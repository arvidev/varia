# varia_lints

Analyzer plugin for [Varia](https://github.com/arvidev/varia#readme):
warnings in the editor and in `flutter analyze` when code bypasses feature
variants.

```yaml
# analysis_options.yaml at the root of your app
plugins:
  varia_lints:
    version: ^0.0.1
    diagnostics:
      varia_prefer_extends: true   # optional
```

| Rule | Warns when | Default |
|---|---|---|
| `varia_direct_variant_use` | A variant is created directly (`CheckoutV1()`). | on |
| `varia_variant_import` | A file outside the feature imports a variant. | on |
| `varia_raw_flag_read` | A flag is read straight from a flag SDK outside `FlagAdapter`. | on |
| `varia_prefer_extends` | A variant `implements` its contract instead of `extends`. | opt-in |

Generated files (`*.g.dart`) and tests are ignored. Restart the analysis
server after changing the `plugins` section.
