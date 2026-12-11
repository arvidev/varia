import 'package:flutter/foundation.dart';
// Material moved to package:material_ui in Flutter 3.47; kept here so the
// package still supports older Flutter versions.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'debug_panel.dart';
import 'material_scope.dart';

/// Adds a small handle on the edge of the screen that opens the
/// [VariaDebugPanel]. Put it in `MaterialApp.builder`:
///
/// ```dart
/// MaterialApp(
///   builder: (context, child) => VariaDebugOverlay(child: child!),
/// )
/// ```
class VariaDebugOverlay extends StatefulWidget {
  const VariaDebugOverlay({
    super.key,
    required this.child,
    this.enabled = !kReleaseMode,
  });

  final Widget child;

  /// Defaults to every non-release build. Pass `true` to ship it in internal
  /// release builds (e.g. a QA flavor).
  final bool enabled;

  @override
  State<VariaDebugOverlay> createState() => _VariaDebugOverlayState();
}

class _VariaDebugOverlayState extends State<VariaDebugOverlay> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Stack(
      children: [
        widget.child,
        if (!_open)
          Positioned(
            right: 0,
            top: MediaQuery.sizeOf(context).height * 0.4,
            child: VariaMaterialScope(
              child: Builder(
                builder: (context) => Material(
                  color: Theme.of(context).colorScheme.inverseSurface,
                  borderRadius:
                      const BorderRadius.horizontal(left: Radius.circular(12)),
                  child: InkWell(
                    key: const Key('varia-handle'),
                    onTap: () => setState(() => _open = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 12, horizontal: 6),
                      child: Icon(
                        Icons.tune,
                        size: 18,
                        color: Theme.of(context).colorScheme.onInverseSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_open)
          Positioned.fill(
            // Own navigator: the overlay sits above the app's navigator.
            child: VariaMaterialScope(
              child: HeroControllerScope.none(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => VariaDebugPanel(
                      onClose: () => setState(() => _open = false),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
