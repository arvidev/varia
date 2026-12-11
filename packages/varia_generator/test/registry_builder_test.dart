import 'dart:convert';

import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:varia_generator/varia_generator.dart';

const contract = '''
import 'package:varia/varia.dart';

@Feature('checkout', description: 'Checkout flow')
abstract class CheckoutEntry {
  String title();
}
''';

String variant(String id, String className, {String args = '', String ctor = ''}) => '''
import 'package:varia/varia.dart';
import '../checkout.dart';

class Api {}

@Variant('$id'$args)
class $className extends CheckoutEntry {
  $ctor
  @override
  String title() => '$id';
}
''';

Future<TestBuilderResult> build(
  Map<String, String> files, {
  Map<String, Object>? outputs,
  bool releaseFilter = true,
}) async {
  final readerWriter = TestReaderWriter(rootPackage: 'app');
  await readerWriter.testing.loadIsolateSources(); // real package:varia
  return testBuilder(
    VariaRegistryBuilder(releaseFilter: releaseFilter),
    {for (final e in files.entries) 'app|lib/${e.key}': e.value},
    rootPackage: 'app',
    readerWriter: readerWriter,
    outputs: outputs,
  );
}

/// Both generated files: lib/varia.g.dart and lib/varia.manifest.json.
Future<({String registry, Map<String, Object?> manifest})> generate(
    Map<String, String> files,
    {bool releaseFilter = true}) async {
  String? registry;
  String? manifest;
  final result = await build(files, releaseFilter: releaseFilter, outputs: {
    'app|lib/varia.g.dart': predicate<List<int>>((bytes) {
      registry = utf8.decode(bytes);
      return true;
    }),
    'app|lib/varia.manifest.json': predicate<List<int>>((bytes) {
      manifest = utf8.decode(bytes);
      return true;
    }),
  });
  expect(result.succeeded, isTrue, reason: result.errors.join('\n'));
  return (
    registry: registry!,
    manifest: jsonDecode(manifest!) as Map<String, Object?>,
  );
}

/// The generated lib/varia.g.dart.
Future<String> registry(Map<String, String> files) async =>
    (await generate(files)).registry;

