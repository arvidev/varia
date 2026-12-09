# varia_cli

Command line tool for [Varia](https://github.com/arvidev/varia#readme):
toggleable feature variants for Dart and Flutter.

> 🇧🇷 [Referência em português](https://github.com/arvidev/varia/blob/main/docs/cli.pt-BR.md)

Add it as a dev dependency: `flutter pub add dev:varia_cli` (see
[installation](https://github.com/arvidev/varia#1-install)). To call just
`varia` anywhere: `dart pub global activate varia_cli`.

Run every command **from the folder that contains `varia.yaml`**:

```bash
dart run varia_cli:varia <command> [options]
dart run varia_cli:varia help <command>
```

| Command | Does | Use it |
|---|---|---|
| [`init`](#init) | Creates the configuration | Once, when adopting Varia |
| [`status`](#status) | Lists features, variants and environments | Any time |
| [`variant`](#variant) | Creates a new variant of a feature | Before changing something that shipped |
| [`fork`](#fork) | Copies one file from an old variant into a new one | When the new variant must change a file it still imports from the old one |
| [`rename`](#rename) | Renames a variant still in `dev` | When two branches created the same variant |
| [`check`](#check) | Fails when a shipped variant was edited | In CI on every PR, and locally before committing |
| [`cleanup`](#cleanup) | Shows what can be deleted | Now and then, so variants don't pile up |
| [`report`](#report) | Writes an HTML report of what runs where | In CI or before a release |

Exit codes: `0` ok · `1` problem found (`check`, `status`) · `64` usage error.

**Shipped** = a variant whose `status` is not `dev` (`rollout`, `live`,
`deprecated`), **or** that is pinned in a protected environment
(`protected_environments` in `varia.yaml`, default `prd`). Shipped variants are
never edited; they get a new variant.

## init

Creates `varia.yaml` and `varia/environments/{dev,stg,prd}.yaml`. Existing
files are left alone.

```yaml
# varia.yaml
source_dirs: [lib]                      # where to look for @Feature/@Variant
environments_dir: varia/environments
protected_environments: [prd]           # variants pinned here are protected
```

## status

```bash
dart run varia_cli:varia status          # human readable
dart run varia_cli:varia status --json   # for tools (used by the VS Code extension)
```

```
checkout  Checkout flow
  v1 ★    live                lib/features/checkout/v1/checkout_v1.dart
  v2      rollout             flag checkout_v2, app >=4.2.0
  v3      dev                 flag checkout_v3, app >=4.3.0
  environments: dev=auto  stg=auto  prd=v1
```

`★` = default variant. `auto` = flags decide, `off` = turned off, otherwise
the pinned variant. Warnings (unknown pins, variants implementing no feature)
are listed at the end and make the command exit with `1`.

## variant

Creates a new variant **without touching the old one**.

```bash
dart run varia_cli:varia variant <feature> [options]
```

| Option | Default | |
|---|---|---|
| `--from <id>` | newest variant | Variant to start from |
| `--id <id>` | next number (`v2` → `v3`) | Id of the new variant |
| `--flag <name>` | `<feature>_<id>` | Flag that turns it on |
| `--full` | off | Copy the whole folder instead of only the entry file |
| `--dry-run` | off | Print what would be done |

Given `checkout/v1/checkout_v1.dart` (the annotated class) and
`checkout/v1/widgets/summary.dart`, `variant checkout --from v1`:

1. creates the sibling folder `checkout/v2/` with **only** `checkout_v2.dart`;
2. renames the class (`CheckoutV1` → `CheckoutV2`);
3. rewrites the annotation: id `v2`, flag `checkout_v2`, status `dev`, no
   `isDefault`; keeps `minAppVersion`, `maxAppVersion` and `requires`;
4. fixes imports: `'widgets/summary.dart'` becomes
   `'../v1/widgets/summary.dart'`. Reusing v1 is safe: it never changes.

Then run `dart run build_runner build` and turn v2 on with its flag.

`--full` copies every file of `v1/` instead. A variant that is not in a folder
named after it gets its file copied next to the original.

Unknown feature/variant or an `--id` already in use exit with `64`; an
existing target file exits with `1` and creates nothing.

## fork

Copies **one file** of an old variant into a newer one so you can change it.

```bash
dart run varia_cli:varia fork <file> [--into <id>]   # default: newest variant
```

`fork lib/features/checkout/v1/widgets/summary.dart`:

1. copies it to `checkout/v2/widgets/summary.dart` (same relative path);
2. points v2's imports of `../v1/widgets/summary.dart` at the copy;
3. fixes the copy's own imports so they keep reaching the same files (or the
   copies already in v2);
4. warns about v1 files that v2 still uses and that import the original, with
   the `fork` command to run for each.

The file must be inside a variant folder; the target must still be `dev`; an
existing target file is never overwritten.

## rename

Renames a variant still in `dev`, e.g. when two branches both created `v3`.

```bash
dart run varia_cli:varia rename <feature> <old id> <new id> [--flag <name>] [--dry-run]
```

`rename checkout v3 v4` moves `checkout/v3/` to `checkout/v4/`, renames
`checkout_v3.dart`, the class (`CheckoutV3` → `CheckoutV4`), the annotation id,
the flag (`checkout_v3` → `checkout_v4`, if it had the default name), every
import pointing at the old files, and pins/flags in the environment files.
Then run `build_runner`. Shipped variants and existing ids are refused (`64`).

## check

Fails when a shipped variant was edited instead of getting a new variant.

```bash
dart run varia_cli:varia check                        # against HEAD (includes uncommitted changes)
dart run varia_cli:varia check --base origin/main     # in CI
dart run varia_cli:varia check --allow checkout@v1    # accept a hotfix
```

| Option | Default | |
|---|---|---|
| `--base <ref>` | `HEAD` | Git ref holding the "shipped" state |
| `--allow <feature@id>` | - | Accept edits to that variant; repeatable; also `VARIA_ALLOW=a@v1,b@v2` |

| Change to a shipped variant | Result |
|---|---|
| Edit its class or file | ✗ |
| Edit another file in its folder | ✗ |
| Change only the annotation (e.g. `live` → `deprecated`) | ✓ |
| Add a new file to its folder | ✓ |
| Delete a `live`/`rollout` variant | ✗ deprecate first |
| Delete a `deprecated` variant still pinned somewhere | ✗ |
| Delete a variant another one still imports | ✗ `fork` first |
| Delete a `deprecated`, unpinned, unimported variant | ✓ |
| Anything in `dev` variants or outside variant folders | not checked |

Needs git; in CI fetch the history:

```yaml
- uses: actions/checkout@v4
  with:
    fetch-depth: 0
- run: dart run varia_cli:varia check --base origin/${{ github.base_ref }}
```

## cleanup

Reports, deletes nothing.

```
delete    checkout@v1  remove lib/features/checkout/v1
blocked   pix@v1       still pinned in stg
blocked   banner@v2    imported by lib/features/banner/v3/banner_v3.dart ; absorb with varia fork
deprecate shipping@v1  prd pins a newer variant; set status: VariantStatus.deprecated
```

- `delete`: deprecated, unpinned, not default, not imported.
- `blocked`: deprecated but still pinned, default or imported (reason shown).
- `deprecate`: shipped, but every protected environment pins a newer variant.

## report

```bash
dart run varia_cli:varia report [--out varia-report.html] [--versions 4.1.0,4.2.0]
```

HTML page with, per feature, an **environment × app version** table computed
with the app's own resolver (pins, environment flags, app-version ranges,
`requires`). Each cell shows the chosen variant and why; hover for the trace.
Default versions: every `minAppVersion`/`maxAppVersion` in the code plus one
below the lowest. Remote flags are unknown offline; the flags that can change
each feature are listed under its table.

## A change, end to end

```bash
dart run varia_cli:varia variant checkout --from v1
dart run varia_cli:varia fork lib/features/checkout/v1/widgets/summary.dart
# edit v2
dart run build_runner build
dart run varia_cli:varia check
# PR → CI runs check --base origin/main
# roll out with the checkout_v2 flag; v2 → rollout → live; prd pins v2; v1 → deprecated
dart run varia_cli:varia cleanup
```
