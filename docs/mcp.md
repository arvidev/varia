# MCP server reference (varia mcp)

> 🇧🇷 [Versão em português](mcp.pt-BR.md)

`varia mcp` is an [MCP](https://modelcontextprotocol.io) server over stdio.
It gives an AI agent (Claude Code, Cursor, Copilot, Codex...) the tools of
Varia: the features of the project, new variants by addition, the auto
variant, the check of CI, the docs, and the running app to switch variants and flags live. It
comes with `varia_cli`; nothing else to install.

```bash
varia mcp [--project <dir>] [--vm-service <uri>]
```

| Option | Meaning |
|---|---|
| `--project` | The project, where `varia.yaml` is. Default: the current folder or the nearest parent with `varia.yaml`, else `$CLAUDE_PROJECT_DIR`. |
| `--vm-service` | The VM service URI of a running app (the one `flutter run` prints), for the tools of the running app. Agents can also pass it to `varia_connect`. |

## Register it

The server must start where the app is (the folder with `pubspec.yaml` and
`varia.yaml`), so `dart run` finds the `varia_cli` of the project, the same
version as its `pubspec.lock`:

```bash
dart run varia_cli:varia mcp
```

When an agent cannot start it in that folder (a global configuration, or the
app in a subfolder of the repository), install the command once and point it
at the app. Activate it again after upgrading `varia_cli` in the app, so both
use the same version:

```bash
dart pub global activate varia_cli
varia mcp --project /path/to/app
```

Without `--project`, `varia mcp` looks for `varia.yaml` in the current folder
and its parents, then in `$CLAUDE_PROJECT_DIR` (set by Claude Code).

The server tells the agent the rules of Varia when it connects (never edit a
shipped variant, ask Varia for the contract, run the check, ask the user
whether an edit is a hotfix or a new version). For agents that read skills,
`varia init --skills` copies the skill `varia` into
`.claude/skills/varia/SKILL.md`.

### Claude Code

At the root of the app (`--scope project` writes `.mcp.json`, shared with the
team; without it, only for you):

```bash
claude mcp add --scope project varia -- dart run varia_cli:varia mcp
```

Or write `.mcp.json` yourself:

```json
{
  "mcpServers": {
    "varia": {"command": "dart", "args": ["run", "varia_cli:varia", "mcp"]}
  }
}
```

### Claude Desktop

Settings > Developer > Edit Config opens `claude_desktop_config.json`
(macOS: `~/Library/Application Support/Claude/`, Windows: `%APPDATA%\Claude\`).
It has no working folder, so use the installed command with absolute paths
(apps opened from the Dock may not see your shell's `PATH`; `which varia`
gives the full path). Restart the app after saving.

```json
{
  "mcpServers": {
    "varia": {"command": "/Users/you/.pub-cache/bin/varia", "args": ["mcp", "--project", "/path/to/app"]}
  }
}
```

### VS Code (GitHub Copilot)

`.vscode/mcp.json` in the workspace. The key is `servers`, and `cwd` points at
the app (here the app is the workspace folder):

```json
{
  "servers": {
    "varia": {
      "type": "stdio",
      "command": "dart",
      "args": ["run", "varia_cli:varia", "mcp"],
      "cwd": "${workspaceFolder}"
    }
  }
}
```

Or for every workspace, from a terminal:

```bash
code --add-mcp '{"name":"varia","type":"stdio","command":"varia","args":["mcp","--project","/path/to/app"]}'
```

### Cursor

`.cursor/mcp.json` in the project (or `~/.cursor/mcp.json` for all). Cursor
fills `${workspaceFolder}` in the arguments, which suits the installed
command:

```json
{
  "mcpServers": {
    "varia": {"command": "varia", "args": ["mcp", "--project", "${workspaceFolder}"]}
  }
}
```

### Gemini CLI

`.gemini/settings.json` in the project (or `~/.gemini/settings.json`), with
`cwd`:

```json
{
  "mcpServers": {
    "varia": {
      "command": "dart",
      "args": ["run", "varia_cli:varia", "mcp"],
      "cwd": "/path/to/app"
    }
  }
}
```

`gemini mcp add varia varia mcp --project /path/to/app` adds the installed
command instead.

### Antigravity

In the agent panel menu: MCP Servers > Manage MCP Servers > View raw config,
which opens `mcp_config.json`. Same format, with an absolute `cwd`:

```json
{
  "mcpServers": {
    "varia": {
      "command": "dart",
      "args": ["run", "varia_cli:varia", "mcp"],
      "cwd": "/path/to/app"
    }
  }
}
```

### Codex CLI

`~/.codex/config.toml` (or `.codex/config.toml` in a trusted project):

```toml
[mcp_servers.varia]
command = "dart"
args = ["run", "varia_cli:varia", "mcp"]
cwd = "/path/to/app"
```

Or `codex mcp add varia -- varia mcp --project /path/to/app`.

### JetBrains (AI Assistant)

Settings > Tools > AI Assistant > Model Context Protocol (MCP) > Add, as
STDIO. Paste the configuration of Claude Code above and set **Working
directory** to the app.

### Zed, Windsurf and others

Any agent that runs stdio MCP servers works. Where the configuration has no
working folder, use the installed command:

```json
{"command": "varia", "args": ["mcp", "--project", "/path/to/app"]}
```

In Zed it goes under `context_servers` in `settings.json`; in Windsurf, under
`mcpServers` of its MCP configuration (Settings > Cascade > MCP).

## The project

| Tool | What it does |
|---|---|
| `varia_status` | Every feature: contract, variants (id, class, file, status, flag, default, app versions), environment pins, the state of `lib/varia.manifest.json` and the issues found. The same as `varia status --json`. |
| `varia_feature` | One feature in detail: each variant with its folder, whether it is shipped and why, flag, versions, `requires` and pins; files outside the feature that import a variant; the id of the next variant. |
| `varia_variant` | Creates the next variant (`varia variant`): `from`, `id`, `flag`, `full`. |
| `varia_fork` | Copies one file of an older variant into a newer one (`varia fork`): `file`, `into`. |
| `varia_rename` | Renames a variant id everywhere (`varia rename`): `feature`, `from`, `to`, `flag`. |
| `varia_check` | What CI checks (`varia check`): `base`, `pr` (fetch first), `hotfix`. Answers `ok` and each violation with its `fix`. |
| `varia_fix` | Auto variant (`varia fix`): moves edits of shipped variants into a variant in dev on top of the newest, one per branch. `moment` (`dev`, `commit`, `pr`), `new`, `hotfix`. Edits only the user can name (a hotfix or a new version) come back in `questions`, with the versions each one reaches: the agent asks the user and calls again. |
| `varia_flatten` | Turns a variant made of overrides into a full copy (`varia flatten`): `feature`, `variant`. |
| `varia_make_feature` | Turns a class into a feature, its code becoming v1 (`varia feature`): `file`, `class`, `id`, `live`. |
| `varia_adopt` | Turns a class into a variant of a feature (`varia adopt`): `file`, `class`, `feature`, `id`, `live`. |
| `varia_cleanup` | Variants to delete, still blocked, or to mark deprecated (`varia cleanup`). |
| `varia_explain` | Explains a lint, a result of the check or a concept (`resolution`, `status`, `environments`, `flags`, `requires`...). |
| `varia_docs` | Searches this documentation and the skill (`query`), or reads a page (`page`). |

`varia_feature` and `varia_status` also give each variant its owner, ticket,
`created`, `expires`, whether it `expired` and whether release builds include
it.

`varia_variant`, `varia_fork`, `varia_rename`, `varia_fix`, `varia_flatten`,
`varia_make_feature` and `varia_adopt` change files, so they are a
**dry run** unless the call has `"apply": true`: the agent sees what would
change first.

## The running app

With the app running in debug or profile (`flutter run`), the tools reach the
`ext.varia.*` extensions that `VariaScope` registers, the same ones the VS
Code extension uses.

| Tool | What it does |
|---|---|
| `varia_connect` | Connects to the app through the VM service URI `flutter run` prints (`http://127.0.0.1:<port>/<code>=/`) and returns its state. |
| `varia_app_state` | Environment, app version, each feature with the active variant, the reason (`override`, `environment`, `flag`, `fallback`) and the trace, each flag with value and source, the overrides. |
| `varia_set_variant` | Overrides the variant of a feature, as the debug panel does: `feature`, `variant` (`off` turns it off; empty clears). |
| `varia_set_flag` | Overrides a flag: `flag`, `value` (`true`, `false`, `null` clears). |
| `varia_clear_overrides` | Clears every override. |

The UI switches at once. Each tool takes `app`, the URI of the app; without
it, the app connected last (or the one of `--vm-service`). Overrides stay on
the device while the app uses a `PersistentOverrideStore`; clear them when
done.

## A session

An agent asked to "make the checkout button green" with the server
registered:

1. `varia_feature` `{"feature": "checkout"}`: v1 is `live` (shipped), v2 is
   `dev` but pinned in `prd`, so also shipped; the next id is `v3`.
2. `varia_variant` `{"feature": "checkout"}`: the dry run says it would create
   `lib/features/checkout/v3/checkout_v3.dart`. Then with `"apply": true`.
3. `varia_fork` `{"file": "lib/features/checkout/v2/widgets/pay_button.dart",
   "apply": true}`: the button now lives in v3 too.
4. It edits the copy, runs `dart run build_runner build`, then
   `varia_check`: `{"ok": true}`.
5. `varia_connect` with the URI of `flutter run`, `varia_set_variant`
   `{"feature": "checkout", "variant": "v3"}` to show the result, and
   `varia_clear_overrides` at the end.

Asked to "fix the total of v1" when v2 inherits that method, `varia_fix`
returns the target `checkout@v1.total` in `questions`, reaching `["v1",
"v2"]`. The agent asks whether it is a fix for both (hotfix) or a new
version, and calls again with `"hotfix": ["checkout@v1.total"]` or
`"new": ["checkout@v1.total"]`.
