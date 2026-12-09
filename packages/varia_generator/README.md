# varia_generator

`build_runner` generator for [Varia](https://github.com/arvidev/varia#readme).
It reads every `@Feature` and `@Variant` in your package and writes
`lib/varia.g.dart` with `variaFeatures`, the list you pass to `Varia`.

```yaml
dev_dependencies:
  build_runner: any
  varia_generator: ^0.0.1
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

Run it again whenever you create, rename or delete a variant. See
[example/README.md](example/README.md) for the generated output.
