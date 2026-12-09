// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia/varia.dart';

import '../pix.dart';

/// No default: Pix is off until its flag is on, and it needs checkout v2+.
@Variant('v1', flag: 'pix', status: VariantStatus.rollout, requires: {
  'checkout': ['v2', 'v3'],
})
class PixV1 extends PixPayment {
  @override
  Widget buildOption(BuildContext context) => const ListTile(
        leading: Icon(Icons.qr_code_2),
        title: Text('Pix'),
        subtitle: Text('Instant payment'),
      );
}
