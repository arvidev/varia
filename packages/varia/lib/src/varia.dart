import 'dart:async';

import 'definitions.dart';
import 'environment.dart';
import 'flags.dart';
import 'listenable.dart';
import 'observer.dart';
import 'overrides.dart';
import 'resolution.dart';
import 'version.dart';

/// Resolves which variant of each feature is active.
///
/// Order, for each feature:
/// 1. **Override** (debug panel): wins over everything.
/// 2. **Environment pin**: `off` or a fixed variant id.
/// 3. **Flags**: the newest variant whose flag is on, that supports the
///    current app version and whose `requires` are met.
/// 4. **Default** variant (if any, and if its `requires` are met), else off.
///
/// Flag values: override → [FlagProvider] → environment `flags:` → false.
class Varia with VariaListenable {
  Varia({
    required List<FeatureDefinition> features,
    VariaEnvironment environment = const VariaEnvironment(name: 'default'),
    String? appVersion,
    FlagProvider? flags,
    OverrideStore? overrides,
    VariaLocator? locator,
    List<VariaObserver> observers = const [],
  })  : _environment = environment,
        observers = List.unmodifiable(observers),
        _locator = locator,
        appVersion = AppVersion.tryParse(appVersion),
        flags = flags ?? MapFlagProvider(),
        overrides = overrides ?? InMemoryOverrideStore() {
    for (final feature in features) {
      if (_byId.containsKey(feature.id)) {
        throw ArgumentError('Feature "${feature.id}" registered twice');
      }
      _byId[feature.id] = feature;
      // Features typed as Object (tools, reports) are resolved by id only.
      if (feature.type == Object) continue;
      if (_byType.containsKey(feature.type)) {
        throw ArgumentError('Type ${feature.type} is used by two features');
      }
      _byType[feature.type] = feature;
    }
    this.flags.addListener(_changed);
    this.overrides.addListener(_changed);
  }

  final Map<String, FeatureDefinition> _byId = {};
  final Map<Type, FeatureDefinition> _byType = {};
  final Map<String, Resolution> _resolutions = {};
  final Map<String, Object> _instances = {};

  /// Last exposure reported per feature (variant id, or 'off').
  final Map<String, String> _exposed = {};

  /// Receive exposures (which variant each feature used), e.g. for analytics.
  final List<VariaObserver> observers;

  final AppVersion? appVersion;
  final VariaLocator? _locator;
  final FlagProvider flags;
  final OverrideStore overrides;

  VariaEnvironment _environment;
  VariaEnvironment get environment => _environment;
  set environment(VariaEnvironment value) {
    _environment = value;
    _changed();
  }

  Iterable<FeatureDefinition> get features => _byId.values;

  FeatureDefinition feature(String id) =>
      _byId[id] ?? (throw StateError('Unknown feature "$id"'));

  FeatureDefinition<T> featureOf<T extends Object>() {
    final feature = _byType[T];
    if (feature == null) {
      throw StateError('No feature registered for type $T. '
          'Did you run build_runner and pass the generated features to Varia?');
    }
    return feature as FeatureDefinition<T>;
  }

  /// The active implementation of feature [T], created once per variant and
  /// reused (good for screens, services, rules). Throws if the feature is off;
  /// use [maybeGet] for features that can be turned off.
  ///
  /// For objects with their own lifecycle (controllers, blocs) use [create].
  T get<T extends Object>() => _orThrow<T>(maybeGet<T>());

  /// Like [get], but `null` when the feature is off.
  T? maybeGet<T extends Object>() {
    final variant = _activeVariant<T>(expose: true);
    if (variant == null) return null;
    return _instances.putIfAbsent(
      '${featureOf<T>().id}/${variant.id}',
      () => variant.create(_get),
    ) as T;
  }

  /// A **new** instance of the active variant of [T] on every call. Use it
  /// for controllers and blocs, or register it in your DI container:
  ///
  /// ```dart
  /// getIt.registerFactory<PaymentController>(
  ///     () => varia.create<PaymentController>());
  /// ```
  T create<T extends Object>() => _orThrow<T>(maybeCreate<T>());

