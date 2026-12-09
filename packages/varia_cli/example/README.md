# varia_cli example

```bash
dart run varia_cli:varia init                         # varia.yaml + environments
dart run varia_cli:varia status                       # features, variants, environments
dart run varia_cli:varia variant checkout --from v1   # change by addition: creates v2
dart run varia_cli:varia fork lib/features/checkout/v1/widgets/summary.dart
dart run varia_cli:varia check --base origin/main     # CI: shipped variants untouched
dart run varia_cli:varia cleanup                      # what can be deleted
dart run varia_cli:varia report                       # varia-report.html
```

Or install it globally and call `varia` directly:

```bash
dart pub global activate varia_cli
varia status
```
