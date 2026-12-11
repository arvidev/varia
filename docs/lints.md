# Analyzer plugin reference (varia_lints)

> 🇧🇷 [Versão em português](lints.pt-BR.md)

Analyzer plugin for [Varia](https://github.com/arvidev/varia#readme):
warnings in the editor and in `flutter analyze` when code bypasses feature
variants.

```yaml
# analysis_options.yaml at the root of your app
plugins:
  varia_lints:
    version: ^0.0.5
    diagnostics:
      varia_prefer_extends: true   # optional
```

| Rule | Warns when | Default |
|---|---|---|
| `varia_direct_variant_use` | A variant is created directly (`CheckoutV1()`). | on |
| `varia_variant_import` | A file outside the feature imports a variant. | on |
| `varia_raw_flag_read` | A flag is read straight from a flag SDK outside `FlagAdapter`. | on |
| `varia_prefer_extends` | A variant `implements` its contract instead of `extends`. | opt-in |

**Quick fixes** (light bulb in the editor, `Ctrl+.` / `Cmd+.`):

| Warning | Fix |
|---|---|
| `varia_direct_variant_use` | Replaces `CheckoutV1()` with `context.feature<CheckoutEntry>()` (when a `BuildContext` is at hand, or inside a `State`) or `varia.get<CheckoutEntry>()` (when a `Varia` is in scope), adding the imports. |
| `varia_prefer_extends` | Replaces `implements CheckoutEntry` with `extends CheckoutEntry`. |

Generated files (`*.g.dart`) and tests are ignored. Restart the analysis
server after changing the `plugins` section.

## Example

```yaml
# analysis_options.yaml (root of the app)
plugins:
  varia_lints: ^0.0.5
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
