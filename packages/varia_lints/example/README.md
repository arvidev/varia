# varia_lints example

```yaml
# analysis_options.yaml (root of the app)
plugins:
  varia_lints: ^0.0.1
```

```dart
import 'features/checkout/v1/checkout_v1.dart';
//     ^ warning: varia_variant_import

final screen = CheckoutV1();
//             ^ warning: varia_direct_variant_use

final on = remoteConfig.getBool('new_checkout');
//                      ^ warning: varia_raw_flag_read
```

Fix: import the contract and ask Varia, `context.feature<CheckoutEntry>()`,
and read flags only through `FlagAdapter`.
