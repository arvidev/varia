import 'package:varia/varia.dart';

import '../../../cart.dart';
import '../../../services/shipping_api.dart';
import '../shipping.dart';

/// Free shipping above a threshold. Its dependency comes from get_it:
/// the generated factory is `(get) => ShippingV2(get())`.
@Variant('v2', flag: 'shipping_v2')
class ShippingV2 extends ShippingRule {
  ShippingV2(this.api);

  final ShippingApi api;

  @override
  double cost(Cart cart) {
    if (cart.items.isEmpty || cart.total >= api.freeShippingFrom) return 0;
    return api.baseRate;
  }

  @override
  String? hint(Cart cart) => cart.total >= api.freeShippingFrom
      ? null
      : 'Free shipping from ${money(api.freeShippingFrom)}';
}
