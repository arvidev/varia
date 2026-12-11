import 'dart:io';

import 'package:path/path.dart' as p;

import '../mcp/docs.g.dart' show skillFiles;
import 'base.dart';

/// Where `varia init --skills` writes the skills for AI agents.
const skillsFolder = '.claude/skills';

class InitCommand extends VariaCommand {
  InitCommand() {
    argParser.addFlag('hooks',
        negatable: false,
        help: 'Also install a git pre-commit hook that runs the auto variant '
            '(varia fix --commit): edits of shipped variants move into a new '
            'variant before the commit.');
    argParser.addFlag('skills',
        negatable: false,
        help: 'Also write the skill for AI agents that work with Varia to '
            '$skillsFolder/varia (updated when it already exists).');
  }

  @override
  String get name => 'init';

  @override
  String get description =>
      'Create varia.yaml and dev/stg/prd environment files '
      '(--skills: also the skill for AI agents).';

  @override
  Future<int> run() async {
    final files = {
      'varia.yaml': '''
# Configuration for the `varia` CLI.
source_dirs: [lib]
environments_dir: varia/environments
# Variants pinned in these environments are protected even if still "dev".
protected_environments: [prd]
# Shared code that shipped variants depend on: `varia check` fails when files
# here are edited or deleted (new files are fine). Example: [lib/core/**]
protected_paths: []
# Pull requests merge into this branch: check and the auto variant compare
# with the point the current branch left it.
base_branch: main
# A variant should be the default or gone this long after it was created
# (90d, 12w, 6m); expired ones make `varia check` warn, or fail with
# `expired: fail`.
# default_lifetime: 90d
# expired: warn
# Link of a ticket (@Variant(ticket: 'PAY-123')); the id is also taken from
# the branch name (feature/PAY-123-...).
# ticket_url: https://company.atlassian.net/browse/{ticket}
''',
      for (final env in ['dev', 'stg', 'prd'])
        'varia/environments/$env.yaml': '''
name: $env
# feature_id: auto | off | <variant id>
features: {}
# Static flag values for this environment (remote flags win over these).
flags: {}
''',
    };
    for (final MapEntry(key: path, value: content) in files.entries) {
      final file = File(p.join(root, path));
      if (file.existsSync()) {
        out.writeln(dim('exists  $path'));
        continue;
      }
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
      out.writeln(green('created $path'));
    }
    if (argResults!['hooks'] as bool) _installHook();
    if (argResults!['skills'] as bool) {
      for (final MapEntry(key: path, value: content) in skillFiles.entries) {
        final relative = p.join(skillsFolder, path);
        final file = File(p.join(root, relative));
        final existed = file.existsSync();
        if (existed && file.readAsStringSync() == content) {
          out.writeln(dim('exists  $relative'));
          continue;
        }
        file
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
        out.writeln(green('${existed ? 'updated' : 'created'} $relative'));
      }
      out.writeln(dim('MCP server for agents: varia mcp '
          '(https://varia.arvidev.com/tools/mcp/)'));
    }
    return 0;
  }

  static const hookMarker = '# varia: auto variant';

  void _installHook() {
    final gitDir = Directory(p.join(root, '.git'));
    if (!gitDir.existsSync()) {
      out.writeln(yellow('! no .git here: run varia init --hooks at the root '
          'of the repository'));
      return;
    }
    final hook = File(p.join(gitDir.path, 'hooks', 'pre-commit'));
    const command = 'dart run varia_cli:varia fix --commit';
    if (hook.existsSync()) {
      final text = hook.readAsStringSync();
      if (text.contains(hookMarker)) {
        out.writeln(dim('exists  .git/hooks/pre-commit'));
      } else {
        out.writeln(yellow('! .git/hooks/pre-commit exists: add this line to '
            'it yourself:\n    $command'));
      }
      return;
    }
    hook
      ..createSync(recursive: true)
      ..writeAsStringSync('''#!/bin/sh
$hookMarker. Edits of shipped variants move into a new
# variant (staged) and the commit stops so you can review them.
$command
''');
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['+x', hook.path]);
    }
    out.writeln(green('created .git/hooks/pre-commit'));
  }
}
