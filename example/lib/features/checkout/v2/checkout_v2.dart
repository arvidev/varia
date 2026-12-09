// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia_flutter/varia_flutter.dart';

import '../../../cart.dart';
import '../../pix/pix.dart';
import '../checkout.dart';

/// One-page checkout with a summary card and a choice of payment methods.
/// Built as a new variant instead of editing v1.
@Variant(
  'v2',
  flag: 'checkout_v2',
  minAppVersion: '4.2.0',
  status: VariantStatus.rollout,
)
class CheckoutV2 extends CheckoutEntry {
  @override
  Widget buildScreen(BuildContext context, Cart cart) => Scaffold(
        appBar: AppBar(title: const Text('Checkout · one page')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${cart.items.length} items',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(money(cart.total),
                        style: Theme.of(context).textTheme.headlineMedium),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Payment method'),
            const ListTile(
              leading: Icon(Icons.credit_card),
              title: Text('Credit card'),
            ),
            // Pix only shows up when its feature resolves (it requires v2+).
            FeatureBuilder<PixPayment>(
              builder: (context, pix) => pix.buildOption(context),
            ),
          ],
        ),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            icon: const Icon(Icons.lock),
            onPressed: () {
              cart.clear();
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Paid (checkout v2)')));
            },
            label: const Text('Pay now'),
          ),
        ),
      );
}
