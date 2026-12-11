## 0.0.6

- Released with varia_flutter 0.0.6 (debug panel fix for apps on `package:material_ui`). No changes.

## 0.0.5

- Auto variant: `varia fix` moves edits of shipped variants into a variant in dev on top of the newest shipped one (one per branch). When only methods changed, the new variant overrides them; otherwise it is a copy. Shipped files go back to the base, the flag is turned on in dev, build_runner runs. `--dry-run`, `--json`, `--no-build`.
- Moments: `varia fix` while working, `varia fix --commit` (staged files only; the pre-commit hook of `varia init --hooks`), `varia fix --pr` (against the latest `origin/<base_branch>`, renumbering ids another branch took first). `varia check --pr` fetches first.
- Hotfix or new version: an edit of an older version that newer ones also run (inherited, or through `super`) is asked about: on a terminal, with `--new` / `--hotfix feature@id.member`, or with a `// varia: hotfix <why>` / `// varia: new` comment above the member. `check` accepts marked hotfixes and lists the versions they reach.
- Edit rules (docs/rules.md): formatting and comments are not edits; lifecycle fields may change, id, flag and back to dev may not; moved files are fine; the contract accepts new members with a body and refuses new abstract or changed ones; ids another branch took first fail; deleted ids are never reused; chains of 3+ variants get a flatten note.
- `varia mcp` finds the project in parent folders or `$CLAUDE_PROJECT_DIR` when started elsewhere.
- `varia flatten <feature> <variant>`: a variant made of overrides becomes a full copy; `check` accepts it on shipped variants.
- `varia feature <file> <Class>`: a class becomes a feature in place (the file keeps the contract, the code becomes v1, constructions are pointed at v1). `varia adopt <file> <Class> --feature <id>`: a class becomes a variant.
- `check` compares with where the branch left `base_branch` (default `main`) instead of `HEAD`.
- Owner, ticket, created (from git when missing) and expiry in `status`, `report` and `varia mcp`; `default_lifetime`, `expired: warn|fail`, `ticket_url`, `ticket_pattern` in varia.yaml; `varia variant` fills `created` and the ticket of the branch.
- `check` fails when a protected environment pins a variant release builds leave out.
- MCP: `varia_fix` (`moment`, `new`, `hotfix`; edits only the user can name come back in `questions`), `varia_flatten`, `varia_make_feature`, `varia_adopt`; `varia_check` takes `pr` and `hotfix`.
- `--allow` is now `--hotfix` (`VARIA_HOTFIX`); the old names still work.
- Documentation: `varia mcp` is registered from the project (`dart run varia_cli:varia mcp` at the root of the app), so it uses the version in `pubspec.lock`; the installed command with `--project` stays for global configurations. Setup for Claude Code, Claude Desktop, VS Code, Cursor, Gemini CLI, Antigravity, Codex, JetBrains, Zed and Windsurf.

## 0.0.4

- `varia mcp`: an MCP server for AI agents. Project tools (`varia_status`, `varia_feature`, `varia_variant`, `varia_fork`, `varia_rename`, `varia_check`, `varia_cleanup`, `varia_explain`, `varia_docs`, the changing ones a dry run unless `"apply": true`) and tools of the running app over the VM service (`varia_connect`, `varia_app_state`, `varia_set_variant`, `varia_set_flag`, `varia_clear_overrides`). Serves MCP 2026-07-28 and earlier clients.
- `varia init --skills`: writes the skill for AI agents to `.claude/skills/varia/SKILL.md`.
- `varia fork --dry-run`.
- Documentation: the guide and references are online at https://varia.arvidev.com (English and Portuguese).

## 0.0.3

- `protected_paths` in `varia.yaml`: `check` treats shared code as shipped; `--allow path:<glob>` for exceptions.
- Reads `lib/varia.manifest.json`, so ids and flags written with constants work in `status`, `check`, `report` and the editor; warns when it is out of date. `check` reads the whole base revision in one git process.
- More scanner tests (comments, strings, prefixed and multi-line annotations).

## 0.0.2

- Documentation: the pub.dev page now has the complete Varia guide plus this package's reference.

## 0.0.1

- Initial release.
- Commands: init, status, variant, fork, rename, check, cleanup, report.
