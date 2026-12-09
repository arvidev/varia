import 'package:flutter/widgets.dart';
import 'package:varia/varia.dart';

import 'service_extensions.dart';

/// Makes a [Varia] instance available to the widget tree and rebuilds
/// dependents whenever flags, overrides or the environment change.
class VariaScope extends StatefulWidget {
  const VariaScope({super.key, required this.varia, required this.child});

  final Varia varia;
  final Widget child;

  /// The nearest [Varia]; the calling widget rebuilds when it changes.
  static Varia of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_VariaInherited>();
    assert(scope != null, 'No VariaScope found above this widget.');
    return scope!.varia;
  }

  /// The nearest [Varia], without subscribing to changes.
  static Varia read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_VariaInherited>();
    assert(scope != null, 'No VariaScope found above this widget.');
    return scope!.varia;
  }

  @override
  State<VariaScope> createState() => _VariaScopeState();
}

class _VariaScopeState extends State<VariaScope> {
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    widget.varia.addListener(_changed);
    VariaServiceExtensions.attach(widget.varia);
  }

  @override
  void didUpdateWidget(VariaScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.varia != widget.varia) {
      oldWidget.varia.removeListener(_changed);
      VariaServiceExtensions.detach(oldWidget.varia);
      widget.varia.addListener(_changed);
      VariaServiceExtensions.attach(widget.varia);
    }
  }

  @override
  void dispose() {
    widget.varia.removeListener(_changed);
    VariaServiceExtensions.detach(widget.varia);
    super.dispose();
  }

  void _changed() => setState(() => _revision++);

  @override
  Widget build(BuildContext context) => _VariaInherited(
        varia: widget.varia,
        revision: _revision,
        child: widget.child,
      );
}

class _VariaInherited extends InheritedWidget {
  const _VariaInherited({
    required this.varia,
    required this.revision,
    required super.child,
  });

  final Varia varia;
  final int revision;

  @override
  bool updateShouldNotify(_VariaInherited oldWidget) =>
      oldWidget.revision != revision || oldWidget.varia != varia;
}

extension VariaBuildContext on BuildContext {
  Varia get varia => VariaScope.of(this);

  /// The active variant of feature [T]. Throws if the feature is off.
  T feature<T extends Object>() => VariaScope.of(this).get<T>();

  /// The active variant of feature [T], or `null` if it is off.
  T? maybeFeature<T extends Object>() => VariaScope.of(this).maybeGet<T>();

  /// A new instance of the active variant of [T] (controllers, blocs).
  /// Doesn't subscribe to changes: call it in `initState`, not in `build`.
  T createFeature<T extends Object>() => VariaScope.read(this).create<T>();

  /// Effective value of a flag.
  bool flag(String name) => VariaScope.of(this).isEnabled(name);
}
