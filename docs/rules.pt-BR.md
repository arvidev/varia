# Regras de edição: o que acontece com cada mudança em código publicado

> 🇺🇸 [English version](rules.md)

O Varia muda código por adição: uma versão que os usuários rodam nunca é
editada, a mudança vai para uma versão nova atrás de uma flag. Esta página
lista cada tipo de edição em código publicado, o que o `varia check` diz, o
que o `varia fix` (o auto variant) faz com ela e o que você pode escolher. Os
números são fixos, então um pull request pode citar "regra 19".

## Termos

| Termo | Significado |
|---|---|
| **Publicada** | Variante com status diferente de `dev`, ou fixada por um ambiente protegido (`protected_environments` do `varia.yaml`, `prd` por padrão). Usuários rodam ela. |
| **Mais nova** | A variante publicada de maior id da feature. |
| **Cadeia** | Variantes que estendem outras: `v1 ← v2 ← v3`. Um método que a v3 não sobrescreve roda o da v2, ou o da v1. |
| **Variante do branch** | Variante `dev` criada neste branch, que não existe na base. |
| **Base** | Onde o branch saiu do `base_branch` do `varia.yaml` (`main`). Edição é o que mudou desde então. |
| **Alcance** | As versões publicadas que rodam um membro editado: a editada, mais toda versão que o herda ou o chama com `super`. |

## Suas opções

Cada caso abaixo diz quais servem.

| Opção | Como |
|---|---|
| **A. Automático** | `varia fix` move a edição para uma variante nova, ou para a variante do branch. |
| **B. Hotfix** | Mantém a edição onde está, como correção do que os usuários rodam: um comentário `// varia: hotfix <motivo>` acima do membro editado, ou `--hotfix feature@v1.membro` (`feature@v1` para a variante inteira). O `check` aceita e mostra o alcance. |
| **C. Manual** | `varia variant feature --from v1` e faça a mudança na cópia. |
| **D. Desfazer** | `git restore` no arquivo. |
| **E. Prévia** | `--dry-run` em `fix`, `variant`, `fork` e nos outros mostra o plano sem gravar. |

## Hotfix ou versão nova

Editar a versão mais nova é versão nova: o `varia fix` move a edição, a não
ser que você a marque como hotfix.

Editar uma versão **mais antiga** é diferente quando versões mais novas também
rodam aquele código. Com `v1 ← v2`, em que a v2 não sobrescreve `total()`,
editar `total()` na v1 muda a v1 e a v2. Isso é uma de duas coisas, e só você
sabe qual:

- **uma correção para todas** (hotfix): a edição fica na v1 e alcança v1 e v2;
- **uma versão nova daquele método**: a edição vai para uma v3 nova em cima da
  v2, e os usuários seguem com o `total()` antigo até a v3 ser liberada.

O `varia fix` não adivinha. Ele pergunta, e você responde do jeito que fizer
sentido no momento:

| Onde | Como responder |
|---|---|
| No código | `// varia: hotfix PAY-12 arredondamento errado` ou `// varia: new` na linha acima do membro. Funciona em todo lugar: terminal, hook, CI, editor. |
| Terminal | O `varia fix` pergunta em cada edição assim: `[n] new version  [h] hotfix  [s] skip`. |
| Linha de comando | `varia fix --new checkout@v1.total` ou `--hotfix checkout@v1.total`. |
| VS Code | O **Auto Variant** mostra um quick pick por edição; **Varia: Mark Edit of Shipped Code** escreve o comentário. |
| Agentes de IA | O `varia_fix` devolve a edição em `questions`; o agente pergunta a você e chama de novo com `new` ou `hotfix`. |

O comentário `// varia: new` é consumido: não vai junto para a variante nova.
O `// varia: hotfix` fica, como registro da correção no código e no
`git blame`. Um comentário só conta na mudança que o adiciona: a próxima
edição do mesmo membro é uma pergunta nova.

### O que o `super` muda

Um método que chama `super` roda código da versão abaixo dele. Mover o método
muda o que o `super` significa, então o `varia fix` confere cada chamada
`super.x` antes de mover:

