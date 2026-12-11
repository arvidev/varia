import 'dart:async';
import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart' as mcp;

import 'docs.g.dart' show packageVersion;
import 'schema.dart';

export 'schema.dart';

/// What a tool answers: a JSON object, sent as text and as structured
/// content.
typedef McpToolHandler = FutureOr<Map<String, Object?>> Function(
    Map<String, Object?> arguments);

/// One tool of `varia mcp`: its definition and what runs when it is called.
///
/// A handler returns a JSON object; an [McpToolError] it throws becomes a
/// result with `isError: true` and the message, so the agent reads why.
final class McpTool {
  /// The tool [definition], answered by [handler].
  const McpTool(this.definition, this.handler);

  /// The name, description and input schema the client lists.
  final Tool definition;

  /// Runs a call with its arguments.
  final McpToolHandler handler;

  /// The name of the tool.
  String get name => definition.name;
}

/// A failure a tool explains to the agent: `isError: true` with [message].
final class McpToolError implements Exception {
  /// The failure with [message].
  const McpToolError(this.message);

  /// What went wrong and, when known, how to fix it.
  final String message;

  @override
  String toString() => message;
}

/// A group of tools of `varia mcp`. The server lists [tools] from the start
/// and calls [close] when it stops.
abstract class McpToolset {
  /// A toolset.
  const McpToolset();

  /// The tools of the toolset.
  List<McpTool> get tools;

  /// Releases what the toolset holds (connections). Does nothing by default.
  Future<void> close() async {}
}

/// What the server tells the agent when it connects.
const mcpInstructions = '''
Tools of Varia, feature variants for Flutter and Dart: code is changed by
addition, not replacement. A feature is a contract (an abstract class with
@Feature('id')); each implementation is a variant (a class with
@Variant('v1'), usually in its own folder v1/, v2/...). The app asks for the
contract (context.feature<T>() or varia.get<T>()) and Varia picks the
variant by debug override, environment pin, flag, app version and default.

Rules:
- Never edit a shipped variant (status rollout, live or deprecated, or
  pinned in a protected environment). Create the next variant with
  varia_variant and change the copy; varia_fork copies one more file into
  it.
- Never construct or import a variant class outside its folder; ask Varia
  for the contract.
- New code shared by variants goes in new files; files under
  protected_paths are not edited.
- After changing annotations, run dart run build_runner build (it writes
  lib/varia.g.dart and lib/varia.manifest.json).
- An edit of an older shipped version that newer ones also run is either a
  fix for all of them (hotfix) or a new version. Only the user knows which:
  when varia_fix returns "questions", ask them, never guess.

Tools:
- varia_status: every feature, its variants and environment pins.
- varia_feature: one feature in detail (files, flags, versions, requires).
- varia_variant, varia_fork, varia_rename: change by addition. They are a
  dry run unless "apply": true.
- varia_check: what CI checks; run it after every change and fix each
  violation as its "fix" says.
- varia_fix (auto variant): moves edits made to a shipped variant into a
  new variant on top of the newest (or the one this branch already made);
  "moment": "pr" before a pull request. varia_flatten turns a variant made
  of overrides into a standalone copy.
- varia_make_feature turns a class into a feature (its code becomes v1);
  varia_adopt turns a class into a variant of an existing feature.
- varia_cleanup: variants that can be deleted or deprecated.
- varia_explain: a lint rule, check result or concept of Varia.
- varia_docs: search the Varia guide, reference and skills.
- With the app running (flutter run, debug or profile), varia_connect with
  the VM service URI it prints, then varia_app_state, varia_set_variant,
  varia_set_flag and varia_clear_overrides read and switch it live.''';

/// The MCP server of `varia mcp`: the tools of [toolsets] over any
/// transport, for clients of every protocol version mcp_dart serves.
final class VariaMcpServer {
  /// A server with the tools of [toolsets].
  VariaMcpServer({required List<McpToolset> toolsets})
      : _toolsets = List.unmodifiable(toolsets),
        _server = mcp.McpServer(
          const mcp.Implementation(name: 'varia', version: packageVersion),
          options: const mcp.McpServerOptions(
            capabilities: mcp.ServerCapabilities(
              tools: mcp.ServerCapabilitiesTools(),
            ),
            instructions: mcpInstructions,
          ),
        ) {
    for (final toolset in _toolsets) {
      toolset.tools.forEach(_add);
    }
  }

  final List<McpToolset> _toolsets;
  final mcp.McpServer _server;
  final _done = Completer<void>();

  /// Every tool, by name.
  List<String> get toolNames => [
        for (final toolset in _toolsets)
          for (final tool in toolset.tools) tool.name,
      ];

  /// Completes when the client closes the connection.
  Future<void> get done => _done.future;

  /// Serves the tools over [transport] until it closes.
  Future<void> connect(mcp.Transport transport) async {
    await _server.connect(transport);
    final previous = _server.server.onclose;
    _server.server.onclose = () {
      previous?.call();
      unawaited(_close());
    };
  }

  var _closing = false;

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    for (final toolset in _toolsets) {
      await toolset.close();
    }
    _done.complete();
  }

  /// Stops serving and releases the toolsets.
  Future<void> close() async {
    await _server.close();
    await _close();
  }

  void _add(McpTool tool) => _server.registerTool(
        tool.name,
        description: tool.definition.description,
        inputSchema: tool.definition.inputSchema,
        annotations: tool.definition.annotations.toMcp,
        callback: (args, extra) async {
          try {
            final result =
                await tool.handler(Map<String, Object?>.from(args));
            return mcp.CallToolResult(
              content: [
                mcp.TextContent(
                  text: const JsonEncoder.withIndent('  ').convert(result),
                ),
              ],
              structuredContent: result,
            );
          } on McpToolError catch (error) {
            return mcp.CallToolResult(
              isError: true,
              content: [mcp.TextContent(text: error.message)],
            );
          }
        },
      );
}

/// The text argument [name] of [arguments]; `null` when absent or empty.
String? textArg(Map<String, Object?> arguments, String name) {
  final value = arguments[name];
  if (value == null) return null;
  if (value is! String) throw McpToolError('"$name" must be a text');
  return value.trim().isEmpty ? null : value.trim();
}

/// The required text argument [name] of [arguments].
String requiredText(Map<String, Object?> arguments, String name) =>
    textArg(arguments, name) ?? (throw McpToolError('"$name" is required'));

/// The boolean argument [name] of [arguments], [orElse] when absent.
bool boolArg(Map<String, Object?> arguments, String name,
    {bool orElse = false}) {
  final value = arguments[name];
  if (value == null) return orElse;
  if (value is! bool) throw McpToolError('"$name" must be true or false');
  return value;
}
