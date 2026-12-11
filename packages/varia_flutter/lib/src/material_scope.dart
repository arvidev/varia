// Material moved to package:material_ui in Flutter 3.47; kept here so the
// package still supports older Flutter versions.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Gives the Material widgets of the debug panel what they need, whichever
/// Material the app uses.
///
/// This package builds its UI with `package:flutter/material.dart`. Since
/// Flutter 3.47 an app may use `package:material_ui` instead: a separate
/// library whose `MaterialApp` provides its own `MaterialLocalizations` and
/// `Theme`, types our `AppBar` or `ListTile` cannot see ("No
/// MaterialLocalizations found"). When ours are missing, this adds the
/// default localizations and a theme that follows the platform brightness.
/// Under an app that uses `package:flutter/material.dart` it changes nothing.
class VariaMaterialScope extends StatelessWidget {
  const VariaMaterialScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ours =
        Localizations.of<MaterialLocalizations>(context, MaterialLocalizations);
    if (ours != null) return child;
    final themed = Theme(
      data: ThemeData(
        brightness: MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light,
      ),
      child: child,
    );
    if (Localizations.maybeLocaleOf(context) == null) {
      return Localizations(
        locale: const Locale('en'),
        delegates: const [
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        child: themed,
      );
    }
    return Localizations.override(
      context: context,
      delegates: const [DefaultMaterialLocalizations.delegate],
      child: themed,
    );
  }
}
