// End to end: starts the Dart language server (the same one VS Code uses)
// on a temporary project that enables this plugin, and checks the quick fixes
// offered at each Varia diagnostic.
@Tags(['e2e'])
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory project;
  late _Lsp lsp;

  setUpAll(() async {
    final pluginDir = Directory.current.path; // packages/varia_lints
    final variaDir = p.normalize(p.join(pluginDir, '..', 'varia'));
    project = await Directory.systemTemp.createTemp('varia_lints_e2e');
    void write(String path, String content) =>
        File(p.join(project.path, path))
          ..createSync(recursive: true)
          ..writeAsStringSync(content);

    write('pubspec.yaml', '''
name: app
environment:
  sdk: ^3.6.0
dependencies:
  varia:
    path: $variaDir
''');
    write('analysis_options.yaml', '''
plugins:
  varia_lints:
    path: $pluginDir
    diagnostics:
      varia_prefer_extends: true
''');
    write('lib/checkout/checkout.dart', '''
import 'package:varia/varia.dart';

@Feature('checkout')
abstract class Checkout {
  String title();
}
''');
    write('lib/checkout/v1/checkout_v1.dart', '''
import 'package:varia/varia.dart';

import '../checkout.dart';

@Variant('v1', isDefault: true)
class CheckoutV1 extends Checkout {
  @override
  String title() => 'v1';
}
''');
    write('lib/checkout/v2/checkout_v2.dart', '''
import 'package:varia/varia.dart';

import '../checkout.dart';

@Variant('v2', flag: 'checkout_v2')
class CheckoutV2 implements Checkout {
  @override
  String title() => 'v2';
}
''');
    write('lib/screen.dart', '''
import 'package:varia/varia.dart';

import 'checkout/v1/checkout_v1.dart';

String withVaria(Varia varia) => CheckoutV1().title();

String withoutVaria() => CheckoutV1().title();
''');
    final pub = await Process.run('dart', ['pub', 'get'], workingDirectory: project.path);
    expect(pub.exitCode, 0, reason: '${pub.stdout}${pub.stderr}');

    lsp = await _Lsp.start(project.path);
    for (final file in [
      'lib/screen.dart',
      'lib/checkout/v2/checkout_v2.dart',
    ]) {
      lsp.open(p.join(project.path, file));
    }
  });

  tearDownAll(() async {
    lsp.dispose();
    await project.delete(recursive: true);
  });

  Future<List<String>> fixesFor(String file, String code, int line) async {
    final path = p.join(project.path, file);
    final diagnostic = await lsp.diagnostic(path, code, line);
    return lsp.quickFixes(path, diagnostic);
  }

  test('implements → extends', () async {
    final fixes =
        await fixesFor('lib/checkout/v2/checkout_v2.dart', 'varia_prefer_extends', 5);
    expect(fixes, contains("Use 'extends Checkout' → extends Checkout"));
  });

  test('direct variant use → varia.get when a Varia is in scope', () async {
    final fixes = await fixesFor('lib/screen.dart', 'varia_direct_variant_use', 4);
    expect(fixes, contains(startsWith("Ask Varia for 'Checkout'")));
    expect(fixes.join(), contains('varia.get<Checkout>()'));
    expect(fixes.join(), contains("import 'package:app/checkout/checkout.dart';"));
  });

  test('no fix when neither a BuildContext nor a Varia is in scope', () async {
    final fixes = await fixesFor('lib/screen.dart', 'varia_direct_variant_use', 6);
    expect(fixes.where((f) => f.startsWith('Ask Varia')), isEmpty);
  });
}

/// Just enough of an LSP client for these tests.
class _Lsp {
  _Lsp(this._process) {
    _process.stdout.listen(_onData);
    _process.stderr.drain<void>();
  }

  static Future<_Lsp> start(String root) async {
    final lsp = _Lsp(await Process.start(
      'dart',
      ['language-server', '--client-id=varia-lints-test', '--client-version=1'],
      workingDirectory: root,
    ));
    await lsp._request('initialize', {
      'processId': pid,
      'rootUri': Uri.directory(root).toString(),
      'capabilities': {
        'textDocument': {
          'codeAction': {
            'codeActionLiteralSupport': {
              'codeActionKind': {'valueSet': ['quickfix']},
            },
          },
        },
        'workspace': {
          'workspaceEdit': {'documentChanges': true},
        },
      },
    });
    lsp._send({'method': 'initialized', 'params': <String, Object?>{}});
    return lsp;
  }

