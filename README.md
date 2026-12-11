# Varia

**Change by addition, not by replacement.**

> 🇧🇷 [Leia em português](README.pt-BR.md)

With Varia, code that already shipped **is never edited**. When something must
change, you add a **new version next to it** (`v1`, `v2`, `v3`…) and choose
which one runs per environment, remote flag, app version or from the in-app
debug panel. If the new version misbehaves, turn its flag off and everyone is
back on the previous one, without a new store release.

<p>
  <img src="docs/images/app-home.png" width="230" alt="App with the panel handle on the right edge">
  <img src="docs/images/debug-panel.png" width="230" alt="Panel listing features and flags">
  <img src="docs/images/debug-panel-override.png" width="230" alt="Checkout overridden to v1; Pix turned off with the reason">
</p>

## Contents

- [The 4 concepts](#the-4-concepts)
- **Step by step**
  1. [Install](#1-install)
  2. [Set up environments](#2-set-up-environments)
  3. [Create your first feature](#3-create-your-first-feature)
  4. [Generate the registry](#4-generate-the-registry)
  5. [Use it in the app](#5-use-it-in-the-app)
  6. [Ship v1](#6-ship-v1)
  7. [Change something: create v2](#7-change-something-create-v2)
  8. [Try v2](#8-try-v2)
  9. [Protect it in CI](#9-protect-it-in-ci)
  10. [Release to production](#10-release-to-production)
  11. [Delete the old version](#11-delete-the-old-version)
- [When the contract changes](#when-the-contract-changes)
- [Next steps](#next-steps)
- [Reference](#reference)

---

## The 4 concepts

| Concept | What it is | In code |
|---|---|---|
| **Feature** | Something you want to switch or turn off: a screen, part of a screen, a controller, a business rule. Defined by a **contract** (an abstract class). | `@Feature('checkout')` |
| **Variant** | A version of the feature (`v1`, `v2`…): a class that extends the contract, in its own folder. | `@Variant('v2')` |
| **Environment** | One YAML file per environment (dev, stg, prd) saying which version of each feature to use. | `varia/environments/prd.yaml` |
| **Flag** | An on/off switch (local or remote, like Firebase or Unleash) that turns a version on. | `flag: 'checkout_v2'` |

The rest of the app only knows the contract. It asks for "the checkout
feature" and Varia hands over the right version.

---

## Step by step

This walkthrough builds a simple feature, the welcome message (`welcome`), and
takes it from v1 to v2 in production. Every step was tested on a new Flutter
app.

### 1. Install

```bash
flutter pub add varia_flutter dev:build_runner dev:varia_generator dev:varia_cli
```

And register the environments folder as an asset in `pubspec.yaml`:

```yaml
flutter:
  assets:
    - varia/environments/
```

- **`varia_flutter`**: what the app uses at runtime.
- **`varia_generator`**: builds the feature registry in step 4.
- **`varia_cli`**: the `varia` command, for your terminal and CI. To call just
  `varia` anywhere: `dart pub global activate varia_cli`.

<details>
<summary>Use straight from GitHub (development version)</summary>

```yaml
dependencies:
  varia_flutter:
    git: {url: https://github.com/arvidev/varia, path: packages/varia_flutter}
dev_dependencies:
  varia_generator:
    git: {url: https://github.com/arvidev/varia, path: packages/varia_generator}
  varia_cli:
    git: {url: https://github.com/arvidev/varia, path: packages/varia_cli}
dependency_overrides:   # the packages reference each other by version
  varia:
    git: {url: https://github.com/arvidev/varia, path: packages/varia}
```

</details>

### 2. Set up environments

```bash
dart run varia_cli:varia init
```

```
varia.yaml                    CLI configuration
varia/environments/dev.yaml   one file per environment
varia/environments/stg.yaml
varia/environments/prd.yaml
```

They start empty. A feature not listed in a file follows its flags (`auto`).

### 3. Create your first feature

A feature has two parts, the **contract** and the **first version**, each in
its own file.

```
lib/features/welcome/
  welcome.dart            ← contract
  v1/welcome_v1.dart      ← version 1
```

`lib/features/welcome/welcome.dart`, the contract (what the feature does):

```dart
import 'package:flutter/widgets.dart';
import 'package:varia_flutter/varia_flutter.dart';

@Feature('welcome', description: 'Home screen message')
abstract class Welcome {
  Widget build(BuildContext context);
}
```

Use `abstract class` (not `interface`): the contract can then gain methods
later without breaking older versions (see
[when the contract changes](#when-the-contract-changes)).

`lib/features/welcome/v1/welcome_v1.dart`, the first version (how it does it):

```dart
import 'package:flutter/widgets.dart';
import 'package:varia_flutter/varia_flutter.dart';

import '../welcome.dart';

@Variant('v1', isDefault: true)
class WelcomeV1 extends Welcome {
  @override
  Widget build(BuildContext context) => const Text('Welcome!');
}
```

`isDefault: true` means "use this one when nothing else picks another".

### 4. Generate the registry

```bash
dart run build_runner build
```

This reads the annotations and writes `lib/varia.g.dart` with every feature
and version, plus `lib/varia.manifest.json` for the CLI and the editor (it
lets ids and flags come from constants). **Run it again whenever you create,
rename or delete a version, and commit both files.**

Check what was found:

```bash
dart run varia_cli:varia status
```

```
welcome  Home screen message
  v1 ★    dev                 lib/features/welcome/v1/welcome_v1.dart
  environments: dev=auto  stg=auto  prd=auto
```

### 5. Use it in the app

`lib/main.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:varia_flutter/varia_flutter.dart';

import 'features/welcome/welcome.dart';
import 'varia.g.dart';

// Which environment to load: flutter run --dart-define=VARIA_ENV=prd
const environment = String.fromEnvironment('VARIA_ENV', defaultValue: 'dev');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final varia = Varia(
    features: variaFeatures, // generated in step 4
    environment: VariaEnvironment.parse(
      await rootBundle.loadString('varia/environments/$environment.yaml'),
    ),
    appVersion: '1.0.0', // in a real app: package_info_plus
  );

  runApp(VariaScope(varia: varia, child: const App()));
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // Handle on the screen edge that opens the debug panel.
      builder: (context, child) => VariaDebugOverlay(child: child!),
      home: Scaffold(
        body: Center(
          // The app asks for "the welcome feature"; Varia picks the version.
          child: context.feature<Welcome>().build(context),
        ),
      ),
    );
  }
}
```

Run the app: "Welcome!" shows up, plus a handle on the right edge that opens
the **debug panel** (screenshots at the top). The panel is hidden in release
builds.

### 6. Ship v1

When v1 goes to the store, mark it as shipped:

```dart
@Variant('v1', isDefault: true, status: VariantStatus.live)
```

From now on v1 is **protected**: users run this code, so it must not be edited
anymore. Step 9 enforces it.

| Status | When |
|---|---|
| `dev` | Being built (default). Edit freely. |
| `rollout` | Released to part of the users. |
| `live` | Released to everyone. |
| `deprecated` | Replaced; will be deleted. |

### 7. Change something: create v2

You need to change the message. **Don't edit v1.** Create v2:

```bash
dart run varia_cli:varia variant welcome
```

```
created lib/features/welcome/v2/welcome_v2.dart

New variant welcome@v2 (copied from v1, status dev, flag "welcome_v2").
```

v1 was copied to a new folder, the class renamed to `WelcomeV2`, marked `dev`,
with a new `welcome_v2` flag. v1 is untouched. Make the change in v2:

```dart
@Variant('v2', flag: 'welcome_v2')
class WelcomeV2 extends Welcome {
  @override
  Widget build(BuildContext context) => const Text('Good to see you again!');
}
```

```bash
dart run build_runner build
```

> **Feature with several files?** `variant` copies only the main file; the
> others keep being imported from v1, which is safe because v1 never changes.
> To change one of them, copy it into v2 first:
> `dart run varia_cli:varia fork lib/features/welcome/v1/widgets/card.dart`.
> To copy the whole folder at once, use `variant --full`.

### 8. Try v2

**From the debug panel** (great for QA): open the panel, tap `welcome`, pick
`v2`. The screen switches right away, on that device only.

**From the environment** (for everyone running dev): turn the flag on in
`varia/environments/dev.yaml`:

```yaml
name: dev
features:
  welcome: auto
flags:
  welcome_v2: true
```

dev now shows v2; stg and prd still show v1.

### 9. Protect it in CI

```bash
dart run varia_cli:varia check
```

```
✓ No shipped variant was edited (1 protected).
```

If someone edits v1, which already shipped, it fails and says what to do:

```
✗ welcome@v1: edited in place (live)
    lib/features/welcome/v1/welcome_v1.dart

Shipped variants are immutable: users are running them.
Move the edit into a new variant automatically:
    varia fix
or create one and make the change there:
    varia variant welcome --from v1
A fix of the shipped code itself (hotfix)? Write
    // varia: hotfix <why>
above each edited member, or re-run with
    --hotfix welcome@v1
```

Run it on every pull request (GitHub Actions):

```yaml
- uses: actions/checkout@v4
  with:
    fetch-depth: 0
- run: dart run varia_cli:varia check --pr
```

`--pr` fetches `base_branch` of `varia.yaml` (`main`) and compares with where
the pull request left it. Urgent bug in shipped code? A `// varia: hotfix
<why>` comment above the edited member makes it a hotfix that `check`
accepts, and shows which versions it reaches. Every case is in the
[edit rules](docs/rules.md).

Shared code the versions depend on (models, API client, design system) can be
protected too, in `varia.yaml`: `protected_paths: [lib/core/**]`. Editing or
deleting files there then fails `check`; adding new ones is fine.

### 10. Release to production

1. **Ship v2 turned off.** It goes into the store build, but `welcome_v2` is
   off in prd. Mark it `status: VariantStatus.rollout`.
2. **Turn it on gradually** with your flag service (Firebase, Unleash or any
   other), for part of the users, without a release (see
   [remote flags](#remote-flags-any-service)). Problem? Turn the flag off and
   everyone is back on v1.
3. **Consolidate.** Once v2 is fine, it becomes the default and prd pins it:

   ```dart
   // v2
   @Variant('v2', flag: 'welcome_v2', isDefault: true, status: VariantStatus.live)
   // v1: drop isDefault (only one default per feature)
   @Variant('v1', status: VariantStatus.live)
   ```

   ```yaml
   # varia/environments/prd.yaml
   name: prd
   features:
     welcome: v2
   ```

### 11. Delete the old version

Ask Varia what can go:

```bash
dart run varia_cli:varia cleanup
```

```
deprecate welcome@v1  prd pins a newer variant; set status: VariantStatus.deprecated
```

Mark v1 `deprecated`. `cleanup` now says:

```
delete    welcome@v1  remove lib/features/welcome/v1
```

Delete `lib/features/welcome/v1` and run `dart run build_runner build`.
`check` accepts the removal because v1 is `deprecated`, no environment pins it
and no file imports it.

Full lifecycle: **`dev → rollout → live → deprecated → deleted`**.

---

## When the contract changes

The contract is what the rest of the app depends on. Picture a payment
controller used by screens v1 to v5:

```dart
@Feature('payment_controller')
abstract class PaymentController {
  Future<void> pay(Order order);
}
```

If the contract **breaks**, screens v1 to v5 stop compiling. So the contract
also changes only by addition. Three cases:

### Case 1: the contract gains something

You need a new method, `applyCoupon`. Add it **with a default body**:

```dart
@Feature('payment_controller')
abstract class PaymentController {
  Future<void> pay(Order order);

  // New. Older versions use this default and stay untouched.
  Future<void> applyCoupon(String coupon) async {}
}
```

```dart
@Variant('v3', flag: 'payment_controller_v3')
class PaymentControllerV3 extends PaymentController {
  @override
  Future<void> pay(Order order) async { ... }

  @override
  Future<void> applyCoupon(String coupon) async { ... }  // only v3 implements it
}
```

v1 and v2 keep compiling without edits and `varia check` stays green. This
works because versions use **`extends`**: with `implements` Dart doesn't
inherit method bodies and you would have to edit every version. That's why
Varia's convention is `abstract class` + `extends`.

### Case 2: the contract changes incompatibly

`pay(Order)` must become `pay(Order, Coupon?)`, or a method must go. That
would break its users, so a **new contract** is born, i.e. a **new feature**,
and the old one stays intact:

```
controllers/payment/              old contract (used by screens v1–v5)
  payment_controller.dart           @Feature('payment_controller')
  v1/  v2/
controllers/payment_2/            new contract
  payment_controller_2.dart         @Feature('payment_controller_2')
  v1/payment_controller_2_v1.dart
```

```dart
@Feature('payment_controller_2')
abstract class PaymentController2 {
  Future<void> pay(Order order, Coupon? coupon);
}
```

The new screen (v6) uses the new contract; older screens keep the old one:

```dart
// inside screen v6
late final controller = context.createFeature<PaymentController2>();
```

When screens v1–v5 are deleted (step 11), the old contract and its versions
go too.

### Case 3: the new piece serves only one version

If the new controller only exists for screen v6, it **doesn't need to be a
feature**. It lives inside v6's folder as a plain class, without a contract or
annotation:

```
screens/payment/v6/
  payment_v6.dart                @Variant('v6')
  payment_controller.dart        plain class, used only by v6
```

Screen and controller changed together, so they form a single version. If the
controller ever needs to vary on its own, then it becomes a feature.

### Summary

| Situation | What to do |
|---|---|
| Add a method or field | Add it to the contract with a default body |
| Change a signature or remove something | New contract (new feature); the old one stays until the versions using it are gone |
| The new piece serves only one version of another feature | Put it inside that version's folder, no contract |

---

## Next steps

### Remote flags (any service)

Connect your flag service with **`FlagAdapter`**. It works with any service;
you only tell it two things:

- **`read`**: how to read a flag. Return `null` when the service has no value,
  so the environment file decides.
- **`changes`** (optional): a stream that fires when values change. If the
  service uses callbacks instead, call `flags.refresh()` from them.

The flag name in the service is the one in code (`welcome_v2`). If it differs,
pass `name: (flag) => 'app_$flag'`.

**Firebase Remote Config:**

```dart
final rc = FirebaseRemoteConfig.instance;
await rc.fetchAndActivate();

final flags = FlagAdapter(
  read: (flag) {
    final value = rc.getValue(flag);
    // valueStatic = not set in the console → the environment file decides
    return value.source == ValueSource.valueStatic ? null : value.asBool();
  },
  changes: rc.onConfigUpdated.asyncMap((_) => rc.activate()),
);
```

**Unleash:**

```dart
final unleash = UnleashClient(url: ..., clientKey: ..., appName: 'my_app');

final flags = FlagAdapter(
  read: (flag) => unleash.clientState == ClientState.initializing
      ? null                      // not loaded yet → environment file
      : unleash.isEnabled(flag),
);
unleash.on('update', (_) => flags.refresh());
await unleash.start();
```

**Your own API:**

```dart
var remote = <String, bool>{};
final flags = FlagAdapter(read: (flag) => remote[flag]);

Future<void> sync() async {
  remote = await myApi.fetchFlags();
  flags.refresh();
}
```

Then `Varia(..., flags: flags)`. Remote values win over the environment file,
and changes reach the app immediately.

### Analytics: which version each user saw

To measure a rollout or run an A/B test you need to know which version each
user actually got. Register an observer:

```dart
Varia(
  ...,
  observers: [
    ExposureCallback((exposure) {
      FirebaseAnalytics.instance.logEvent(
        name: 'variant_exposure',
        parameters: exposure.toMap(),
        // {feature: checkout, variant: v2, reason: flag, flag: checkout_v2,
        //  environment: prd, app_version: 4.2.0}
      );
    }),
  ],
);
```

- An exposure is reported when the app **uses** a feature (`context.feature`,
  `FeatureBuilder`, `get`, `create`), not when the panel or the report only
  look at it.
- **Once per feature and version**: rebuilding a screen doesn't repeat it; a
  flag change, override or new environment that switches the version reports
  again. A feature that is off reports `variant: off`.
- Works with any tool (Amplitude, Mixpanel, PostHog, your API). For several
  destinations, pass several observers, or extend `VariaObserver`.
- An observer that throws never breaks the feature: the error goes to the
  zone's error handler.

### Versions with dependencies (repositories, services, controllers)

Constructor parameters of a version come from your DI container:

```dart
@Variant('v2', flag: 'shipping_v2')
class ShippingV2 extends ShippingRule {
  ShippingV2(this.api);   // api comes from get_it
  final ShippingApi api;
}

Varia(..., locator: GetIt.I.get);   // or Modular.get
```

For controllers, which need a new instance per screen, use
`varia.create<T>()` or `context.createFeature<T>()` in `initState`.

### A version that needs another feature

```dart
@Variant('v1', flag: 'pix', requires: {'checkout': ['v2', 'v3']})
```

Pix only turns on when the active checkout is v2 or v3; otherwise it stays off
and the panel shows why.

### Minimum app version

```dart
@Variant('v3', flag: 'checkout_v3', minAppVersion: '4.3.0')
```

Even with its flag on, v3 doesn't run on app 4.2. Pass `appVersion` when
creating `Varia`.

### Debug panel choices that survive restarts

```dart
final prefs = await SharedPreferences.getInstance();
Varia(
  ...,
  overrides: PersistentOverrideStore(
    json: prefs.getString('varia.overrides'),
    save: (json) => prefs.setString('varia.overrides', json),
  ),
);
```

### VS Code extension: features and the running app

Install **varia** (`arvidev.varia`) from the
[Visual Studio Marketplace](https://marketplace.visualstudio.com/items?itemName=arvidev.varia),
or from the Extensions view of VS Code (search "varia"). A **Varia** panel shows up in the sidebar with two parts:

- **Features**: every feature and version in the code, with status, flag and
  what each environment uses. Right-click a feature or version folder →
  **Varia: New Variant…** does step 7 without a terminal; on a file of an old
  version, **Varia: Fork into Newer Variant** runs `fork`.
- **Running app**: appears when you run the app in debug from VS Code (F5).
  Shows live which version each feature uses and why, and every flag's value.
  **Click a feature or flag to force another version** in the running app,
  without opening the debug panel on the device.

**Running app** needs no setup: `varia_flutter` exposes the app's state to the
editor in debug builds.

### Editor warnings (analyzer plugin)

Add to the app's **root** `analysis_options.yaml`:

```yaml
plugins:
  varia_lints: ^0.0.6
```

Restart the analyzer (VS Code: **Dart: Restart Analysis Server**). Warnings
show up in the editor and in `flutter analyze`:

| Rule | Warns when | Default |
|---|---|---|
| `varia_direct_variant_use` | A version is created directly (`CheckoutV1()`) instead of asking Varia, so flags, environments and the panel can't switch it. | on |
| `varia_variant_import` | A file outside the feature imports a version. The rest of the app should import only the contract. | on |
| `varia_raw_flag_read` | A flag is read straight from an SDK (Firebase, Unleash, Flagsmith, GrowthBook, LaunchDarkly…) outside `FlagAdapter`. | on |
| `varia_prefer_extends` | A version `implements` the contract instead of `extends`. | opt-in |

To turn on the opt-in one:

```yaml
plugins:
  varia_lints:
    version: ^0.0.6
    diagnostics:
      varia_prefer_extends: true
```

**Quick fixes** (light bulb in the editor, `Ctrl+.` / `Cmd+.`):

| Warning | Fix |
|---|---|
| `varia_direct_variant_use` | Replaces `CheckoutV1()` with `context.feature<CheckoutEntry>()` (when a `BuildContext` is at hand, or inside a `State`) or `varia.get<CheckoutEntry>()` (when a `Varia` is in scope), adding the imports. |
| `varia_prefer_extends` | Replaces `implements CheckoutEntry` with `extends CheckoutEntry`. |

Generated code (`*.g.dart`) and tests are not flagged. Editing a shipped
version is still caught by `varia check` (step 9), since it needs git history.

### Report: what runs where

```bash
dart run varia_cli:varia report
```

Writes `varia-report.html` with a table per feature: **environment × app
version**, computed with the same logic the app uses (pins, environment flags,
`minAppVersion`, `requires`). Publish it as a CI artifact or attach it to a
release. Remote flags aren't known offline; the report lists which flags can
change each feature.

### Two branches created the same version

You and someone else both created checkout `v3`. Whoever merges second renames
theirs:

```bash
dart run varia_cli:varia rename checkout v3 v4
dart run build_runner build
```

It renames the folder, files, class (`CheckoutV3` → `CheckoutV4`), annotation
id, flag (`checkout_v3` → `checkout_v4`), imports pointing at it and the
environment files, in one go. The two versions are siblings: v4 is not "on top
of" v3. Only `dev` versions can be renamed, since shipped ones have users
depending on their id and flag. `varia check` notices it (it compares new
versions with `main` as it is now), and `varia fix --pr` does the rename for
you.

### Auto variant: edit, and let Varia make the version

Editing the shipped file is what everyone does first. **Auto variant** turns
that edit into a new version instead of a failure:

```bash
dart run varia_cli:varia fix
```

```
created lib/features/welcome/v2/welcome_v2.dart
welcome@v2 overrides build (from v1) on top of v1
restored lib/features/welcome/v1/welcome_v1.dart
moved the edits of welcome@v1 into welcome@v2 (new)
turned on "welcome_v2" in varia/environments/dev.yaml
```

- **v1 goes back to how it shipped** and the edit lives in v2, behind its flag,
  which is turned on in dev so you see your change right away.
- **When only methods changed**, v2 extends v1 and overrides just those: the new
  version is the change and nothing else. Otherwise (a field, the constructor,
  something private to the file changed) v2 is a copy of v1 with the edit, and
  other edited files of v1 are copied into v2 (as `fork` does).
- **On top of the newest.** Edit any version, even v1: the change goes into a
  new version on top of the newest shipped one, so nothing v2 and v3 changed
  is lost.
- **Hotfix or new version?** Editing an older version that newer ones also
  run (v3 inherits that method from v1) is either a fix for all of them or a
  new version. Only you know, so `varia fix` asks: on the terminal, in a
  quick pick in VS Code, or through a comment you write above the member,
  `// varia: hotfix <why>` or `// varia: new`.
- **One version per pull request.** The comparison starts where the branch left
  `main` (`base_branch` in `varia.yaml`). The first edit makes v2; later edits
  in the same branch go to that same v2, not v3, v4… When v2 already changed
  the same method, it stops and says to edit v2.
- Later, `varia flatten welcome v2` turns a version made of overrides into a
  full copy, so v1 can be deleted. `check` accepts it even when v2 already
  shipped, because the code is the same.

What happens in each case (a method that calls `super`, the contract, two
versions edited in one pull request, a deprecated version…) is in the
[edit rules](docs/rules.md). The VS Code extension has it in the panel (wand
icon), and AI agents get it as `varia_fix` from `varia mcp`.

### Command order while you work

`varia fix` runs at three moments, each a command you can automate:

| When | Command | What it does |
|---|---|---|
| Starting a change | `varia status`, then `varia variant <feature>` | See what is shipped; make the next version by hand, if you prefer. |
| Turning code into Varia | `varia feature <file> <Class>` or `varia adopt …` | A plain class becomes a feature (v1) or a variant. |
| While you work | `varia fix` | Moves edits of shipped code into a new version. Run it any time (or bind it to a task in your editor); `--dry-run` first if you like. |
| On every commit | `varia fix --commit` | The pre-commit hook of `varia init --hooks`: only staged files, stages what it moved and stops the commit so you review it. |
| Before the pull request | `varia fix --pr` | Fetches `main`, renumbers a version another branch took first, moves what is left. |
| In CI | `varia check --pr` | The gate: fails, never writes. |
| After merging | `dart run build_runner build`, `varia status` | The registry and what ships. |
| When a version is done | `varia flatten`, `varia cleanup` | Make it stand alone; find what can be deleted. |

A typical day: `varia init --hooks` once, then edit freely; the hook moves
what needs moving on each commit, `varia fix --pr` runs before opening the
pull request, and CI runs `varia check --pr`.

### Owner, ticket and expiry

Optional, on the feature and on each version:

```dart
@Feature('checkout', owner: 'payments')
abstract class Checkout { ... }

@Variant('v3', flag: 'checkout_v3', ticket: 'PAY-123', created: '2026-12-11')
class CheckoutV3 extends Checkout { ... }
```

```yaml
# varia.yaml
default_lifetime: 90d          # a version should be the default or gone 90 days after created
expired: warn                  # or fail: varia check fails in CI
ticket_url: https://company.atlassian.net/browse/{ticket}
```

- `varia variant` and the auto variant fill `created` in, and take `ticket`
  from the branch name (`feature/PAY-123-new-checkout`).
- Without `created`, the date of the first commit of the file is used.
  `expires: '2027-03-01'` on a version overrides `default_lifetime`.
- `status`, `report`, the VS Code extension, the debug panel and `varia mcp`
  show the owner, the ticket (as a link) and the expiry. `check` warns about
  expired versions (still in dev or rollout, or live but not the default), or
  fails with `expired: fail`.

### What release builds include

Release builds leave out versions still in `dev` and `deprecated` versions that
are not the default: unfinished and retired code is not in the binary, so no
flag can turn it on by mistake. Debug and profile builds keep everything.

- To test a dev version in a release build (TestFlight, an internal track),
  build with `--dart-define=VARIA_INCLUDE_DEV=true`
  (`VARIA_INCLUDE_RETIRED=true` keeps deprecated ones).
- `check` fails when a protected environment pins a version release builds
  leave out, and `status` tells when a feature's default is still dev (it is
  off in release builds until it ships).
- To keep every version: `release_filter: false` in the app's `build.yaml`:

  ```yaml
  targets:
    $default:
      builders:
        varia_generator:registry:
          options:
            release_filter: false
  ```

### Turn an existing class into a feature

Code written before Varia becomes a feature in one step:

```bash
dart run varia_cli:varia feature lib/services/payment_service.dart PaymentService --live
```

- The file keeps the class name as the **contract** (an abstract class with its
  public members), so every type annotation in the app still works.
- The code moves, unchanged, to `payment_service/v1/payment_service_v1.dart` as
  `PaymentServiceV1` (`--live` when it already runs in production). Private
  helpers only it uses go with it; statics stay on the contract.
- Places that built `PaymentService(...)` now build `PaymentServiceV1(...)`, so
  the app does the same thing; `varia_lints` then marks each one, and its quick
  fix asks Varia for the feature.

A class that already implements the contract becomes a version with `varia
adopt lib/fake_payment.dart FakePayment --feature payment_service`. In VS Code:
right-click the class, **Varia: Turn Class into Feature…** or **Turn Class into
Variant…**.

### AI agents (MCP)

`varia mcp` is an MCP server: it gives an AI agent (Claude Code, Cursor,
Copilot, Codex...) the tools of Varia. The agent sees which versions are
shipped, creates the next one instead of editing them (`varia_variant`,
`varia_fork`), runs the same check as CI (`varia_check`), searches this guide,
and switches versions and flags in the running app. Register it in the MCP
configuration at the root of the app (`.mcp.json`, `.cursor/mcp.json`); it
runs the `varia_cli` of the project, installed in step 1:

```json
{"mcpServers": {"varia": {"command": "dart", "args": ["run", "varia_cli:varia", "mcp"]}}}
```

For a global configuration, or an app in a subfolder of the repository, use
the installed command instead (`dart pub global activate varia_cli`):
`{"command": "varia", "args": ["mcp", "--project", "/path/to/app"]}`. The
configuration for each agent (Claude Code, Claude Desktop, VS Code, Cursor,
Gemini CLI, Antigravity, Codex, JetBrains, Zed, Windsurf) is in the
[MCP server reference](docs/mcp.md#register-it).

`varia init --skills` also writes a skill that teaches agents to change code
by addition. Every tool: [MCP server reference](docs/mcp.md).

### Example app

[example](example) has a checkout with v1/v2/v3, a Pix feature that requires
checkout v2+, a banner that turns on and off and a shipping rule with a get_it
dependency. Run `flutter run` inside `example/`.

---

## Reference

- **[CLI commands](docs/cli.md)**: every command, its options
  and the `check` rules.
- **[Edit rules](docs/rules.md)**: what happens to each change of shipped
  code, and what you can choose.
- **[Annotations and API](docs/reference.md)**: every parameter of
  `@Feature`, `@Variant`, `Varia`, the environment file, the widgets and flag
  adapters.
- **[MCP server](docs/mcp.md)**: the tools of `varia mcp` for AI agents.
- Online, with search-friendly pages: **[varia.arvidev.com](https://varia.arvidev.com)**.

### Packages

| Package | |
|---|---|
| `varia` | Pure Dart core: annotations and the decision of which version runs. Included by `varia_flutter`. |
| `varia_flutter` | `VariaScope`, `context.feature<T>()`, `FeatureBuilder`, debug panel. |
| `varia_generator` | Generates `lib/varia.g.dart` from the annotations. |
| `varia_cli` | The `varia` command: `init`, `status`, `variant`, `feature`, `adopt`, `fork`, `flatten`, `rename`, `fix`, `check`, `cleanup`, `report`, `mcp`. |
| `varia_lints` | Analyzer plugin: editor warnings. |
| `vscode/` | VS Code extension (`arvidev.varia`): features, creating versions and the running app. |

### Maintaining this repository

This is a Dart pub workspace: `flutter pub get` at the root resolves every
package. The pub.dev page of each package and the docs `varia mcp` serves are
generated from this README, `docs/` and `skills/` by `dart run
tool/sync_readmes.dart`; the site (`website/`) by `dart run
tool/build_site.dart`. Always edit the source. A new
version ships with `tool/release.sh 0.0.6`, after setting the version in the
packages' `pubspec.yaml` and `CHANGELOG.md`.

### Why this exists

Trunk-based development with feature flags solves most multi-environment pain,
but in practice teams keep **overwriting the old code**, because it's the
easiest thing to do, and then nothing can be turned off. Mobile is worse:
binaries live on phones for months, there is no rollback and store review
takes days. Varia makes the right way the easy way and the wrong way fail in
CI.

## Roadmap

- The VS Code extension on Open VSX (Cursor, Windsurf, VSCodium).

## License

MIT
