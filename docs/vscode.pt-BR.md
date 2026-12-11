# Extensão do VS Code (varia)

> 🇺🇸 [English](vscode.md)

A **varia** (`arvidev.varia`) mostra e cria as versões de um projeto Dart ou
Flutter que usa o Varia, e troca essas versões no app rodando. Instale pelo
[Visual Studio Marketplace](https://marketplace.visualstudio.com/items?itemName=arvidev.varia)
ou pela aba de extensões do VS Code (busque "varia"). Ela liga sozinha em
qualquer workspace com um `varia.yaml`.

## O painel Varia

Um ícone **Varia** na barra de atividades abre duas visões.

**Features**: todas as features e as versões de cada uma, com status, flag,
faixa de versões do app e os ambientes que a fixam. Clique numa versão para
abrir o arquivo.

**Running app**: aparece quando um app Dart ou Flutter roda em debug pelo VS
Code (F5). Mostra, ao vivo, qual versão cada feature usa, por quê, e o valor
de cada flag. Clique numa feature ou flag para forçar outra no app rodando; o
ícone de reset limpa tudo. Usa as extensões de serviço `ext.varia.*` que o
`varia_flutter` registra em builds de debug, então não há nada para
configurar.

## Comandos

| Comando | Onde | O que faz |
|---|---|---|
| **Varia: New Variant…** | Botão direito numa pasta de feature, numa pasta de versão (`checkout/v1`) ou num arquivo delas | `varia variant`: pergunta o id e se copia só o arquivo principal (recomendado) ou a pasta inteira. |
| **Varia: Fork into Newer Variant** | Botão direito num arquivo de uma versão antiga | `varia fork`: copia o arquivo para a versão mais nova antes de você mudá-lo. |
| **Check Shipped Variants** | Ícone de escudo do painel | `varia check` nas mudanças ainda não commitadas. |
| **Cleanup Report** | Ícone de lixeira do painel | `varia cleanup`: o que pode ser apagado ou marcado como deprecated. |
| **Init** | Paleta de comandos | `varia init`: cria o `varia.yaml` e os ambientes. |
| **Override Variant / Flag in Running App…**, **Reset Overrides** | Visão Running app | O mesmo que o painel de debug, pelo editor. |

## Configurações

| Configuração | Padrão | Significado |
|---|---|---|
| `varia.command` | `dart run varia_cli:varia` | Como a extensão roda o CLI, a partir da pasta do `varia.yaml`. Use `varia` se ele estiver ativado globalmente. |
| `varia.runBuildRunner` | `true` | Oferece rodar o `build_runner` depois de criar uma versão. |

## Requisitos

Um projeto com `varia.yaml` e o `varia_cli` nas `dev_dependencies`; o app
rodando precisa do `varia_flutter` com um `VariaScope`.
