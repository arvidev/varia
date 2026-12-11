import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:varia_flutter/varia_flutter.dart';

abstract interface class Greeting {
  String get text;
}

class GreetingV1 implements Greeting {
  @override
  String get text => 'Hello v1';
}

/// An app built with package:material_ui (Flutter 3.47+), whose
/// MaterialLocalizations and Theme are other types than the ones of
/// package:flutter/material.dart that the debug panel uses.
void main() {
  testWidgets('the debug panel opens in an app that uses material_ui',
      (tester) async {
    final varia = Varia(
      features: [
        FeatureDefinition<Greeting>('greeting', variants: [
          VariantDefinition('v1', (_) => GreetingV1(), isDefault: true),
        ]),
      ],
      environment: VariaEnvironment.parse('name: test'),
    );
    await tester.pumpWidget(VariaScope(
      varia: varia,
      child: MaterialApp(
        builder: (context, child) =>
            VariaDebugOverlay(enabled: true, child: child!),
        home: Scaffold(
          appBar: AppBar(title: const Text('App')),
          body: FeatureBuilder<Greeting>(
            builder: (context, greeting) => Text(greeting.text),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('Hello v1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('varia-handle')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Varia'), findsOneWidget);
    expect(find.text('greeting'), findsWidgets);

    await tester.tap(find.byKey(const Key('varia-close')));
    await tester.pumpAndSettle();
    expect(find.text('Varia'), findsNothing);
  });
}
