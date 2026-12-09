// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia/varia.dart';

import '../../cart.dart';

/// The checkout is a feature: the rest of the app only knows this interface.
/// Each version lives in its own folder (v1/, v2/, v3/) and is never edited
/// after it ships; a change becomes a new variant.
@Feature('checkout', description: 'Checkout flow')
abstract class CheckoutEntry {
  Widget buildScreen(BuildContext context, Cart cart);
}
