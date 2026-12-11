# Generator reference (varia_generator)

> 🇧🇷 [Versão em português](generator.pt-BR.md)

`build_runner` generator for [Varia](https://github.com/arvidev/varia#readme).
It reads every `@Feature` and `@Variant` in your package and writes
`lib/varia.g.dart` with `variaFeatures`, the list you pass to `Varia`.

```yaml
dev_dependencies:
  build_runner: any
  varia_generator: ^0.0.5
```

```bash
dart run build_runner build
```

```dart
final varia = Varia(features: variaFeatures, locator: GetIt.I.get);
```

- Variants are ordered naturally (`v2` before `v10`); the newest one with its
  flag on wins.
- Required constructor parameters are filled from the `locator`
  (`(get) => CheckoutV2(get(), get())`), so variants can receive repositories
  and services from get_it, modular or any container.
- Errors are reported at build time: a variant that implements no feature or
  two, duplicate ids, more than one default.

Run it again whenever you create, rename or delete a variant.

It also writes **`lib/varia.manifest.json`**: every feature and variant with
annotation values already resolved by the analyzer, so ids, flags and
versions can come from constants (`@Variant(kV2, flag: Flags.v2)`), plus a
digest of the sources. `varia_cli` and the VS Code extension read it; when
the sources change and the digest no longer matches, they warn until
`build_runner` runs again. **Commit it together with `lib/varia.g.dart`.**

**Release builds.** In `lib/varia.g.dart`, variants still in `dev` and
`deprecated` variants that are not the default are wrapped in a constant
`if`: release builds compile them out, debug and profile builds keep them.
`--dart-define=VARIA_INCLUDE_DEV=true` (and `VARIA_INCLUDE_RETIRED=true`)
keeps them in a release build, for QA. To keep every variant:

```yaml
# build.yaml of the app
targets:
  $default:
    builders:
      varia_generator:registry:
        options:
          release_filter: false
```

The manifest also carries `owner`, `ticket`, `created` and `expires` of every
variant, and variants that extend another variant (made by the auto variant)
belong to the feature of that one.

## Example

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
