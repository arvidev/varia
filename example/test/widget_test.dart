// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:varia_flutter/varia_flutter.dart';
import 'package:varia_shop/main.dart';
import 'package:varia_shop/services/shipping_api.dart';
import 'package:varia_shop/varia.g.dart';

Varia variaFor(String env, {Map<String, bool> flags = const {}}) => Varia(
      features: variaFeatures,
      environment: VariaEnvironment.parse(env),
      appVersion: '4.2.0',
      flags: MapFlagProvider(flags),
      locator: <T extends Object>() => ShippingApi() as T,
    );

Future<void> openCheckout(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.add_shopping_cart).first);
  await tester.pump();
  await tester.tap(find.byKey(const Key('go-to-checkout')));
  await tester.pumpAndSettle();
}

void main() {
  test('generated registry contains every feature', () {
    expect(variaFeatures.map((f) => f.id),
        ['checkout', 'pix', 'promo_banner', 'shipping']);
    expect(variaFeatures.first.variants.map((v) => v.id), ['v1', 'v2', 'v3']);
  });

  testWidgets('prd uses checkout v1 and hides the banner', (tester) async {
    await tester.pumpWidget(ShopApp(
      varia: variaFor('name: prd\nfeatures: {checkout: v1, promo_banner: off}'),
    ));
    expect(find.textContaining('Black Friday'), findsNothing);
    await openCheckout(tester);
    expect(find.text('Pay with card'), findsOneWidget);
  });

  testWidgets('flag turns on checkout v2 with Pix', (tester) async {
    await tester.pumpWidget(ShopApp(
      varia: variaFor('name: stg', flags: {'checkout_v2': true, 'pix': true}),
    ));
    await openCheckout(tester);
    expect(find.text('Pay now'), findsOneWidget);
    expect(find.text('Pix'), findsOneWidget);
  });

  testWidgets('v3 is blocked on app 4.2.0 even with its flag on',
      (tester) async {
    final varia = variaFor('name: dev', flags: {'checkout_v3': true});
    expect(varia.resolve('checkout').variantId, 'v1');
    expect(varia.resolve('checkout').trace.first, contains('>=4.3.0'));
  });

  testWidgets('shipping v2 gets its dependency from the locator',
      (tester) async {
    final varia = variaFor('name: dev');
    await tester.pumpWidget(ShopApp(varia: varia));
    await tester.tap(find.byIcon(Icons.add_shopping_cart).last); // R\$ 119
    await tester.pump();
    expect(find.text('Shipping: R\$ 15.00'), findsOneWidget);

    varia.overrides.setFlag('shipping_v2', true);
    await tester.pump();
    expect(find.text('Shipping: R\$ 0.00'), findsOneWidget);
  });

  testWidgets('a method added to the contract later has a default',
      (tester) async {
    final varia = variaFor('name: dev');
    await tester.pumpWidget(ShopApp(varia: varia));
    await tester.tap(find.byIcon(Icons.add_shopping_cart).first); // R\$ 39.90
    await tester.pump();
    // v1 never implemented hint(): the contract's default (null) applies.
    expect(find.textContaining('Free shipping from'), findsNothing);

    varia.overrides.setFlag('shipping_v2', true);
    await tester.pump();
    expect(find.text('Free shipping from R\$ 100.00'), findsOneWidget);
  });

  testWidgets('override switches the open screen live', (tester) async {
    final varia = variaFor('name: dev');
    await tester.pumpWidget(ShopApp(varia: varia));
    await openCheckout(tester);
    expect(find.text('Pay with card'), findsOneWidget);

    varia.overrides.setVariant('checkout', 'v3');
    await tester.pumpAndSettle();
    expect(find.text('Pay in one tap'), findsOneWidget);
  });
}
