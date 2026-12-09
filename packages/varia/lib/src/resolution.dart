/// Why a feature resolved the way it did.
enum ResolutionReason {
  /// A local override (debug panel) chose it.
  override,

  /// The environment pinned it (or turned the feature off).
  environment,

  /// Its flag was on.
  flag,

  /// Nothing else applied, so the default variant was used.
  fallback,
}

/// Where a flag value came from.
enum FlagSource { override, provider, environment, none }

/// The outcome of resolving one feature, with a human readable trace that the
/// debug panel and logs can show.
class Resolution {
  const Resolution({
    required this.featureId,
    required this.variantId,
    required this.reason,
    required this.trace,
  });

  final String featureId;

  /// The chosen variant, or `null` when the feature is off.
  final String? variantId;
  final ResolutionReason reason;
  final List<String> trace;

  bool get isOff => variantId == null;

  @override
  String toString() =>
      '$featureId → ${variantId ?? 'off'} (${reason.name}): ${trace.join('; ')}';
}
