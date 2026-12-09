// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia/varia.dart';

import '../promo_banner.dart';

@Variant('v1', flag: 'promo_banner', status: VariantStatus.live)
class PromoBannerV1 extends PromoBanner {
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text('Black Friday: 20% off on everything ☕'),
      );
}
