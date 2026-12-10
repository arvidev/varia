# CLI do Varia: referência

> 🇺🇸 [English](cli.md)

O CLI entra no app como dependência de desenvolvimento:
`flutter pub add dev:varia_cli` (veja a [instalação](../README.pt-BR.md#1-instalar)).
Para chamar só `varia` em qualquer pasta: `dart pub global activate varia_cli`.

Todos os comandos rodam **na pasta que tem o `varia.yaml`** (a raiz do app):

```bash
dart run varia_cli:varia <comando> [opções]
dart run varia_cli:varia help <comando>   # ajuda de um comando
```

| Comando | Para quê | Quando usar |
|---|---|---|
| [`init`](#init) | Cria a configuração | Uma vez, ao adotar o Varia no app |
| [`status`](#status) | Lista features, versões e ambientes | Sempre que quiser ver o estado |
| [`variant`](#variant) | Cria uma versão nova de uma feature | Antes de mudar algo que já foi publicado |
| [`fork`](#fork) | Copia um arquivo da versão antiga para a nova | Quando a versão nova precisa mudar um arquivo que ainda importa da antiga |
| [`rename`](#rename) | Renomeia uma versão em `dev` | Quando duas branches criaram a mesma versão |
| [`check`](#check) | Barra edição de versão publicada | No CI, em todo PR (e localmente antes do commit) |
| [`cleanup`](#cleanup) | Mostra o que pode ser apagado | De tempos em tempos, para não acumular versões |
| [`report`](#report) | Gera um HTML com o que roda onde | No CI ou antes de uma release |

Códigos de saída: `0` ok · `1` problema encontrado (`check`, `status`) · `64` uso errado (argumento faltando, feature desconhecida).

---

## Conceitos usados abaixo

- **Feature**: a classe com `@Feature('id')`, o contrato.
- **Variante**: cada classe com `@Variant('v1')` que implementa o contrato. O ideal é cada uma viver numa pasta com o próprio nome (`checkout/v1/`). Essa pasta inteira pertence à variante.
- **Publicada**: variante com `status` diferente de `dev` (`rollout`, `live` ou `deprecated`), **ou** fixada num ambiente protegido (`protected_environments` no `varia.yaml`, por padrão `prd`). Variante publicada não se edita, só ganha uma versão nova.

---

## init

Cria a configuração inicial. Não sobrescreve arquivos que já existem.

```bash
dart run varia_cli:varia init
```

Cria:

```
varia.yaml                     # configuração do CLI
varia/environments/dev.yaml    # um arquivo por ambiente
varia/environments/stg.yaml
varia/environments/prd.yaml
```

`varia.yaml`:

```yaml
source_dirs: [lib]                      # onde procurar @Feature/@Variant
environments_dir: varia/environments    # onde ficam os ambientes
protected_environments: [prd]           # versões fixadas aqui ficam protegidas
protected_paths: [lib/core/**]          # código compartilhado tratado como publicado
```

---

## status

Lista cada feature, suas versões e o que cada ambiente usa.

```bash
dart run varia_cli:varia status
dart run varia_cli:varia status --json   # saída para ferramentas (a extensão do VS Code usa)
```

Exemplo de saída:

```
checkout  Checkout flow
  v1 ★    live                lib/features/checkout/v1/checkout_v1.dart
  v2      rollout             flag checkout_v2, app >=4.2.0
  v3      dev                 flag checkout_v3, app >=4.3.0
  environments: dev=auto  stg=auto  prd=v1
```

- `★` marca a versão padrão (`isDefault: true`).
- Cada linha mostra o status, a flag que liga a versão, a faixa de versão do app e o `requires`.
- `environments` mostra o que cada ambiente diz: `auto` (as flags decidem), `off` (desligada) ou uma versão fixa.

No fim, avisa sobre problemas, como um ambiente fixando uma versão que não existe ou uma variante que não implementa nenhuma feature. **Sai com código `1` se houver algum aviso.**

Ids, flags e versões escritos com **constantes** (`@Variant(kV2, flag:
Flags.v2)`) vêm do `lib/varia.manifest.json`, gerado pelo `build_runner`. Se o
manifesto não existe ou está mais velho que as fontes, o `status` avisa
(`run dart run build_runner build`) e lista só o que consegue ler do texto. No
`status --json`, aparece como `"manifest": "fresh" | "stale" | "missing"`.

---

## variant

Cria uma versão nova de uma feature **sem tocar na anterior**.

```bash
dart run varia_cli:varia variant <feature> [opções]
```

| Opção | Padrão | O que faz |
|---|---|---|
| `--from <id>` | a versão mais nova | De qual versão partir |
| `--id <id>` | próximo número (`v2` → `v3`) | Id da versão nova |
| `--flag <nome>` | `<feature>_<id>` | Flag que liga a versão nova |
| `--full` | desligado | Copia a pasta inteira em vez de só o arquivo de entrada |
| `--dry-run` | desligado | Só mostra o que faria, sem criar nada |

### O que acontece (modo padrão)

Com `checkout/v1/` contendo `checkout_v1.dart` (a classe anotada) e `widgets/summary.dart`:

```bash
dart run varia_cli:varia variant checkout --from v1
```

1. Cria a pasta irmã `checkout/v2/` com **só** o arquivo de entrada: `checkout_v2.dart`.
2. A classe é renomeada (`CheckoutV1` → `CheckoutV2`).
3. A anotação é reescrita: id `v2`, flag `checkout_v2`, status `dev`, sem `isDefault`. `minAppVersion`, `maxAppVersion` e `requires` são mantidos.
4. Os imports são ajustados: o que era `import 'widgets/summary.dart'` vira `import '../v1/widgets/summary.dart'`. A v2 reaproveita os arquivos da v1, o que é seguro porque a v1 nunca muda.

```
checkout/
  v1/checkout_v1.dart        ← intacto
  v1/widgets/summary.dart    ← intacto
  v2/checkout_v2.dart        ← novo (importa ../v1/widgets/summary.dart)
```

Depois:

```bash
dart run build_runner build   # registra a v2
```

E ligue a v2 com a flag `checkout_v2`, pelo painel de debug ou num ambiente.

### Com `--full`

Copia todos os arquivos de `v1/` para `v2/`, e a v2 fica independente da v1. Use quando a mudança mexe em quase tudo.

### Variante fora de pasta própria

Se a variante não está numa pasta com o nome dela (por exemplo, `checkout/checkout_v1.dart`), o comando copia só o arquivo, ao lado do original (`checkout/checkout_v2.dart`).

### Erros

- Feature desconhecida, versão `--from` inexistente ou `--id` já usado: sai com código `64`.
- Algum arquivo de destino já existe: não cria nada e sai com código `1`.

---

## fork

Copia **um arquivo** da versão antiga para a versão nova, para você alterá-lo lá.

```bash
dart run varia_cli:varia fork <arquivo> [--into <id>]
```

| Opção | Padrão | O que faz |
|---|---|---|
| `--into <id>` | a versão mais nova da feature | Para qual versão copiar |

Continuando o exemplo: a v2 importa `../v1/widgets/summary.dart` e você precisa mudar o resumo.

```bash
dart run varia_cli:varia fork lib/features/checkout/v1/widgets/summary.dart
```

1. Copia para `checkout/v2/widgets/summary.dart` (mesmo caminho relativo).
2. Os arquivos da v2 que importavam `../v1/widgets/summary.dart` passam a importar `widgets/summary.dart`.
3. Os imports da cópia são ajustados para continuar apontando para os mesmos arquivos. Se o `summary.dart` importava `format.dart` da v1, a cópia importa `../../v1/widgets/format.dart`, a não ser que o `format.dart` também já tenha sido copiado.
4. Se algum arquivo da v1 que a v2 ainda usa importa o original, o comando avisa e sugere o `fork` dele também:

```
These v1 files used by v2 still import the original:
    lib/features/checkout/v1/widgets/card.dart   →  varia fork lib/features/checkout/v1/widgets/card.dart
```

Regras:

- O arquivo precisa estar dentro de uma pasta de variante (`.../v1/...`).
- O destino precisa estar em `dev`. Não dá para fazer fork **para** uma versão publicada.
- Se o arquivo já existe no destino, nada é feito.

---

## rename

Renomeia uma versão que ainda está em `dev`. Serve para quando duas pessoas,
em branches diferentes, criaram a mesma versão (duas `v3`): quem faz o merge
depois renomeia a sua.

```bash
dart run varia_cli:varia rename <feature> <id antigo> <id novo> [opções]
```

| Opção | Padrão | O que faz |
|---|---|---|
| `--flag <nome>` | renomeia se era `<feature>_<id antigo>` | Nome novo da flag |
| `--dry-run` | desligado | Só mostra o que faria |

`varia rename checkout v3 v4`:

1. Move a pasta `checkout/v3/` para `checkout/v4/` e renomeia
   `checkout_v3.dart` para `checkout_v4.dart`.
2. Renomeia a classe (`CheckoutV3` → `CheckoutV4`) e o id na anotação.
3. Renomeia a flag `checkout_v3` para `checkout_v4` (se era o nome padrão).
4. Corrige todos os imports que apontavam para arquivos da v3.
5. Atualiza os arquivos de ambiente: pins (`checkout: v3`) e flags
   (`checkout_v3: true`).

Depois rode `dart run build_runner build`.

Recusa (código `64`) versões publicadas, porque usuários já dependem do id e da
flag, ids que já existem e ids escritos com uma expressão (`@Variant(kV3)`):
nesse caso, renomeie a constante à mão.

---

## check

Falha quando uma versão publicada foi editada em vez de ganhar uma versão nova. É o que garante a regra no time.

```bash
dart run varia_cli:varia check                          # compara com o último commit (HEAD)
dart run varia_cli:varia check --base origin/main       # no CI: compara com a branch alvo do PR
dart run varia_cli:varia check --allow checkout@v1      # aceita edição (hotfix)
```

| Opção | Padrão | O que faz |
|---|---|---|
| `--base <ref>` | `HEAD` | Com o que comparar (inclui mudanças ainda não commitadas) |
| `--allow <feature@id>` | - | Aceita a edição de uma versão publicada. Pode repetir. Também lido de `VARIA_ALLOW=checkout@v1,pix@v1` |
| `--allow path:<padrão>` | - | Aceita a edição em caminhos protegidos, ex.: `path:lib/core/api.dart` ou `path:lib/core/**` |

### O que é verificado

O estado "publicado" é lido do `--base`: quais versões tinham status diferente de `dev`, ou estavam fixadas em ambiente protegido, **antes** da sua mudança.

| Mudança numa versão publicada | Resultado |
|---|---|
| Editar o código da classe ou do arquivo dela | ✗ falha |
| Editar outro arquivo dentro da pasta dela (`v1/widgets/...`) | ✗ falha |
| Mudar só a anotação (ex.: `status: live` → `deprecated`) | ✓ permitido |
| Adicionar arquivo novo na pasta dela | ✓ permitido |
| Apagar uma versão `live`/`rollout` | ✗ falha (precisa ser `deprecated` antes) |
| Apagar uma versão `deprecated` ainda fixada em algum ambiente | ✗ falha |
| Apagar uma versão que outra ainda importa (ex.: v2 importa `../v1/...`) | ✗ falha (faça `fork` antes) |
| Apagar uma versão `deprecated`, não fixada e não importada | ✓ permitido |
| Qualquer mudança em versão `dev` ou fora das pastas de variante | ✓ não é verificado (a não ser que esteja em `protected_paths`) |

### Código compartilhado: `protected_paths`

Versões publicadas costumam depender de código compartilhado (models, cliente
de API, design system). Mudar esse código muda as versões também, então dá
para protegê-lo no `varia.yaml`:

```yaml
protected_paths: [lib/core/**, lib/models/**]
```

| Mudança em `protected_paths` | Resultado |
|---|---|
| Editar ou apagar um arquivo | ✗ `protected path edited` / `removed` |
| Adicionar um arquivo novo | ✓ |
| `--allow path:lib/core/api.dart` (ou um padrão) | ✓ registrado como permitido |

```
✗ lib/core/api.dart: protected path edited (protected_paths: lib/core/**)
    lib/core/api.dart
```

### Constantes nas anotações

O `check` lê as versões da revisão base. Ids e flags escritos com constantes
(`@Variant(kV2, flag: Flags.v2)`) são resolvidos pelo `lib/varia.manifest.json`,
que o `build_runner` gera ao lado do `lib/varia.g.dart`: **commite os dois**.
Um manifesto que não corresponde mais às fontes é ignorado, e as versões com id
em constante deixam de ser verificadas.

Exemplo de falha:

```
✗ checkout@v1: edited in place (live)
    lib/features/checkout/v1/checkout_v1.dart

Shipped variants are immutable: users are running them.
Create a new variant and make the change there:
    varia variant checkout --from v1
Fixing a bug in shipped code (hotfix)? Re-run with
    --allow checkout@v1
and explain why in the pull request.
```

Sai com código `1` quando falha. Precisa de git, e no CI precisa do histórico (`fetch-depth: 0`).

### No GitHub Actions

```yaml
- uses: actions/checkout@v4
  with:
    fetch-depth: 0
- run: dart run varia_cli:varia check --base origin/${{ github.base_ref }}
```

---

## cleanup

Mostra o que pode ser apagado e o que já pode ser marcado como `deprecated`. Não apaga nada, só informa.

```bash
dart run varia_cli:varia cleanup
```

Exemplo:

```
delete    checkout@v1  remove lib/features/checkout/v1
blocked   pix@v1       still pinned in stg
blocked   banner@v2    imported by lib/features/banner/v3/banner_v3.dart ; absorb with varia fork
deprecate shipping@v1  prd pins a newer variant; set status: VariantStatus.deprecated
```

| Linha | Significa |
|---|---|
| `delete` | Versão `deprecated`, não fixada, não é padrão e ninguém importa: pode apagar a pasta |
| `blocked` | Versão `deprecated` que ainda não pode sair, com o motivo (fixada, é padrão ou é importada) |
| `deprecate` | Versão publicada que nenhum ambiente protegido usa mais, porque todos fixam uma versão mais nova: pode virar `deprecated` |

Sem nada a fazer: `✓ Nothing to clean up.`

---

## report

Gera uma página HTML com o que roda onde: para cada feature, uma tabela
**ambiente × versão do app**.

```bash
dart run varia_cli:varia report [opções]
```

| Opção | Padrão | O que faz |
|---|---|---|
| `--out <arquivo>` | `varia-report.html` | Onde salvar |
| `--versions 4.1.0,4.2.0` | as versões que aparecem em `minAppVersion`/`maxAppVersion`, mais uma abaixo da menor | Colunas de versão do app |

Cada célula mostra a versão escolhida e o motivo (`pinned`, `flag`,
`default`, `turned off`, `nothing on`), calculados com a mesma lógica que o
app usa: pins, flags dos arquivos de ambiente, faixa de versão do app e
`requires`. Passando o mouse, aparece o trace completo.

Flags remotas não são conhecidas fora do app, então o relatório lista, abaixo
de cada tabela, quais flags podem mudar aquela feature.

No GitHub Actions, para publicar como artefato:

```yaml
- run: dart run varia_cli:varia report
- uses: actions/upload-artifact@v4
  with:
    name: varia-report
    path: varia-report.html
```

---

## Fluxo completo de uma mudança

```bash
dart run varia_cli:varia variant checkout --from v1         # 1. cria v2
dart run varia_cli:varia fork lib/features/checkout/v1/widgets/summary.dart  # 2. copia o que vai mudar
# 3. edita os arquivos da v2
dart run build_runner build                                  # 4. registra
dart run varia_cli:varia check                               # 5. confere antes do commit
# 6. PR → CI roda check --base origin/main
# 7. liga a flag checkout_v2 aos poucos; v2 vira rollout → live; prd fixa v2
# 8. v1 vira deprecated
dart run varia_cli:varia cleanup                             # 9. mostra quando a v1 pode sair
```
