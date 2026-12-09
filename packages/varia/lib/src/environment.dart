import 'package:yaml/yaml.dart';

import 'definitions.dart';

/// What an environment says about one feature.
sealed class Pin {
  const Pin();

  static Pin parse(String value) => switch (value.trim()) {
        FeatureDefinition.autoId => const AutoPin(),
        FeatureDefinition.offId => const OffPin(),
        final id => VariantPin(id),
      };
}

/// Let flags (and the default) decide.
class AutoPin extends Pin {
  const AutoPin();
  @override
  String toString() => FeatureDefinition.autoId;
}

/// Feature turned off in this environment.
class OffPin extends Pin {
  const OffPin();
  @override
  String toString() => FeatureDefinition.offId;
}

/// Always use [variantId] in this environment.
class VariantPin extends Pin {
  const VariantPin(this.variantId);
  final String variantId;
  @override
  String toString() => variantId;
}

/// An environment "lockfile": which variant each feature uses, plus static
/// flag values. Usually loaded from `varia/environments/<name>.yaml`:
///
/// ```yaml
/// name: prd
/// features:
///   checkout: auto      # flags decide
///   promo_banner: off   # turned off
///   pix: v1             # pinned
/// flags:
///   checkout_v2: false
/// ```
class VariaEnvironment {
  const VariaEnvironment({
    required this.name,
    this.pins = const {},
    this.flags = const {},
  });

  factory VariaEnvironment.parse(String yamlSource, {String? fallbackName}) {
    final Object? doc = loadYaml(yamlSource);
    if (doc != null && doc is! YamlMap) {
      throw const FormatException('Environment file must be a YAML map');
    }
    final map = (doc as YamlMap?) ?? YamlMap();
    final name = map['name']?.toString() ?? fallbackName;
    if (name == null) {
      throw const FormatException('Environment file has no "name"');
    }
    final pins = <String, Pin>{};
    final features = map['features'];
    if (features is YamlMap) {
      for (final entry in features.entries) {
        // YAML turns a bare `off` into false.
        final raw = entry.value == false ? FeatureDefinition.offId : entry.value;
        pins[entry.key.toString()] = Pin.parse(raw.toString());
      }
    } else if (features != null) {
      throw const FormatException('"features" must be a map');
    }
    final flags = <String, bool>{};
    final rawFlags = map['flags'];
    if (rawFlags is YamlMap) {
      for (final entry in rawFlags.entries) {
        final value = entry.value;
        if (value is! bool) {
          throw FormatException('Flag "${entry.key}" must be true or false');
        }
        flags[entry.key.toString()] = value;
      }
    } else if (rawFlags != null) {
      throw const FormatException('"flags" must be a map');
    }
    return VariaEnvironment(name: name, pins: pins, flags: flags);
  }

  final String name;
  final Map<String, Pin> pins;
  final Map<String, bool> flags;

  Pin pinFor(String featureId) => pins[featureId] ?? const AutoPin();
}
