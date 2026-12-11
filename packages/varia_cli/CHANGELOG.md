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
