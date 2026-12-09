// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia/varia.dart';

import '../../../cart.dart';
import '../checkout.dart';

/// The original checkout: a plain list and a pay button.
@Variant('v1', isDefault: true, status: VariantStatus.live)
class CheckoutV1 extends CheckoutEntry {
  @override
  Widget buildScreen(BuildContext context, Cart cart) => Scaffold(
        appBar: AppBar(title: const Text('Checkout')),
        body: ListView(
          children: [
            for (final item in cart.items)
              ListTile(title: Text(item.name), trailing: Text(money(item.price))),
            const Divider(),
            ListTile(
              title: const Text('Total'),
              trailing: Text(money(cart.total)),
            ),
          ],
        ),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () => _pay(context, cart),
            child: const Text('Pay with card'),
          ),
        ),
      );
}

void _pay(BuildContext context, Cart cart) {
  cart.clear();
  Navigator.of(context).pop();
  ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text('Paid (checkout v1)')));
}
