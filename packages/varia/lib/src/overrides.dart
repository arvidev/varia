import 'dart:convert';

import 'listenable.dart';

/// Local overrides set from the debug panel (QA, devs). They beat every other
/// source. Implement this to persist overrides (e.g. shared_preferences).
abstract class OverrideStore with VariaListenable {
  /// Variant id, `off`, or `null` for no override.
  String? variantFor(String featureId);
  void setVariant(String featureId, String? variantId);

  bool? flag(String flag);
  void setFlag(String flag, bool? value);

  Map<String, String> get variants;
  Map<String, bool> get flags;

  void clear();
}

class InMemoryOverrideStore extends OverrideStore {
  InMemoryOverrideStore({Map<String, String>? variants, Map<String, bool>? flags})
      : _variants = {...?variants},
        _flags = {...?flags};

  final Map<String, String> _variants;
  final Map<String, bool> _flags;

  @override
  String? variantFor(String featureId) => _variants[featureId];

  @override
  void setVariant(String featureId, String? variantId) {
    if (variantId == null) {
      _variants.remove(featureId);
    } else {
      _variants[featureId] = variantId;
    }
    notifyListeners();
  }

  @override
  bool? flag(String flag) => _flags[flag];

  @override
  void setFlag(String flag, bool? value) {
    if (value == null) {
      _flags.remove(flag);
    } else {
      _flags[flag] = value;
    }
    notifyListeners();
  }

  @override
  Map<String, String> get variants => Map.unmodifiable(_variants);

  @override
  Map<String, bool> get flags => Map.unmodifiable(_flags);

  @override
  void clear() {
    _variants.clear();
    _flags.clear();
    notifyListeners();
  }
}

/// Overrides that survive app restarts. Storage-agnostic: give it the saved
/// JSON and a function to save it, e.g. with shared_preferences:
///
/// ```dart
/// final prefs = await SharedPreferences.getInstance();
/// final overrides = PersistentOverrideStore(
///   json: prefs.getString('varia.overrides'),
///   save: (json) => prefs.setString('varia.overrides', json),
/// );
/// ```
class PersistentOverrideStore extends InMemoryOverrideStore {
  PersistentOverrideStore._(this._save, Map<String, String> variants,
      Map<String, bool> flags)
      : super(variants: variants, flags: flags);

  factory PersistentOverrideStore({
    String? json,
    required void Function(String json) save,
  }) {
    final variants = <String, String>{};
    final flags = <String, bool>{};
    try {
      final Object? decoded = json == null ? null : jsonDecode(json);
      if (decoded is Map<String, Object?>) {
        final rawVariants = decoded['variants'];
        final rawFlags = decoded['flags'];
        if (rawVariants is Map<String, Object?>) {
          rawVariants.forEach((k, v) {
            if (v is String) variants[k] = v;
          });
        }
        if (rawFlags is Map<String, Object?>) {
          rawFlags.forEach((k, v) {
            if (v is bool) flags[k] = v;
          });
        }
      }
    } on FormatException {
      // Corrupted storage: start clean.
    }
    return PersistentOverrideStore._(save, variants, flags);
  }

  final void Function(String json) _save;

  String toJson() => jsonEncode({'variants': variants, 'flags': flags});

  @override
  void notifyListeners() {
    _save(toJson());
    super.notifyListeners();
  }
}
