# varia_generator example

```yaml
# pubspec.yaml
dependencies:
  varia_flutter: ^0.0.5
dev_dependencies:
  build_runner: any
  varia_generator: ^0.0.5
```

```dart
// lib/features/welcome/welcome.dart
@Feature('welcome')
abstract class Welcome {
  Widget build(BuildContext context);
}

// lib/features/welcome/v2/welcome_v2.dart
@Variant('v2', flag: 'welcome_v2')
class WelcomeV2 extends Welcome {
  WelcomeV2(this.api); // filled from the locator (get_it, modular...)
  final GreetingApi api;
  ...
}
```

```bash
dart run build_runner build
```

Generated `lib/varia.g.dart`:

```dart
final List<FeatureDefinition<Object>> variaFeatures = [
  FeatureDefinition<i0.Welcome>(
    'welcome',
    variants: [
      VariantDefinition('v1', (_) => i1.WelcomeV1(), isDefault: true, status: VariantStatus.live),
      VariantDefinition('v2', (get) => i2.WelcomeV2(get()), flag: 'welcome_v2', status: VariantStatus.dev),
    ],
  ),
];
```

Pass it to Varia: `Varia(features: variaFeatures, locator: GetIt.I.get)`.
