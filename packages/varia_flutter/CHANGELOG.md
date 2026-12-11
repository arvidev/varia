## 0.0.6

- Fix: the debug panel threw "No MaterialLocalizations found" in apps that use `package:material_ui` (Flutter 3.47+). It now brings its own Material localizations and theme when the app's are of the other Material library.

## 0.0.5

- The debug panel shows the owner and ticket of the active variant; `ext.varia.getState` gives `owner` and `ticket`.
- Documentation: `varia mcp` is registered from the project (`dart run varia_cli:varia mcp` at the root of the app), so it uses the version in `pubspec.lock`; the installed command with `--project` stays for global configurations.

## 0.0.4

- Documentation: the guide and references are online at https://varia.arvidev.com (English and Portuguese).

## 0.0.3

- Tested: widget rebuilds do not repeat exposures.

## 0.0.2

- Documentation: the pub.dev page now has the complete Varia guide plus this package's reference.

## 0.0.1

- Initial release.
- VariaScope, context.feature, FeatureBuilder, FlagBuilder, in-app debug panel and ext.varia.* service extensions.
