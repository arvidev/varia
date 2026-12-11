# Varia

**Mude adicionando, não substituindo.**

> 🇺🇸 [Read in English](README.md)

No Varia, código que já foi para produção **não é editado**. Quando algo
precisa mudar, você cria uma **versão nova ao lado** (`v1`, `v2`, `v3`…) e
escolhe qual roda em cada ambiente, por flag remota, por versão do app ou pelo
painel de debug dentro do app. Se a versão nova der problema, você desliga a
flag e todo mundo volta para a anterior, sem publicar nada na loja.

<p>
  <img src="docs/images/app-home.png" width="230" alt="App com o puxador do painel na borda direita">
  <img src="docs/images/debug-panel.png" width="230" alt="Painel com features e flags">
  <img src="docs/images/debug-panel-override.png" width="230" alt="Checkout forçado na v1 e Pix desligado com o motivo">
</p>

## Sumário

- [Os 4 conceitos](#os-4-conceitos)
- **Passo a passo**
  1. [Instalar](#1-instalar)
  2. [Configurar os ambientes](#2-configurar-os-ambientes)
  3. [Criar a primeira feature](#3-criar-a-primeira-feature)
  4. [Gerar o registro](#4-gerar-o-registro)
  5. [Usar no app](#5-usar-no-app)
  6. [Publicar a v1](#6-publicar-a-v1)
  7. [Mudar algo: criar a v2](#7-mudar-algo-criar-a-v2)
  8. [Testar a v2](#8-testar-a-v2)
  9. [Proteger no CI](#9-proteger-no-ci)
  10. [Liberar em produção](#10-liberar-em-produção)
  11. [Apagar a versão antiga](#11-apagar-a-versão-antiga)
- [Quando o contrato muda](#quando-o-contrato-muda)
- [Próximos passos](#próximos-passos)
- [Referências](#referências)

---

## Os 4 conceitos

| Conceito | O que é | No código |
|---|---|---|
| **Feature** | Algo que você quer poder trocar ou desligar: uma tela, um pedaço de tela, um controller, uma regra de negócio. É definida por um **contrato** (uma classe abstrata). | `@Feature('checkout')` |
| **Variante** | Uma versão da feature (`v1`, `v2`…). Cada uma é uma classe que estende o contrato e fica na própria pasta. | `@Variant('v2')` |
| **Ambiente** | Um arquivo YAML por ambiente (dev, stg, prd) dizendo qual versão de cada feature usar. | `varia/environments/prd.yaml` |
| **Flag** | Um liga/desliga (local ou remoto, como Firebase ou Unleash) que ativa uma versão. | `flag: 'checkout_v2'` |

O resto do app só conhece o contrato. Ele pede "a feature checkout" e o Varia
entrega a versão certa.

---

## Passo a passo

O exemplo abaixo cria uma feature simples, a mensagem de boas-vindas
(`welcome`), e a leva da v1 até a v2 em produção. Cada passo foi testado num
app Flutter novo.

### 1. Instalar

```bash
flutter pub add varia_flutter dev:build_runner dev:varia_generator dev:varia_cli
```

E no `pubspec.yaml`, registre a pasta dos ambientes como asset:

```yaml
flutter:
  assets:
    - varia/environments/
```

Para que serve cada pacote:

- **`varia_flutter`**: o que o app usa em tempo de execução.
- **`varia_generator`**: gera o registro das features no passo 4.
- **`varia_cli`**: o comando `varia`, usado no terminal e no CI. Se preferir
  chamar só `varia` em qualquer pasta: `dart pub global activate varia_cli`.

<details>
<summary>Usar direto do GitHub (versão em desenvolvimento)</summary>

```yaml
dependencies:
  varia_flutter:
    git: {url: https://github.com/arvidev/varia, path: packages/varia_flutter}
dev_dependencies:
  varia_generator:
    git: {url: https://github.com/arvidev/varia, path: packages/varia_generator}
  varia_cli:
    git: {url: https://github.com/arvidev/varia, path: packages/varia_cli}
dependency_overrides:   # os pacotes se referenciam por versão
  varia:
    git: {url: https://github.com/arvidev/varia, path: packages/varia}
```

</details>

### 2. Configurar os ambientes

```bash
dart run varia_cli:varia init
```

Isso cria:

```
varia.yaml                    configuração do CLI
varia/environments/dev.yaml   um arquivo por ambiente
varia/environments/stg.yaml
varia/environments/prd.yaml
```

Por enquanto os ambientes ficam vazios. Feature que não aparece no arquivo
segue as flags (`auto`).

### 3. Criar a primeira feature

Uma feature tem duas partes: o **contrato** e a **primeira versão**, cada uma
num arquivo.

```
lib/features/welcome/
  welcome.dart            ← contrato
  v1/welcome_v1.dart      ← versão 1
```

`lib/features/welcome/welcome.dart`, o contrato (o que a feature faz):

```dart
import 'package:flutter/widgets.dart';
import 'package:varia_flutter/varia_flutter.dart';

@Feature('welcome', description: 'Mensagem da tela inicial')
abstract class Welcome {
  Widget build(BuildContext context);
}
```

Use `abstract class` (e não `interface`): assim o contrato pode ganhar métodos
novos depois sem quebrar as versões antigas (veja
[quando o contrato muda](#quando-o-contrato-muda)).

`lib/features/welcome/v1/welcome_v1.dart`, a primeira versão (como faz):

```dart
import 'package:flutter/widgets.dart';
import 'package:varia_flutter/varia_flutter.dart';

import '../welcome.dart';

@Variant('v1', isDefault: true)
class WelcomeV1 extends Welcome {
  @override
  Widget build(BuildContext context) => const Text('Bem-vindo!');
}
```

`isDefault: true` quer dizer: "use esta versão quando nada mais escolher outra".

### 4. Gerar o registro

```bash
dart run build_runner build
```

Isso lê as anotações e cria `lib/varia.g.dart` com a lista de todas as
features e versões, mais o `lib/varia.manifest.json` usado pelo CLI e pelo
editor (ele permite ids e flags em constantes). **Rode de novo sempre que
criar, renomear ou apagar uma versão, e commite os dois arquivos.**

Para conferir o que foi encontrado:

```bash
dart run varia_cli:varia status
```

```
welcome  Mensagem da tela inicial
  v1 ★    dev                 lib/features/welcome/v1/welcome_v1.dart
  environments: dev=auto  stg=auto  prd=auto
```

### 5. Usar no app

`lib/main.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:varia_flutter/varia_flutter.dart';

import 'features/welcome/welcome.dart';
import 'varia.g.dart';

// Qual ambiente carregar: flutter run --dart-define=VARIA_ENV=prd
const environment = String.fromEnvironment('VARIA_ENV', defaultValue: 'dev');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final varia = Varia(
    features: variaFeatures, // gerado no passo 4
    environment: VariaEnvironment.parse(
      await rootBundle.loadString('varia/environments/$environment.yaml'),
    ),
    appVersion: '1.0.0', // num app real: package_info_plus
  );

  runApp(VariaScope(varia: varia, child: const App()));
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // Puxador na borda da tela que abre o painel de debug.
      builder: (context, child) => VariaDebugOverlay(child: child!),
      home: Scaffold(
        body: Center(
          // O app pede "a feature welcome"; o Varia entrega a versão certa.
          child: context.feature<Welcome>().build(context),
        ),
      ),
    );
  }
}
```

Rode o app. Aparece "Bem-vindo!" e um puxador na borda direita, que abre o
**painel de debug** (os prints no topo desta página). O painel só aparece fora
de builds de release.

### 6. Publicar a v1

Quando a v1 for para a loja, marque-a como publicada:

```dart
@Variant('v1', isDefault: true, status: VariantStatus.live)
```

A partir daqui a v1 está **protegida**: usuários estão rodando esse código, e
ele não deve mais ser editado. O passo 9 garante isso.

| Status | Quando usar |
|---|---|
| `dev` | Em construção (padrão). Pode editar à vontade. |
| `rollout` | Liberada para parte dos usuários. |
| `live` | Liberada para todos. |
| `deprecated` | Substituída; vai ser apagada. |

### 7. Mudar algo: criar a v2

Você precisa mudar a mensagem. **Não edite a v1.** Crie a v2:

```bash
dart run varia_cli:varia variant welcome
```

```
created lib/features/welcome/v2/welcome_v2.dart

New variant welcome@v2 (copied from v1, status dev, flag "welcome_v2").
```

O comando copiou a v1 para uma pasta nova, renomeou a classe para `WelcomeV2`,
marcou como `dev` e criou a flag `welcome_v2`. A v1 continua intacta.

Agora faça a mudança na v2:

```dart
@Variant('v2', flag: 'welcome_v2')
class WelcomeV2 extends Welcome {
  @override
  Widget build(BuildContext context) => const Text('Que bom te ver de novo!');
}
```

E gere o registro de novo:

```bash
dart run build_runner build
```

> **Feature com vários arquivos?** O `variant` copia só o arquivo principal;
> os outros continuam sendo importados da v1, o que é seguro porque a v1 nunca
> muda. Quando precisar alterar um deles, copie-o para a v2 primeiro:
> `dart run varia_cli:varia fork lib/features/welcome/v1/widgets/card.dart`.
> Para copiar a pasta inteira de uma vez, use `variant --full`.

### 8. Testar a v2

Duas formas:

**Pelo painel de debug** (bom para QA): abra o painel, toque na feature
`welcome` e escolha `v2`. A tela troca na hora. A escolha vale só naquele
aparelho.

**Pelo ambiente** (vale para todo mundo que rodar o app em dev): ligue a flag
em `varia/environments/dev.yaml`:

```yaml
name: dev
features:
  welcome: auto
flags:
  welcome_v2: true
```

Agora, em dev, aparece a v2. Em stg e prd continua a v1, porque lá a flag está
desligada.

### 9. Proteger no CI

```bash
dart run varia_cli:varia check
```

```
✓ No shipped variant was edited (1 protected).
```

Se alguém editar a v1, que já está publicada, o check falha e diz o que fazer:

```
✗ welcome@v1: edited in place (live)
    lib/features/welcome/v1/welcome_v1.dart

Shipped variants are immutable: users are running them.
Create a new variant and make the change there:
    varia variant welcome --from v1
```

Coloque no CI para rodar em todo PR (GitHub Actions):

```yaml
- uses: actions/checkout@v4
  with:
    fetch-depth: 0
- run: dart run varia_cli:varia check --base origin/${{ github.base_ref }}
```

Bug urgente em código publicado? `--allow welcome@v1` aceita a edição; explique
o motivo no PR.

O código compartilhado do qual as versões dependem (models, cliente de API,
design system) também pode ser protegido, no `varia.yaml`:
`protected_paths: [lib/core/**]`. Editar ou apagar arquivos ali passa a falhar
o `check`; criar arquivos novos continua liberado.

### 10. Liberar em produção

1. **Publique a v2 desligada.** Ela vai na versão da loja, mas a flag
   `welcome_v2` está desligada em prd. Marque `status: VariantStatus.rollout`.
2. **Ligue aos poucos** pela flag remota. No seu serviço de flags (Firebase,
   Unleash ou outro), ligue `welcome_v2` para uma parte dos usuários, sem
   publicar nada (veja [flags remotas](#flags-remotas-qualquer-serviço)).
   Deu problema? Desligue a flag e todos voltam para a v1.
3. **Consolide.** Quando a v2 estiver bem, ela vira a padrão e prd passa a
   fixá-la:

   ```dart
   // v2
   @Variant('v2', flag: 'welcome_v2', isDefault: true, status: VariantStatus.live)
   // v1: sai o isDefault (só pode haver uma padrão)
   @Variant('v1', status: VariantStatus.live)
   ```

   ```yaml
   # varia/environments/prd.yaml
   name: prd
   features:
     welcome: v2
   ```

### 11. Apagar a versão antiga

Pergunte ao Varia o que já pode sair:

```bash
dart run varia_cli:varia cleanup
```

```
deprecate welcome@v1  prd pins a newer variant; set status: VariantStatus.deprecated
```

Marque a v1 como `deprecated`. O `cleanup` passa a dizer:

```
delete    welcome@v1  remove lib/features/welcome/v1
```

Apague a pasta `lib/features/welcome/v1` e rode `dart run build_runner build`.
O `check` aceita a remoção, porque a v1 está `deprecated`, nenhum ambiente a
fixa e nenhum arquivo a importa.

Ciclo completo: **`dev → rollout → live → deprecated → apagada`**.

---

## Quando o contrato muda

O contrato é o que as outras partes do app usam. Imagine um controller de
pagamento usado pelas telas v1 a v5:

```dart
@Feature('pagamento_controller')
abstract class PagamentoController {
  Future<void> pagar(Pedido pedido);
}
```

Se o contrato **quebra**, as telas v1 a v5 param de compilar. Por isso ele
também só muda por adição. São três casos:

### Caso 1: o contrato ganha algo novo

Você precisa de um método novo, `aplicarCupom`. Acrescente-o **com uma
implementação padrão**:

```dart
@Feature('pagamento_controller')
abstract class PagamentoController {
  Future<void> pagar(Pedido pedido);

  // Novo. As versões antigas usam este padrão sem mudar nada.
  Future<void> aplicarCupom(String cupom) async {}
}
```

```dart
@Variant('v3', flag: 'pagamento_controller_v3')
class PagamentoControllerV3 extends PagamentoController {
  @override
  Future<void> pagar(Pedido pedido) async { ... }

  @override
  Future<void> aplicarCupom(String cupom) async { ... }  // só a v3 implementa
}
```

As versões v1 e v2 continuam compilando, sem edição, e o `varia check` não
reclama. Isso só funciona porque as versões usam **`extends`**: com
`implements`, o Dart não herda o corpo do método e obrigaria a editar cada
versão. Por isso o padrão do Varia é `abstract class` + `extends`.

### Caso 2: o contrato muda de forma incompatível

`pagar(Pedido)` precisa virar `pagar(Pedido, Cupom?)`, ou um método precisa
sair. Isso quebraria quem usa o contrato. Nesse caso nasce um **contrato
novo**, ou seja, uma **feature nova**, e o antigo fica intacto:

```
controllers/pagamento/              contrato antigo (usado pelas telas v1–v5)
  pagamento_controller.dart           @Feature('pagamento_controller')
  v1/  v2/
controllers/pagamento_2/            contrato novo
  pagamento_controller_2.dart         @Feature('pagamento_controller_2')
  v1/pagamento_controller_2_v1.dart
```

```dart
@Feature('pagamento_controller_2')
abstract class PagamentoController2 {
  Future<void> pagar(Pedido pedido, Cupom? cupom);
}
```

A tela nova (v6) usa o contrato novo; as telas antigas continuam no antigo:

```dart
// dentro da tela v6
late final controller = context.createFeature<PagamentoController2>();
```

Quando as telas v1 a v5 forem apagadas (passo 11), o contrato antigo e as
versões dele também saem.

### Caso 3: a peça nova só serve a uma versão

Se o controller novo só existe para a tela v6, ele **não precisa ser uma
feature**. Fica dentro da pasta da v6, como uma classe comum, sem contrato e
sem anotação:

```
telas/pagamento/v6/
  pagamento_v6.dart              @Variant('v6')
  pagamento_controller.dart      classe comum, só a v6 usa
```

Tela e controller mudaram juntos, então formam uma versão só. Se um dia o
controller precisar variar sozinho, aí ele vira feature.

### Resumo

| Situação | O que fazer |
|---|---|
| Acrescentar método ou campo | Acrescente no contrato com implementação padrão |
| Mudar assinatura ou remover algo | Contrato novo (feature nova); o antigo fica até as versões que o usam saírem |
| A peça nova só serve a uma versão de outra feature | Coloque dentro da pasta dessa versão, sem contrato |

---

## Próximos passos

### Flags remotas (qualquer serviço)

Para ligar e desligar versões em produção sem publicar nada, conecte o seu
serviço de flags com o **`FlagAdapter`**. Ele funciona com qualquer serviço:
você só informa duas coisas.

- **`read`**: como ler uma flag. Devolva `null` quando o serviço não tem valor
  para ela; aí vale o arquivo de ambiente.
- **`changes`** (opcional): um stream que avisa quando os valores mudaram. Se o
  serviço usa callback em vez de stream, chame `flags.refresh()` nele.

O nome da flag no serviço é o mesmo do código (`welcome_v2`). Se for diferente,
use `name: (flag) => 'app_$flag'`.

**Firebase Remote Config:**

```dart
final rc = FirebaseRemoteConfig.instance;
await rc.fetchAndActivate();

final flags = FlagAdapter(
  read: (flag) {
    final value = rc.getValue(flag);
    // valueStatic = não existe no console → usa o arquivo de ambiente
    return value.source == ValueSource.valueStatic ? null : value.asBool();
  },
  changes: rc.onConfigUpdated.asyncMap((_) => rc.activate()),
);
```

**Unleash:**

```dart
final unleash = UnleashClient(url: ..., clientKey: ..., appName: 'meu_app');

final flags = FlagAdapter(
  read: (flag) => unleash.clientState == ClientState.initializing
      ? null                      // ainda não carregou → arquivo de ambiente
      : unleash.isEnabled(flag),
);
unleash.on('update', (_) => flags.refresh());
await unleash.start();
```

**Sua própria API:**

```dart
var remote = <String, bool>{};
final flags = FlagAdapter(read: (flag) => remote[flag]);

Future<void> sync() async {
  remote = await minhaApi.buscarFlags();
  flags.refresh();
}
```

Depois é só passar ao Varia: `Varia(..., flags: flags)`. O valor remoto vence
o do arquivo de ambiente, e as mudanças chegam ao app na hora.

### Analytics: qual versão cada usuário viu

Para medir um rollout ou fazer um teste A/B você precisa saber qual versão
cada usuário recebeu de fato. Registre um observer:

```dart
Varia(
  ...,
  observers: [
    ExposureCallback((exposure) {
      FirebaseAnalytics.instance.logEvent(
        name: 'variant_exposure',
        parameters: exposure.toMap(),
        // {feature: checkout, variant: v2, reason: flag, flag: checkout_v2,
        //  environment: prd, app_version: 4.2.0}
      );
    }),
  ],
);
```

- A exposição é registrada quando o app **usa** a feature (`context.feature`,
  `FeatureBuilder`, `get`, `create`), não quando o painel ou o relatório só
  consultam.
- **Uma vez por feature e versão**: redesenhar a tela não repete; uma flag,
  override ou ambiente que troque a versão registra de novo. Feature desligada
  registra `variant: off`.
- Funciona com qualquer ferramenta (Amplitude, Mixpanel, PostHog, sua API).
  Para vários destinos, passe vários observers ou estenda `VariaObserver`.
- Um observer que lança erro nunca quebra a feature: o erro vai para o
  tratador de erros da zona.

### Versões com dependências (repositórios, services, controllers)

Se o construtor da versão recebe parâmetros, o Varia os pega do seu DI:

```dart
@Variant('v2', flag: 'frete_v2')
class FreteV2 extends RegraFrete {
  FreteV2(this.api);   // a api vem do get_it
  final FreteApi api;
}

Varia(..., locator: GetIt.I.get);   // ou Modular.get
```

Para controllers, que precisam de uma instância nova a cada tela, use
`varia.create<T>()` ou `context.createFeature<T>()` no `initState`.

### Uma versão que depende de outra feature

```dart
@Variant('v1', flag: 'pix', requires: {'checkout': ['v2', 'v3']})
```

O Pix só liga se o checkout ativo for v2 ou v3. Caso contrário fica desligado,
e o painel mostra o motivo.

### Versão mínima do app

```dart
@Variant('v3', flag: 'checkout_v3', minAppVersion: '4.3.0')
```

Mesmo com a flag ligada, a v3 não roda em quem ainda tem o app 4.2. Para isso,
passe `appVersion` ao criar o `Varia`.

### Escolhas do painel que sobrevivem ao reiniciar

```dart
final prefs = await SharedPreferences.getInstance();
Varia(
  ...,
  overrides: PersistentOverrideStore(
    json: prefs.getString('varia.overrides'),
    save: (json) => prefs.setString('varia.overrides', json),
  ),
);
```

### Extensão do VS Code: features e o app rodando

Instale a **varia** (`arvidev.varia`) pelo
[Visual Studio Marketplace](https://marketplace.visualstudio.com/items?itemName=arvidev.varia)
ou pela aba de extensões do VS Code (busque "varia"). Aparece um painel **Varia** na barra lateral com duas partes:

- **Features**: todas as features e versões do código, com status, flag e o
  que cada ambiente usa. Botão direito numa pasta de feature ou de versão →
  **Varia: New Variant…** faz o passo 7 sem terminal; num arquivo de versão
  antiga, **Varia: Fork into Newer Variant** faz o `fork`.
- **Running app**: aparece quando você roda o app em debug pelo VS Code
  (F5). Mostra, ao vivo, qual versão cada feature está usando e por quê, e o
  valor de cada flag. **Clique numa feature ou flag para forçar outra versão**
  no app rodando, sem abrir o painel de debug no celular.

A parte **Running app** não precisa de configuração: o `varia_flutter`
expõe o estado do app para o editor em builds de debug.

### Avisos no editor (plugin do analyzer)

Acrescente ao `analysis_options.yaml` **da raiz** do app:

```yaml
plugins:
  varia_lints: ^0.0.4
```

Reinicie o analisador (no VS Code: **Dart: Restart Analysis Server**). Os
avisos aparecem no editor e no `flutter analyze`:

| Regra | Avisa quando | Padrão |
|---|---|---|
| `varia_direct_variant_use` | Alguém cria uma versão direto (`CheckoutV1()`) em vez de pedir ao Varia. Aí ela não pode mais ser trocada por flag, ambiente ou painel. | ligada |
| `varia_variant_import` | Um arquivo de fora da feature importa uma versão. O resto do app deve importar só o contrato. | ligada |
| `varia_raw_flag_read` | Uma flag é lida direto do SDK (Firebase, Unleash, Flagsmith, GrowthBook, LaunchDarkly…) fora do `FlagAdapter`. | ligada |
| `varia_prefer_extends` | Uma versão usa `implements` no contrato em vez de `extends`. | opcional |

Para ligar a opcional:

```yaml
plugins:
  varia_lints:
    version: ^0.0.4
    diagnostics:
      varia_prefer_extends: true
```

**Correções rápidas** (lâmpada no editor, `Ctrl+.` / `Cmd+.`):

| Aviso | Correção |
|---|---|
| `varia_direct_variant_use` | Troca `CheckoutV1()` por `context.feature<CheckoutEntry>()` (quando há um `BuildContext` à mão, ou dentro de um `State`) ou `varia.get<CheckoutEntry>()` (quando há um `Varia` no escopo), acrescentando os imports. |
| `varia_prefer_extends` | Troca `implements CheckoutEntry` por `extends CheckoutEntry`. |

Código gerado (`*.g.dart`) e testes não são apontados. Editar uma versão já
publicada continua sendo papel do `varia check` (passo 9), porque depende do
histórico do git.

### Relatório: o que roda onde

```bash
dart run varia_cli:varia report
```

Gera `varia-report.html` com uma tabela por feature: **ambiente × versão do
app**, calculada com a mesma lógica que o app usa (pins, flags dos arquivos de
ambiente, `minAppVersion`, `requires`). Bom para publicar como artefato do CI
ou anexar numa release. Flags remotas não são conhecidas offline; o relatório
lista quais flags podem mudar cada feature.

### Duas branches criaram a mesma versão

Você e outra pessoa criaram a `v3` do checkout ao mesmo tempo. Quem fizer o
merge depois renomeia a sua:

```bash
dart run varia_cli:varia rename checkout v3 v4
dart run build_runner build
```

O comando renomeia de uma vez a pasta, os arquivos, a classe (`CheckoutV3` →
`CheckoutV4`), o id na anotação, a flag (`checkout_v3` → `checkout_v4`), os
imports que apontavam para ela e os arquivos de ambiente. As duas versões são
irmãs: a v4 não fica "em cima" da v3. Só funciona em versões `dev`, porque
versão publicada já tem usuários dependendo do id e da flag.

### Agentes de IA (MCP)

`varia mcp` é um servidor MCP: dá a um agente de IA (Claude Code, Cursor,
Copilot, Codex...) as ferramentas do Varia. O agente vê quais versões já foram
publicadas, cria a próxima em vez de editá-las (`varia_variant`,
`varia_fork`), roda a mesma verificação do CI (`varia_check`), busca neste
guia e troca versões e flags no app rodando. Instale o comando e registre no
agente:

```bash
dart pub global activate varia_cli
```

```json
{"mcpServers": {"varia": {"command": "varia", "args": ["mcp", "--project", "/caminho/do/app"]}}}
```

`varia init --skills` também escreve uma skill que ensina agentes a mudar o
código adicionando. Todas as ferramentas: [referência do servidor MCP](docs/mcp.pt-BR.md).

### App de exemplo

O [example](example) tem um checkout com v1/v2/v3, um Pix que exige checkout
v2+, um banner que liga e desliga e uma regra de frete com dependência do
get_it. Rode com `flutter run` dentro de `example/`.

---

## Referências

- **[Comandos do CLI](docs/cli.pt-BR.md)**: cada comando, opções e regras do `check`.
- **[Anotações e API](docs/referencia.pt-BR.md)**: todos os parâmetros de
  `@Feature`, `@Variant`, `Varia`, do arquivo de ambiente, dos widgets e dos
  provedores de flag.
- **[Servidor MCP](docs/mcp.pt-BR.md)**: as ferramentas do `varia mcp` para
  agentes de IA.
- Online, em páginas separadas: **[varia.arvidev.com/pt-BR](https://varia.arvidev.com/pt-BR/)**.

### Pacotes

| Pacote | O que faz |
|---|---|
| `varia` | Núcleo em Dart puro: anotações e decisão de qual versão roda. Já vem dentro do `varia_flutter`. |
| `varia_flutter` | `VariaScope`, `context.feature<T>()`, `FeatureBuilder`, painel de debug. |
| `varia_generator` | Gera `lib/varia.g.dart` a partir das anotações. |
| `varia_cli` | Comando `varia`: `init`, `status`, `variant`, `fork`, `rename`, `check`, `cleanup`, `report`, `mcp`. |
| `varia_lints` | Plugin do analyzer: avisos no editor. |
| `vscode/` | Extensão do VS Code (`arvidev.varia`): features, criação de versões e o app rodando. |

### Manutenção deste repositório

É um workspace do pub: `flutter pub get` na raiz resolve todos os pacotes. A
página de cada pacote no pub.dev e a documentação que o `varia mcp` serve são
geradas a partir do README em inglês, de `docs/` e de `skills/` por `dart run
tool/sync_readmes.dart`; o site (`website/`) por `dart run
tool/build_site.dart`. Edite sempre a fonte. Uma
versão nova sai com `tool/release.sh 0.0.4`, depois de ajustar a versão nos
`pubspec.yaml` e nos `CHANGELOG.md` dos pacotes.

### Por que isso existe

Trunk-based com feature flags resolve a maior parte da dor de manter vários
ambientes, mas na prática os times continuam **sobrescrevendo o código
antigo**, porque é o caminho mais fácil, e aí nada pode ser desligado. No
mobile é pior: o binário fica meses no celular do usuário, não existe rollback
e a loja leva dias para aprovar. O Varia torna o jeito certo o mais fácil e faz
o jeito errado falhar no CI.

## Roadmap

- A extensão do VS Code no Open VSX (Cursor, Windsurf, VSCodium).

## Licença

MIT
