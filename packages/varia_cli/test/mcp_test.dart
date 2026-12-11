@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:varia_cli/src/mcp/app_tools.dart';
import 'package:varia_cli/src/mcp/docs.dart';
import 'package:varia_cli/src/mcp/docs.g.dart';
import 'package:varia_cli/src/mcp/project_tools.dart';
import 'package:varia_cli/varia_cli.dart';

import 'mcp_client.dart';

late Directory repo;

void write(String path, String content) => File(p.join(repo.path, path))
  ..createSync(recursive: true)
  ..writeAsStringSync(content);

bool exists(String path) => File(p.join(repo.path, path)).existsSync();

Future<void> git(List<String> args) async {
  final r = await Process.run('git', args, workingDirectory: repo.path);
  if (r.exitCode != 0) throw StateError('git $args: ${r.stderr}');
}

const contract = '''
import 'package:varia/varia.dart';

@Feature('checkout', description: 'Checkout flow')
abstract class Checkout {
  String title();
}
''';

const v1 = '''
import 'package:varia/varia.dart';

import '../checkout.dart';
import 'button.dart';

@Variant('v1', isDefault: true, status: VariantStatus.live)
class CheckoutV1 extends Checkout {
  @override
  String title() => button('Pay');
}
''';

const v2 = '''
import 'package:varia/varia.dart';

import '../checkout.dart';
import '../v1/button.dart';

@Variant('v2', flag: 'checkout_v2')
class CheckoutV2 extends Checkout {
  @override
  String title() => button('Pay now');
}
''';

Future<McpTestClient> connect({VariaAppConnect? app}) =>
    McpTestClient.connect([
      ProjectToolset(repo.path),
      AppToolset(connect: app),
    ]);

/// A [VariaApp] that records the calls and answers a fixed state.
final class FakeApp implements VariaApp {
  final calls = <(String, Map<String, String>)>[];
  var closed = false;

  @override
  Future<Map<String, Object?>> call(String method,
      [Map<String, String> args = const {}]) async {
    calls.add((method, args));
    return {'attached': true, 'environment': 'dev', 'method': method};
  }

  @override
  Future<void> close() async => closed = true;
}

