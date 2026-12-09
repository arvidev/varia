// Minimal Flutter app. A complete one (checkout v1/v2/v3, Pix, environments,
// generated registry) lives in the repository's example/ folder.
// Material moved to package:material_ui in Flutter 3.47; kept for older SDKs.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia_flutter/varia_flutter.dart';

abstract class Welcome {
  Widget build(BuildContext context);
}

class WelcomeV1 extends Welcome {
  @override
  Widget build(BuildContext context) => const Text('Welcome!');
}

class WelcomeV2 extends Welcome {
  @override
  Widget build(BuildContext context) => const Text('Good to see you again!');
}

void main() {
  // With varia_generator this list is `variaFeatures` from lib/varia.g.dart.
  final varia = Varia(
    features: [
      FeatureDefinition<Welcome>('welcome', variants: [
        VariantDefinition('v1', (_) => WelcomeV1(), isDefault: true),
        VariantDefinition('v2', (_) => WelcomeV2(), flag: 'welcome_v2'),
      ]),
    ],
    environment: VariaEnvironment.parse('name: dev\nflags: {welcome_v2: true}'),
  );

  runApp(VariaScope(
    varia: varia,
    child: MaterialApp(
      // Handle on the right edge that opens the debug panel.
      builder: (context, child) => VariaDebugOverlay(child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(child: context.feature<Welcome>().build(context)),
        ),
      ),
    ),
  ));
}
