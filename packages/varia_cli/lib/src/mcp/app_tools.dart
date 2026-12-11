import 'dart:async';

import 'package:vm_service/vm_service.dart' as vm;
import 'package:vm_service/vm_service_io.dart' as vm_io;

import 'server.dart';

/// The `ext.varia.*` service extensions of a running app, as `varia mcp`
/// reaches them. [VmServiceApp] is the real one; tests give their own.
abstract interface class VariaApp {
  /// Runs `ext.varia.<method>` with [args] and returns its JSON answer.
  Future<Map<String, Object?>> call(String method,
      [Map<String, String> args]);

  /// Closes the connection.
  Future<void> close();
}

/// Opens a [VariaApp] at a VM service URI.
typedef VariaAppConnect = Future<VariaApp> Function(Uri uri);

/// [VariaApp] over the VM service of a debug or profile build.
final class VmServiceApp implements VariaApp {
  VmServiceApp._(this._service, this._isolate);

  /// Connects to the VM service at [uri] (the `http://.../<code>=/` that
  /// `flutter run` prints, or its `ws://.../ws` form) and finds the isolate
  /// with the Varia extensions, waiting up to [wait] for them (VariaScope
  /// registers them when it first builds).
  static Future<VmServiceApp> connect(Uri uri,
      {Duration wait = const Duration(seconds: 10)}) async {
    final vm.VmService service;
    try {
      service = await vm_io.vmServiceConnectUri('${webSocketUri(uri)}');
    } on Object catch (error) {
      throw McpToolError('could not connect to the VM service at $uri '
          '($error); is the app still running?');
    }
    try {
      final added = Completer<String>();
      final subscription = service.onIsolateEvent.listen((event) {
        if (event.kind == vm.EventKind.kServiceExtensionAdded &&
            event.extensionRPC == _probe &&
            !added.isCompleted) {
          added.complete(event.isolate!.id!);
        }
      });
      await service.streamListen(vm.EventStreams.kIsolate);
      String? isolate;
      for (final ref in (await service.getVM()).isolates ?? <vm.IsolateRef>[]) {
        final found = await service.getIsolate(ref.id!);
        if (found.extensionRPCs?.contains(_probe) ?? false) {
          isolate = ref.id;
          break;
        }
      }
      isolate ??= await added.future.timeout(
        wait,
        onTimeout: () => throw const McpToolError(
          'the app has no Varia extensions: they come with VariaScope, in '
          'debug and profile builds only',
        ),
      );
      await subscription.cancel();
      return VmServiceApp._(service, isolate);
    } on Object {
      await service.dispose();
      rethrow;
    }
  }

  static const _probe = 'ext.varia.getState';

  final vm.VmService _service;
  final String _isolate;

  @override
  Future<Map<String, Object?>> call(String method,
      [Map<String, String> args = const {}]) async {
    final vm.Response response;
    try {
      response = await _service.callServiceExtension('ext.varia.$method',
          isolateId: _isolate, args: args);
    } on vm.RPCError catch (error) {
      throw McpToolError('ext.varia.$method failed: '
          '${error.details ?? error.message}');
    } on vm.SentinelException {
      throw const McpToolError('the app stopped; connect again');
    }
    final json = Map<String, Object?>.from(response.json ?? const {})
      ..remove('type');
    return json;
  }

  @override
  Future<void> close() => _service.dispose();
}

/// The WebSocket URI of the VM service at [uri]: `http://host:port/code=/`
/// becomes `ws://host:port/code=/ws`.
Uri webSocketUri(Uri uri) {
  if (uri.scheme == 'ws' || uri.scheme == 'wss') return uri;
  final path = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
  return uri.replace(
      scheme: uri.scheme == 'https' ? 'wss' : 'ws', path: '${path}ws');
}

final _appArg = Schema.string(
  description: 'The VM service URI of the app (the "app" varia_connect '
      'returns). Default: the app connected last, or the one of '
      '--vm-service.',
);

/// The tools of a running app: `varia_connect`, `varia_app_state`,
/// `varia_set_variant`, `varia_set_flag` and `varia_clear_overrides`,
/// through the `ext.varia.*` extensions VariaScope registers.
final class AppToolset extends McpToolset {
  /// The tools; [vmService] is the app to use when none is connected.
  AppToolset({this.vmService, VariaAppConnect? connect})
      : _connect = connect ?? VmServiceApp.connect;

  /// The app of `--vm-service`.
  final Uri? vmService;

  final VariaAppConnect _connect;
  final _apps = <String, VariaApp>{};
  String? _last;