void main() {
  setUp(() async {
    repo = await Directory.systemTemp.createTemp('varia_mcp_test');
    write('varia.yaml', 'protected_environments: [prd]\n');
    write('varia/environments/dev.yaml', 'name: dev\n');
    write('varia/environments/prd.yaml',
        'name: prd\nfeatures:\n  checkout: v1\n');
    write('lib/features/checkout/checkout.dart', contract);
    write('lib/features/checkout/v1/checkout_v1.dart', v1);
    write('lib/features/checkout/v1/button.dart',
        'String button(String s) => s;\n');
    write('lib/features/checkout/v2/checkout_v2.dart', v2);
    write('lib/home.dart',
        "import 'features/checkout/v2/checkout_v2.dart';\n");
    await git(['init', '-q']);
    await git(['config', 'user.email', 'test@example.com']);
    await git(['config', 'user.name', 'test']);
    await git(['add', '.']);
    await git(['commit', '-qm', 'init']);
  });

  tearDown(() => repo.delete(recursive: true));

  group('server', () {
    test('lists every tool with a description and annotations', () async {
      final client = await connect();
      final tools = await client.listTools();
      expect(tools.tools.map((t) => t.name), unorderedEquals([
        'varia_status',
        'varia_feature',
        'varia_variant',
        'varia_fork',
        'varia_rename',
        'varia_check',
        'varia_fix',
        'varia_flatten',
        'varia_make_feature',
        'varia_adopt',
        'varia_cleanup',
        'varia_explain',
        'varia_docs',
        'varia_connect',
        'varia_app_state',
        'varia_set_variant',
        'varia_set_flag',
        'varia_clear_overrides',
      ]));
      for (final tool in tools.tools) {
        expect(tool.description, isNotEmpty, reason: tool.name);
        expect(tool.inputSchema['type'], 'object', reason: tool.name);
      }
      final status = tools.tools.firstWhere((t) => t.name == 'varia_status').json;
      expect((status['annotations'] as Map)['readOnlyHint'], isTrue);
    });

    test('older clients initialize and get the instructions', () async {
      final client = await McpTestClient.connect(
          [ProjectToolset(repo.path)],
          legacy: true);
      final status = await client.json('varia_status');
      expect(status['features'], hasLength(1));
    });

    test('varia mcp serves over streams until the client closes', () async {
      final toServer = StreamController<List<int>>();
      final fromServer = StreamController<List<int>>();
      final lines = fromServer.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .asBroadcastStream();
      final done = runMcp(repo.path,
          input: toServer.stream, output: fromServer.sink);
      toServer.add(utf8.encode('${jsonEncode({
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'initialize',
            'params': {
              'protocolVersion': '2025-06-18',
              'capabilities': <String, Object?>{},
              'clientInfo': {'name': 'test', 'version': '0'},
            },
          })}\n'));
      final answer = jsonDecode(await lines.first) as Map<String, Object?>;
      final result = answer['result']! as Map<String, Object?>;
      expect((result['serverInfo']! as Map)['name'], 'varia');
      expect((result['serverInfo']! as Map)['version'], packageVersion);
      expect(result['instructions'], contains('Never edit a shipped variant'));
      await toServer.close();
      expect(await done.timeout(const Duration(seconds: 10)), 0);
    });
  });

  group('project', () {
    test('varia_status is status --json', () async {
      final client = await connect();
      final status = await client.json('varia_status');
      expect(status['project'], repo.path);
      expect(status['manifest'], 'missing');
      final feature = (status['features']! as List).single as Map;
      expect(feature['id'], 'checkout');
      expect((feature['variants'] as List).map((v) => (v as Map)['id']),
          ['v1', 'v2']);
    });

    test('varia_feature says what is shipped and what imports variants',
        () async {
      final client = await connect();
      final feature = await client.json('varia_feature', {'feature': 'checkout'});
      final variants =
          (feature['variants']! as List).cast<Map<String, Object?>>();
      expect(variants.first['shipped'], isTrue);
      expect(variants.first['protectedBecause'], 'status live');
      expect(variants.first['pinnedIn'], ['prd']);
      expect(variants.first['folder'], 'lib/features/checkout/v1');
      expect(variants.last['shipped'], isFalse);
      expect(variants.last['flag'], 'checkout_v2');
      expect(feature['nextVariant'], 'v3');
      expect(feature['directImports'], [
        {'file': 'lib/home.dart', 'imports': 'lib/features/checkout/v2'},
      ]);

      final unknown = await client.call('varia_feature', {'feature': 'nope'});
      expect(unknown.isError, isTrue);
      expect(unknown.text, contains('the features are: checkout'));
    });

    test('a variant pinned in a protected environment is shipped', () async {
      write('varia/environments/prd.yaml',
          'name: prd\nfeatures:\n  checkout: v2\n');
      final client = await connect();
      final feature = await client.json('varia_feature', {'feature': 'checkout'});
      final v2 = (feature['variants']! as List).last as Map;
      expect(v2['shipped'], isTrue);
      expect(v2['protectedBecause'], 'pinned in prd');
    });

    test('varia_variant is a dry run until apply', () async {
      final client = await connect();
      final dry = await client.json('varia_variant', {'feature': 'checkout'});
      expect(dry['applied'], isFalse);
      expect(dry['output'], contains('lib/features/checkout/v3/checkout_v3.dart'));
      expect(exists('lib/features/checkout/v3/checkout_v3.dart'), isFalse);

      final applied = await client.json(
          'varia_variant', {'feature': 'checkout', 'apply': true});
      expect(applied['applied'], isTrue);
      expect(applied['next'], contains('build_runner'));
      expect(exists('lib/features/checkout/v3/checkout_v3.dart'), isTrue);
    });

    test('varia_variant passes its options and reports errors', () async {
      final client = await connect();
      final applied = await client.json('varia_variant', {
        'feature': 'checkout',
        'from': 'v1',
        'id': 'v5',
        'flag': 'new_checkout',
        'apply': true,
      });
      expect(applied['applied'], isTrue);
      final source = File(p.join(
              repo.path, 'lib/features/checkout/v5/checkout_v5.dart'))
          .readAsStringSync();
      expect(source, contains("@Variant('v5', flag: 'new_checkout', created: '"));

      final error = await client.call('varia_variant', {'feature': 'nope'});
      expect(error.isError, isTrue);

      final missing = await client.call('varia_variant');
      expect(missing.isError, isTrue);
      expect(missing.text, contains('feature'));
    });

    test('varia_fork is a dry run until apply', () async {
      final client = await connect();
      const file = 'lib/features/checkout/v1/button.dart';
      final dry = await client.json('varia_fork', {'file': file});
      expect(dry['output'], contains('would create lib/features/checkout/v2/button.dart'));
      expect(dry['output'], contains('would update lib/features/checkout/v2/checkout_v2.dart'));
      expect(exists('lib/features/checkout/v2/button.dart'), isFalse);

      await client.json('varia_fork', {'file': file, 'apply': true});
      expect(exists('lib/features/checkout/v2/button.dart'), isTrue);
      expect(
          File(p.join(repo.path, 'lib/features/checkout/v2/checkout_v2.dart'))
              .readAsStringSync(),
          contains("import 'button.dart';"));
    });

    test('varia_rename is a dry run until apply', () async {
      final client = await connect();
      final dry = await client.json(
          'varia_rename', {'feature': 'checkout', 'from': 'v2', 'to': 'v3'});
      expect(dry['applied'], isFalse);
      expect(exists('lib/features/checkout/v2/checkout_v2.dart'), isTrue);
      await client.json('varia_rename',
          {'feature': 'checkout', 'from': 'v2', 'to': 'v3', 'apply': true});
      expect(exists('lib/features/checkout/v3/checkout_v3.dart'), isTrue);
    });

    test('varia_check lists violations with the fix', () async {
      final client = await connect();
      expect((await client.json('varia_check'))['ok'], isTrue);

      write('lib/features/checkout/v1/checkout_v1.dart',
          v1.replaceFirst("'Pay'", "'Pay!'"));
      final result = await client.json('varia_check');
      expect(result['ok'], isFalse);
      final violation = (result['violations']! as List).single as Map;
      expect(violation['kind'], 'variant');
      expect(violation['variant'], 'checkout@v1');
      expect(violation['files'],
          ['lib/features/checkout/v1/checkout_v1.dart']);
      expect(violation['fix'], contains('varia_variant'));

      final allowed = await client.json('varia_check', {
        'allow': ['checkout@v1'],
      });
      expect(allowed['ok'], isTrue);
    });

    test('varia_check reports protected paths', () async {
      write('varia.yaml',
          'protected_environments: [prd]\nprotected_paths: [lib/home.dart]\n');
      await git(['commit', '-qam', 'config']);
      write('lib/home.dart', '// changed\n');
      final client = await connect();
      final result = await client.json('varia_check');
      final violation = (result['violations']! as List).single as Map;
      expect(violation['kind'], 'path');
      expect(violation['path'], 'lib/home.dart');
      expect(result['protectedPathPatterns'], ['lib/home.dart']);
    });

    test('varia_check explains a bad base', () async {
      final client = await connect();
      final result = await client.call('varia_check', {'base': 'nope'});
      expect(result.isError, isTrue);
      expect(result.text, contains('nope'));
    });

    test('varia_cleanup lists what can go', () async {
      write('varia/environments/prd.yaml',
          'name: prd\nfeatures:\n  checkout: v2\n');
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1.replaceFirst('VariantStatus.live', 'VariantStatus.deprecated'));
      final client = await connect();
      final items = (await client.json('varia_cleanup'))['items']! as List;
      expect(items.single, {
        'kind': 'blocked',
        'variant': 'checkout@v1',
        'detail': 'is the default; make a newer variant the default first',
      });
    });

    test('varia_explain explains rules and lists topics', () async {
      final client = await connect();
      final topics = await client.json('varia_explain');
      expect(topics['topics'], containsPair('varia_raw_flag_read', 'lint (warning)'));
      final lint = await client.json(
          'varia_explain', {'topic': 'varia_direct_variant_use'});
      expect(lint['fix'], contains('context.feature'));
      final loose = await client.json('varia_explain', {'topic': 'Resolution'});
      expect(loose['topic'], 'resolution');
      final unknown = await client.call('varia_explain', {'topic': 'zzz'});
      expect(unknown.isError, isTrue);
    });

    test('varia_docs searches the packaged docs and reads pages', () async {
      final client = await connect();
      final index = await client.json('varia_docs');
      final pages = (index['pages']! as List).map((p) => (p as Map)['page']);
      expect(pages, containsAll(['guide.md', 'docs/cli.md', 'docs/mcp.md',
          'skills/varia/SKILL.md']));

      final found = await client.json('varia_docs', {'query': 'remote flags'});
      final first = (found['results']! as List).first as Map;
      expect(first['heading'], contains('Remote flags'));

      final page = await client.json('varia_docs', {'page': 'docs/mcp.md'});
      expect(page['text'], startsWith('# MCP server reference'));
      final missing = await client.call('varia_docs', {'page': 'nope.md'});
      expect(missing.isError, isTrue);
    });
  });

  group('docs index', () {
    test('splits at headings outside code and ranks every word first', () {
      final docs = DocsIndex({
        'a.md': '# A\n\nintro\n\n## Flags\n\nflag text\n\n```\n## not a heading\n```\n',
        'b.md': '# B\n\n## Other\n\nflags and versions\n',
      });
      expect(docs.sections.map((s) => s.heading), ['A', 'Flags', 'Other']);
      final results =
          docs.search('flags versions')['results']! as List<Object?>;
      expect((results.first! as Map)['page'], 'b.md');
    });

    test('the packaged docs include the skills init writes', () {
      expect(docsPages['skills/varia/SKILL.md'], skillFiles['varia/SKILL.md']);
    });
  });

  group('running app', () {
    test('needs an app first', () async {
      final client = await connect();
      final result = await client.call('varia_app_state');
      expect(result.isError, isTrue);
      expect(result.text, contains('varia_connect'));
    });

    test('connects once and sends the extension calls', () async {
      final app = FakeApp();
      final uris = <Uri>[];
      final client = await connect(app: (uri) async {
        uris.add(uri);
        return app;
      });
      const uri = 'http://127.0.0.1:1234/abc=/';
      final state = await client.json('varia_connect', {'vmService': uri});
      expect(state['app'], uri);
      await client.json('varia_set_variant',
          {'feature': 'checkout', 'variant': 'v2'});
      await client.json('varia_set_flag', {'flag': 'checkout_v2', 'value': true});
      await client.json('varia_set_flag', {'flag': 'checkout_v2', 'value': null});
      await client.json('varia_set_variant', {'feature': 'checkout'});
      await client.json('varia_clear_overrides');
      expect(uris, [Uri.parse(uri)]);
      expect(app.calls.map((c) => '${c.$1} ${c.$2}'), [
        'getState {}',
        'setVariantOverride {feature: checkout, variant: v2}',
        'setFlagOverride {flag: checkout_v2, value: true}',
        'setFlagOverride {flag: checkout_v2, value: }',
        'setVariantOverride {feature: checkout, variant: }',
        'clearOverrides {}',
      ]);
      final bad = await client.call('varia_set_flag', {'flag': 'x', 'value': 'yes'});
      expect(bad.isError, isTrue);
    });

    test('talks to a real VM service', () async {
      final process = await Process.start(Platform.resolvedExecutable, [
        '--enable-vm-service=0',
        p.join('test', 'fixtures', 'fake_app.dart'),
      ]);
      addTearDown(process.kill);
      final uri = Completer<String>();
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        final match = RegExp(r'listening on (http\S+)').firstMatch(line);
        if (match != null && !uri.isCompleted) uri.complete(match[1]);
      });
      process.stderr.drain<void>();
      final address = await uri.future.timeout(const Duration(seconds: 30));

      final client = await connect(app: VmServiceApp.connect);
      final connected =
          await client.json('varia_connect', {'vmService': address});
      expect(connected['environment'], 'dev');
      final features = connected['features']! as List;
      expect((features.single as Map)['active'], 'v1');

      final overridden = await client.json(
          'varia_set_variant', {'feature': 'checkout', 'variant': 'v3'});
      expect(((overridden['features']! as List).single as Map)['reason'],
          'override');
      final flagged = await client.json(
          'varia_set_flag', {'flag': 'checkout_v2', 'value': true});
      expect(((flagged['flags']! as List).single as Map)['value'], isTrue);
      final cleared = await client.json('varia_clear_overrides');
      expect(((cleared['features']! as List).single as Map)['active'], 'v1');

      final error = await client.call(
          'varia_set_variant', {'feature': 'nope', 'variant': 'v1'});
      expect(error.isError, isTrue);
      expect(error.text, contains('Unknown feature nope'));
    });

    test('webSocketUri turns the printed URI into the WebSocket one', () {
      expect(webSocketUri(Uri.parse('http://127.0.0.1:8181/abc=/')),
          Uri.parse('ws://127.0.0.1:8181/abc=/ws'));
      expect(webSocketUri(Uri.parse('ws://127.0.0.1:8181/abc=/ws')),
          Uri.parse('ws://127.0.0.1:8181/abc=/ws'));
    });
  });

  group('cli', () {
    Future<(int, String)> varia(List<String> args) async {
      final out = StringBuffer();
      final code = await runVaria(args, out: out, root: repo.path);
      return (code, out.toString());
    }

    test('init --skills writes the skill and updates it', () async {
      final (code, out) = await varia(['init', '--skills']);
      expect(code, 0, reason: out);
      final skill = File(p.join(repo.path, '.claude/skills/varia/SKILL.md'));
      expect(skill.readAsStringSync(), skillFiles['varia/SKILL.md']);
      expect(out, contains('created .claude/skills/varia/SKILL.md'));
      skill.writeAsStringSync('old');
      final (_, again) = await varia(['init', '--skills']);
      expect(again, contains('updated .claude/skills/varia/SKILL.md'));
      final (_, same) = await varia(['init', '--skills']);
      expect(same, contains('exists  .claude/skills/varia/SKILL.md'));
    });

    test('mcp rejects a missing project and a bad URI', () async {
      final (code, out) = await varia(['mcp', '--project', 'nope']);
      expect(code, 64);
      expect(out, contains('does not exist'));
      final (code2, out2) = await varia(['mcp', '--vm-service', 'nope']);
      expect(code2, 64);
      expect(out2, contains('expects a URI'));
    });

    test('fork --dry-run writes nothing', () async {
      final (code, out) = await varia(
          ['fork', 'lib/features/checkout/v1/button.dart', '--dry-run']);
      expect(code, 0, reason: out);
      expect(out, contains('would create lib/features/checkout/v2/button.dart'));
      expect(exists('lib/features/checkout/v2/button.dart'), isFalse);
    });
  });

  group('auto variant and classes', () {
    test('varia_fix moves an edit of a shipped variant, dry run first',
        () async {
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1.replaceFirst("button('Pay')", "button('Pay!')"));
      final client = await connect();
      final dry = await client.json('varia_fix');
      expect(dry['applied'], isFalse);
      expect(dry['actions'], contains('would create lib/features/checkout/v3/checkout_v3.dart'));
      final applied = await client.json('varia_fix', {'apply': true});
      expect(applied['ok'], isTrue, reason: '$applied');
      expect(exists('lib/features/checkout/v3/checkout_v3.dart'), isTrue);
      expect((await client.json('varia_check'))['ok'], isTrue);
      final feature = await client.json('varia_feature', {'feature': 'checkout'});
      final v3 = (feature['variants']! as List).last as Map;
      expect(v3['extends'], 'CheckoutV1');
      expect(v3['created'], isNotNull);
    });

    test('varia_make_feature and varia_adopt', () async {
      write('lib/services/greeter.dart',
          "class Greeter {\n  String hello() => 'hi';\n}\n");
      write('lib/services/loud.dart',
          "import 'greeter.dart';\n\nclass Loud implements Greeter {\n  @override\n  String hello() => 'HI';\n}\n");
      final client = await connect();
      final made = await client.json('varia_make_feature',
          {'file': 'lib/services/greeter.dart', 'class': 'Greeter', 'apply': true});
      expect(made['output'], contains('greeter: Greeter is now the contract'));
      final adopted = await client.json('varia_adopt', {
        'file': 'lib/services/loud.dart',
        'class': 'Loud',
        'feature': 'greeter',
        'apply': true,
      });
      expect(adopted['output'], contains('greeter@v2: Loud now extends Greeter'));
      final status = await client.json('varia_status');
      final greeter = (status['features']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere((f) => f['id'] == 'greeter');
      expect((greeter['variants']! as List).length, 2);
    });
  });
}