  /// Like [create], but `null` when the feature is off.
  T? maybeCreate<T extends Object>() =>
      _activeVariant<T>(expose: true)?.create(_get);

  VariantDefinition<T>? _activeVariant<T extends Object>({bool expose = false}) {
    final feature = featureOf<T>();
    final resolution = resolve(feature.id);
    final variantId = resolution.variantId;
    final variant = variantId == null ? null : feature.variant(variantId);
    if (expose) _expose(resolution, variant?.flag);
    return variant;
  }

  /// Reports an exposure once per feature and variant (see [VariaObserver]).
  void _expose(Resolution resolution, String? flag) {
    if (observers.isEmpty) return;
    final key = resolution.variantId ?? FeatureDefinition.offId;
    if (_exposed[resolution.featureId] == key) return;
    _exposed[resolution.featureId] = key;
    final exposure = Exposure(
      featureId: resolution.featureId,
      variantId: resolution.variantId,
      reason: resolution.reason,
      flag: flag,
      environment: _environment.name,
      appVersion: appVersion?.toString(),
    );
    for (final observer in observers) {
      try {
        observer.onExposure(exposure);
      } on Object catch (error, stack) {
        // An analytics failure must never break the feature itself.
        Zone.current.handleUncaughtError(error, stack);
      }
    }
  }

  T _orThrow<T extends Object>(T? value) {
    if (value != null) return value;
    throw StateError('Feature "${featureOf<T>().id}" is off. '
        'Use maybeGet<$T>()/maybeCreate<$T>() or FeatureBuilder.');
  }

  T _get<T extends Object>() {
    final locator = _locator;
    if (locator == null) {
      throw StateError('A variant needs a $T but Varia has no locator. '
          'Pass one, e.g. Varia(locator: GetIt.I.get).');
    }
    return locator<T>();
  }

  Resolution resolutionOf<T extends Object>() => resolve(featureOf<T>().id);

  /// Resolves a feature by id, with a trace explaining the decision.
  Resolution resolve(String featureId) {
    final cached = _resolutions[featureId];
    if (cached != null) return cached;
    return _resolutions[featureId] = _resolve(feature(featureId), {});
  }

  bool isEnabled(String flag) => flagState(flag).$1;

  /// Effective value of [flag] and where it came from.
  (bool, FlagSource) flagState(String flag) {
    final override = overrides.flag(flag);
    if (override != null) return (override, FlagSource.override);
    final remote = flags.valueOf(flag);
    if (remote != null) return (remote, FlagSource.provider);
    final local = _environment.flags[flag];
    if (local != null) return (local, FlagSource.environment);
    return (false, FlagSource.none);
  }

  /// Every flag declared by any variant.
  List<String> get allFlags =>
      {for (final feature in features) ...feature.flags}.toList()..sort();

  /// Configuration problems (unknown pins, broken requirements...).
  List<String> validate() {
    final issues = <String>[];
    _environment.pins.forEach((featureId, pin) {
      final feature = _byId[featureId];
      if (feature == null) {
        issues.add('Environment "${_environment.name}" pins unknown feature '
            '"$featureId"');
      } else if (pin is VariantPin && feature.variant(pin.variantId) == null) {
        issues.add('Environment "${_environment.name}" pins unknown variant '
            '"$featureId@${pin.variantId}"');
      }
    });
    for (final feature in features) {
      for (final variant in feature.variants) {
        variant.requires.forEach((requiredId, allowed) {
          final required = _byId[requiredId];
          if (required == null) {
            issues.add('${feature.id}@${variant.id} requires unknown feature '
                '"$requiredId"');
            return;
          }
          for (final id in allowed) {
            if (id != '*' && required.variant(id) == null) {
              issues.add('${feature.id}@${variant.id} requires unknown '
                  'variant "$requiredId@$id"');
            }
          }
        });
      }
    }
    return issues;
  }

