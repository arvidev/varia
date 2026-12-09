import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';
import 'package:yaml/yaml.dart';

import 'source_scanner.dart';

/// Contents of `varia.yaml`.
class VariaConfig {
  const VariaConfig({
    this.sourceDirs = const ['lib'],
    this.environmentsDir = 'varia/environments',
    this.protectedEnvironments = const ['prd'],
  });

  factory VariaConfig.parse(String source) {
    final Object? doc = loadYaml(source);
    if (doc == null) return const VariaConfig();
    if (doc is! YamlMap) {
      throw const FormatException('varia.yaml must be a map');
    }
    List<String>? list(String key) =>
        (doc[key] as YamlList?)?.map((e) => e.toString()).toList();
    return VariaConfig(
      sourceDirs: list('source_dirs') ?? const ['lib'],
      environmentsDir:
          doc['environments_dir']?.toString() ?? 'varia/environments',
      protectedEnvironments: list('protected_environments') ?? const ['prd'],
    );
  }

  final List<String> sourceDirs;
  final String environmentsDir;
  final List<String> protectedEnvironments;
}

/// Features and variants found in a set of source files.
class ProjectScan {
  ProjectScan(Map<String, String> files) {
    final scanner = SourceScanner();
    for (final entry in files.entries) {
      final result = scanner.scan(entry.key, entry.value);
      features.addAll(result.features);
      variants.addAll(result.variants);
    }
    final byType = {for (final f in features) f.typeName: f};
    for (final variant in variants) {
      final matches = variant.supertypes.where(byType.containsKey).toList();
      if (matches.length == 1) {
        variant.featureId = byType[matches.single]!.id;
      } else {
        warnings.add('${variant.path}: ${variant.className} must implement '
            'exactly one @Feature type (found ${matches.length})');
      }
    }
    for (final list in [features, variants]) {
      list.sort((a, b) => _key(a).compareTo(_key(b)));
    }
  }

  static String _key(Object o) => switch (o) {
        SourceFeature f => f.id,
        SourceVariant v => '${v.featureId}/${v.id.padLeft(8)}',
        _ => '',
      };

  final List<SourceFeature> features = [];
  final List<SourceVariant> variants = [];
  final List<String> warnings = [];

  SourceFeature? feature(String id) {
    for (final feature in features) {
      if (feature.id == id) return feature;
    }
    return null;
  }

  /// Variants of [featureId], oldest first (natural order: v2 < v10).
  List<SourceVariant> variantsOf(String featureId) =>
      variants.where((v) => v.featureId == featureId).toList()
        ..sort((a, b) => naturalCompare(a.id, b.id));
}

/// A project on disk: config, sources and environments.
class VariaProject {
  VariaProject(this.root, this.config);

  static VariaProject load(String root) {
    final file = File(p.join(root, 'varia.yaml'));
    final config = file.existsSync()
        ? VariaConfig.parse(file.readAsStringSync())
        : const VariaConfig();
    return VariaProject(root, config);
  }

  final String root;
  final VariaConfig config;

  /// Every `.dart` source (relative path → content), skipping generated code.
  Map<String, String> sources() {
    final files = <String, String>{};
    for (final dir in config.sourceDirs) {
      final directory = Directory(p.join(root, dir));
      if (!directory.existsSync()) continue;
      for (final entity in directory.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.endsWith('.g.dart')) continue;
        files[p.relative(entity.path, from: root)] = entity.readAsStringSync();
      }
    }
    return files;
  }

  ProjectScan scan() => ProjectScan(sources());

  Map<String, VariaEnvironment> environments() {
    final dir = Directory(p.join(root, config.environmentsDir));
    if (!dir.existsSync()) return {};
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yaml') || f.path.endsWith('.yml'))
        .toList()
      ..sort((a, b) => _envOrder(a.path).compareTo(_envOrder(b.path)));
    return {
      for (final file in files)
        p.basenameWithoutExtension(file.path): VariaEnvironment.parse(
          file.readAsStringSync(),
          fallbackName: p.basenameWithoutExtension(file.path),
        ),
    };
  }

  static String _envOrder(String path) {
    const known = ['dev', 'qa', 'stg', 'staging', 'hml', 'prd', 'prod'];
    final name = p.basenameWithoutExtension(path);
    final index = known.indexOf(name);
    return '${index == -1 ? 9 : index}$name';
  }
}

/// Natural order so that v2 < v10.
int naturalCompare(String a, String b) {
  final pattern = RegExp(r'(\d+)|(\D+)');
  final pa = pattern.allMatches(a).map((m) => m[0]!).toList();
  final pb = pattern.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]);
    final nb = int.tryParse(pb[i]);
    final c = (na != null && nb != null)
        ? na.compareTo(nb)
        : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}