  final Process _process;
  final _pending = <int, Completer<Object?>>{};
  final _diagnostics = <String, List<Map<String, Object?>>>{};
  final _diagnosticsChanged = StreamController<void>.broadcast();
  var _buffer = <int>[];
  var _id = 1;

  void open(String path) => _send({
        'method': 'textDocument/didOpen',
        'params': {
          'textDocument': {
            'uri': Uri.file(path).toString(),
            'languageId': 'dart',
            'version': 1,
            'text': File(path).readAsStringSync(),
          },
        },
      });

  /// Waits for [code] reported on 0-based [line] of [path].
  Future<Map<String, Object?>> diagnostic(String path, String code, int line) async {
    final uri = Uri.file(path).toString();
    Map<String, Object?>? find() {
      for (final d in _diagnostics[uri] ?? const <Map<String, Object?>>[]) {
        final start = (d['range']! as Map)['start'] as Map;
        if ('${d['code']}'.endsWith(code) && start['line'] == line) return d;
      }
      return null;
    }

    final deadline = DateTime.now().add(const Duration(minutes: 3));
    while (find() == null) {
      if (DateTime.now().isAfter(deadline)) {
        fail('$code not reported on line $line of $path: ${_diagnostics[uri]}');
      }
      await _diagnosticsChanged.stream.first
          .timeout(const Duration(seconds: 5), onTimeout: () {});
    }
    return find()!;
  }

  /// "title → new text, new text" for every quick fix at [diagnostic].
  Future<List<String>> quickFixes(String path, Map<String, Object?> diagnostic) async {
    final actions = await _request('textDocument/codeAction', {
      'textDocument': {'uri': Uri.file(path).toString()},
      'range': diagnostic['range'],
      'context': {
        'diagnostics': [diagnostic],
      },
    }) as List<Object?>? ?? const [];
    return [
      for (final action in actions.cast<Map<String, Object?>>())
        if ('${action['kind']}'.startsWith('quickfix'))
          '${action['title']} → ${[
            for (final change in ((action['edit'] as Map?)?['documentChanges'] as List?) ?? const [])
              for (final edit in (change as Map)['edits'] as List) (edit as Map)['newText'],
          ].join(', ')}',
    ];
  }

  Future<Object?> _request(String method, Object params) {
    final id = _id++;
    final completer = _pending[id] = Completer<Object?>();
    _send({'id': id, 'method': method, 'params': params});
    return completer.future;
  }

  void _send(Map<String, Object?> message) {
    final body = utf8.encode(jsonEncode({'jsonrpc': '2.0', ...message}));
    _process.stdin
      ..add(utf8.encode('Content-Length: ${body.length}\r\n\r\n'))
      ..add(body);
  }

  void _onData(List<int> data) {
    _buffer.addAll(data);
    while (true) {
      final text = latin1.decode(_buffer, allowInvalid: true);
      final headerEnd = text.indexOf('\r\n\r\n');
      if (headerEnd < 0) return;
      final length = int.parse(
          RegExp(r'Content-Length: (\d+)', caseSensitive: false)
              .firstMatch(text.substring(0, headerEnd))![1]!);
      if (_buffer.length < headerEnd + 4 + length) return;
      final body = _buffer.sublist(headerEnd + 4, headerEnd + 4 + length);
      _buffer = _buffer.sublist(headerEnd + 4 + length);
      final message = jsonDecode(utf8.decode(body)) as Map<String, Object?>;
      final id = message['id'];
      final method = message['method'];
      if (method == null) {
        // A response to one of our requests.
        _pending.remove(id)?.complete(message['result']);
      } else if (id != null) {
        _send({'id': id, 'result': null}); // a request from the server
      } else if (method == 'textDocument/publishDiagnostics') {
        final params = message['params']! as Map<String, Object?>;
        _diagnostics[params['uri']! as String] =
            (params['diagnostics']! as List).cast<Map<String, Object?>>();
        _diagnosticsChanged.add(null);
      }
    }
  }

  void dispose() {
    _process.kill();
    _diagnosticsChanged.close();
  }
}
