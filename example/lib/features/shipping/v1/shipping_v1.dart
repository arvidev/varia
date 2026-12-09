import 'package:varia/varia.dart';

import '../../../cart.dart';
import '../shipping.dart';

/// Flat rate.
@Variant('v1', isDefault: true, status: VariantStatus.live)
class ShippingV1 extends ShippingRule {
  @override
  double cost(Cart cart) => cart.items.isEmpty ? 0 : 15;
}
