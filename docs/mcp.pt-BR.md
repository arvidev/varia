# Servidor MCP: referência (varia mcp)

> 🇺🇸 [English](mcp.md)

`varia mcp` é um servidor [MCP](https://modelcontextprotocol.io) por stdio.
Ele dá a um agente de IA (Claude Code, Cursor, Copilot, Codex...) as
ferramentas do Varia: as features do projeto, versões novas por adição, a
verificação do CI, a documentação e o app rodando, para trocar versões e flags
ao vivo. Vem com o `varia_cli`; não há mais nada para instalar.

```bash
varia mcp [--project <pasta>] [--vm-service <uri>]
```

| Opção | Significado |
|---|---|
| `--project` | O projeto, onde fica o `varia.yaml`. Padrão: a pasta atual. |
| `--vm-service` | A URI do VM service de um app rodando (a que o `flutter run` mostra), para as ferramentas do app rodando. O agente também pode passá-la ao `varia_connect`. |

## Registrar

O comando `varia` no PATH vem de `dart pub global activate varia_cli`. Na
configuração MCP do agente (`.mcp.json` no Claude Code, `.cursor/mcp.json` no
Cursor; no `.vscode/mcp.json` a chave é `servers` em vez de `mcpServers`):

```json
{
  "mcpServers": {
    "varia": {
      "command": "varia",
      "args": ["mcp", "--project", "/caminho/do/app"]
    }
  }
}
```

Prefira a ativação global a `dart run varia_cli:varia mcp`: o `dart run` pode
escrever mensagens de build no stdout, que o cliente MCP lê como protocolo.
Ative de novo depois de atualizar o `varia_cli` no app, para os dois usarem a
mesma versão.

Ao conectar, o servidor passa ao agente as regras do Varia (nunca editar uma
versão publicada, pedir o contrato ao Varia, rodar a verificação). Para
agentes que leem skills, `varia init --skills` copia a skill `varia` para
`.claude/skills/varia/SKILL.md`.

## O projeto

| Ferramenta | O que faz |
|---|---|
| `varia_status` | Todas as features: contrato, versões (id, classe, arquivo, status, flag, padrão, versões do app), o que cada ambiente fixa, o estado do `lib/varia.manifest.json` e os problemas encontrados. O mesmo que `varia status --json`. |
| `varia_feature` | Uma feature em detalhe: cada versão com a pasta, se já foi publicada e por quê, flag, versões, `requires` e ambientes que a fixam; arquivos de fora da feature que importam uma versão; o id da próxima versão. |
| `varia_variant` | Cria a próxima versão (`varia variant`): `from`, `id`, `flag`, `full`. |
| `varia_fork` | Copia um arquivo de uma versão antiga para uma mais nova (`varia fork`): `file`, `into`. |
| `varia_rename` | Renomeia o id de uma versão em todo lugar (`varia rename`): `feature`, `from`, `to`, `flag`. |
| `varia_check` | O que o CI verifica (`varia check`): `base`, `allow`. Responde `ok` e cada violação com a correção (`fix`). |
| `varia_cleanup` | Versões para apagar, ainda bloqueadas, ou para marcar como deprecated (`varia cleanup`). |
| `varia_explain` | Explica um lint, um resultado da verificação ou um conceito (`resolution`, `status`, `environments`, `flags`, `requires`...). |
| `varia_docs` | Busca nesta documentação e na skill (`query`), ou lê uma página (`page`). |

`varia_variant`, `varia_fork` e `varia_rename` mudam arquivos, por isso são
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
