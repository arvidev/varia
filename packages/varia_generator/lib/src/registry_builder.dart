import 'dart:convert';

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:convert/convert.dart' show AccumulatorSink;
import 'package:crypto/crypto.dart';
import 'package:glob/glob.dart';
import 'package:source_gen/source_gen.dart';
import 'package:varia/varia.dart' show Feature, Variant, VariantStatus;

const _featureChecker = TypeChecker.typeNamed(Feature, inPackage: 'varia');
const _variantChecker = TypeChecker.typeNamed(Variant, inPackage: 'varia');

/// Scans every library under `lib/` for `@Variant` classes and writes:
///
/// - `lib/varia.g.dart`: `variaFeatures`, the registry the app uses;
/// - `lib/varia.manifest.json`: the same features with every annotation value
///   already resolved (constants included) and a digest of the sources, read
///   by `varia_cli` and the editor tooling.
///
/// Release builds leave out the variants still in `dev` and the `deprecated`
/// ones that are not the default, so unfinished and retired code is not in
/// the binary (`release_filter: false` in build.yaml keeps every variant).
class VariaRegistryBuilder implements Builder {
  VariaRegistryBuilder({this.releaseFilter = true});

  /// Whether release builds leave out dev and retired variants.
  final bool releaseFilter;

  @override
  Map<String, List<String>> get buildExtensions => const {
        r'$lib$': ['varia.g.dart', 'varia.manifest.json'],
      };

