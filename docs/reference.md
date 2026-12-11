# Reference: annotations, environments and API

> 🇧🇷 [Versão em português](referencia.pt-BR.md)

Every parameter you can use. For terminal commands see the
[CLI reference](cli.md).

- [`@Feature`](#feature)
- [`@Variant`](#variant)
- [`VariantStatus`](#variantstatus)
- [Environment file](#environment-file)
- [`Varia`](#varia)
- [How a variant is chosen](#how-a-variant-is-chosen)
- [Flutter](#flutter)
- [Remote flags: `FlagAdapter`](#remote-flags-flagadapter)
- [Overrides](#overrides)

---

## `@Feature`

On the abstract class that defines the contract.

```dart
@Feature('checkout', description: 'Checkout flow')
abstract class CheckoutEntry {
  Widget buildScreen(BuildContext context, Cart cart);
}
```

| Parameter | Type | Required | |
|---|---|---|---|
| `id` (1st, positional) | `String` | yes | Stable feature name used by environments (`checkout: v1`), the panel and the CLI. Don't change it once shipped. |
| `description` | `String?` | no | Shown in the debug panel, `varia status` and the VS Code extension. |
| `owner` | `String?` | no | Team or person that owns it, as `'payments'`. Variants without an `owner` belong to it. |

Use **`abstract class`** and make versions **`extend`** it, so the contract can
gain methods with a default body without editing shipped versions.
`implements` / `abstract interface class` also work, but then every new
contract method forces edits to every version. For incompatible changes see
[when the contract changes](../README.md#when-the-contract-changes).

---

## `@Variant`

On every class that extends the contract. Each one is a version of the
feature.

```dart
@Variant(
  'v2',
  flag: 'checkout_v2',
  minAppVersion: '4.2.0',
  status: VariantStatus.rollout,
  requires: {'auth': ['v2', 'v3']},
  description: 'One-page checkout',
)
class CheckoutV2 extends CheckoutEntry { ... }
```

| Parameter | Type | Default | |
|---|---|---|---|
| `id` (1st, positional) | `String` | - | Unique inside the feature: `v1`, `v2`… `auto` and `off` are reserved. Natural order (`v2` < `v10`) decides which is newest. |
| `flag` | `String?` | none | Flag that turns this variant on. When several flags are on, **the newest variant wins**. Without a flag the variant only runs as default, pinned or overridden. |
| `minAppVersion` | `String?` | no limit | Lowest app version (inclusive) allowed to run it, e.g. `'4.2.0'`. |
| `maxAppVersion` | `String?` | no limit | App version (exclusive) from which it no longer runs. |
| `isDefault` | `bool` | `false` | Used when nothing else selects a variant. **At most one per feature.** Without a default the feature is **off** until a flag, pin or override turns it on. |
| `status` | `VariantStatus` | `dev` | Lifecycle stage. Anything but `dev` is **protected** by `varia check`. |
| `requires` | `Map<String, List<String>>` | `{}` | Other features this variant needs: `{'checkout': ['v2', 'v3']}`. `['*']` accepts any enabled variant. If unmet, the variant is skipped. |
| `description` | `String?` | - | Free text. |
| `owner` | `String?` | the feature's | Who owns this version. |
| `ticket` | `String?` | - | The ticket of the change, as `'PAY-123'`; a link with `ticket_url` of `varia.yaml`. `varia variant` takes it from the branch name. |
| `created` | `String?` | first commit of the file | When it was created, `yyyy-mm-dd`. `varia variant` and the auto variant fill it in. |
| `expires` | `String?` | `created` + `default_lifetime` | When it should be the default or gone, `yyyy-mm-dd`. `varia check` warns after it (or fails, with `expired: fail`). |

Dates that are not `yyyy-mm-dd` fail the build.

**Release builds** leave out variants in `dev` and `deprecated` ones that are
not the default (see [what release builds include](../README.md#what-release-builds-include)).

**Constructor:** an unnamed constructor is required. Its required parameters
are filled by the `locator` (get_it, modular…), see [`Varia`](#varia).

---

## `VariantStatus`

| Value | Meaning | Protected by `check` |
|---|---|---|
| `dev` | Being built, not shipped. Edit freely. | no |
| `rollout` | Shipped to part of the users. | yes |
| `live` | Shipped to everyone somewhere. | yes |
| `deprecated` | Replaced; will be deleted. | yes; deletable once unpinned and unimported |

Changing only `status` in the annotation is always allowed:
`dev → rollout → live → deprecated → deleted`.

---

## Environment file

`varia/environments/<name>.yaml`:

```yaml
name: prd
features:
  checkout: v1        # pinned
  pix: auto           # flags decide
  promo_banner: off   # turned off
flags:
  checkout_v2: false  # static value for this environment
```

| Field | |
|---|---|
| `name` | Shown in the panel. Defaults to the file name. |
| `features.<id>: auto` | Flags decide (same as not listing it). |
| `features.<id>: off` | Feature off in this environment. |
| `features.<id>: v2` | Pin. Still subject to app version and `requires`; falls back to the default if it can't run. |
| `flags.<name>` | Static flag value. **Remote providers win**; this applies when they have no value. |

---

## `Varia`

```dart
final varia = Varia(
  features: variaFeatures,                     // generated lib/varia.g.dart
  environment: VariaEnvironment.parse(yaml),
  appVersion: '4.2.0',                         // package_info_plus
  flags: FlagAdapter(read: ...),               // your flag service
  overrides: PersistentOverrideStore(...),
  locator: GetIt.I.get,
);
```

| Parameter | Default | |
|---|---|---|
| `features` | required | Use `variaFeatures` from the generated file. |
| `environment` | empty (`default`) | Can be replaced later: `varia.environment = ...`. |
| `appVersion` | unknown | **If unknown, only variants without app-version limits run.** |
| `flags` | empty `MapFlagProvider` | Remote flag source (usually a `FlagAdapter`). |
| `overrides` | `InMemoryOverrideStore` | Debug panel choices. |
| `observers` | none | Receive exposures (which version each feature used), e.g. for analytics. |
| `locator` | none | Resolves constructor dependencies: `GetIt.I.get`, `Modular.get`. |

| Method | |
|---|---|
| `get<T>()` / `maybeGet<T>()` | Active variant, one shared instance per variant (screens, rules, services). `maybe` returns `null` when off. |
| `create<T>()` / `maybeCreate<T>()` | **New instance** every call (controllers, blocs). |
| `resolutionOf<T>()` / `resolve('id')` | Chosen variant, reason and trace. |
| `isEnabled('flag')` / `flagState('flag')` | Effective flag value (and its source). |
| `validate()` | Configuration problems. |
| `allFlags` | Every declared flag. |

Let your DI container hand out the active variant:

```dart
getIt.registerFactory<PaymentController>(() => varia.create<PaymentController>());
```

---

## Observers (analytics)

| API | |
|---|---|
| `Varia(observers: [...])` | Receive events, e.g. to log exposures to analytics. |
| `ExposureCallback((Exposure e) {...})` | Observer from a function. |
| `VariaObserver` | Base class; override `onExposure`. |
| `Exposure` | `featureId`, `variantId` (null = off), `reason`, `flag`, `environment`, `appVersion`, `isOff`, `toMap()` (flat map for `logEvent`). |

Exposures are reported when a feature is **used** (`get`, `maybeGet`,
`create`, `maybeCreate`, `context.feature`, `FeatureBuilder`), once per
feature and version; a switch to another version reports again. Errors thrown
by an observer go to the zone's error handler and never break the feature.

---

## How a variant is chosen

1. **Override** (debug panel). Ignores app version and `requires`.
2. **Environment pin**: `off`, or a fixed variant if it can run.
3. **Flags**: newest first; flag on, app version allowed, `requires` met.
4. **Default**, if its `requires` are met.
5. Otherwise **off**.

Flag value: **override → remote provider → environment `flags:` → `false`**.

---

## Flutter

| API | |
|---|---|
| `VariaScope(varia:, child:)` | Above `MaterialApp`; rebuilds dependents on changes. |
| `context.feature<T>()` / `maybeFeature<T>()` | Active variant (rebuilds on change). |
| `context.createFeature<T>()` | New instance; call in `initState`. |
| `context.flag('name')` / `context.varia` | Flag value / the `Varia` instance. |
| `FeatureBuilder<T>(builder:, off:)` | Builds with the active variant, or `off` when the feature is off. |
| `FlagBuilder(flag:, builder:)` | Builds from a flag. |
| `VariaDebugOverlay(child:, enabled:)` | Edge handle that opens the panel; `enabled` defaults to non-release builds. Put it in `MaterialApp.builder`. |
| `VariaDebugPanel(onClose:)` | The panel itself, for your own route. |

<p>
  <img src="images/app-home.png" width="260" alt="App with the panel handle on the right edge">
  <img src="images/debug-panel.png" width="260" alt="Panel listing features and flags">
  <img src="images/debug-panel-override.png" width="260" alt="Checkout overridden to v1; Pix turned off with the reason">
</p>

---

## Remote flags: `FlagAdapter`

Varia ships no package per flag service. `FlagAdapter` plugs **any** of them
(Firebase Remote Config, Unleash, Flagsmith, GrowthBook, LaunchDarkly, your own
API). Ready-made recipes in the [README](../README.md#remote-flags-any-service).

```dart
final flags = FlagAdapter(
  read: (flag) => myService.value(flag),   // bool?, null = "unknown"
  changes: myService.onChange,             // optional Stream
  name: (flag) => 'app_$flag',             // optional
);
```

| Parameter | Required | |
|---|---|---|
| `read` | yes | Flag name → `true`, `false` or `null`. **`null`** means no value, so the environment file's `flags:` apply. |
| `changes` | no | Stream that fires when values change; every event re-evaluates all features. |
| `name` | no | Maps the flag name in code to the name in the service. |

| Method | |
|---|---|
| `refresh()` | Tell Varia values changed (for callback-based services). |
| `dispose()` | Stop listening to `changes`. |

Also in the core: `MapFlagProvider` (in memory, `set('flag', true)`),
`CompositeFlagProvider([a, b])` (first with a value wins) and the
`FlagProvider` base class (implement `valueOf`, call `notifyListeners()`).

---

## Editor integration (`ext.varia.*`)

In debug and profile builds `VariaScope` registers Dart VM service extensions,
used by the VS Code extension to show and control the running app. Nothing to
call; they are off in release builds.

| Method | Params | |
|---|---|---|
| `ext.varia.getState` | - | Environment, app version, every feature (active variant, reason, trace, override) and flag (value, source, override). |
| `ext.varia.setVariantOverride` | `feature`, `variant` (`''` clears, `off` turns off) | Force a variant in the running app. |
| `ext.varia.setFlagOverride` | `flag`, `value` (`true`, `false`, `''`) | Force a flag. |
| `ext.varia.clearOverrides` | - | Remove every override. |

---

## Overrides

| Class | |
|---|---|
| `InMemoryOverrideStore` | Default; lost on restart. |
| `PersistentOverrideStore(json:, save:)` | Survives restarts (e.g. shared_preferences). |
