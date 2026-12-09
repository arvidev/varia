import 'package:varia/varia.dart';

import '../../cart.dart';

/// A business rule with no UI: how much shipping costs.
///
/// An `abstract class` (not an interface) so the contract can grow: `hint`
/// was added later with a default body, and v1 kept compiling untouched.
@Feature('shipping', description: 'Shipping cost rule')
abstract class ShippingRule {
  double cost(Cart cart);

  /// Optional message under the shipping cost. Added after v1 shipped.
  String? hint(Cart cart) => null;
}