  void dispose() {
    flags.removeListener(_changed);
    overrides.removeListener(_changed);
  }

  void _changed() {
    _resolutions.clear();
    notifyListeners();
  }

  Resolution _resolve(FeatureDefinition feature, Set<String> visiting) {
    final trace = <String>[];
    Resolution result(String? variantId, ResolutionReason reason) =>
        Resolution(
          featureId: feature.id,
          variantId: variantId,
          reason: reason,
          trace: List.unmodifiable(trace),
        );

    if (!visiting.add(feature.id)) {
      trace.add('dependency cycle through "${feature.id}"');
      return result(null, ResolutionReason.fallback);
    }
    try {
      // 1. Local override.
      final override = overrides.variantFor(feature.id);
      if (override == FeatureDefinition.offId) {
        trace.add('turned off by override');
        return result(null, ResolutionReason.override);
      }
      if (override != null) {
        if (feature.variant(override) != null) {
          trace.add('overridden to $override');
          return result(override, ResolutionReason.override);
        }
        trace.add('ignored override to unknown variant "$override"');
      }

      // 2. Environment pin.
      final pin = _environment.pinFor(feature.id);
      switch (pin) {
        case OffPin():
          trace.add('turned off by environment "${_environment.name}"');
          return result(null, ResolutionReason.environment);
        case VariantPin(:final variantId):
          final variant = feature.variant(variantId);
          if (variant == null) {
            trace.add('environment pins unknown variant "$variantId"');
          } else {
            final problem = _ineligibility(variant, visiting);
            if (problem == null) {
              trace.add('pinned by environment "${_environment.name}"');
              return result(variantId, ResolutionReason.environment);
            }
            trace.add('pinned $variantId skipped: $problem');
          }
        case AutoPin():
          // 3. Flags: newest variant first.
          for (final variant in feature.variants.reversed) {
            final flag = variant.flag;
            if (flag == null) continue;
            final (on, source) = flagState(flag);
            if (!on) {
              trace.add('${variant.id}: flag "$flag" off');
              continue;
            }
            final problem = _ineligibility(variant, visiting);
            if (problem != null) {
              trace.add('${variant.id}: flag "$flag" on but $problem');
              continue;
            }
            trace.add('${variant.id}: flag "$flag" on (${source.name})');
            return result(variant.id, ResolutionReason.flag);
          }
      }

      // 4. Default.
      final fallback = feature.defaultVariant;
      if (fallback == null) {
        trace.add('nothing turned it on and there is no default: off');
        return result(null, ResolutionReason.fallback);
      }
      final problem = _unmetRequirement(fallback, visiting);
      if (problem != null) {
        trace.add('default ${fallback.id} $problem: off');
        return result(null, ResolutionReason.fallback);
      }
      trace.add('using default ${fallback.id}');
      return result(fallback.id, ResolutionReason.fallback);
    } finally {
      visiting.remove(feature.id);
    }
  }

  /// Why [variant] cannot run right now, or `null` if it can.
  String? _ineligibility(VariantDefinition variant, Set<String> visiting) {
    if (!variant.versions.allows(appVersion)) {
      return 'app version ${appVersion ?? 'unknown'} outside '
          '${variant.versions}';
    }
    return _unmetRequirement(variant, visiting);
  }

  String? _unmetRequirement(VariantDefinition variant, Set<String> visiting) {
    for (final MapEntry(key: requiredId, value: allowed)
        in variant.requires.entries) {
      final required = _byId[requiredId];
      if (required == null) return 'requires unknown feature "$requiredId"';
      final resolved = _resolve(required, visiting).variantId;
      if (resolved == null) return 'requires "$requiredId", which is off';
      if (!allowed.contains('*') && !allowed.contains(resolved)) {
        return 'requires $requiredId@${allowed.join('|')} '
            '(active: $resolved)';
      }
    }
    return null;
  }
}
