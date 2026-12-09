# varia_shop

Demo app for Varia. The checkout has three variants:

- **v1** (`live`, default): classic list.
- **v2** (`rollout`, flag `checkout_v2`, app ≥ 4.2.0): one-page checkout with Pix.
- **v3** (`dev`, flag `checkout_v3`, app ≥ 4.3.0): express checkout; on app
  4.2.0 only reachable through a debug override.

Plus `pix` (needs checkout v2/v3) and `promo_banner` (off in stg/prd).

```bash
flutter run                              # dev environment
flutter run --dart-define=VARIA_ENV=prd  # production lockfile
dart run varia_cli:varia status
```

Tap the handle on the right edge of the screen to open the debug panel.