void main() {
  test('collects features and variants with their annotation values', () async {
    final out = await registry({
      'features/checkout/checkout.dart': contract,
      'features/checkout/v1/checkout_v1.dart': variant('v1', 'CheckoutV1',
          args: ', isDefault: true, status: VariantStatus.live'),
      'features/checkout/v2/checkout_v2.dart': variant('v2', 'CheckoutV2',
          args: ", flag: 'checkout_v2', minAppVersion: '4.2.0', "
              "maxAppVersion: '5.0.0', requires: {'auth': ['v2', '*']}"),
    });
    expect(out, contains('FeatureDefinition<i0.CheckoutEntry>('));
    expect(out, contains("description: 'Checkout flow'"));
    expect(out, contains("VariantDefinition('v1', (_) => i1.CheckoutV1(), "
        'isDefault: true, status: VariantStatus.live)'));
    expect(out, contains("VariantDefinition('v2', (_) => i2.CheckoutV2(), "
        "flag: 'checkout_v2', minAppVersion: '4.2.0', maxAppVersion: '5.0.0', "
        "status: VariantStatus.dev, requires: {'auth': ['v2', '*']})"));
  });

  test('fills required constructor parameters from the locator', () async {
    final out = await registry({
      'features/checkout/checkout.dart': contract,
      'features/checkout/v1/checkout_v1.dart': variant('v1', 'CheckoutV1',
          ctor: 'CheckoutV1(this.api, {required this.other, this.optional});\n'
              '  final Api api; final Api other; final Api? optional;'),
    });
    expect(out, contains('(get) => i1.CheckoutV1(get(), other: get())'));
  });

  test('orders variants naturally (v2 before v10)', () async {
    final out = await registry({
      'features/checkout/checkout.dart': contract,
      'features/checkout/v10/checkout_v10.dart': variant('v10', 'CheckoutV10'),
      'features/checkout/v2/checkout_v2.dart': variant('v2', 'CheckoutV2'),
    });
    expect(out.indexOf("'v2'"), lessThan(out.indexOf("'v10'")));
  });

  test('escapes quotes and dollar signs in strings', () async {
    final out = await registry({
      'features/checkout/checkout.dart': contract.replaceFirst(
          "'Checkout flow'", r'''"It's \$5"'''),
      'features/checkout/v1/checkout_v1.dart': variant('v1', 'CheckoutV1'),
    });
    expect(out, contains(r"description: 'It\'s \$5'"));
  });

  test('writes an empty registry when there are no variants', () async {
    final out = await registry({'main.dart': 'void main() {}'});
    expect(out, contains('final List<FeatureDefinition<Object>> variaFeatures = ['));
    expect(out, isNot(contains('FeatureDefinition<i')));
  });

  test('manifest resolves constants and fingerprints the sources', () async {
    final files = {
      'features/checkout/checkout.dart': contract,
      'flags.dart': '''
abstract final class Flags {
  static const checkoutV2 = 'checkout_v2';
  static const minApp = '4.2.0';
}
const kV2 = 'v2';
''',
      'features/checkout/v2/checkout_v2.dart': variant('kV2', 'CheckoutV2',
              args: ', flag: Flags.checkoutV2, minAppVersion: Flags.minApp')
          .replaceFirst("@Variant('kV2'", '@Variant(kV2')
          .replaceFirst("import '../checkout.dart';",
              "import '../checkout.dart';\nimport '../../../flags.dart';"),
    };
    final out = await generate(files);
    final feature = (out.manifest['features']! as List).single as Map;
    expect(feature['id'], 'checkout');
    expect(feature['type'], 'CheckoutEntry');
    expect(feature['path'], 'lib/features/checkout/checkout.dart');
    final v2 = (feature['variants']! as List).single as Map;
    expect(v2['id'], 'v2');
    expect(v2['class'], 'CheckoutV2');
    expect(v2['path'], 'lib/features/checkout/v2/checkout_v2.dart');
    expect(v2['flag'], 'checkout_v2');
    expect(v2['minAppVersion'], '4.2.0');
    expect(v2['status'], 'dev');
    expect(out.manifest['digest'],
        sourcesDigest({for (final e in files.entries) 'lib/${e.key}': e.value}));
    expect(out.registry, contains("VariantDefinition('v2', (_) => i"));
  });

  group('errors', () {
    Future<String> failure(Map<String, String> files) async {
      final result = await build(files);
      expect(result.succeeded, isFalse);
      return result.errors.join('\n');
    }

    test('variant that implements no feature', () async {
      expect(
        await failure({
          'a.dart': '''
import 'package:varia/varia.dart';
@Variant('v1')
class Orphan {}
''',
        }),
        contains('must implement exactly one @Feature type, found 0'),
      );
    });

    test('duplicate variant ids', () async {
      expect(
        await failure({
          'features/checkout/checkout.dart': contract,
          'features/checkout/v1/a.dart': variant('v1', 'A'),
          'features/checkout/v1/b.dart': variant('v1', 'B'),
        }),
        contains('has two variants with id "v1"'),
      );
    });

    test('more than one default', () async {
      expect(
        await failure({
          'features/checkout/checkout.dart': contract,
          'features/checkout/v1/a.dart': variant('v1', 'A', args: ', isDefault: true'),
          'features/checkout/v2/b.dart': variant('v2', 'B', args: ', isDefault: true'),
        }),
        contains('more than one isDefault variant'),
      );
    });

    test('abstract variant', () async {
      expect(
        await failure({
          'features/checkout/checkout.dart': contract,
          'features/checkout/v1/a.dart': variant('v1', 'A')
              .replaceFirst('class A extends', 'abstract class A extends'),
        }),
        contains('must not be abstract'),
      );
    });
  });

  group('metadata', () {
    test('owner, ticket and dates reach the registry and the manifest',
        () async {
      final out = await generate({
        'features/checkout/checkout.dart': contract.replaceFirst(
            "description: 'Checkout flow'",
            "description: 'Checkout flow', owner: 'payments'"),
        'features/checkout/v2/checkout_v2.dart': variant('v2', 'CheckoutV2',
            args: ", status: VariantStatus.live, owner: 'growth', "
                "ticket: 'PAY-123', created: '2026-12-11', "
                "expires: '2027-03-01'"),
      });
      expect(out.registry, contains("owner: 'payments',"));
      expect(
          out.registry,
          contains("owner: 'growth', ticket: 'PAY-123', "
              "created: '2026-12-11', expires: '2027-03-01'"));
      final feature = (out.manifest['features']! as List).single as Map;
      expect(feature['owner'], 'payments');
      final v2 = (feature['variants'] as List).single as Map;
      expect(v2, containsPair('ticket', 'PAY-123'));
      expect(v2, containsPair('created', '2026-12-11'));
      expect(v2, containsPair('expires', '2027-03-01'));
    });

    test('a date that is not yyyy-mm-dd fails the build', () async {
      final result = await build({
        'features/checkout/checkout.dart': contract,
        'features/checkout/v1/checkout_v1.dart':
            variant('v1', 'CheckoutV1', args: ", created: '11/12/2026'"),
      });
      expect(result.succeeded, isFalse);
      expect(result.errors.join('\n'),
          contains('created of CheckoutV1 must be a date as 2026-12-11'));
    });
  });

  group('release builds', () {
    final files = {
      'features/checkout/checkout.dart': contract,
      'features/checkout/v1/checkout_v1.dart': variant('v1', 'CheckoutV1',
          args: ', status: VariantStatus.deprecated'),
      'features/checkout/v2/checkout_v2.dart': variant('v2', 'CheckoutV2',
          args: ', isDefault: true, status: VariantStatus.live'),
      'features/checkout/v3/checkout_v3.dart': variant('v3', 'CheckoutV3'),
    };

    test('leave out dev variants and retired ones', () async {
      final out = (await generate(files)).registry;
      expect(out, contains("const _release = bool.fromEnvironment('dart.vm.product');"));
      expect(out, contains("!_release || bool.fromEnvironment('VARIA_INCLUDE_DEV')"));
      expect(out, contains("!_release || bool.fromEnvironment('VARIA_INCLUDE_RETIRED')"));
      expect(out, contains("if (_includeRetired) VariantDefinition('v1'"));
      expect(out, contains("      VariantDefinition('v2'"));
      expect(out, contains("if (_includeDev) VariantDefinition('v3'"));
    });

    test('a deprecated default stays', () async {
      final out = (await generate({
        'features/checkout/checkout.dart': contract,
        'features/checkout/v1/checkout_v1.dart': variant('v1', 'CheckoutV1',
            args: ', isDefault: true, status: VariantStatus.deprecated'),
      }))
          .registry;
      expect(out, isNot(contains('_include')));
      expect(out, isNot(contains('_release')));
    });

    test('release_filter: false keeps every variant', () async {
      final out = (await generate(files, releaseFilter: false)).registry;
      expect(out, isNot(contains('_include')));
    });

    test('a variant that extends another variant belongs to its feature',
        () async {
      final out = (await generate({
        'features/checkout/checkout.dart': contract,
        'features/checkout/v2/checkout_v2.dart': variant('v2', 'CheckoutV2',
            args: ', status: VariantStatus.live'),
        'features/checkout/v3/checkout_v3.dart': '''
import 'package:varia/varia.dart';
import '../v2/checkout_v2.dart';

@Variant('v3', flag: 'checkout_v3')
class CheckoutV3 extends CheckoutV2 {
  @override
  String title() => 'v3';
}
''',
      }))
          .registry;
      expect(out, contains("VariantDefinition('v3', (_) => i2.CheckoutV3()"));
    });
  });
}
