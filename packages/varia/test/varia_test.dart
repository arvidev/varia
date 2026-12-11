import 'dart:async';

import 'package:test/test.dart';
import 'package:varia/varia.dart';

abstract interface class Checkout {
  String get name;
}

class CheckoutV1 implements Checkout {
  @override
  String get name => 'v1';
}

class CheckoutV2 implements Checkout {
  @override
  String get name => 'v2';
}

class CheckoutV3 implements Checkout {
  @override
  String get name => 'v3';
}

abstract interface class Pix {}

class PaymentApi {}

abstract interface class Payment {}

class PaymentV1 implements Payment {
  PaymentV1(this.api);
  final PaymentApi api;
}

class PixV1 implements Pix {}

FeatureDefinition<Checkout> checkout() => FeatureDefinition<Checkout>(
      'checkout',
      variants: [
        VariantDefinition('v1', (_) => CheckoutV1(),
            isDefault: true, status: VariantStatus.live),
        VariantDefinition('v2', (_) => CheckoutV2(),
            flag: 'checkout_v2', minAppVersion: '4.2.0'),
        VariantDefinition('v3', (_) => CheckoutV3(),
            flag: 'checkout_v3', minAppVersion: '4.3.0'),
      ],
    );

FeatureDefinition<Pix> pix() => FeatureDefinition<Pix>(
      'pix',
      variants: [
        VariantDefinition('v1', (_) => PixV1(), flag: 'pix', requires: const {
          'checkout': ['v2', 'v3'],
        }),
      ],
    );

