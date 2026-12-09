// ignore_for_file: avoid_print
// Pure Dart example: `dart run example/varia_example.dart`.
//
// In an app you declare features with @Feature/@Variant and let
// varia_generator build the list; here it is written by hand.
import 'package:varia/varia.dart';

/// The contract: what the feature does.
abstract class Greeting {
  String text();
}

class GreetingV1 extends Greeting {
  @override
  String text() => 'Welcome!';
}

class GreetingV2 extends Greeting {
  @override
  String text() => 'Good to see you again!';
}

final features = [
  FeatureDefinition<Greeting>('greeting', variants: [
    VariantDefinition('v1', (_) => GreetingV1(),
        isDefault: true, status: VariantStatus.live),
    VariantDefinition('v2', (_) => GreetingV2(),
        flag: 'greeting_v2', minAppVersion: '1.1.0'),
  ]),
];

void main() {
  final remote = <String, bool>{};
  final varia = Varia(
    features: features,
    environment: VariaEnvironment.parse('''
name: prd
flags:
  greeting_v2: false
'''),
    appVersion: '1.2.0',
    // Any flag service plugs in here (Firebase, Unleash, your API...).
    flags: FlagAdapter(read: (flag) => remote[flag]),
  );

  print(varia.get<Greeting>().text()); // Welcome! (v2's flag is off)

  remote['greeting_v2'] = true;
  (varia.flags as FlagAdapter).refresh();
  print(varia.get<Greeting>().text()); // Good to see you again!
  print(varia.resolutionOf<Greeting>()); // greeting → v2 (flag): ...

  varia.overrides.setVariant('greeting', 'v1'); // what the debug panel does
  print(varia.get<Greeting>().text()); // Welcome!
}
