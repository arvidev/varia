/// The `varia` command line tool.
library;

import 'package:args/command_runner.dart';

import 'src/commands/base.dart';
import 'src/commands/check.dart';
import 'src/commands/cleanup.dart';
import 'src/commands/fork.dart';
import 'src/commands/init.dart';
import 'src/commands/mcp.dart';
import 'src/commands/rename.dart';
import 'src/commands/report.dart';
import 'src/commands/status.dart';
import 'src/commands/variant.dart';

export 'src/commands/check.dart' show checkShippedVariants, CheckResult;
export 'src/commands/cleanup.dart' show cleanupReport, CleanupKind;
export 'src/commands/fork.dart' show forkFile, importersOf;
export 'src/imports.dart';
export 'src/commands/mcp.dart' show runMcp;
export 'src/commands/variant.dart' show nextId, renameWithId, rewriteVariantSource;
export 'src/project.dart';
export 'src/source_scanner.dart';

/// Runs the CLI and returns the exit code.
Future<int> runVaria(List<String> args, {StringSink? out, String? root}) async {
  final runner = VariaRunner(out: out, root: root)
    ..addCommand(InitCommand())
    ..addCommand(StatusCommand())
    ..addCommand(VariantCommand())
    ..addCommand(ForkCommand())
    ..addCommand(RenameCommand())
    ..addCommand(CheckCommand())
    ..addCommand(CleanupCommand())
    ..addCommand(ReportCommand())
    ..addCommand(McpCommand());
  try {
    return await runner.run(args) ?? 0;
  } on UsageException catch (e) {
    (out ?? runner.out).writeln(e);
    return 64;
  }
}
