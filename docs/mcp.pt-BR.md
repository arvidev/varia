# Servidor MCP: referência (varia mcp)

> 🇺🇸 [English](mcp.md)

`varia mcp` é um servidor [MCP](https://modelcontextprotocol.io) por stdio.
Ele dá a um agente de IA (Claude Code, Cursor, Copilot, Codex...) as
ferramentas do Varia: as features do projeto, versões novas por adição, o
auto variant, a verificação do CI, a documentação e o app rodando, para trocar versões e flags
ao vivo. Vem com o `varia_cli`; não há mais nada para instalar.

```bash
varia mcp [--project <pasta>] [--vm-service <uri>]
```

| Opção | Significado |
|---|---|
| `--project` | O projeto, onde fica o `varia.yaml`. Padrão: a pasta atual ou a mais próxima acima com `varia.yaml`, senão `$CLAUDE_PROJECT_DIR`. |
| `--vm-service` | A URI do VM service de um app rodando (a que o `flutter run` mostra), para as ferramentas do app rodando. O agente também pode passá-la ao `varia_connect`. |

## Registrar

O servidor precisa iniciar onde o app está (a pasta com `pubspec.yaml` e
`varia.yaml`), para o `dart run` achar o `varia_cli` do projeto, na mesma
versão do `pubspec.lock`:

```bash
dart run varia_cli:varia mcp
```

Quando o agente não consegue iniciar nessa pasta (configuração global, ou o
app numa subpasta do repositório), instale o comando uma vez e aponte para o
app. Ative de novo depois de atualizar o `varia_cli` do app, para os dois
usarem a mesma versão:

```bash
dart pub global activate varia_cli
varia mcp --project /caminho/do/app
```

Sem `--project`, o `varia mcp` procura o `varia.yaml` na pasta atual e nas
pastas acima, depois em `$CLAUDE_PROJECT_DIR` (definida pelo Claude Code).

O servidor passa as regras do Varia ao agente quando ele conecta (nunca editar
versão publicada, pedir o contrato ao Varia, rodar a verificação, perguntar
ao usuário se uma edição é hotfix ou versão nova). Para agentes que leem
skills, `varia init --skills` copia a skill `varia` para
`.claude/skills/varia/SKILL.md`.

### Claude Code

Na raiz do app (`--scope project` grava o `.mcp.json`, compartilhado com o
time; sem ele, vale só para você):

```bash
claude mcp add --scope project varia -- dart run varia_cli:varia mcp
```

Ou escreva o `.mcp.json` você mesmo:

```json
{
  "mcpServers": {
    "varia": {"command": "dart", "args": ["run", "varia_cli:varia", "mcp"]}
  }
}
```

### Claude Desktop

Settings > Developer > Edit Config abre o `claude_desktop_config.json`
(macOS: `~/Library/Application Support/Claude/`, Windows: `%APPDATA%\Claude\`).
Não há pasta de trabalho, então use o comando instalado com caminhos
absolutos (apps abertos pelo Dock podem não ver o `PATH` do seu shell;
`which varia` dá o caminho completo). Reinicie o app depois de salvar.

```json
{
  "mcpServers": {
    "varia": {"command": "/Users/voce/.pub-cache/bin/varia", "args": ["mcp", "--project", "/caminho/do/app"]}
  }
}
```

### VS Code (GitHub Copilot)

`.vscode/mcp.json` no workspace. A chave é `servers`, e o `cwd` aponta para o
app (aqui, o app é a pasta do workspace):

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

Ou para todos os workspaces, num terminal:

```bash
code --add-mcp '{"name":"varia","type":"stdio","command":"varia","args":["mcp","--project","/caminho/do/app"]}'
```

### Cursor

`.cursor/mcp.json` no projeto (ou `~/.cursor/mcp.json` para todos). O Cursor
preenche `${workspaceFolder}` nos argumentos, o que combina com o comando
instalado:

```json
{
  "mcpServers": {
    "varia": {"command": "varia", "args": ["mcp", "--project", "${workspaceFolder}"]}
  }
}
```

### Gemini CLI

`.gemini/settings.json` no projeto (ou `~/.gemini/settings.json`), com `cwd`:

```json
{
  "mcpServers": {
    "varia": {
      "command": "dart",
      "args": ["run", "varia_cli:varia", "mcp"],
      "cwd": "/caminho/do/app"
    }
  }
}
```

`gemini mcp add varia varia mcp --project /caminho/do/app` adiciona o comando
instalado.

### Antigravity

No menu do painel do agente: MCP Servers > Manage MCP Servers > View raw
config, que abre o `mcp_config.json`. Mesmo formato, com `cwd` absoluto:

```json
{
  "mcpServers": {
    "varia": {
      "command": "dart",
      "args": ["run", "varia_cli:varia", "mcp"],
      "cwd": "/caminho/do/app"
    }
  }
}
```

### Codex CLI

`~/.codex/config.toml` (ou `.codex/config.toml` num projeto confiável):

```toml
[mcp_servers.varia]
command = "dart"
args = ["run", "varia_cli:varia", "mcp"]
cwd = "/caminho/do/app"
```

Ou `codex mcp add varia -- varia mcp --project /caminho/do/app`.

### JetBrains (AI Assistant)

Settings > Tools > AI Assistant > Model Context Protocol (MCP) > Add, como
STDIO. Cole a configuração do Claude Code acima e defina o **Working
directory** como o app.

### Zed, Windsurf e outros

Todo agente que roda servidores MCP por stdio funciona. Onde a configuração
não tem pasta de trabalho, use o comando instalado:

```json
{"command": "varia", "args": ["mcp", "--project", "/caminho/do/app"]}
```

No Zed, vai em `context_servers` do `settings.json`; no Windsurf, em
`mcpServers` da configuração MCP (Settings > Cascade > MCP).

## O projeto

| Ferramenta | O que faz |
|---|---|
| `varia_status` | Todas as features: contrato, versões (id, classe, arquivo, status, flag, padrão, versões do app), o que cada ambiente fixa, o estado do `lib/varia.manifest.json` e os problemas encontrados. O mesmo que `varia status --json`. |
| `varia_feature` | Uma feature em detalhe: cada versão com a pasta, se já foi publicada e por quê, flag, versões, `requires` e ambientes que a fixam; arquivos de fora da feature que importam uma versão; o id da próxima versão. |
| `varia_variant` | Cria a próxima versão (`varia variant`): `from`, `id`, `flag`, `full`. |
| `varia_fork` | Copia um arquivo de uma versão antiga para uma mais nova (`varia fork`): `file`, `into`. |
| `varia_rename` | Renomeia o id de uma versão em todo lugar (`varia rename`): `feature`, `from`, `to`, `flag`. |
| `varia_check` | O que o CI verifica (`varia check`): `base`, `pr` (fetch antes), `hotfix`. Responde `ok` e cada violação com a correção (`fix`). |
| `varia_fix` | Auto variant (`varia fix`): move edições de versões publicadas para uma versão em dev em cima da mais nova, uma por branch. `moment` (`dev`, `commit`, `pr`), `new`, `hotfix`. Edições que só o usuário sabe classificar (hotfix ou versão nova) voltam em `questions`, com as versões que cada uma alcança: o agente pergunta ao usuário e chama de novo. |
| `varia_flatten` | Transforma uma versão feita de sobrescritas numa cópia completa (`varia flatten`): `feature`, `variant`. |
| `varia_make_feature` | Transforma uma classe em feature; o código dela vira a v1 (`varia feature`): `file`, `class`, `id`, `live`. |
| `varia_adopt` | Transforma uma classe em versão de uma feature (`varia adopt`): `file`, `class`, `feature`, `id`, `live`. |
| `varia_cleanup` | Versões para apagar, ainda bloqueadas, ou para marcar como deprecated (`varia cleanup`). |
| `varia_explain` | Explica um lint, um resultado da verificação ou um conceito (`resolution`, `status`, `environments`, `flags`, `requires`...). |
| `varia_docs` | Busca nesta documentação e na skill (`query`), ou lê uma página (`page`). |

`varia_feature` e `varia_status` também dão de cada versão o dono, o ticket,
`created`, `expires`, se venceu (`expired`) e se vai no build de release.

`varia_variant`, `varia_fork`, `varia_rename`, `varia_fix`, `varia_flatten`,
`varia_make_feature` e `varia_adopt` mudam arquivos, por isso são
uma **simulação** (dry run) a menos que a chamada tenha `"apply": true`: o
agente vê antes o que mudaria.

## O app rodando

Com o app rodando em debug ou profile (`flutter run`), as ferramentas chegam
às extensões `ext.varia.*` que o `VariaScope` registra, as mesmas que a
extensão do VS Code usa.

| Ferramenta | O que faz |
|---|---|
| `varia_connect` | Conecta no app pela URI do VM service que o `flutter run` mostra (`http://127.0.0.1:<porta>/<código>=/`) e devolve o estado dele. |
| `varia_app_state` | Ambiente, versão do app, cada feature com a versão ativa, o motivo (`override`, `environment`, `flag`, `fallback`) e o rastro, cada flag com valor e origem, os overrides. |
| `varia_set_variant` | Força a versão de uma feature, como o painel de debug: `feature`, `variant` (`off` desliga; vazio limpa). |
| `varia_set_flag` | Força uma flag: `flag`, `value` (`true`, `false`; `null` limpa). |
| `varia_clear_overrides` | Limpa todos os overrides. |

A tela muda na hora. Cada ferramenta aceita `app`, a URI do app; sem ela, vale
o último app conectado (ou o do `--vm-service`). Os overrides ficam no
aparelho enquanto o app usar um `PersistentOverrideStore`; limpe ao terminar.

## Uma sessão

Um agente com o servidor registrado, recebendo o pedido "deixe o botão do
checkout verde":

1. `varia_feature` `{"feature": "checkout"}`: a v1 está `live` (publicada), a
   v2 está `dev` mas fixada em `prd`, então também está publicada; o próximo
   id é `v3`.
2. `varia_variant` `{"feature": "checkout"}`: a simulação diz que criaria
   `lib/features/checkout/v3/checkout_v3.dart`. Depois, com `"apply": true`.
3. `varia_fork` `{"file": "lib/features/checkout/v2/widgets/pay_button.dart",
   "apply": true}`: o botão passa a existir também na v3.
4. Ele edita a cópia, roda `dart run build_runner build` e depois
   `varia_check`: `{"ok": true}`.
5. `varia_connect` com a URI do `flutter run`, `varia_set_variant`
   `{"feature": "checkout", "variant": "v3"}` para mostrar o resultado, e
   `varia_clear_overrides` no fim.

Se o pedido for "corrija o total da v1" e a v2 herda esse método, o
`varia_fix` devolve em `questions` o alvo `checkout@v1.total`, com alcance
`["v1", "v2"]`. O agente pergunta se é uma correção para as duas (hotfix) ou
uma versão nova, e chama de novo com `"hotfix": ["checkout@v1.total"]` ou
`"new": ["checkout@v1.total"]`.
