# Gerador: referência (varia_generator)

> 🇺🇸 [English](generator.md)

Gerador do `build_runner` para o [Varia](https://github.com/arvidev/varia#readme).
Ele lê todo `@Feature` e `@Variant` do seu pacote e escreve
`lib/varia.g.dart` com `variaFeatures`, a lista que você passa para o `Varia`.

```yaml
dev_dependencies:
  build_runner: any
  varia_generator: ^0.0.6
```

```bash
dart run build_runner build
```

```dart
final varia = Varia(features: variaFeatures, locator: GetIt.I.get);
```

- As versões ficam em ordem natural (`v2` antes de `v10`); entre as que têm a
  flag ligada, vence a mais nova.
- Parâmetros obrigatórios do construtor vêm do `locator`
  (`(get) => CheckoutV2(get(), get())`), então as versões podem receber
  repositórios e services do get_it, do modular ou de qualquer container.
- Os erros aparecem na hora do build: uma versão que não implementa nenhuma
  feature ou implementa duas, ids repetidos, mais de uma versão padrão.

Rode de novo sempre que criar, renomear ou apagar uma versão.

Ele também escreve **`lib/varia.manifest.json`**: todas as features e versões
com os valores das anotações já resolvidos pelo analyzer, então ids, flags e
versões podem vir de constantes (`@Variant(kV2, flag: Flags.v2)`), mais um
resumo (digest) das fontes. O `varia_cli` e a extensão do VS Code leem esse
arquivo; quando as fontes mudam e o resumo não bate mais, eles avisam até o
`build_runner` rodar de novo. **Commite junto com o `lib/varia.g.dart`.**

**Builds de release.** No `lib/varia.g.dart`, as versões ainda em `dev` e as
`deprecated` que não são a padrão ficam dentro de um `if` constante: o build de
release as remove na compilação, debug e profile mantêm.
`--dart-define=VARIA_INCLUDE_DEV=true` (e `VARIA_INCLUDE_RETIRED=true`) mantém
num build de release, para o QA. Para manter todas:

```yaml
# build.yaml do app
targets:
  $default:
    builders:
      varia_generator:registry:
        options:
          release_filter: false
```

O manifesto também leva `owner`, `ticket`, `created` e `expires` de cada
versão, e versões que estendem outra versão (feitas pelo auto variant)
pertencem à feature dela.

## Exemplo

```yaml
# pubspec.yaml
dependencies:
  varia_flutter: ^0.0.6
dev_dependencies:
  build_runner: any
  varia_generator: ^0.0.6
```

```dart
// lib/features/welcome/welcome.dart
@Feature('welcome')
abstract class Welcome {
  Widget build(BuildContext context);
}

// lib/features/welcome/v2/welcome_v2.dart
@Variant('v2', flag: 'welcome_v2')
class WelcomeV2 extends Welcome {
  WelcomeV2(this.api); // vem do locator (get_it, modular...)
  final GreetingApi api;
  ...
}
```

```bash
dart run build_runner build
```

O `lib/varia.g.dart` gerado:

```dart
final List<FeatureDefinition<Object>> variaFeatures = [
  FeatureDefinition<i0.Welcome>(
    'welcome',
    variants: [
      VariantDefinition('v1', (_) => i1.WelcomeV1(), isDefault: true, status: VariantStatus.live),
      VariantDefinition('v2', (get) => i2.WelcomeV2(get()), flag: 'welcome_v2', status: VariantStatus.dev),
    ],
  ),
];
```

Passe para o Varia: `Varia(features: variaFeatures, locator: GetIt.I.get)`.
