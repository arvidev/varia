---
name: varia
description: Change Flutter or Dart code that uses Varia (feature variants, @Feature and @Variant, varia.yaml) by addition instead of replacement - create the next variant (or let the auto variant move an edit), fork files into it, turn classes into features, keep shipped variants untouched, pass varia check, roll out with flags and clean up. Use when the project has varia.yaml or the varia_* MCP tools are available.
---

# Working with Varia

Varia keeps shipped code untouched: every change to a feature is a **new
variant** next to the old one (`v1/`, `v2/`, `v3/`...), and Varia picks which
one runs by debug override, environment pin, flag, app version and default.

- A **feature** is a contract: an `abstract class` with `@Feature('id')`.
- A **variant** is a class that `extends` the contract, with
  `@Variant('v2', flag: 'checkout_v2')`, in its own folder.
- The app asks for the contract: `context.feature<Checkout>()` in a widget,
  `varia.get<Checkout>()` elsewhere. Never `CheckoutV2()` and never an import
  of a variant file outside its feature.
- A variant is **shipped** when its status is `rollout`, `live` or
  `deprecated`, or a protected environment (`prd`) pins it. Shipped code is
  never edited.

With `varia mcp` registered, use the `varia_*` tools; without it, the same
commands run as `dart run varia_cli:varia <command>`.

## Changing a feature

1. **Look first.** `varia_feature` (or `varia status`) for the feature: which
   variants exist, which are shipped (`"shipped": true`), their folders and
   flags, and the id of the next variant.
2. **If the newest variant is still `dev`** and nothing pins it in a protected
   environment, edit it in place.
3. **Otherwise create the next one:** `varia_variant` with the feature (dry run
   first, then `"apply": true`; `varia variant <feature>`). It copies the entry
   file of the newest variant into `vN/`, renames the class, sets `status:
   dev` and `flag: '<feature>_vN'`. The other files are still imported from the
   older variant, which is safe because it never changes.
4. **To change one of those files**, fork it into the new variant first:
   `varia_fork` with the file (`varia fork lib/.../v2/widgets/card.dart`). Use
   `"full": true` on `varia_variant` to copy the whole folder at once.
5. Make the change in the new variant only.
6. Run `dart run build_runner build`: it writes `lib/varia.g.dart` and
   `lib/varia.manifest.json`. Commit both.
7. Run `varia_check` (`varia check`). Every violation has a `fix`: undo the
   edit to the shipped variant and move it to the new one. `"hotfix"` (or a
   `// varia: hotfix <why>` comment above the member) is only for a fix the
   user explicitly asked for.

**Auto variant.** If you (or the user) edited a shipped variant in place,
`varia_fix` (`varia fix`) moves the edit into a variant in dev on top of the
newest shipped one: a new one the first time in the branch, the same one
afterwards. When only methods changed, the new variant overrides them.
Prefer it to undoing the edit by hand; then run `dart run build_runner build`
and `varia_check`. Before a pull request, call it with `"moment": "pr"`.

**Hotfix or new version: ask, never guess.** An edit of an older version that
newer ones also run (they inherit the member, or call `super`) is either a
fix for all of them or a new version. When `varia_fix` returns `questions`,
show the user each `why` and `reach`, then call again with `"new"` or
`"hotfix"`. Every case: https://varia.arvidev.com/docs/rules/ A variant made of overrides is turned into a full copy with
`varia_flatten` before the variant it extends can be deleted.

## When the contract changes

| Situation | Do |
|---|---|
| A new method or field | Add it to the contract **with a default body**; only the new variant overrides it. Older variants extend the contract, so they keep compiling untouched. |
| A signature changes or something is removed | A **new feature** (`payment_2`) with the new contract; the old feature stays until the variants that use it are deleted. |
| A helper only one variant uses | A plain class inside that variant's folder, no annotation. |

Variants that `implements` the contract break when it gains a method: switch
them to `extends` only if they are still `dev` (the `varia_prefer_extends`
quick fix does it).

## Code that is not a feature yet

- `varia_make_feature` (`varia feature <file> <Class>`) turns a class into a
  feature: the file keeps the class as the contract, the code becomes `v1`
  (`"live": true` when it already runs in production). Then replace the places
  it lists that build `<Class>V1` with `context.feature<Class>()` or
  `varia.get<Class>()`.
- `varia_adopt` (`varia adopt <file> <Class> --feature <id>`) turns an existing
  implementation into the next variant of a feature.

## Owner, ticket and expiry

`@Feature(owner:)`, `@Variant(owner:, ticket:, created:, expires:)` are
optional. `varia variant` and the auto variant fill `created` and the ticket of
the branch; keep them. An expired variant (past `expires`, or `created` plus
`default_lifetime` of `varia.yaml`) should become the default or be
deprecated; `varia_status` and `varia_feature` show it.

## Release builds

Variants in `dev` and `deprecated` variants that are not the default are not in
release builds. A variant that must ship is `rollout` or `live`; never pin a
dev variant in a protected environment (`varia check` fails).

## Shared code

Files under `protected_paths` of `varia.yaml` (such as `lib/core/**`) are
used by shipped variants: do not edit or delete them. Add new code in new
files, or copy a file into the new variant and change the copy.

## Trying and releasing a variant

- **On a device:** the debug panel of the app, or, with the app running under
  `flutter run`, `varia_connect` with the VM service URI it prints, then
  `varia_set_variant` / `varia_set_flag` (empty or `null` clears) and
  `varia_app_state` to see the active variant and why. `varia_clear_overrides`
  when done.
- **For a whole environment:** `varia/environments/<env>.yaml`, `features:`
  pins (`checkout: v2`, `auto`, `off`) and `flags:` static values.
- **Release:** ship it with `status: VariantStatus.rollout` and its flag off in
  `prd`, turn the flag on remotely, then make it `isDefault: true` with `status:
  live` (drop `isDefault` from the old one) and pin it in `prd`.
- **Clean up:** `varia_cleanup` says which variants to mark `deprecated` and
  which folders can be deleted; delete, rebuild, check.

## Flags

Never read a flag in code (`remoteConfig.getBool(...)`, `if (flag)`): that
replaces code instead of adding a variant, and `varia_raw_flag_read` warns.
The variant is the code behind the flag; the flag service is connected once
with `FlagAdapter`.

## Looking things up

`varia_explain` explains a lint (`varia_direct_variant_use`,
`varia_variant_import`, `varia_raw_flag_read`, `varia_prefer_extends`), a
check result or a concept (`resolution`, `status`, `requires`...).
`varia_docs` searches the whole guide and reference; read it instead of
guessing an API.
