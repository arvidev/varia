import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia_flutter/varia_flutter.dart';

import 'cart.dart';
import 'features/checkout/checkout.dart';
import 'features/promo_banner/promo_banner.dart';
import 'features/shipping/shipping.dart';
import 'varia_setup.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ShopApp(varia: await loadVaria()));
}

class ShopApp extends StatelessWidget {
  const ShopApp({super.key, required this.varia});

  final Varia varia;

  @override
  Widget build(BuildContext context) => VariaScope(
        varia: varia,
        child: MaterialApp(
          title: 'Varia Shop',
          theme: ThemeData(colorSchemeSeed: Colors.brown),
          // Floating handle that opens the variant/flag debug panel. Off in
          // release builds unless built with --dart-define=VARIA_PANEL=true
          // (e.g. an internal QA flavor).
          builder: (context, child) => VariaDebugOverlay(
            enabled: const bool.fromEnvironment('VARIA_PANEL',
                defaultValue: !kReleaseMode),
            child: child!,
          ),
          home: HomePage(cart: Cart()),
        ),
      );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Varia Shop'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Chip(label: Text(context.varia.environment.name)),
            ),
          ],
        ),
        body: ListView(
          children: [
            // Renders nothing when the feature is off.
            FeatureBuilder<PromoBanner>(
              builder: (context, banner) => banner.build(context),
            ),
            for (final product in products)
              ListTile(
                title: Text(product.name),
                subtitle: Text(money(product.price)),
                trailing: IconButton(
                  icon: const Icon(Icons.add_shopping_cart),
                  onPressed: () => cart.add(product),
                ),
              ),
          ],
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: cart,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Shipping: ${money(context.feature<ShippingRule>().cost(cart))}',
                  key: const Key('shipping'),
                ),
                if (context.feature<ShippingRule>().hint(cart) case final hint?)
                  Text(hint, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('go-to-checkout'),
                  onPressed: cart.items.isEmpty
                      ? null
                      : () =>
                          Navigator.of(context).push(MaterialPageRoute<void>(
                            // The app only knows the interface; varia picks v1/v2/v3.
                            builder: (context) => context
                                .feature<CheckoutEntry>()
                                .buildScreen(context, cart),
                          )),
                  child: Text('Checkout (${cart.items.length})'),
                ),
              ],
            ),
          ),
        ),
      );
}
