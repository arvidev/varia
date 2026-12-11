# Varia for VS Code

Browse and create toggleable feature variants of a Dart/Flutter project that
uses [Varia](https://github.com/arvidev/varia#readme).

## Features

- **Varia panel** (activity bar): every feature, its variants with status,
  flag, app-version range and which environment pins it. Click a variant to
  open it.
- **Right-click → Varia: New Variant…** on a feature folder, a variant folder
  (`checkout/v1`) or any of their files. Choose the id and whether to copy only
  the entry file (recommended) or the whole folder.
- **Right-click → Varia: Fork into Newer Variant** on a file of an old variant
  to copy it into the newest one before changing it.
- **Running app**: when a Dart/Flutter app runs in debug from VS Code, the
  panel shows which version each feature uses right now, why, and every flag.
  Click a feature or flag to override it in the running app; the reset icon
  clears every override. Uses the `ext.varia.*` service extensions registered
  by `varia_flutter` in debug builds.
- **Right-click a class → Varia: Turn Class into Feature…**: the class
  becomes a feature (the file keeps it as the contract, its code becomes v1).
  **Turn Class into Variant…** makes it a variant of a feature you pick.
- **Check** (shield icon): runs `varia check` on your changes; when a shipped
  variant was edited, one click moves the edit into a new variant.
- **Auto Variant** (wand icon): `varia fix`, edits of shipped variants move
  into a new variant on top of the newest (one per branch). When an edit of an
  older version also reaches newer ones, a quick pick asks: hotfix or new
  version.
- **Mark Edit of Shipped Code** (right-click a member): writes
  `// varia: hotfix <why>` or `// varia: new` above it.
- Owner, ticket and expiry of every variant, and which variants release builds
  leave out.
- **Cleanup** (trash icon): what can be deleted or deprecated.

## Requirements

A project with `varia.yaml` and `varia_cli` in `dev_dependencies`. The
extension runs `dart run varia_cli:varia` from the folder that holds
`varia.yaml` (change it with the `varia.command` setting).

## Development

```bash
npm install
npm test           # unit tests
npm run package    # builds varia-<version>.vsix
code --install-extension varia-0.0.5.vsix
```

Press F5 with this folder open to launch an Extension Development Host.
