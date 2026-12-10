## 0.0.3

- `protected_paths` in `varia.yaml`: `check` treats shared code as shipped; `--allow path:<glob>` for exceptions.
- Reads `lib/varia.manifest.json`, so ids and flags written with constants work in `status`, `check`, `report` and the editor; warns when it is out of date. `check` reads the whole base revision in one git process.
- More scanner tests (comments, strings, prefixed and multi-line annotations).

## 0.0.2

- Documentation: the pub.dev page now has the complete Varia guide plus this package's reference.

## 0.0.1

- Initial release.
- Commands: init, status, variant, fork, rename, check, cleanup, report.
