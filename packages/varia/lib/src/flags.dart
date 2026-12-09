import 'dart:async';

import 'listenable.dart';

/// Source of remote flag values. Return `null` when the provider has no value
/// for a flag so the next source (the environment file) is consulted.
///
/// Reads are synchronous: implementations should cache values and call
/// [notifyListeners] when they change. To plug a flag service, [FlagAdapter]
/// is usually all you need.
abstract class FlagProvider with VariaListenable {
  bool? valueOf(String flag);
}

/// In-memory provider, handy for tests, demos and static configuration.
class MapFlagProvider extends FlagProvider {
  MapFlagProvider([Map<String, bool>? values]) : _values = {...?values};

  final Map<String, bool> _values;

  @override
  bool? valueOf(String flag) => _values[flag];

  void set(String flag, bool? value) {
    if (value == null) {
      _values.remove(flag);
    } else {
      _values[flag] = value;
    }
    notifyListeners();
  }

  void setAll(Map<String, bool> values) {
    _values
      ..clear()
      ..addAll(values);
    notifyListeners();
  }
}

/// Asks each provider in order and returns the first non-null answer.
class CompositeFlagProvider extends FlagProvider {
  CompositeFlagProvider(this.providers) {
    for (final provider in providers) {
      provider.addListener(notifyListeners);
    }
  }

  final List<FlagProvider> providers;

  @override
  bool? valueOf(String flag) {
    for (final provider in providers) {
      final value = provider.valueOf(flag);
      if (value != null) return value;
    }
    return null;
  }
}

/// Plugs **any** flag service into Varia (Firebase Remote Config, Unleash,
/// Flagsmith, GrowthBook, LaunchDarkly, your own API) with two functions:
/// how to read a flag, and when values changed.
///
/// ```dart
/// final rc = FirebaseRemoteConfig.instance;
/// final flags = FlagAdapter(
///   read: (flag) {
///     final value = rc.getValue(flag);
///     return value.source == ValueSource.valueStatic ? null : value.asBool();
///   },
///   changes: rc.onConfigUpdated.asyncMap((_) => rc.activate()),
/// );
/// ```
///
/// - [read] returns `null` when the service has no value for the flag, so
///   the environment file decides.
/// - [changes] is optional: any event re-evaluates every feature. Services
///   with callbacks instead of streams can call [refresh].
class FlagAdapter extends FlagProvider {
  FlagAdapter({
    required bool? Function(String flag) read,
    Stream<Object?>? changes,
    String Function(String flag)? name,
  })  : _read = read,
        _name = name {
    _subscription = changes?.listen(
      (_) => notifyListeners(),
      // A failing update stream must not break the app.
      onError: (Object _) {},
    );
  }

  final bool? Function(String flag) _read;
  final String Function(String flag)? _name;
  StreamSubscription<Object?>? _subscription;

  @override
  bool? valueOf(String flag) => _read(_name?.call(flag) ?? flag);

  /// Tell Varia that values changed (re-evaluates every feature).
  void refresh() => notifyListeners();

  Future<void> dispose() async => _subscription?.cancel();
}
