# varia_flutter

Flutter bindings for [Varia](https://github.com/arvidev/varia#readme):
toggleable feature variants where every change to shipped code becomes a new
variant, switched by environment, remote flag, app version or override.

<p>
  <img src="https://raw.githubusercontent.com/arvidev/varia/main/docs/images/debug-panel.png" width="260" alt="Debug panel listing features and flags">
  <img src="https://raw.githubusercontent.com/arvidev/varia/main/docs/images/debug-panel-override.png" width="260" alt="Checkout overridden to v1; Pix turned off with the reason">
</p>

```dart
runApp(VariaScope(
  varia: varia,
  child: MaterialApp(
    // Handle on the screen edge that opens the debug panel (non-release builds).
    builder: (context, child) => VariaDebugOverlay(child: child!),
    home: const HomePage(),
  ),
));

// Anywhere below:
context.feature<CheckoutEntry>().buildScreen(context, cart);

FeatureBuilder<PromoBanner>(
  builder: (context, banner) => banner.build(context),
  off: (_) => const SizedBox.shrink(), // when the feature is off
);
```

| API | |
|---|---|
| `VariaScope` | Provides `Varia` and rebuilds dependents when flags, overrides or the environment change. |
| `context.feature<T>()` / `maybeFeature<T>()` | Active variant of a feature. |
| `context.createFeature<T>()` | New instance (controllers); call in `initState`. |
| `FeatureBuilder<T>`, `FlagBuilder` | Build from a feature (with an `off` fallback) or a flag. |
| `VariaDebugOverlay`, `VariaDebugPanel` | In-app panel to see why each variant runs and override variants and flags. |
| `ext.varia.*` | Service extensions (debug builds) used by the Varia VS Code extension to show and control the running app. |

Getting started, the full workflow and every parameter:
**[github.com/arvidev/varia](https://github.com/arvidev/varia#readme)**.