- **A mais nova sobrescreve o membro e chama `super.membro()`** (a v2 tem
  `int total() => super.total() + 1;` e você edita o `total()` da v1): a
  edição também roda dentro da v2, mas uma variante nova não consegue mudar só
  a parte que a v2 herda. Opções: fazer a mudança na v2 (aí o `varia fix` move,
  regra 18), ou B.
- **A edição chama `super` de algo que, na variante nova, cairia em outro
  código** (você edita o `total()` da v2, que chama `super.total()`; em cima da
  v2, essa chamada cairia no `total()` antigo da v2): quando a v2 é a mais
  nova, a variante nova vira uma cópia do arquivo da v2 (o `super` continua
  sendo a v1). Fora isso, o `varia fix` para: C.

## Os momentos

O `varia fix` roda em três momentos; o `varia check` é a barreira.

| Momento | Comando | Compara com | O que faz |
|---|---|---|---|
| **Enquanto trabalha** | `varia fix` | a base | Move edições, pergunta no terminal, nunca faz stage. Rode quantas vezes quiser. |
| **Commit** | `varia fix --commit` (o hook do `varia init --hooks`) | a base | Só arquivos em stage. Faz stage do que moveu e para o commit para você revisar; commite de novo e passa. Arquivo em stage com mudanças fora do stage é recusado. |
| **Pull request** | `varia fix --pr` | o `origin/<base_branch>` mais recente (com fetch) | Renumera variantes cujo id outro branch levou antes (regra 33) e move as edições. |
| **CI** | `varia check` (`--pr` faz fetch antes) | a base | Falha em toda regra abaixo que diz "falha". Não grava nada. |

