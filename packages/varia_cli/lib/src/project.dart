import 'dart:convert';
import 'dart:io';

import 'package:convert/convert.dart' show AccumulatorSink;
import 'package:crypto/crypto.dart';

import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';
import 'package:yaml/yaml.dart';

import 'imports.dart' show posixPath;
import 'source_scanner.dart';

/// Contents of `varia.yaml`.
class VariaConfig {
  const VariaConfig({
    this.sourceDirs = const ['lib'],
    this.environmentsDir = 'varia/environments',
    this.protectedEnvironments = const ['prd'],
    this.protectedPaths = const [],
    this.ticketUrl,
    this.ticketPattern = r'[A-Z][A-Z0-9]+-\d+',
    this.expired = 'warn',
    this.defaultLifetime,
    this.baseBranch = 'main',
    this.devEnvironment = 'dev',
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
      protectedPaths: list('protected_paths') ?? const [],
      ticketUrl: doc['ticket_url']?.toString(),
      ticketPattern:
          doc['ticket_pattern']?.toString() ?? r'[A-Z][A-Z0-9]+-\d+',
      expired: switch (doc['expired']?.toString()) {
        null || 'warn' => 'warn',
        'fail' => 'fail',
        final other => throw FormatException(
            'varia.yaml: expired must be warn or fail, not "$other"'),
      },
      defaultLifetime: switch (doc['default_lifetime']) {
        null => null,
        final value => parseLifetime('$value'),
      },
      baseBranch: doc['base_branch']?.toString() ?? 'main',
      devEnvironment: doc['dev_environment']?.toString() ?? 'dev',
    );
  }

  final List<String> sourceDirs;
  final String environmentsDir;
  final List<String> protectedEnvironments;

  /// Glob patterns of shared code (e.g. `lib/core/**`) that `varia check`
  /// treats as shipped: editing or deleting files there fails the check.
  final List<String> protectedPaths;

  /// The link of a ticket, with `{ticket}` in place of its id.
  final String? ticketUrl;

  /// How to find a ticket id in the branch name (`feature/PAY-123-x`).
  final String ticketPattern;

  /// What an expired variant does to `varia check`: `warn` or `fail`.
  final String expired;

  /// How long a variant may stay before it should be the default or gone,
  /// counted from its creation; `null` when variants do not expire.
  final Duration? defaultLifetime;

  /// The branch pull requests merge into: `varia check` compares with the
  /// point the current branch left it.
  final String baseBranch;

  /// The environment where the auto variant turns on the new variant.
  final String devEnvironment;

  /// The URL of [ticket], when [ticketUrl] is set.
  String? linkOf(String? ticket) => ticket == null || ticketUrl == null
      ? null
      : ticketUrl!.replaceAll('{ticket}', ticket);
}

/// `90d`, `12w` or `6m` (30 days each) as a [Duration].
Duration parseLifetime(String value) {
  final match = RegExp(r'^(\d+)\s*([dwm])$').firstMatch(value.trim());
  if (match == null) {
    throw FormatException(
        'varia.yaml: default_lifetime must be as 90d, 12w or 6m, not "$value"');
  }
  final n = int.parse(match[1]!);
  return Duration(days: n * switch (match[2]) { 'w' => 7, 'm' => 30, _ => 1 });
}

/// Where varia_generator writes the manifest, relative to the project root.
const manifestPath = 'lib/varia.manifest.json';

/// SHA-256 over every `lib/**.dart` file except `*.g.dart`, in path order
/// (`path NUL content NUL`). Must match varia_generator's `sourcesDigest`.
String sourcesDigest(Map<String, String> sources) {
  final byPath = {for (final e in sources.entries) posixPath(e.key): e.value};
  final paths = byPath.keys
      .where((p) => p.startsWith('lib/') && p.endsWith('.dart') && !p.endsWith('.g.dart'))
      .toList()
    ..sort();
  final sink = AccumulatorSink<Digest>();
  final input = sha256.startChunkedConversion(sink);
  for (final path in paths) {
    input
      ..add(utf8.encode(path))
      ..add(const [0])
      ..add(utf8.encode(byPath[path]!))
      ..add(const [0]);
  }
  input.close();
  return sink.events.single.toString();
}

