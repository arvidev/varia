# Changelog

## [Unreleased]

## 0.0.6 (2026-12-11)

### Fixed
- `varia_flutter`: o painel de debug (`VariaDebugOverlay`, `VariaDebugPanel`) quebrava com "No MaterialLocalizations found" em apps que usam `package:material_ui` (Flutter 3.47+). O pacote usa `package:flutter/material.dart`, outra biblioteca com outros tipos; agora o painel traz as próprias localizações e tema quando os do app não servem. Apps com `package:flutter/material.dart` não mudam.

## 0.0.5 (2026-12-11)

### Added
- **Auto variant** (`varia fix`): edições em versões publicadas viram uma versão nova em dev, em cima da mais nova publicada, uma por branch. Quando só métodos mudam, a versão nova sobrescreve só eles; senão é uma cópia. Os arquivos publicados voltam ao estado da base e a flag é ligada em dev. `varia flatten` transforma uma versão feita de sobrescritas numa cópia (o `check` aceita).
- Três momentos do `varia fix`: enquanto trabalha (`varia fix`), no commit (`--commit`, o hook do `varia init --hooks`, só arquivos em stage) e antes do PR (`--pr`, compara com o `origin/main` atualizado e renumera ids que outro branch levou antes). `varia check --pr` no CI.
- Hotfix ou versão nova: editar uma versão antiga que as mais novas também rodam (herança ou `super`) faz o `varia fix` perguntar. Resposta no terminal, por `--new`/`--hotfix feature@id.membro`, por comentário `// varia: hotfix <motivo>` ou `// varia: new` acima do membro, num quick pick do VS Code (e o comando Mark Edit of Shipped Code) ou pelo agente via MCP (`questions`). O `check` aceita hotfix marcado e mostra quais versões ele alcança.
- Regras de edição (`docs/rules.md`, 38 casos numerados): formatação e comentários não contam; metadados e status para frente são livres; id, flag e volta para dev falham; mover arquivo é permitido; contrato aceita membro novo com corpo e barra membro abstrato novo ou alterado; id que outro branch levou falha; ids apagados nunca são reutilizados; cadeia de 3 ou mais versões sugere `flatten`.
- Ordem dos comandos enquanto trabalha (README) e instalação do servidor MCP no Claude Code, Claude Desktop, VS Code, Cursor, Gemini CLI, Antigravity, Codex, JetBrains, Zed e Windsurf (`docs/mcp.md`). `varia mcp` sem `--project` procura o `varia.yaml` nas pastas acima e em `$CLAUDE_PROJECT_DIR`.
- `varia feature` (classe vira feature, o código vira a v1) e `varia adopt` (classe vira versão de uma feature). No VS Code: botão direito na classe, Turn Class into Feature… / Turn Class into Variant…
- Dono, ticket e datas: `@Feature(owner:)`, `@Variant(owner:, ticket:, created:, expires:)`; `default_lifetime`, `expired: warn|fail`, `ticket_url` no `varia.yaml`. `created` vem do git quando falta; o ticket vem do nome do branch. Aparecem no `status`, no `report`, no VS Code, no painel de debug e no MCP.
- Builds de release deixam de fora versões em dev e versões deprecated que não são a padrão (`VARIA_INCLUDE_DEV` / `VARIA_INCLUDE_RETIRED` para QA, `release_filter: false` para desligar). O `check` falha se um ambiente protegido fixar uma versão que o release deixa de fora.
- MCP: `varia_fix` (momento, `new`, `hotfix`, `questions`), `varia_flatten`, `varia_make_feature`, `varia_adopt`; `varia_check` com `pr` e `hotfix`; tópicos novos no `varia_explain`.

### Changed
- O `check` compara com o ponto onde o branch saiu de `base_branch` (padrão `main`), não mais com o `HEAD`.
- `--allow` virou `--hotfix` (e `VARIA_ALLOW` virou `VARIA_HOTFIX`); os nomes antigos continuam funcionando.

### Fixed
- Documentação do `varia mcp`: o registro recomendado passa a ser pelo projeto (`dart run varia_cli:varia mcp` na raiz do app, com a versão do `pubspec.lock`). A instalação global com `--project` fica para configurações globais ou apps em subpastas. A afirmação de que o `dart run` sujava o stdout do protocolo estava errada e saiu.

## 0.0.4 (2026-12-10)

### Added
- `varia mcp` (no `varia_cli`): servidor MCP para agentes de IA. Ferramentas do projeto (`varia_status`, `varia_feature`, `varia_variant`, `varia_fork`, `varia_rename`, `varia_check`, `varia_cleanup`, `varia_explain`, `varia_docs`; as que mudam arquivos simulam até `"apply": true`) e do app rodando pelo VM service (`varia_connect`, `varia_app_state`, `varia_set_variant`, `varia_set_flag`, `varia_clear_overrides`).
- Skill `varia` para agentes (`skills/varia/SKILL.md`), copiada para o projeto por `varia init --skills` e embutida no `varia_cli` junto com a documentação que o `varia_docs` busca.
- `varia fork --dry-run`.
- Site https://varia.arvidev.com (inglês e português), gerado de `README.md` e `docs/` por `tool/build_site.dart`; o CI confere que está em dia e que os links funcionam.
- Referências em português do gerador, dos lints e do MCP; página da extensão do VS Code (`docs/vscode.md`).

### Changed
- README: seção de agentes de IA (MCP), extensão do VS Code instalada pelo Marketplace, roadmap atualizado.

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
