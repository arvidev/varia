import 'dart:async';
import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart' as mcp;
import 'package:test/test.dart';
import 'package:varia_cli/src/mcp/server.dart';

/// A tool as `tools/list` lists it.
final class ListedTool {
  ListedTool(this.json);

  final Map<String, Object?> json;

  String get name => json['name']! as String;
  String? get description => json['description'] as String?;
  Map<String, Object?> get inputSchema =>
      (json['inputSchema']! as Map).cast<String, Object?>();
}

/// The tools of `tools/list`.
final class ListedTools {
  ListedTools(this.tools);

  final List<ListedTool> tools;
}

/// The result of a `tools/call`.
final class ToolResult {
  ToolResult(this.json);

  final Map<String, Object?> json;

  bool? get isError => json['isError'] as bool?;

  Map<String, Object?>? get structuredContent =>
      (json['structuredContent'] as Map?)?.cast<String, Object?>();

  /// The text of every text content.
  String get text => [
    for (final content in (json['content'] as List? ?? const []))
      if (content is Map && content['type'] == 'text') content['text'],
  ].join('\n');
}

/// A test client of `varia mcp` in plain JSON-RPC, over memory: by default a
/// client of the stateless protocol 2026-07-28 (no `initialize`, the
/// version and the capabilities in the `_meta` of every request); with
/// [legacy], a 2025-06-18 client that initializes first.
final class McpTestClient {
  McpTestClient._(this._toServer, Stream<List<int>> fromServer, this.legacy) {
    fromServer.transform(utf8.decoder).transform(const LineSplitter()).listen((
      line,
    ) {
      final message = jsonDecode(line);
      if (message is! Map) return;
      final id = message['id'];
      final waiting = _pending.remove(id);
      if (waiting != null) waiting.complete(message.cast<String, Object?>());
    });
  }

  /// A server over [toolsets] and a client connected to it, closed after
  /// the test.
  static Future<McpTestClient> connect(
    List<McpToolset> toolsets, {
    bool legacy = false,
  }) async {
    final toServer = StreamController<List<int>>();
    final toClient = StreamController<List<int>>();
    final server = VariaMcpServer(toolsets: toolsets);
    await server.connect(
      mcp.IOStreamTransport(stream: toServer.stream, sink: toClient.sink),
    );
    final client = McpTestClient._(toServer, toClient.stream, legacy);
    addTearDown(() async {
      await server.close();
      await toServer.close();
    });
    if (legacy) {
      final result = await client.request('initialize', {
        'protocolVersion': '2025-06-18',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'test', 'version': '0.0.0'},
      });
      expect(result['instructions'], contains('varia_check'));
      client._notify('notifications/initialized');
    }
    return client;
  }

  final StreamController<List<int>> _toServer;

  /// Whether this client initializes, as clients before 2026-07-28 do.
  final bool legacy;

  final _pending = <Object, Completer<Map<String, Object?>>>{};
  var _id = 0;

  static const _meta = {
    'io.modelcontextprotocol/protocolVersion': '2026-07-28',
    'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
    'io.modelcontextprotocol/clientInfo': {'name': 'test', 'version': '0.0.0'},
  };

  void _send(Map<String, Object?> message) =>
      _toServer.add(utf8.encode('${jsonEncode(message)}\n'));

  void _notify(String method) => _send({'jsonrpc': '2.0', 'method': method});

  /// The answer to [method] with [params]: its result, or a failed test
  /// when the server answers an error.
  Future<Map<String, Object?>> request(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final id = ++_id;
    final answer = Completer<Map<String, Object?>>();
    _pending[id] = answer;
    _send({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': {
        ...params,
        if (!legacy && method != 'initialize') '_meta': _meta,
      },
    });
    final message = await answer.future;
    final error = message['error'];
    if (error != null) fail('$method: $error');
    return (message['result']! as Map).cast<String, Object?>();
  }

  /// `tools/list`.
  Future<ListedTools> listTools() async {
    final result = await request('tools/list');
    return ListedTools([
      for (final tool in result['tools']! as List)
        ListedTool((tool as Map).cast<String, Object?>()),
    ]);
  }

  /// `tools/call` of [name] with [arguments].
  Future<ToolResult> callTool(
    String name, [
    Map<String, Object?> arguments = const {},
  ]) async => ToolResult(
    await request('tools/call', {'name': name, 'arguments': arguments}),
  );

  /// The same as [callTool].
  Future<ToolResult> call(
    String name, [
    Map<String, Object?> arguments = const {},
  ]) => callTool(name, arguments);

  /// The structured content of a successful call of [name].
  Future<Map<String, Object?>> json(
    String name, [
    Map<String, Object?> arguments = const {},
  ]) async {
    final result = await callTool(name, arguments);
    expect(result.isError, isNot(true), reason: result.text);
    return result.structuredContent!;
  }
}
