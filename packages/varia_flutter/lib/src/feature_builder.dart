import 'package:flutter/widgets.dart';

import 'scope.dart';

/// Builds with the active variant of feature [T], or [off] when the feature
/// is turned off.
///
/// ```dart
/// FeatureBuilder<PromoBanner>(
///   builder: (context, banner) => banner.build(context),
/// )
/// ```
class FeatureBuilder<T extends Object> extends StatelessWidget {
  const FeatureBuilder({super.key, required this.builder, this.off});

  final Widget Function(BuildContext context, T feature) builder;

  /// Shown when the feature is off. Defaults to nothing.
  final WidgetBuilder? off;

  @override
  Widget build(BuildContext context) {
    final feature = context.maybeFeature<T>();
    if (feature == null) return off?.call(context) ?? const SizedBox.shrink();
    return builder(context, feature);
  }
}

/// Builds with the effective value of a single flag.
class FlagBuilder extends StatelessWidget {
  const FlagBuilder({super.key, required this.flag, required this.builder});

  final String flag;
  final Widget Function(BuildContext context, bool enabled) builder;

  @override
  Widget build(BuildContext context) => builder(context, context.flag(flag));
}
