# Changelog

## [Unreleased]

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
