# Changelog

## [Unreleased]

## 0.0.3 (2026-12-10)

### Added
- `varia`: observers de exposição (`observers`, `VariaObserver`, `ExposureCallback`, `Exposure`) para analytics e testes A/B, uma vez por feature e versão.
- `varia_lints`: correções rápidas (`context.feature<T>()` / `varia.get<T>()` e `extends`), testadas de ponta a ponta pelo servidor de linguagem do Dart.
- Testes do gerador, mais testes do scanner do CLI e da extensão do VS Code.
- Extensão do VS Code pronta para o Marketplace (ícone, banner, links) e `tool/publish_vscode.sh` (Marketplace e Open VSX). Publicada como `arvidev.varia`.
- `protected_paths` no `varia.yaml`: o `check` trata código compartilhado como publicado (`--allow path:<padrão>` para exceções).
- `lib/varia.manifest.json` gerado pelo `varia_generator`: o CLI e a extensão entendem ids e flags escritos com constantes e avisam quando o manifesto está desatualizado.

## 0.0.2 (2026-12-09)

### Changed
- Página de cada pacote no pub.dev com o guia completo do repositório mais a referência do pacote, gerada por `tool/sync_readmes.dart` a partir de `README.md` e `docs/`.
- Referências do CLI, do gerador e do plugin do analyzer em `docs/cli.md`, `docs/generator.md` e `docs/lints.md`.

### Added
- `tool/release.sh`: release de uma versão (checagens, commit `vX.Y.Z`, tag, push e publicação dos pacotes na ordem certa).

## 0.0.1 (2026-12-09)

Primeira versão.

### Added
- `varia`: anotações `@Feature`/`@Variant`, resolvedor (override, pin do ambiente, flags, padrão), regras por versão do app, `requires` entre features, trace de cada decisão, `FlagAdapter` para qualquer serviço de flags, overrides (em memória e persistentes) e dependências do construtor via locator (get_it, modular).
- `varia_flutter`: `VariaScope`, `context.feature<T>()`, `FeatureBuilder`, `FlagBuilder`, painel de debug no app e extensões de serviço `ext.varia.*` para editores.
- `varia_generator`: registro `lib/varia.g.dart` gerado a partir das anotações.
- `varia_cli`: `init`, `status`, `variant`, `fork`, `rename`, `check`, `cleanup` e `report`.
- `varia_lints`: plugin do analyzer com avisos no editor.
- Extensão do VS Code: painel de features, criação de versões e fork pelo botão direito, visão ao vivo e overrides do app rodando.
- App de exemplo, guia passo a passo e referências em português e inglês.
