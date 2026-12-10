import 'resolution.dart';

/// A feature version that the app actually used: what an analytics or A/B
/// testing tool needs to know which variant each user saw.
class Exposure {
  const Exposure({
    required this.featureId,
    required this.variantId,
    required this.reason,
    required this.flag,
    required this.environment,
    required this.appVersion,
  });

  final String featureId;

  /// The variant used, or `null` when the feature was off.
  final String? variantId;
  final ResolutionReason reason;

  /// Flag of the variant, if it has one.
  final String? flag;
  final String environment;
  final String? appVersion;

  bool get isOff => variantId == null;

  /// Flat map with simple values, ready for `logEvent` parameters.
  Map<String, Object> toMap() => {
        'feature': featureId,
        'variant': variantId ?? 'off',
        'reason': reason.name,
        if (flag != null) 'flag': flag!,
        'environment': environment,
        if (appVersion != null) 'app_version': appVersion!,
      };

  @override
  String toString() => 'Exposure($featureId → ${variantId ?? 'off'}, '
      '${reason.name}, env $environment)';
}

/// Receives events from a [Varia] instance. Extend it and override what you
/// need; register it with `Varia(observers: [...])`.
///
/// Exposures are reported **once per feature and variant**: the first time
/// the app uses a feature, and again only when it switches to another variant
/// (flag change, override, environment). Rebuilding a widget that reads the
/// same variant does not report again.
abstract class VariaObserver {
  const VariaObserver();

  /// A feature was used through `get`, `maybeGet`, `create` or `maybeCreate`
  /// (or `context.feature` / `FeatureBuilder` in Flutter).
  void onExposure(Exposure exposure) {}
}

/// [VariaObserver] from a function, for one-liners:
///
/// ```dart
/// Varia(
///   ...,
///   observers: [
///     ExposureCallback((e) => analytics.logEvent(
///           name: 'variant_exposure',
///           parameters: e.toMap(),
///         )),
///   ],
/// );
/// ```
class ExposureCallback extends VariaObserver {
  const ExposureCallback(this.callback);

  final void Function(Exposure exposure) callback;

  @override
  void onExposure(Exposure exposure) => callback(exposure);
}
