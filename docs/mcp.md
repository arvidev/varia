# MCP server reference (varia mcp)

> 🇧🇷 [Versão em português](mcp.pt-BR.md)

`varia mcp` is an [MCP](https://modelcontextprotocol.io) server over stdio.
It gives an AI agent (Claude Code, Cursor, Copilot, Codex...) the tools of
Varia: the features of the project, new variants by addition, the check of
CI, the docs, and the running app to switch variants and flags live. It
comes with `varia_cli`; nothing else to install.

```bash
varia mcp [--project <dir>] [--vm-service <uri>]
```

| Option | Meaning |
|---|---|
| `--project` | The project, where `varia.yaml` is. Default: the current folder. |
| `--vm-service` | The VM service URI of a running app (the one `flutter run` prints), for the tools of the running app. Agents can also pass it to `varia_connect`. |

## Register it

`varia` on the PATH comes from `dart pub global activate varia_cli`. In the
MCP configuration of the agent (`.mcp.json` for Claude Code, `.cursor/mcp.json`
for Cursor; in `.vscode/mcp.json` the key is `servers` instead of
`mcpServers`):

```json
{
  "mcpServers": {
    "varia": {
      "command": "varia",
      "args": ["mcp", "--project", "/path/to/app"]
    }
  }
}
```

Use the global activation rather than `dart run varia_cli:varia mcp`: `dart
run` may print build messages to stdout, which the MCP client reads as
protocol. Activate again after upgrading `varia_cli` in the app, so both use
the same version.

The server tells the agent the rules of Varia when it connects (never edit a
shipped variant, ask Varia for the contract, run the check). For agents that
read skills, `varia init --skills` copies the skill `varia` into
`.claude/skills/varia/SKILL.md`.

## The project

| Tool | What it does |
|---|---|
| `varia_status` | Every feature: contract, variants (id, class, file, status, flag, default, app versions), environment pins, the state of `lib/varia.manifest.json` and the issues found. The same as `varia status --json`. |
| `varia_feature` | One feature in detail: each variant with its folder, whether it is shipped and why, flag, versions, `requires` and pins; files outside the feature that import a variant; the id of the next variant. |
| `varia_variant` | Creates the next variant (`varia variant`): `from`, `id`, `flag`, `full`. |
| `varia_fork` | Copies one file of an older variant into a newer one (`varia fork`): `file`, `into`. |
| `varia_rename` | Renames a variant id everywhere (`varia rename`): `feature`, `from`, `to`, `flag`. |
| `varia_check` | What CI checks (`varia check`): `base`, `allow`. Answers `ok` and each violation with its `fix`. |
| `varia_cleanup` | Variants to delete, still blocked, or to mark deprecated (`varia cleanup`). |
| `varia_explain` | Explains a lint, a result of the check or a concept (`resolution`, `status`, `environments`, `flags`, `requires`...). |
| `varia_docs` | Searches this documentation and the skill (`query`), or reads a page (`page`). |

`varia_variant`, `varia_fork` and `varia_rename` change files, so they are a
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
