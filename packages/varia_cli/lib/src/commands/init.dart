import 'dart:io';

import 'package:path/path.dart' as p;

import 'base.dart';

class InitCommand extends VariaCommand {
  @override
  String get name => 'init';

  @override
  String get description =>
      'Create varia.yaml and dev/stg/prd environment files.';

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
    return 0;
  }
}
