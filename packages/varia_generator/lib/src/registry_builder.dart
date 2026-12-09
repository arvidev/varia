import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:source_gen/source_gen.dart';
import 'package:varia/varia.dart' show Feature, Variant, VariantStatus;

const _featureChecker = TypeChecker.typeNamed(Feature, inPackage: 'varia');
const _variantChecker = TypeChecker.typeNamed(Variant, inPackage: 'varia');

/// Scans every library under `lib/` for `@Variant` classes and writes a
/// single registry, `lib/varia.g.dart`, exposing `variaFeatures`.
class VariaRegistryBuilder implements Builder {
  @override
  Map<String, List<String>> get buildExtensions => const {
        r'$lib$': ['varia.g.dart'],
      };

  @override
  Future<void> build(BuildStep buildStep) async {
    final features = <String, _FeatureInfo>{};
    final assets = await buildStep.findAssets(Glob('lib/**.dart')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final asset in assets) {
      if (asset.path.endsWith('.g.dart')) continue;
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

    await buildStep.writeAsString(
      AssetId(buildStep.inputId.package, 'lib/varia.g.dart'),
      _render(features.values.toList()..sort((a, b) => a.id.compareTo(b.id))),
    );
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
    for (final feature in features) {
      body
        ..writeln('  FeatureDefinition<${ref(feature.libraryUri, feature.typeName)}>(')
        ..writeln('    ${_str(feature.id)},');
      if (feature.description != null) {
        body.writeln('    description: ${_str(feature.description!)},');
      }
      body.writeln('    variants: [');
      for (final v in feature.variants) {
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
        ];
        body.writeln('      VariantDefinition(${args.join(', ')}),');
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
    out
      ..writeln()
      ..writeln('/// Every feature and variant declared in this package.')
      ..writeln('final List<FeatureDefinition<Object>> variaFeatures = [')
      ..write(body)
      ..writeln('];');
    return out.toString();
  }
}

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
    required this.typeName,
    required this.libraryUri,
  });

  final String id;
  final String? description;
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
}
