# varia

**Change by addition, not by replacement.** Toggleable feature variants for
Dart: code that already shipped is never edited. Each change becomes a new
variant (`v1`, `v2`, `v3`...) and Varia picks which one runs per environment,
remote flag, app version or override.

This is the pure Dart core. In a Flutter app use
[`varia_flutter`](https://pub.dev/packages/varia_flutter), which includes it,
and generate the feature list with
[`varia_generator`](https://pub.dev/packages/varia_generator).

```dart
@Feature('checkout', description: 'Checkout flow')
abstract class CheckoutEntry {
  Widget buildScreen(BuildContext context);
}

@Variant('v1', isDefault: true, status: VariantStatus.live)
class CheckoutV1 extends CheckoutEntry { ... }

@Variant('v2', flag: 'checkout_v2', minAppVersion: '4.2.0')
class CheckoutV2 extends CheckoutEntry { ... }
```

```dart
final varia = Varia(
  features: variaFeatures,                      // generated
  environment: VariaEnvironment.parse(prdYaml), // pins and static flags
  appVersion: '4.2.0',
  flags: FlagAdapter(read: (flag) => remoteConfig[flag]), // any flag service
  locator: GetIt.I.get,                         // constructor dependencies
);

varia.get<CheckoutEntry>();          // the active variant
varia.resolutionOf<CheckoutEntry>(); // which one and why
```

How a variant is chosen, first match wins:

1. Override (debug panel, editor).
2. Environment pin: `off` or a fixed variant.
3. Flags: the newest variant whose flag is on, allowed for this app version and
   whose `requires` are met.
4. The default variant; without one the feature is off.

Step-by-step guide, CLI, editor tooling and full reference:
**[github.com/arvidev/varia](https://github.com/arvidev/varia#readme)**.
