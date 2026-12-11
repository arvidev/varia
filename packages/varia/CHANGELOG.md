## 0.0.6

- Released with varia_flutter 0.0.6 (debug panel fix for apps on `package:material_ui`). No changes.

## 0.0.5

- `@Feature(owner:)` and `@Variant(owner:, ticket:, created:, expires:)`, also on `FeatureDefinition` and `VariantDefinition`: who owns a variant, its ticket, when it was created and when it should be the default or gone.
- A feature may have no variants (release builds leave out the ones still in dev); it is then off.
- Documentation: `varia mcp` is registered from the project (`dart run varia_cli:varia mcp` at the root of the app), so it uses the version in `pubspec.lock`; the installed command with `--project` stays for global configurations.

## 0.0.4

- Documentation: the guide and references are online at https://varia.arvidev.com (English and Portuguese).

## 0.0.3

- `observers`, `VariaObserver`, `ExposureCallback` and `Exposure`: report which version each feature used, once per feature and version, for analytics and A/B tests.

## 0.0.2

- Documentation: the pub.dev page now has the complete Varia guide plus this package's reference.

## 0.0.1

- Initial release.
- Core: annotations, resolver, environments, flags (FlagAdapter for any service), app-version rules and overrides.
