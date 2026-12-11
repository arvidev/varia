import 'dart:io';

import 'package:path/path.dart' as p;

import '../mcp/docs.g.dart' show skillFiles;
import 'base.dart';

/// Where `varia init --skills` writes the skills for AI agents.
const skillsFolder = '.claude/skills';

class InitCommand extends VariaCommand {
  InitCommand() {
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
}