  Future<(String, VariaApp)> _app(Map<String, Object?> arguments) async {
    final given = textArg(arguments, 'app');
    final key = given ?? _last ?? vmService?.toString();
    if (key == null) {
      throw const McpToolError('no app: run the app with flutter run and '
          'call varia_connect with the VM service URI it prints '
          '(http://127.0.0.1:<port>/<code>=/)');
    }
    return (key, _apps[key] ?? await _open(key));
  }

  Future<VariaApp> _open(String key) async {
    final uri = Uri.tryParse(key);
    if (uri == null || !uri.hasScheme) {
      throw McpToolError('"$key" is not a VM service URI, as '
          'http://127.0.0.1:<port>/<code>=/');
    }
    final app = await _connect(uri);
    _apps[key] = app;
    _last = key;
    return app;
  }

  Future<Map<String, Object?>> _call(Map<String, Object?> arguments,
      String method, [Map<String, String> args = const {}]) async {
    final (key, app) = await _app(arguments);
    final Map<String, Object?> state;
    try {
      state = await app.call(method, args);
    } on McpToolError {
      // A stale connection (hot restart, new run): forget it.
      _apps.remove(key);
      rethrow;
    }
    if (state['attached'] == false) {
      throw const McpToolError('the app has no VariaScope attached yet');
    }
    return {'app': key, ...state};
  }

  @override
  List<McpTool> get tools => [
        McpTool(
          Tool(
            name: 'varia_connect',
            description:
                'Connects to a running app (debug or profile, with '
                'VariaScope) through the VM service URI flutter run prints, '
                'and returns its state, as varia_app_state. The other app '
                'tools then use it by default.',
            inputSchema: Schema.object(
              properties: {
                'vmService': Schema.string(
                    description: 'The URI flutter run prints, as '
                        'http://127.0.0.1:50300/abc=/'),
              },
              required: ['vmService'],
            ),
            annotations: ToolAnnotations.readOnly,
          ),
          (arguments) async {
            final key = requiredText(arguments, 'vmService');
            await _apps.remove(key)?.close();
            await _open(key);
            return _call({'app': key}, 'getState');
          },
        ),
        McpTool(
          Tool(
            name: 'varia_app_state',
            description:
                'The state of the running app: environment, app version, '
                'every feature with the active variant, why (override, '
                'environment, flag, fallback) and the trace, every flag '
                'with its value and source, the overrides, and issues.',
            inputSchema: Schema.object(properties: {'app': _appArg}),
            annotations: ToolAnnotations.readOnly,
          ),
          (arguments) => _call(arguments, 'getState'),
        ),
        McpTool(
          Tool(
            name: 'varia_set_variant',
            description:
                'Overrides the variant of a feature in the running app, as '
                'the debug panel does: the UI switches at once. "variant" '
                '"off" turns the feature off; empty or absent clears the '
                'override. Returns the new state.',
            inputSchema: Schema.object(
              properties: {
                'feature': Schema.string(description: 'The feature id.'),
                'variant': Schema.string(
                    description: 'A variant id, "off", or empty to clear.'),
                'app': _appArg,
              },
              required: ['feature'],
            ),
            annotations: const ToolAnnotations(idempotentHint: true),
          ),
          (arguments) => _call(arguments, 'setVariantOverride', {
            'feature': requiredText(arguments, 'feature'),
            'variant': textArg(arguments, 'variant') ?? '',
          }),
        ),
        McpTool(
          Tool(
            name: 'varia_set_flag',
            description:
                'Overrides a flag in the running app: true or false, or '
                'null to clear the override. Returns the new state.',
            inputSchema: Schema.object(
              properties: {
                'flag': Schema.string(description: 'The flag name.'),
                'value': Schema.nullableBoolean(
                    description: 'true, false, or null to clear.'),
                'app': _appArg,
              },
              required: ['flag'],
            ),
            annotations: const ToolAnnotations(idempotentHint: true),
          ),
          (arguments) {
            final value = arguments['value'];
            if (value != null && value is! bool) {
              throw const McpToolError('"value" must be true, false or null');
            }
            return _call(arguments, 'setFlagOverride', {
              'flag': requiredText(arguments, 'flag'),
              'value': value == null ? '' : '$value',
            });
          },
        ),
        McpTool(
          Tool(
            name: 'varia_clear_overrides',
            description: 'Clears every variant and flag override of the '
                'running app. Returns the new state.',
            inputSchema: Schema.object(properties: {'app': _appArg}),
            annotations: const ToolAnnotations(idempotentHint: true),
          ),
          (arguments) => _call(arguments, 'clearOverrides'),
        ),
      ];

  @override
  Future<void> close() async {
    for (final app in _apps.values) {
      await app.close();
    }
    _apps.clear();
  }
}