  @override
  Future<void> build(BuildStep buildStep) async {
    final features = <String, _FeatureInfo>{};
    final assets = await buildStep.findAssets(Glob('lib/**.dart')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    final sources = <String, String>{};
    for (final asset in assets) {
      if (asset.path.endsWith('.g.dart')) continue;
      sources[asset.path] = await buildStep.readAsString(asset);
      if (!await buildStep.resolver.isLibrary(asset)) continue;
      final library = await buildStep.resolver.libraryFor(asset);
      for (final cls in LibraryReader(library).classes) {
        final annotation = _variantChecker.firstAnnotationOfExact(cls);
        if (annotation == null) continue;
        final feature = _featureOf(cls, features);
        feature.variants.add(_readVariant(cls, ConstantReader(annotation)));
      }
    }

    if (features.isEmpty) {
      log.info('varia: no @Variant classes found.');
    }
    for (final feature in features.values) {
      feature.variants.sort((a, b) => _naturalCompare(a.id, b.id));
      _validate(feature);
    }

    final sorted = features.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    final package = buildStep.inputId.package;
    await buildStep.writeAsString(
        AssetId(package, 'lib/varia.g.dart'), _render(sorted));
    await buildStep.writeAsString(
      AssetId(package, 'lib/varia.manifest.json'),
      _manifest(sorted, package, sources),
    );
  }

  /// JSON read by varia_cli. `digest` lets the CLI tell whether the sources
  /// changed since it was generated (see [sourcesDigest]).
  String _manifest(
      List<_FeatureInfo> features, String package, Map<String, String> sources) {
    String? path(Uri uri) => uri.scheme == 'package' &&
            uri.pathSegments.first == package
        ? 'lib/${uri.pathSegments.skip(1).join('/')}'
        : null;
    return '${const JsonEncoder.withIndent('  ').convert({
          'generator': 'varia_generator',
          'version': 1,
          'digest': sourcesDigest(sources),
          'features': [
            for (final f in features)
              {
                'id': f.id,
                'type': f.typeName,
                'path': path(f.libraryUri),
                'description': f.description,
                'owner': f.owner,
                'variants': [
                  for (final v in f.variants)
                    {
                      'id': v.id,
                      'class': v.className,
                      'path': path(v.libraryUri),
                      'flag': v.flag,
                      'minAppVersion': v.minAppVersion,
                      'maxAppVersion': v.maxAppVersion,
                      'isDefault': v.isDefault,
                      'status': v.status.name,
                      'requires': v.requires,
                      'owner': v.owner,
                      'ticket': v.ticket,
                      'created': v.created,
                      'expires': v.expires,
                    },
                ],
              },
          ],
        })}\n';
  }

  _FeatureInfo _featureOf(ClassElement cls, Map<String, _FeatureInfo> features) {
    final candidates = cls.allSupertypes
        .map((type) => type.element)
        .where(_featureChecker.hasAnnotationOfExact)
        .toList();
    final name = cls.name ?? '<unnamed>';
    if (candidates.length != 1) {
      throw InvalidGenerationSourceError(
        '@Variant class $name must implement exactly one @Feature type, '
        'found ${candidates.length}.',
        element: cls,
      );
    }
    final featureElement = candidates.single;
    final reader =
        ConstantReader(_featureChecker.firstAnnotationOfExact(featureElement));
    final id = reader.read('id').stringValue;
    final existing = features[id];
    if (existing != null) {
      if (existing.typeName != featureElement.name ||
          existing.libraryUri != featureElement.library.uri) {
        throw InvalidGenerationSourceError(
          'Feature id "$id" is used by ${existing.typeName} and '
          '${featureElement.name}.',
          element: featureElement,
        );
      }
      return existing;
    }
    return features[id] = _FeatureInfo(
      id: id,
      description: reader.peek('description')?.stringValue,
      owner: reader.peek('owner')?.stringValue,
      typeName: featureElement.name!,
      libraryUri: featureElement.library.uri,
    );
  }

  _VariantInfo _readVariant(ClassElement cls, ConstantReader reader) {
    final name = cls.name!;
    if (cls.isAbstract) {
      throw InvalidGenerationSourceError(
          '@Variant class $name must not be abstract.',
          element: cls);
    }
    final constructor = cls.unnamedConstructor;
    if (constructor == null) {
      throw InvalidGenerationSourceError(
        '@Variant class $name needs an unnamed constructor. Its required '
        'parameters are filled from the locator (get_it, modular...).',
        element: cls,
      );
    }
    // Required parameters come from the locator; `get()` infers the type.
    final arguments = [
      for (final p in constructor.formalParameters)
        if (p.isRequiredPositional)
          'get()'
        else if (p.isRequiredNamed)
          '${p.name}: get()',
    ];
    final statusIndex =
        reader.read('status').objectValue.getField('index')?.toIntValue() ?? 0;
    final requires = <String, List<String>>{};
    reader.read('requires').mapValue.forEach((key, value) {
      requires[key!.toStringValue()!] = [
        for (final DartObject item in value?.toListValue() ?? const [])
          item.toStringValue()!,
      ];
    });
    String? date(String field) {
      final value = reader.peek(field)?.stringValue;
      if (value != null && !_isDate(value)) {
        throw InvalidGenerationSourceError(
          '@Variant $field of $name must be a date as 2026-12-11, not "$value".',
          element: cls,
        );
      }
      return value;
    }

    return _VariantInfo(
      id: reader.read('id').stringValue,
      className: name,
      arguments: arguments,
      libraryUri: cls.library.uri,
      flag: reader.peek('flag')?.stringValue,
      minAppVersion: reader.peek('minAppVersion')?.stringValue,
      maxAppVersion: reader.peek('maxAppVersion')?.stringValue,
      isDefault: reader.read('isDefault').boolValue,
      status: VariantStatus.values[statusIndex],
      requires: requires,
      description: reader.peek('description')?.stringValue,
      owner: reader.peek('owner')?.stringValue,
      ticket: reader.peek('ticket')?.stringValue,
      created: date('created'),
      expires: date('expires'),
    );
  }

  void _validate(_FeatureInfo feature) {
    final ids = <String>{};
    for (final variant in feature.variants) {
      if (!ids.add(variant.id)) {
        throw InvalidGenerationSourceError(
            'Feature "${feature.id}" has two variants with id "${variant.id}".');
      }
    }
    if (feature.variants.where((v) => v.isDefault).length > 1) {
      throw InvalidGenerationSourceError(
          'Feature "${feature.id}" has more than one isDefault variant.');
    }
  }

  String _render(List<_FeatureInfo> features) {
    final prefixes = <Uri, String>{};
    String ref(Uri uri, String name) =>
        '${prefixes.putIfAbsent(uri, () => 'i${prefixes.length}')}.$name';

    final body = StringBuffer();
    var usesDev = false;
    var usesRetired = false;
    for (final feature in features) {
      body
        ..writeln('  FeatureDefinition<${ref(feature.libraryUri, feature.typeName)}>(')
        ..writeln('    ${_str(feature.id)},');
      if (feature.description != null) {
        body.writeln('    description: ${_str(feature.description!)},');
      }
      if (feature.owner != null) {
        body.writeln('    owner: ${_str(feature.owner!)},');
      }
      body.writeln('    variants: [');
      for (final v in feature.variants) {
        final guard = !releaseFilter
            ? ''
            : v.status == VariantStatus.dev
                ? 'if (_includeDev) '
                : v.status == VariantStatus.deprecated && !v.isDefault
                    ? 'if (_includeRetired) '
                    : '';
        if (guard.contains('Dev')) usesDev = true;
        if (guard.contains('Retired')) usesRetired = true;
        final args = [
          _str(v.id),
          v.arguments.isEmpty
              ? '(_) => ${ref(v.libraryUri, v.className)}()'
              : '(get) => ${ref(v.libraryUri, v.className)}(${v.arguments.join(', ')})',
          if (v.flag != null) 'flag: ${_str(v.flag!)}',
          if (v.minAppVersion != null) 'minAppVersion: ${_str(v.minAppVersion!)}',
          if (v.maxAppVersion != null) 'maxAppVersion: ${_str(v.maxAppVersion!)}',
          if (v.isDefault) 'isDefault: true',
          'status: VariantStatus.${v.status.name}',
          if (v.requires.isNotEmpty)
            'requires: {${v.requires.entries.map((e) => '${_str(e.key)}: [${e.value.map(_str).join(', ')}]').join(', ')}}',
          if (v.description != null) 'description: ${_str(v.description!)}',
          if (v.owner != null) 'owner: ${_str(v.owner!)}',
          if (v.ticket != null) 'ticket: ${_str(v.ticket!)}',
          if (v.created != null) 'created: ${_str(v.created!)}',
          if (v.expires != null) 'expires: ${_str(v.expires!)}',
        ];
        body.writeln('      ${guard}VariantDefinition(${args.join(', ')}),');
      }
      body
        ..writeln('    ],')
        ..writeln('  ),');
    }

    final out = StringBuffer()
      ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND.')
      ..writeln('// Generated by varia_generator from @Feature / @Variant.')
      ..writeln('// ignore_for_file: type=lint')
      ..writeln()
      ..writeln("import 'package:varia/varia.dart';");
    prefixes.forEach((uri, prefix) => out.writeln("import '$uri' as $prefix;"));
    if (usesDev || usesRetired) {
      out
        ..writeln()
        ..writeln('// Release builds leave out variants still in dev and '
            'deprecated variants')
        ..writeln('// that are not the default, so that code is not in the '
            'binary. Build with')
        ..writeln('// --dart-define=VARIA_INCLUDE_DEV=true (a QA build) or '
            'VARIA_INCLUDE_RETIRED=true')
        ..writeln('// to keep them.')
        ..writeln("const _release = bool.fromEnvironment('dart.vm.product');");
      if (usesDev) {
        out.writeln('const _includeDev = '
            "!_release || bool.fromEnvironment('VARIA_INCLUDE_DEV');");
      }
      if (usesRetired) {
        out.writeln('const _includeRetired = '
            "!_release || bool.fromEnvironment('VARIA_INCLUDE_RETIRED');");
      }
    }
    out
      ..writeln()
      ..writeln('/// Every feature and variant declared in this package.')
      ..writeln('final List<FeatureDefinition<Object>> variaFeatures = [')
      ..write(body)
      ..writeln('];');
    return out.toString();
  }
}

