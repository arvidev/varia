# VS Code extension (varia)

> 🇧🇷 [Versão em português](vscode.pt-BR.md)

**varia** (`arvidev.varia`) browses and creates the variants of a Dart or
Flutter project that uses Varia, and switches them in the running app. Install
it from the
[Visual Studio Marketplace](https://marketplace.visualstudio.com/items?itemName=arvidev.varia)
or from the Extensions view of VS Code (search "varia"). It turns on in any
workspace with a `varia.yaml`.

## The Varia panel

A **Varia** icon in the activity bar opens two views.

**Features**: every feature, its variants with status, flag, app version range,
the environments that pin it, the owner, the ticket and the expiry. Click a variant to open its file.

**Running app**: shows up when a Dart or Flutter app runs in debug from VS
Code (F5). It lists, live, which variant each feature uses, why, and every
flag with its value. Click a feature or a flag to override it in the running
app; the reset icon clears every override. It uses the `ext.varia.*` service
extensions `varia_flutter` registers in debug builds, so there is nothing to
set up.

## Commands

| Command | Where | What it does |
|---|---|---|
| **Varia: New Variant…** | Right-click a feature folder, a variant folder (`checkout/v1`) or one of their files | `varia variant`: asks for the id and whether to copy only the entry file (recommended) or the whole folder. |
| **Varia: Fork into Newer Variant** | Right-click a file of an older variant | `varia fork`: copies it into the newest variant before you change it. |
| **Check Shipped Variants** | Shield icon of the panel | `varia check` on your uncommitted changes. |
| **Cleanup Report** | Trash icon of the panel | `varia cleanup`: what can be deleted or deprecated. |
| **Varia: Turn Class into Feature…** | Right-click a class in the editor | `varia feature`: the class becomes a feature; asks the id and whether it already runs in production. |
| **Varia: Turn Class into Variant…** | Right-click a class in the editor | `varia adopt`: the class becomes a variant of the feature you pick. |
| **Auto Variant** | Wand icon of the panel, or the button when Check fails | `varia fix`: edits of shipped variants move into a new variant. An edit of an older version that newer ones also run shows a quick pick: hotfix (it stays, for every version listed) or new version. |
| **Varia: Mark Edit of Shipped Code** | Right-click a member in the editor | Writes `// varia: hotfix <why>` or `// varia: new` above it, so `varia fix` and `varia check` know what the edit is ([edit rules](rules.md)). |
| **Init** | Command palette | `varia init`: creates `varia.yaml` and the environments. |
| **Override Variant / Flag in Running App…**, **Reset Overrides** | Running app view | The same as the debug panel, from the editor. |

## Settings

| Setting | Default | Meaning |
|---|---|---|
| `varia.command` | `dart run varia_cli:varia` | How the extension runs the CLI, from the folder that holds `varia.yaml`. Set `varia` when it is activated globally. |
| `varia.runBuildRunner` | `true` | Offer to run `build_runner` after creating a variant. |

## Requirements

A project with `varia.yaml` and `varia_cli` in its `dev_dependencies`; the
running app needs `varia_flutter` with a `VariaScope`.