A ordem dos comandos durante o trabalho está no guia:
[Ordem dos comandos enquanto trabalha](../README.pt-BR.md#ordem-dos-comandos-enquanto-trabalha).

## Os casos

### O que conta como edição

| # | Mudança numa variante publicada | Resultado | Opções |
|---|---|---|---|
| 1 | Só formatação ou comentários (`dart format`, doc comment) | Não é edição. | |
| 2 | `owner`, `ticket`, `created`, `expires` no `@Variant` | Permitido. | |
| 3 | `status` para frente: `dev` → `rollout` → `live` → `deprecated` | Permitido. Voltar para `dev` falha: o build de release a deixaria de fora. | |
| 4 | O `id` ou a `flag` | Falha: pins e config remota dependem deles. | Criar outra variante (A, C). |
| 5 | Arquivo movido ou renomeado, a classe igual | Permitido. Imports em outros arquivos que acompanham a mudança não são edição. Movido e alterado falha. | |
| 6 | A variante apagada | Só quando deprecated, não default, sem pin e sem import (o `varia cleanup` diz quando). Fora isso falha. | |
| 7 | Arquivos gerados (`varia.g.dart`, o manifest) | Ignorados. | |

### Onde está a edição

| # | Editado | Resultado | Opções |
|---|---|---|---|
| 8 | A variante do branch | Livre. | |
| 9 | Uma variante `dev` que já estava na base (outro pull request, não publicada) | Livre. | |
| 10 | O contrato (`@Feature`) | Membro novo com corpo: permitido. Membro abstrato novo, membro alterado ou removido, ou declaração da classe nova: falha, porque toda variante publicada o implementa. | Dar corpo ao membro; B com `--hotfix feature@contract`. |
| 11 | Outro arquivo na pasta `vN/` da variante | Protegido como a classe. O `varia fix` copia o arquivo para a variante nova (como o `varia fork`). | A, B, C, D |
| 12 | Código compartilhado fora das variantes (services, models) | Livre, a não ser que esteja em `protected_paths`; aí falha, e o `varia fix` explica em vez de mover. | Código novo em arquivo novo; B com `--hotfix path:<arquivo>`; D |
| 13 | Uma variante `deprecated` | Falha. Ela não ganha versão nova. | B, D |

### Tipo de mudança (versões sem cadeia)

| # | Mudança | Resultado |
|---|---|---|
| 14 | Corpo de método, getter ou setter público | A variante nova estende a editada e sobrescreve só aquele membro. |
| 15 | Método novo | Entra na variante nova do mesmo jeito. |
| 16 | Método removido | Herança não remove: a variante nova é uma cópia do arquivo sem ele. |
| 17 | Campo, construtor, membro privado ou static, ou código fora da classe | A variante nova é a cópia do arquivo inteiro com a mudança. |

### Qual versão foi editada

| # | Editada | Resultado | Opções |
|---|---|---|---|
| 18 | A mais nova | Variante nova a partir dela (regras 14 a 17). | A, B, C, D |
| 19 | Uma mais antiga, e a mais nova herda o membro | O `varia fix` pergunta: hotfix ou versão nova. Versão nova: a variante nova estende a **mais nova** e sobrescreve o membro. | A com `new`, B, D |
| 20 | Uma mais antiga, mas a mais nova sobrescreve o membro por conta própria | A edição nunca chega à mais nova: provavelmente é correção da antiga. O `varia fix` pergunta, e só hotfix serve. | B, C, D |
| 21 | Uma mais antiga sem cadeia (a mais nova é cópia completa) | Igual à 20. Quando a mais nova tem o mesmo código naquele membro, `new` faz a mudança em cima da mais nova. | B, A com `new` quando o código é igual, C, D |
| 22 | Uma versão no meio da cadeia | Regras 19 e 20. | |
| 23 | Mudança além de métodos (regra 17) numa versão que outras estendem | Para: uma cópia perderia o que as versões de cima mudam. | Fazer a mudança na mais nova; `varia flatten` antes; B |
| 24 | Existe uma v4 `dev` de outro pull request e você edita a v3 | A variante nova sai da mais nova publicada (v3) e pega o próximo id livre (v5). | |
| 25 | O default não é a mais nova (v2 live default, v3 em rollout) e você edita a v2 | Regras 19 e 20, em cima da mais nova publicada (v3). | |

### Vários commits no mesmo branch

| # | Situação | Resultado |
|---|---|---|
| 26 | Primeiro commit que edita código publicado | Cria a variante do branch e liga a flag dela no ambiente dev. |
| 27 | Commits seguintes que voltam a editar código publicado | Vão para a mesma variante do branch, nunca para uma nova. |
| 28 | O branch tem duas variantes `dev` da feature (v4, v5) | As edições vão para a mais nova delas (v5). |
| 29 | A variante do branch já mudou aquele membro e você o edita de novo na publicada | Para: edite na variante do branch. |

### Várias edições no mesmo pull request

| # | Situação | Resultado |
|---|---|---|
| 30 | Membros diferentes editados em versões diferentes da mesma feature | Tudo numa variante nova, cada membro pelas regras 18 a 21. |
| 31 | O mesmo membro editado em duas versões | Para: mantenha a edição em uma delas. |
| 32 | Várias features | Uma variante nova por feature. O que dá para mover é movido; o resto é listado e o comando falha. |

### Equipe e merge

| # | Situação | Resultado |
|---|---|---|
| 33 | Dois pull requests criam a v4 da mesma feature | O `check` compara as variantes novas com a ponta do `base_branch` e falha no segundo; o `varia fix --pr` renumera para o próximo id livre (`varia rename`). |
| 34 | Cadeia de 3 ou mais variantes | O `check` sugere `varia flatten`. |

### Como a variante nova é criada

| # | Regra |
|---|---|
| 35 | Segue o layout da variante que estende: pasta `vN/` própria, ou arquivo ao lado. |
| 36 | O id é o próximo depois de todo id na base, no branch, no `base_branch` agora, e de todo id apagado da pasta da feature (histórico do git). Um id, e a flag dele, nunca é reutilizado. |
| 37 | `created` é a data de hoje, o ticket vem do nome do branch, o owner da variante editada. A flag é ligada no ambiente dev. |
| 38 | No momento do commit, faz stage do resultado e para o commit para revisão. |