bool _isDate(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
    DateTime.tryParse(value) != null;

String _str(String value) =>
    "'${value.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$').replaceAll('\n', r'\n')}'";

/// Natural order so that v2 < v10.
int _naturalCompare(String a, String b) {
  final pattern = RegExp(r'(\d+)|(\D+)');
  final pa = pattern.allMatches(a).map((m) => m[0]!).toList();
  final pb = pattern.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]);
    final nb = int.tryParse(pb[i]);
    final c = (na != null && nb != null) ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

class _FeatureInfo {
  _FeatureInfo({
    required this.id,
    required this.description,
    required this.owner,
    required this.typeName,
    required this.libraryUri,
  });

  final String id;
  final String? description;
  final String? owner;
  final String typeName;
  final Uri libraryUri;
  final List<_VariantInfo> variants = [];
}

class _VariantInfo {
  _VariantInfo({
    required this.id,
    required this.className,
    required this.arguments,
    required this.libraryUri,
    required this.flag,
    required this.minAppVersion,
    required this.maxAppVersion,
    required this.isDefault,
    required this.status,
    required this.requires,
    required this.description,
    required this.owner,
    required this.ticket,
    required this.created,
    required this.expires,
  });

  final String id;
  final String className;
  final List<String> arguments;
  final Uri libraryUri;
  final String? flag;
  final String? minAppVersion;
  final String? maxAppVersion;
  final bool isDefault;
  final VariantStatus status;
  final Map<String, List<String>> requires;
  final String? description;
  final String? owner;
  final String? ticket;
  final String? created;
  final String? expires;
}

/// SHA-256 over every `lib/**.dart` file except generated `*.g.dart`, in path
/// order: `path NUL content NUL` for each. `varia_cli` computes the same value
/// to detect a manifest that is out of date.
String sourcesDigest(Map<String, String> sources) {
  final paths = sources.keys
      .where((p) => p.startsWith('lib/') && p.endsWith('.dart') && !p.endsWith('.g.dart'))
      .toList()
    ..sort();
  final sink = AccumulatorSink<Digest>();
  final input = sha256.startChunkedConversion(sink);
  for (final path in paths) {
    input
      ..add(utf8.encode(path))
      ..add(const [0])
      ..add(utf8.encode(sources[path]!))
      ..add(const [0]);
  }
  input.close();
  return sink.events.single.toString();
}
