import 'dart:async';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart' as mcp;
import 'package:path/path.dart' as p;

import '../mcp/app_tools.dart';
import '../mcp/project_tools.dart';
import '../mcp/server.dart';
import 'base.dart';

/// `varia mcp`: an MCP server over stdio with the tools of Varia.
class McpCommand extends VariaCommand {
  McpCommand() {
    argParser
      ..addOption('project',
          valueHelp: 'dir',
          help: 'The project, where varia.yaml is. Default: the current '
              'folder or the nearest parent with varia.yaml, else '
              r'$CLAUDE_PROJECT_DIR.')
      ..addOption('vm-service',
          valueHelp: 'uri',
          help: 'The VM service of a running app (the URI flutter run '
              'prints), for the tools of the running app; agents can also '
              'pass it to varia_connect.');
  }

  @override
  String get name => 'mcp';

  @override
  String get description =>
      'Run an MCP server over stdio for AI agents: status, features, new '
      'variants, fork, rename, check, cleanup, docs, and the running app.';

  @override
  String get invocation => 'varia mcp [--project <dir>] [--vm-service <uri>]';

  @override
  Future<int> run() async {
    final project = argResults!['project'] as String?;
    final directory =
        project == null ? findProject(root) : p.normalize(p.join(root, project));
    if (!Directory(directory).existsSync()) {
      usageException('--project $directory does not exist');
    }
    final uri = argResults!['vm-service'] as String?;
    final parsed = uri == null ? null : Uri.tryParse(uri);
    if (uri != null && (parsed == null || !parsed.hasScheme)) {
      usageException(
          '--vm-service expects a URI, as http://127.0.0.1:<port>/<code>=/');
    }
    return runMcp(directory, vmService: parsed);
  }
}

/// Where the project of [start] is: [start] or its nearest parent with a
/// `varia.yaml`, else `$CLAUDE_PROJECT_DIR` (set by Claude Code), else
/// [start]. Agents start servers in different folders; this finds the app.
String findProject(String start) {
  for (var dir = p.normalize(p.absolute(start));; dir = p.dirname(dir)) {
    if (File(p.join(dir, 'varia.yaml')).existsSync()) return dir;
    if (p.dirname(dir) == dir) break;
  }
  final claude = Platform.environment['CLAUDE_PROJECT_DIR'];
  if (claude != null && File(p.join(claude, 'varia.yaml')).existsSync()) return claude;
  return start;
}

/// Serves the tools of `varia mcp` for the project at [root] over [input]
/// and [output] (stdin and stdout by default) until the client closes the
/// connection. Nothing else is written to [output]: the commands the tools
/// run have their output captured, and problems go to stderr.
Future<int> runMcp(
  String root, {
  Uri? vmService,
  Stream<List<int>>? input,
  StreamSink<List<int>>? output,
}) async {
  mcp.setMcpLogHandler((name, level, message) {
    if (level.index >= mcp.LogLevel.warn.index) {
      stderr.writeln('varia mcp: $message');
    }
  });
  final server = VariaMcpServer(toolsets: [
    ProjectToolset(root),
    AppToolset(vmService: vmService),
  ]);
  await server.connect(input == null && output == null
      ? mcp.StdioServerTransport()
      : mcp.IOStreamTransport(
          stream: input ?? stdin,
          sink: output ?? stdout,
        ));
  await server.done;
  return 0;
}