/// `lib/varia.manifest.json`, written by varia_generator: every feature and
/// variant with annotation values already resolved (constants included).
class VariaManifest {
  VariaManifest({required this.digest, required this.features});

  factory VariaManifest.parse(String source) {
    final json = jsonDecode(source) as Map<String, Object?>;
    String? str(Object? v) => v as String?;
    return VariaManifest(
      digest: json['digest']! as String,
      features: [
        for (final f in (json['features']! as List).cast<Map<String, Object?>>())
          ManifestFeature(
            id: f['id']! as String,
            type: f['type']! as String,
            path: str(f['path']),
            description: str(f['description']),
            owner: str(f['owner']),
            variants: [
              for (final v in (f['variants']! as List).cast<Map<String, Object?>>())
                ManifestVariant(
                  id: v['id']! as String,
                  className: v['class']! as String,
                  path: str(v['path']),
                  flag: str(v['flag']),
                  minAppVersion: str(v['minAppVersion']),
                  maxAppVersion: str(v['maxAppVersion']),
                  isDefault: v['isDefault'] == true,
                  status: VariantStatus.values.byName(v['status']! as String),
                  requires: {
                    for (final e in ((v['requires'] as Map?) ?? const {}).entries)
                      '${e.key}': [for (final x in e.value as List) '$x'],
                  },
                  owner: str(v['owner']),
                  ticket: str(v['ticket']),
                  created: str(v['created']),
                  expires: str(v['expires']),
                ),
            ],
          ),
      ],
    );
  }

  static VariaManifest? tryParse(String? source) {
    if (source == null) return null;
    try {
      return VariaManifest.parse(source);
    } on Object {
      return null;
    }
  }

  final String digest;
  final List<ManifestFeature> features;

  /// Usable for [sources] only if they did not change since generation.
  bool isFreshFor(Map<String, String> sources) => digest == sourcesDigest(sources);
}

class ManifestFeature {
  ManifestFeature({
    required this.id,
    required this.type,
    required this.path,
    required this.description,
    required this.variants,
    this.owner,
  });

  final String id;
  final String type;
  final String? path;
  final String? description;
  final String? owner;
  final List<ManifestVariant> variants;
}

class ManifestVariant {
  ManifestVariant({
    required this.id,
    required this.className,
    required this.path,
    required this.flag,
    required this.minAppVersion,
    required this.maxAppVersion,
    required this.isDefault,
    required this.status,
    required this.requires,
    this.owner,
    this.ticket,
    this.created,
    this.expires,
  });

  final String id;
  final String className;
  final String? path;
  final String? flag;
  final String? minAppVersion;
  final String? maxAppVersion;
  final bool isDefault;
  final VariantStatus status;
  final Map<String, List<String>> requires;
  final String? owner;
  final String? ticket;
  final String? created;
  final String? expires;
}

