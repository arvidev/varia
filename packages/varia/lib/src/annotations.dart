import 'definitions.dart';

/// Marks an abstract class as a toggleable **feature** (the contract).
///
/// Every subclass annotated with [Variant] becomes one switchable version of
/// this feature. Prefer `abstract class` + `extends` over interfaces: the
/// contract can then gain methods with a default body without touching
/// versions that already shipped.
///
/// ```dart
/// @Feature('checkout', description: 'Checkout flow')
/// abstract class CheckoutEntry {
///   Widget buildScreen(BuildContext context);
/// }
/// ```
class Feature {
  const Feature(this.id, {this.description, this.owner});

  /// Stable identifier used by environments, overrides and tooling.
  final String id;

  /// Human readable description shown in the debug panel and CLI.
  final String? description;

  /// The team or person that owns the feature, as `'payments'`. Variants
  /// without an [Variant.owner] belong to it.
  final String? owner;
}

/// Marks a class as one **variant** (v1, v2, v3...) of the [Feature] it
/// implements.
///
/// Instead of editing a variant that already shipped, create a new one
/// (`varia variant <feature>`) and switch between them.
///
/// ```dart
/// @Variant('v2', flag: 'checkout_v2', minAppVersion: '4.2.0',
///     owner: 'payments', ticket: 'PAY-123', created: '2026-12-11')
/// class CheckoutV2 extends CheckoutEntry { ... }
/// ```
class Variant {
  const Variant(
    this.id, {
    this.flag,
    this.minAppVersion,
    this.maxAppVersion,
    this.isDefault = false,
    this.status = VariantStatus.dev,
    this.requires = const {},
    this.description,
    this.owner,
    this.ticket,
    this.created,
    this.expires,
  });

  /// Variant identifier, unique inside its feature (e.g. `v1`, `v2`).
  final String id;

  /// Flag that turns this variant on. When several variants have their flag
  /// on, the one declared last (the newest) wins.
  final String? flag;

  /// Lowest app version (inclusive) that may run this variant.
  final String? minAppVersion;

  /// App version (exclusive) from which this variant must no longer run.
  final String? maxAppVersion;

  /// The variant used when nothing else selects one. At most one per feature.
  /// A feature without a default is off until something turns it on.
  final bool isDefault;

  /// Lifecycle stage. Anything other than [VariantStatus.dev] is considered
  /// shipped and is protected by `varia check`.
  final VariantStatus status;

  /// Other features this variant needs, e.g. `{'checkout': ['v2', 'v3']}`.
  /// Use `['*']` to accept any enabled variant.
  final Map<String, List<String>> requires;

  final String? description;

  /// Who owns this variant; the [Feature.owner] when `null`.
  final String? owner;

  /// The ticket of the change, as `'PAY-123'`. `varia.yaml` can turn it into
  /// a link (`ticket_url`).
  final String? ticket;

  /// When the variant was created, as `'2026-12-11'`. `varia variant` fills
  /// it in; without it the tools use the date of the first commit of the file.
  final String? created;

  /// When the variant should be the default or gone, as `'2027-03-01'`.
  /// Without it, [created] plus `default_lifetime` of `varia.yaml`.
  /// `varia check` warns (or fails) once a variant still in dev or rollout
  /// passes it.
  final String? expires;
}
