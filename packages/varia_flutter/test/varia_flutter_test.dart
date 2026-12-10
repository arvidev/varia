// Material moved to package:material_ui in Flutter 3.47; kept here so the
// package still supports older Flutter versions.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:varia_flutter/varia_flutter.dart';

abstract interface class Greeting {
  String get text;
}

class GreetingV1 implements Greeting {
  @override
  String get text => 'Hello v1';
}

class GreetingV2 implements Greeting {
  @override
  String get text => 'Hello v2';
}

Varia buildVaria({MapFlagProvider? flags, String env = 'name: test'}) => Varia(
      features: [
        FeatureDefinition<Greeting>('greeting', variants: [
          VariantDefinition('v1', (_) => GreetingV1(), isDefault: true),
          VariantDefinition('v2', (_) => GreetingV2(), flag: 'greeting_v2'),
        ]),
      ],
      flags: flags,
      environment: VariaEnvironment.parse(env),
    );

Widget app(Varia varia) => VariaScope(
      varia: varia,
      child: MaterialApp(
        builder: (context, child) =>
            VariaDebugOverlay(enabled: true, child: child!),
        home: Scaffold(
          body: FeatureBuilder<Greeting>(
            builder: (context, greeting) => Text(greeting.text),
            off: (_) => const Text('greeting off'),
          ),
        ),
      ),
    );

void main() {
  testWidgets('rebuilds when a flag changes', (tester) async {
    final flags = MapFlagProvider();
    await tester.pumpWidget(app(buildVaria(flags: flags)));
    expect(find.text('Hello v1'), findsOneWidget);

    flags.set('greeting_v2', true);
    await tester.pump();
    expect(find.text('Hello v2'), findsOneWidget);
  });

  testWidgets('rebuilds do not repeat exposures', (tester) async {
    final events = <Exposure>[];
    final flags = MapFlagProvider();
    final varia = Varia(
      features: buildVaria().features.toList(),
      flags: flags,
      observers: [ExposureCallback(events.add)],
    );
    await tester.pumpWidget(app(varia));
    await tester.pumpWidget(app(varia)); // rebuild
    expect(events.map((e) => '${e.featureId}@${e.variantId}'), ['greeting@v1']);

    flags.set('greeting_v2', true);
    await tester.pump();
    expect(events.map((e) => e.variantId), ['v1', 'v2']);
  });

  testWidgets('shows the off builder', (tester) async {
    await tester.pumpWidget(app(buildVaria(
      env: 'name: prd\nfeatures:\n  greeting: off',
    )));
    expect(find.text('greeting off'), findsOneWidget);
  });

  testWidgets('service extensions expose state and accept overrides',
      (tester) async {
    final varia = buildVaria(flags: MapFlagProvider({'greeting_v2': true}));
    await tester.pumpWidget(app(varia));

    var state = VariaServiceExtensions.handle('getState', {});
    expect(state['environment'], 'test');
    final feature = (state['features']! as List).single as Map;
    expect(feature['id'], 'greeting');
    expect(feature['active'], 'v2');
    expect(feature['reason'], 'flag');
    final flag = (state['flags']! as List).single as Map;
    expect(flag['source'], 'provider');

    state = VariaServiceExtensions.handle(
        'setVariantOverride', {'feature': 'greeting', 'variant': 'v1'});
    await tester.pump();
    expect(find.text('Hello v1'), findsOneWidget);

    VariaServiceExtensions.handle(
        'setFlagOverride', {'flag': 'greeting_v2', 'value': 'false'});
    expect(varia.overrides.flag('greeting_v2'), isFalse);

    VariaServiceExtensions.handle('clearOverrides', {});
    await tester.pump();
    expect(find.text('Hello v2'), findsOneWidget);

    expect(() => VariaServiceExtensions.handle(
        'setVariantOverride', {'feature': 'nope', 'variant': 'v1'}),
        throwsStateError);
  });

  testWidgets('debug panel overrides a variant', (tester) async {
    await tester.pumpWidget(app(buildVaria()));
    await tester.tap(find.byKey(const Key('varia-handle')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('greeting'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('varia-greeting-v2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('overridden to v2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('varia-close')));
    await tester.pumpAndSettle();
    expect(find.text('Hello v2'), findsOneWidget);
  });
}