/// Features and variants found in a set of source files. With a fresh
/// [VariaManifest], values written with constants are resolved too.
class ProjectScan {
  ProjectScan(Map<String, String> files, {VariaManifest? manifest}) {
    final scanner = SourceScanner();
    final scannedFeatures = <SourceFeature>[];
    final scannedVariants = <SourceVariant>[];
    for (final entry in files.entries) {
      final result = scanner.scan(entry.key, entry.value);
      scannedFeatures.addAll(result.features);
      scannedVariants.addAll(result.variants);
    }

    final manifestFeatures = {
      for (final f in manifest?.features ?? const <ManifestFeature>[])
        '${f.path}#${f.type}': f,
    };
    final manifestVariants = {
      for (final f in manifest?.features ?? const <ManifestFeature>[])
        for (final v in f.variants) '${v.path}#${v.className}': (f, v),
    };

    for (final feature in scannedFeatures) {
      final known = manifestFeatures['${posixPath(feature.path)}#${feature.typeName}'];
      if (known != null) {
        features.add(SourceFeature(
          id: known.id,
          typeName: feature.typeName,
          path: feature.path,
          description: known.description,
          owner: known.owner,
          idIsLiteral: feature.idIsLiteral,
        ));
      } else if (feature.idIsLiteral) {
        features.add(feature);
      } else {
        warnings.add(_unresolved(feature.path, feature.typeName, feature.id));
      }
    }

    final byType = {for (final f in features) f.typeName: f};
    for (final variant in scannedVariants) {
      final known = manifestVariants['${posixPath(variant.path)}#${variant.className}'];
      if (known != null) {
        final (feature, v) = known;
        variants.add(variant.resolved(
          id: v.id,
          featureId: feature.id,
          flag: v.flag,
          minAppVersion: v.minAppVersion,
          maxAppVersion: v.maxAppVersion,
          isDefault: v.isDefault,
          status: v.status,
          requires: v.requires,
          owner: v.owner,
          ticket: v.ticket,
          created: v.created,
          expires: v.expires,
        ));
        continue;
      }
      if (!variant.idIsLiteral) {
        warnings.add(_unresolved(variant.path, variant.className, variant.id));
        continue;
      }
      final matches = variant.supertypes.where(byType.containsKey).toList();
      if (matches.length == 1) {
        variant.featureId = byType[matches.single]!.id;
      } else if (matches.isNotEmpty) {
        warnings.add('${variant.path}: ${variant.className} must implement '
            'exactly one @Feature type (found ${matches.length})');
      }
      variants.add(variant);
    }
    // A variant made of overrides extends another variant: it belongs to
    // the feature of that one.
    final byClass = {for (final v in variants) v.className: v};
    for (final variant in variants) {
      final parent = variant.supertypes.map((t) => byClass[t]).nonNulls.firstOrNull;
      if (parent != null) variant.parentClass = parent.className;
    }
    for (var changed = true; changed;) {
      changed = false;
      for (final variant in variants) {
        if (variant.featureId != null || variant.parentClass == null) continue;
        final parentFeature = byClass[variant.parentClass]!.featureId;
        if (parentFeature != null) {
          variant.featureId = parentFeature;
          changed = true;
        }
      }
    }
    for (final variant in variants) {
      if (variant.featureId == null) {
        warnings.add('${variant.path}: ${variant.className} must implement '
            'exactly one @Feature type (found 0)');
      }
    }
    for (final list in [features, variants]) {
      list.sort((a, b) => _key(a).compareTo(_key(b)));
    }
  }

  static String _unresolved(String path, String className, String expression) =>
      '$path: $className uses "$expression" as its id; run '
      'dart run build_runner build so $manifestPath can resolve it';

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

enum ManifestState { missing, fresh, stale }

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

  /// The manifest and whether it matches the current sources.
  ({VariaManifest? manifest, ManifestState state}) manifest(
      Map<String, String> sources) {
    final file = File(p.join(root, manifestPath));
    if (!file.existsSync()) return (manifest: null, state: ManifestState.missing);
    final manifest = VariaManifest.tryParse(file.readAsStringSync());
    if (manifest == null || !manifest.isFreshFor(sources)) {
      return (manifest: null, state: ManifestState.stale);
    }
    return (manifest: manifest, state: ManifestState.fresh);
  }

  ProjectScan scan() {
    final files = sources();
    final (:manifest, :state) = this.manifest(files);
    final scan = ProjectScan(files, manifest: manifest);
    if (state == ManifestState.stale) {
      scan.warnings.insert(0,
          '$manifestPath is out of date: run dart run build_runner build '
          '(ids and flags written with constants are not resolved meanwhile)');
    }
    return scan;
  }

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
