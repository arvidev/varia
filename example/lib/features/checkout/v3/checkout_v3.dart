// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia/varia.dart';

import '../../../cart.dart';
import '../checkout.dart';

/// Express checkout with a saved card. Still in development and only allowed
/// from app 4.3.0; on 4.2.0 it can only be seen through a debug override.
@Variant('v3', flag: 'checkout_v3', minAppVersion: '4.3.0')
class CheckoutV3 extends CheckoutEntry {
  @override
  Widget buildScreen(BuildContext context, Cart cart) => Scaffold(
        appBar: AppBar(title: const Text('Express checkout')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.bolt, size: 64),
              Text(money(cart.total),
                  style: Theme.of(context).textTheme.displaySmall),
              const Text('Visa •••• 4242'),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () {
                  cart.clear();
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Paid (checkout v3)')));
                },
                child: const Text('Pay in one tap'),
              ),
            ],
          ),
        ),
      );
}
