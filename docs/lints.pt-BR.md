# Plugin do analyzer: referência (varia_lints)

> 🇺🇸 [English](lints.md)

Plugin do analyzer para o [Varia](https://github.com/arvidev/varia#readme):
avisos no editor e no `flutter analyze` quando o código contorna as versões
das features.

```yaml
# analysis_options.yaml na raiz do app
plugins:
  varia_lints:
    version: ^0.0.6
    diagnostics:
      varia_prefer_extends: true   # opcional
```

| Regra | Avisa quando | Padrão |
|---|---|---|
| `varia_direct_variant_use` | Uma versão é criada direto (`CheckoutV1()`). | ligada |
| `varia_variant_import` | Um arquivo de fora da feature importa uma versão. | ligada |
| `varia_raw_flag_read` | Uma flag é lida direto do SDK de flags, fora de um `FlagAdapter`. | ligada |
| `varia_prefer_extends` | Uma versão usa `implements` no contrato em vez de `extends`. | opcional |

**Correções rápidas** (a lâmpada do editor, `Ctrl+.` / `Cmd+.`):

| Aviso | Correção |
|---|---|
| `varia_direct_variant_use` | Troca `CheckoutV1()` por `context.feature<CheckoutEntry>()` (quando há um `BuildContext` por perto, ou dentro de um `State`) ou por `varia.get<CheckoutEntry>()` (quando há um `Varia` no escopo), já com os imports. |
| `varia_prefer_extends` | Troca `implements CheckoutEntry` por `extends CheckoutEntry`. |

Arquivos gerados (`*.g.dart`) e testes são ignorados. Reinicie o analysis
server depois de mudar a seção `plugins`.

## Exemplo

```yaml
# analysis_options.yaml (raiz do app)
plugins:
  varia_lints: ^0.0.6
```

```dart
import 'features/checkout/v1/checkout_v1.dart';
//     ^ aviso: varia_variant_import

final screen = CheckoutV1();
//             ^ aviso: varia_direct_variant_use

final on = remoteConfig.getBool('new_checkout');
//                      ^ aviso: varia_raw_flag_read
```

Correção: importe o contrato e peça ao Varia, `context.feature<CheckoutEntry>()`,
e leia flags só pelo `FlagAdapter`.
