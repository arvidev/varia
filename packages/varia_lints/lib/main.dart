import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';

import 'src/direct_variant_use.dart';
import 'src/fixes.dart';
import 'src/prefer_extends.dart';
import 'src/raw_flag_read.dart';
import 'src/variant_import.dart';

/// Entry point loaded by the Dart analysis server.
final plugin = VariaPlugin();

class VariaPlugin extends Plugin {
  @override
  String get name => 'varia';

  @override
  void register(PluginRegistry registry) {
    // Warnings: on by default.
    registry
      ..registerWarningRule(DirectVariantUse())
      ..registerWarningRule(VariantImport())
      ..registerWarningRule(RawFlagRead())
      // Lint: opt-in (diagnostics: varia_prefer_extends: true).
      ..registerLintRule(PreferExtends())
      // Quick fixes (also applied by `dart fix --apply`).
      ..registerFixForRule(PreferExtends.code, UseExtends.new)
      ..registerFixForRule(DirectVariantUse.code, AskVaria.new);
  }
}
