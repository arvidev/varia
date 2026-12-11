# Referência: anotações, ambientes e API

> 🇺🇸 [English](reference.md)

Todos os parâmetros que você pode usar. Para os comandos do terminal, veja a
[referência do CLI](cli.pt-BR.md).

- [`@Feature`](#feature)
- [`@Variant`](#variant)
- [`VariantStatus`](#variantstatus)
- [Arquivo de ambiente (`varia/environments/*.yaml`)](#arquivo-de-ambiente)
- [`Varia` (a instância)](#varia)
- [Como a versão é escolhida](#como-a-versão-é-escolhida)
- [Flutter: `VariaScope`, `context`, widgets, painel](#flutter)
- [Flags remotas: `FlagAdapter`](#flags-remotas-flagadapter)
- [Overrides](#overrides)

---

## `@Feature`

Vai na classe abstrata que define o contrato.

```dart
@Feature('checkout', description: 'Fluxo de checkout')
abstract class CheckoutEntry {
  Widget buildScreen(BuildContext context, Cart cart);
}
```

| Parâmetro | Tipo | Obrigatório | O que faz |
|---|---|---|---|
| `id` (1º, posicional) | `String` | sim | Nome estável da feature. É o que aparece nos ambientes (`checkout: v1`), no painel e no CLI. Não mude depois de publicado. |
| `description` | `String?` | não | Texto exibido no painel de debug, no `varia status` e na extensão. |
| `owner` | `String?` | não | Time ou pessoa dona da feature, como `'pagamentos'`. Versões sem `owner` são dela. |

Regras: o `id` é único no app, e cada contrato tem uma `@Feature` só.

Use **`abstract class`** e faça as versões com **`extends`**. Assim o contrato
pode ganhar métodos com implementação padrão sem editar versões publicadas.
`implements` e `abstract interface class` também funcionam, mas aí qualquer
método novo no contrato obriga a editar todas as versões. Para mudanças
incompatíveis, veja
[quando o contrato muda](../README.pt-BR.md#quando-o-contrato-muda).

---

## `@Variant`

Vai em cada classe que estende o contrato. Cada uma é uma versão da feature.

```dart
@Variant(
  'v2',
  flag: 'checkout_v2',
  minAppVersion: '4.2.0',
  status: VariantStatus.rollout,
  requires: {'auth': ['v2', 'v3']},
  description: 'Checkout em uma página',
)
class CheckoutV2 extends CheckoutEntry { ... }
```

| Parâmetro | Tipo | Padrão | O que faz |
|---|---|---|---|
| `id` (1º, posicional) | `String` | - | Id da versão dentro da feature: `v1`, `v2`… Os ids `auto` e `off` são reservados. A ordem natural (`v2` < `v10`) define qual é a mais nova. |
| `flag` | `String?` | sem flag | Nome da flag que liga esta versão. Se várias versões têm a flag ligada, **vence a mais nova**. Sem flag, a versão só roda como padrão, por pin no ambiente ou por override. |
| `minAppVersion` | `String?` | sem limite | Menor versão do app (inclusive) que pode rodar esta versão. Ex.: `'4.2.0'`. |
| `maxAppVersion` | `String?` | sem limite | A partir desta versão do app (exclusive) esta versão não roda mais. |
| `isDefault` | `bool` | `false` | Versão usada quando nada mais escolhe uma. **No máximo uma por feature.** Se nenhuma versão é padrão, a feature fica **desligada** até uma flag, pin ou override ligá-la. |
| `status` | `VariantStatus` | `dev` | Fase do ciclo de vida (ver abaixo). Qualquer status diferente de `dev` torna a versão **protegida** pelo `varia check`. |
| `requires` | `Map<String, List<String>>` | `{}` | Outras features que esta versão precisa. `{'checkout': ['v2', 'v3']}` = só roda se o checkout ativo for v2 ou v3. `['*']` = aceita qualquer versão ligada. Se o requisito falha, esta versão é pulada. |
| `description` | `String?` | - | Texto livre. |
| `owner` | `String?` | o da feature | Quem é dono desta versão. |
| `ticket` | `String?` | - | O ticket da mudança, como `'PAY-123'`; vira link com o `ticket_url` do `varia.yaml`. O `varia variant` tira do nome do branch. |
| `created` | `String?` | primeiro commit do arquivo | Quando foi criada, `aaaa-mm-dd`. O `varia variant` e o auto variant preenchem. |
| `expires` | `String?` | `created` + `default_lifetime` | Quando deve ser a padrão ou sair, `aaaa-mm-dd`. O `varia check` avisa depois disso (ou falha, com `expired: fail`). |

Datas fora do formato `aaaa-mm-dd` fazem o build falhar.

**Builds de release** deixam de fora versões em `dev` e as `deprecated` que
não são a padrão (veja [o que vai no build de release](../README.pt-BR.md#o-que-vai-no-build-de-release)).

**Construtor:** a classe precisa de um construtor sem nome. Os parâmetros
obrigatórios dele são preenchidos pelo `locator` (get_it, modular…). Veja
[`Varia`](#varia).

---

## `VariantStatus`

| Valor | Significa | Protegida pelo `check`? |
|---|---|---|
| `dev` | Em construção, ainda não foi para usuários. Pode editar à vontade. | não |
| `rollout` | Publicada para parte dos usuários (flag ligando aos poucos). | sim |
| `live` | Publicada para todos em algum ambiente. | sim |
| `deprecated` | Substituída por uma mais nova; vai ser apagada. | sim, mas pode ser apagada quando não está fixada nem importada |

Mudar só o `status` na anotação é sempre permitido. É assim que a versão
avança no ciclo: `dev → rollout → live → deprecated → apagada`.

---

## Arquivo de ambiente

`varia/environments/<nome>.yaml`, um por ambiente (dev, stg, prd…).

```yaml
name: prd

features:
  checkout: v1        # fixa a v1
  pix: auto           # as flags decidem
  promo_banner: off   # desligada

flags:
  checkout_v2: false  # valor fixo deste ambiente
  pix: true
```

| Campo | O que faz |
|---|---|
| `name` | Nome do ambiente (aparece no painel). Se faltar, usa o nome do arquivo. |
| `features.<id>: auto` | As flags decidem. É o mesmo que não listar a feature. |
| `features.<id>: off` | Feature desligada neste ambiente. |
| `features.<id>: v2` | Fixa a versão (**pin**). Ainda respeita `minAppVersion`/`maxAppVersion` e `requires`; se não puder rodar, cai na padrão. |
| `flags.<nome>: true/false` | Valor da flag neste ambiente. **O valor remoto (`FlagAdapter`) vence**; este valor vale quando o remoto não tem a flag. |

Qual arquivo carregar é decisão do app. No exemplo:
`--dart-define=VARIA_ENV=prd`.

---

## `Varia`

A instância que decide tudo. Crie uma no início do app.

```dart
final varia = Varia(
  features: variaFeatures,                     // gerado em lib/varia.g.dart
  environment: VariaEnvironment.parse(yaml),   // arquivo do ambiente
  appVersion: '4.2.0',                         // package_info_plus
  flags: FlagAdapter(read: ...),               // seu serviço de flags
  overrides: PersistentOverrideStore(...),     // escolhas do painel
  locator: GetIt.I.get,                        // dependências dos construtores
);
```

| Parâmetro | Padrão | O que faz |
|---|---|---|
| `features` | obrigatório | Lista de features. Use `variaFeatures` do arquivo gerado. |
| `environment` | ambiente vazio (`default`) | O ambiente carregado. Pode ser trocado depois: `varia.environment = ...`. |
| `appVersion` | desconhecida | Versão do app. **Se desconhecida, só rodam versões sem `minAppVersion`/`maxAppVersion`.** |
| `flags` | `MapFlagProvider()` vazio | De onde vêm as flags remotas (normalmente um `FlagAdapter`). |
| `overrides` | `InMemoryOverrideStore()` | Onde ficam as escolhas do painel. |
| `observers` | nenhum | Recebem as exposições (qual versão cada feature usou), por exemplo para analytics. |
| `locator` | nenhum | Função que entrega dependências: `GetIt.I.get`, `Modular.get`. Necessário se alguma versão tem parâmetros no construtor. |

| Método | O que faz |
|---|---|
| `get<T>()` | A versão ativa da feature `T`. Uma instância por versão, reaproveitada. Erro se a feature estiver desligada. Use para telas, regras, services. |
| `maybeGet<T>()` | Igual, mas retorna `null` se desligada. |
| `create<T>()` | **Instância nova** a cada chamada. Use para controllers e blocs. |
| `maybeCreate<T>()` | Igual, mas `null` se desligada. |
| `resolutionOf<T>()` / `resolve('id')` | Qual versão foi escolhida, por quê (`override`, `environment`, `flag`, `fallback`) e o trace completo. |
| `isEnabled('flag')` | Valor efetivo de uma flag. |
| `flagState('flag')` | Valor e origem: `override`, `provider`, `environment` ou `none`. |
| `validate()` | Lista problemas de configuração (pin de versão inexistente, `requires` quebrado). |
| `allFlags` | Todas as flags declaradas. |

Para o seu DI entregar a versão ativa sem o resto do app conhecer o Varia:

```dart
getIt.registerFactory<PagamentoController>(() => varia.create<PagamentoController>());
```

---

## Observers (analytics)

| API | O que faz |
|---|---|
| `Varia(observers: [...])` | Recebe eventos, por exemplo para registrar exposições no analytics. |
| `ExposureCallback((Exposure e) {...})` | Observer a partir de uma função. |
| `VariaObserver` | Classe base; sobrescreva `onExposure`. |
| `Exposure` | `featureId`, `variantId` (null = desligada), `reason`, `flag`, `environment`, `appVersion`, `isOff`, `toMap()` (mapa simples para `logEvent`). |

A exposição é registrada quando a feature é **usada** (`get`, `maybeGet`,
`create`, `maybeCreate`, `context.feature`, `FeatureBuilder`), uma vez por
feature e versão; trocar de versão registra de novo. Erros lançados por um
observer vão para o tratador de erros da zona e nunca quebram a feature.

---

## Como a versão é escolhida

Para cada feature, vale a primeira regra que se aplica:

1. **Override** do painel de debug. Ignora versão do app e `requires`.
2. **Pin do ambiente**: `off` desliga; `v2` fixa (se a v2 puder rodar).
3. **Flags**: da versão mais nova para a mais antiga, a primeira com flag
   ligada, versão do app compatível e `requires` atendido.
4. **Padrão** (`isDefault: true`), se o `requires` dela for atendido.
5. Senão, a feature fica **desligada**.

Valor de cada flag: **override → provedor remoto → `flags:` do ambiente →
`false`**.

Cada decisão tem um **trace** explicando o porquê, visível no painel.

---

## Flutter

### `VariaScope`

Coloque acima do `MaterialApp`. Faz os widgets reconstruírem quando flags,
overrides ou ambiente mudam.

```dart
runApp(VariaScope(varia: varia, child: const MyApp()));
```

### Extensões no `BuildContext`

| Chamada | O que faz |
|---|---|
| `context.feature<T>()` | Versão ativa de `T` (reconstrói quando muda). Erro se desligada. |
| `context.maybeFeature<T>()` | Igual, ou `null` se desligada. |
| `context.createFeature<T>()` | Instância nova (controllers). Chame no `initState`, não no `build`. |
| `context.flag('nome')` | Valor efetivo de uma flag. |
| `context.varia` | A instância `Varia`. |

### Widgets

| Widget | Parâmetros | O que faz |
|---|---|---|
| `FeatureBuilder<T>` | `builder: (context, feature)`, `off:` (opcional) | Constrói com a versão ativa; mostra `off` (ou nada) se a feature estiver desligada. |
| `FlagBuilder` | `flag:`, `builder: (context, ligada)` | Constrói conforme uma flag. |
| `VariaDebugOverlay` | `child`, `enabled` (padrão: fora de release) | Puxador na borda direita que abre o painel. Coloque no `MaterialApp.builder`. |
| `VariaDebugPanel` | `onClose` (opcional) | O painel em si, se quiser abrir por uma rota sua. |

```dart
MaterialApp(
  builder: (context, child) => VariaDebugOverlay(child: child!),
)
```

### O painel de debug

<p>
  <img src="images/app-home.png" width="260" alt="App com o puxador do painel na borda direita">
  <img src="images/debug-panel.png" width="260" alt="Painel com features e flags">
  <img src="images/debug-panel-override.png" width="260" alt="Checkout forçado na v1 e Pix desligado com o motivo">
</p>

1. **App**: o puxador fica na borda direita.
2. **Painel**: ambiente, versão do app e, para cada feature, a versão ativa e o
   motivo (`flag`, `fallback`, `override`…). Embaixo, cada flag com valor e
   origem e os botões `auto`/`on`/`off`.
3. **Feature aberta**: escolha `auto`, uma versão ou `off`. No print, o
   checkout foi forçado para a v1 e o Pix desligou sozinho, porque exige
   checkout v2 ou v3; o trace mostra o motivo. **Reset** desfaz tudo.

Em builds de release o painel fica escondido. Para um flavor de QA:
`VariaDebugOverlay(enabled: true, ...)`.

---

## Flags remotas: `FlagAdapter`

O Varia não traz pacote para cada serviço de flags. O `FlagAdapter` conecta
**qualquer** um (Firebase Remote Config, Unleash, Flagsmith, GrowthBook,
LaunchDarkly, API própria). Receitas prontas no
[README](../README.pt-BR.md#flags-remotas-qualquer-serviço).

```dart
final flags = FlagAdapter(
  read: (flag) => meuServico.valor(flag),   // bool?, null = "não sei"
  changes: meuServico.quandoMudar,          // Stream opcional
  name: (flag) => 'app_$flag',              // opcional
);
```

| Parâmetro | Obrigatório | O que faz |
|---|---|---|
| `read` | sim | Recebe o nome da flag e devolve `true`, `false` ou `null`. **`null`** significa que o serviço não tem valor; aí vale o `flags:` do arquivo de ambiente. |
| `changes` | não | Stream que avisa quando os valores mudaram. Cada evento faz o Varia reavaliar todas as features e redesenhar a tela. |
| `name` | não | Converte o nome da flag do código para o nome no serviço. Padrão: o mesmo nome. |

| Método | O que faz |
|---|---|
| `refresh()` | Avisa o Varia que os valores mudaram. Use em serviços que avisam por callback em vez de stream. |
| `dispose()` | Para de ouvir o `changes`. |

Outras opções no núcleo:

| Classe | Uso |
|---|---|
| `MapFlagProvider` | Valores em memória (testes, demos). `set('flag', true)` muda na hora. |
| `CompositeFlagProvider([a, b])` | Junta vários: o primeiro que tiver valor responde. |
| `FlagProvider` | Classe base, se quiser escrever o seu do zero: implemente `valueOf` e chame `notifyListeners()` quando mudar. |

---

## Integração com editores (`ext.varia.*`)

Em builds de debug e profile, o `VariaScope` registra extensões de serviço da
VM do Dart, usadas pela extensão do VS Code para mostrar e controlar o app
rodando. Você não precisa chamar nada; ficam desligadas em release.

| Método | Parâmetros | O que faz |
|---|---|---|
| `ext.varia.getState` | - | Ambiente, versão do app, cada feature (versão ativa, motivo, trace, override) e cada flag (valor, origem, override). |
| `ext.varia.setVariantOverride` | `feature`, `variant` (`''` limpa, `off` desliga) | Força uma versão no app rodando. |
| `ext.varia.setFlagOverride` | `flag`, `value` (`true`, `false` ou `''`) | Força uma flag. |
| `ext.varia.clearOverrides` | - | Remove todos os overrides. |

---

## Overrides

| Classe | O que faz |
|---|---|
| `InMemoryOverrideStore` | Padrão. Some ao reiniciar o app. |
| `PersistentOverrideStore(json:, save:)` | Sobrevive a reinícios. Você entrega o JSON salvo e uma função para salvar. |

```dart
final prefs = await SharedPreferences.getInstance();
PersistentOverrideStore(
  json: prefs.getString('varia.overrides'),
  save: (json) => prefs.setString('varia.overrides', json),
);
```