void main() {
  group('resolution order', () {
    test('falls back to the default variant', () {
      final varia = Varia(features: [checkout()], appVersion: '4.2.0');
      expect(varia.get<Checkout>().name, 'v1');
      expect(varia.resolutionOf<Checkout>().reason, ResolutionReason.fallback);
    });

    test('newest variant with flag on wins', () {
      final varia = Varia(
        features: [checkout()],
        appVersion: '4.3.0',
        flags: MapFlagProvider({'checkout_v2': true, 'checkout_v3': true}),
      );
      expect(varia.get<Checkout>().name, 'v3');
      expect(varia.resolutionOf<Checkout>().reason, ResolutionReason.flag);
    });

    test('app version constraint skips a variant', () {
      final varia = Varia(
        features: [checkout()],
        appVersion: '4.2.5',
        flags: MapFlagProvider({'checkout_v2': true, 'checkout_v3': true}),
      );
      expect(varia.get<Checkout>().name, 'v2');
      expect(varia.resolutionOf<Checkout>().trace.first,
          contains('outside >=4.3.0'));
    });

    test('unknown app version only allows unconstrained variants', () {
      final varia = Varia(
        features: [checkout()],
        flags: MapFlagProvider({'checkout_v2': true}),
      );
      expect(varia.get<Checkout>().name, 'v1');
    });

    test('environment pin beats flags', () {
      final varia = Varia(
        features: [checkout()],
        appVersion: '4.3.0',
        flags: MapFlagProvider({'checkout_v3': true}),
        environment: VariaEnvironment.parse('''
name: prd
features:
  checkout: v2
'''),
      );
      expect(varia.get<Checkout>().name, 'v2');
      expect(
          varia.resolutionOf<Checkout>().reason, ResolutionReason.environment);
    });

    test('environment can turn a feature off', () {
      final varia = Varia(
        features: [checkout()],
        environment: VariaEnvironment.parse('''
name: prd
features:
  checkout: off
'''),
      );
      expect(varia.maybeGet<Checkout>(), isNull);
      expect(() => varia.get<Checkout>(), throwsStateError);
    });

    test('override beats everything, ignoring constraints', () {
      final overrides = InMemoryOverrideStore();
      final varia = Varia(
        features: [checkout()],
        appVersion: '1.0.0',
        overrides: overrides,
        environment: VariaEnvironment.parse('name: prd\nfeatures: {checkout: off}'),
      );
      expect(varia.maybeGet<Checkout>(), isNull);
      overrides.setVariant('checkout', 'v3');
      expect(varia.get<Checkout>().name, 'v3');
      overrides.setVariant('checkout', 'off');
      expect(varia.maybeGet<Checkout>(), isNull);
    });
  });

  group('flags', () {
    test('override → provider → environment → false', () {
      final provider = MapFlagProvider();
      final overrides = InMemoryOverrideStore();
      final varia = Varia(
        features: [checkout()],
        flags: provider,
        overrides: overrides,
        environment: VariaEnvironment.parse(
            'name: dev\nflags:\n  checkout_v2: true'),
      );
      expect(varia.flagState('checkout_v2'), (true, FlagSource.environment));
      provider.set('checkout_v2', false);
      expect(varia.flagState('checkout_v2'), (false, FlagSource.provider));
      overrides.setFlag('checkout_v2', true);
      expect(varia.flagState('checkout_v2'), (true, FlagSource.override));
      expect(varia.flagState('nope'), (false, FlagSource.none));
    });

    test('changes notify listeners and clear the cache', () {
      final provider = MapFlagProvider();
      final varia = Varia(
          features: [checkout()], flags: provider, appVersion: '9.0.0');
      var calls = 0;
      varia.addListener(() => calls++);
      expect(varia.get<Checkout>().name, 'v1');
      provider.set('checkout_v2', true);
      expect(calls, 1);
      expect(varia.get<Checkout>().name, 'v2');
    });
  });

  group('FlagAdapter', () {
    test('reads through the function, null falls back to the environment',
        () {
      final remote = <String, bool>{'checkout_v2': false};
      final varia = Varia(
        features: [checkout()],
        flags: FlagAdapter(read: (flag) => remote[flag]),
        environment: VariaEnvironment.parse(
            'name: dev\nflags: {checkout_v2: true, checkout_v3: true}'),
      );
      expect(varia.flagState('checkout_v2'), (false, FlagSource.provider));
      expect(varia.flagState('checkout_v3'), (true, FlagSource.environment));
    });

    test('maps names and re-evaluates on changes and refresh()', () async {
      final remote = <String, bool>{};
      final changes = StreamController<Object?>();
      final adapter = FlagAdapter(
        read: (key) => remote[key],
        changes: changes.stream,
        name: (flag) => 'app.$flag',
      );
      final varia = Varia(
          features: [checkout()], flags: adapter, appVersion: '9.0.0');
      var notified = 0;
      varia.addListener(() => notified++);
      expect(varia.get<Checkout>().name, 'v1');

      remote['app.checkout_v2'] = true;
      changes.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(notified, 1);
      expect(varia.get<Checkout>().name, 'v2');

      remote['app.checkout_v3'] = true;
      adapter.refresh();
      expect(varia.get<Checkout>().name, 'v3');
      await adapter.dispose();
      await changes.close();
    });
  });

  group('requires', () {
    test('variant is skipped until its requirement is met', () {
      final provider = MapFlagProvider({'pix': true});
      final varia = Varia(
        features: [checkout(), pix()],
        flags: provider,
        appVersion: '5.0.0',
      );
      expect(varia.maybeGet<Pix>(), isNull);
      expect(varia.resolutionOf<Pix>().trace.first,
          contains('requires checkout@v2|v3 (active: v1)'));
      provider.set('checkout_v2', true);
      expect(varia.resolutionOf<Pix>().reason, ResolutionReason.flag);
    });

    test('requirement on a feature that is off', () {
      final varia = Varia(
        features: [checkout(), pix()],
        flags: MapFlagProvider({'pix': true}),
        environment: VariaEnvironment.parse('name: x\nfeatures: {checkout: off}'),
      );
      expect(varia.resolutionOf<Pix>().trace.first,
          contains('requires "checkout", which is off'));
    });
  });

  group('defaults', () {
    test('a feature without default is off until a flag turns it on', () {
      final flags = MapFlagProvider();
      final varia = Varia(features: [pix(), checkout()], flags: flags);
      expect(varia.maybeGet<Pix>(), isNull);
      expect(varia.resolutionOf<Pix>().trace.last, contains('no default'));
    });

    test('a default whose requirement is unmet turns the feature off', () {
      final varia = Varia(features: [
        checkout(),
        FeatureDefinition<Pix>('pix', variants: [
          VariantDefinition('v1', (_) => PixV1(), isDefault: true, requires: const {
            'checkout': ['v2'],
          }),
        ]),
      ]);
      expect(varia.maybeGet<Pix>(), isNull);
      expect(varia.resolutionOf<Pix>().trace.last,
          contains('default v1 requires checkout@v2 (active: v1): off'));
    });
  });

  group('observers (exposure)', () {
    test('reports once per feature and variant, again when it switches', () {
      final events = <Exposure>[];
      final flags = MapFlagProvider();
      final varia = Varia(
        features: [checkout()],
        flags: flags,
        appVersion: '4.2.0',
        environment: VariaEnvironment.parse('name: prd'),
        observers: [ExposureCallback(events.add)],
      );
      varia.get<Checkout>();
      varia.get<Checkout>(); // rebuild: no new event
      varia.create<Checkout>();
      expect(events.map((e) => e.variantId), ['v1']);
      expect(events.single.toMap(), {
        'feature': 'checkout',
        'variant': 'v1',
        'reason': 'fallback',
        'environment': 'prd',
        'app_version': '4.2.0',
      });

      flags.set('checkout_v2', true);
      varia.get<Checkout>();
      expect(events.map((e) => e.variantId), ['v1', 'v2']);
      expect(events.last.flag, 'checkout_v2');
      expect(events.last.reason, ResolutionReason.flag);
    });

    test('reports off, and resolve() alone is not an exposure', () {
      final events = <Exposure>[];
      final varia = Varia(
        features: [checkout()],
        environment: VariaEnvironment.parse('name: x\nfeatures: {checkout: off}'),
        observers: [ExposureCallback(events.add)],
      );
      varia.resolve('checkout');
      varia.resolutionOf<Checkout>();
      expect(events, isEmpty);
      expect(varia.maybeGet<Checkout>(), isNull);
      expect(events.single.isOff, isTrue);
      expect(events.single.toMap()['variant'], 'off');
    });

    test('a failing observer does not break the feature or the others', () {
      final events = <Exposure>[];
      final errors = <Object>[];
      runZonedGuarded(() {
        final varia = Varia(
          features: [checkout()],
          observers: [
            ExposureCallback((_) => throw StateError('analytics down')),
            ExposureCallback(events.add),
          ],
        );
        expect(varia.get<Checkout>().name, 'v1');
      }, (error, _) => errors.add(error));
      expect(events, hasLength(1));
      expect(errors.single, isA<StateError>());
    });
  });

  group('PersistentOverrideStore', () {
    test('saves on change and restores', () {
      String? saved;
      final store = PersistentOverrideStore(save: (json) => saved = json)
        ..setVariant('checkout', 'v2')
        ..setFlag('pix', true);
      final restored = PersistentOverrideStore(json: saved, save: (_) {});
      expect(restored.variants, {'checkout': 'v2'});
      expect(restored.flags, {'pix': true});
      store.clear();
      expect(PersistentOverrideStore(json: saved, save: (_) {}).variants,
          isEmpty);
    });

    test('ignores corrupted data', () {
      final store = PersistentOverrideStore(json: '{oops', save: (_) {});
      expect(store.variants, isEmpty);
    });
  });

  group('dependencies', () {
    test('create() builds a new instance with dependencies from the locator',
        () {
      final api = PaymentApi();
      T locate<T extends Object>() => switch (T) {
            const (PaymentApi) => api as T,
            _ => throw StateError('no $T'),
          };
      final varia = Varia(
        locator: locate,
        features: [
          FeatureDefinition<Payment>('payment', variants: [
            VariantDefinition('v1', (get) => PaymentV1(get()), isDefault: true),
          ]),
        ],
      );
      final a = varia.create<Payment>();
      final b = varia.create<Payment>();
      expect(identical(a, b), isFalse);
      expect((a as PaymentV1).api, same(api));
      expect(identical(varia.get<Payment>(), varia.get<Payment>()), isTrue);
    });

    test('a missing locator gives a helpful error', () {
      final varia = Varia(features: [
        FeatureDefinition<Payment>('payment', variants: [
          VariantDefinition('v1', (get) => PaymentV1(get()), isDefault: true),
        ]),
      ]);
      expect(
        () => varia.create<Payment>(),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('Varia(locator: GetIt.I.get)'))),
      );
    });
  });

  group('validation', () {
    test('reports unknown pins and requirements', () {
      final varia = Varia(
        features: [checkout(), pix()],
        environment: VariaEnvironment.parse('''
name: stg
features:
  checkout: v9
  ghost: v1
'''),
      );
      expect(varia.validate(), [
        'Environment "stg" pins unknown variant "checkout@v9"',
        'Environment "stg" pins unknown feature "ghost"',
      ]);
    });

    test('definitions reject duplicates and reserved ids', () {
      expect(
        () => FeatureDefinition<Checkout>('c', variants: [
          VariantDefinition('v1', (_) => CheckoutV1()),
          VariantDefinition('v1', (_) => CheckoutV2()),
        ]),
        throwsArgumentError,
      );
      expect(
        () => FeatureDefinition<Checkout>('c', variants: [
          VariantDefinition('off', (_) => CheckoutV1()),
        ]),
        throwsArgumentError,
      );
    });

    test('an unknown pin falls back to the default at runtime', () {
      final varia = Varia(
        features: [checkout()],
        environment:
            VariaEnvironment.parse('name: stg\nfeatures: {checkout: v9}'),
      );
      expect(varia.get<Checkout>().name, 'v1');
    });
  });

  group('AppVersion', () {
    test('parses and compares', () {
      expect(AppVersion.parse('4.2'), const AppVersion(4, 2, 0));
      expect(AppVersion.parse('4.2.1+33'), const AppVersion(4, 2, 1));
      expect(AppVersion.parse('4.10.0') > AppVersion.parse('4.9.9'), isTrue);
      expect(() => AppVersion.parse('4.x'), throwsFormatException);
    });

    test('range is [min, max)', () {
      final range = VersionRange.parse(min: '4.0.0', max: '5.0.0');
      expect(range.allows(AppVersion.parse('4.0.0')), isTrue);
      expect(range.allows(AppVersion.parse('5.0.0')), isFalse);
      expect(range.allows(AppVersion.parse('3.9.9')), isFalse);
    });
  });

  group('release builds', () {
    test('a feature whose variants were all left out is off', () {
      final varia = Varia(features: [
        FeatureDefinition<_Draft>('draft', variants: const []),
      ]);
      expect(varia.resolve('draft').isOff, isTrue);
      expect(varia.maybeGet<_Draft>(), isNull);
    });

    test('variants carry owner, ticket and dates', () {
      final variant = VariantDefinition<Object>('v2', (_) => Object(),
          owner: 'payments', ticket: 'PAY-1', created: '2026-12-11',
          expires: '2027-03-01');
      final feature = FeatureDefinition<Object>('checkout',
          owner: 'growth', variants: [variant]);
      expect(feature.owner, 'growth');
      expect(variant.owner, 'payments');
      expect(variant.ticket, 'PAY-1');
      expect(variant.created, '2026-12-11');
      expect(variant.expires, '2027-03-01');
    });
  });
}

abstract class _Draft {}
