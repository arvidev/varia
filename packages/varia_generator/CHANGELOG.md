## 0.0.6

- Released with varia_flutter 0.0.6 (debug panel fix for apps on `package:material_ui`). No changes.

## 0.0.5

- Release builds leave out variants still in `dev` and `deprecated` variants that are not the default (a constant `if` the compiler removes). `--dart-define=VARIA_INCLUDE_DEV=true` / `VARIA_INCLUDE_RETIRED=true` keep them; `release_filter: false` in build.yaml turns it off.
- `owner`, `ticket`, `created` and `expires` in the registry and the manifest; dates must be `yyyy-mm-dd`.
- Documentation: `varia mcp` is registered from the project (`dart run varia_cli:varia mcp` at the root of the app), so it uses the version in `pubspec.lock`; the installed command with `--project` stays for global configurations.

## 0.0.4

- Documentation: the guide and references are online at https://varia.arvidev.com (English and Portuguese).

## 0.0.3

- Writes `lib/varia.manifest.json` with resolved annotation values (constants included) and a digest of the sources.
- Test suite for the generator (annotation values, constructor dependencies, ordering, escaping, build errors).

## 0.0.2

- Documentation: the pub.dev page now has the complete Varia guide plus this package's reference.

## 0.0.1

- Initial release.
- Generates lib/varia.g.dart from @Feature/@Variant, filling constructor dependencies from the locator.
