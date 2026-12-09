import 'package:meta/meta.dart';

/// A simplified semantic version (`major.minor.patch`). Pre-release and build
/// suffixes (`-beta`, `+12`) are ignored for comparisons.
@immutable
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, [this.minor = 0, this.patch = 0]);

  factory AppVersion.parse(String input) {
    final core = input.trim().split(RegExp(r'[+-]')).first;
    final parts = core.split('.');
    if (parts.isEmpty || parts.length > 3 || parts.any((p) => p.isEmpty)) {
      throw FormatException('Invalid app version', input);
    }
    final numbers = parts.map((p) {
      final value = int.tryParse(p);
      if (value == null || value < 0) {
        throw FormatException('Invalid app version', input);
      }
      return value;
    }).toList();
    while (numbers.length < 3) {
      numbers.add(0);
    }
    return AppVersion(numbers[0], numbers[1], numbers[2]);
  }

  static AppVersion? tryParse(String? input) {
    if (input == null) return null;
    try {
      return AppVersion.parse(input);
    } on FormatException {
      return null;
    }
  }

  final int major;
  final int minor;
  final int patch;

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator <(AppVersion other) => compareTo(other) < 0;
  bool operator <=(AppVersion other) => compareTo(other) <= 0;
  bool operator >(AppVersion other) => compareTo(other) > 0;
  bool operator >=(AppVersion other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

/// `[min, max)` range of app versions. Either side may be open.
@immutable
class VersionRange {
  const VersionRange({this.min, this.max});

  factory VersionRange.parse({String? min, String? max}) => VersionRange(
        min: min == null ? null : AppVersion.parse(min),
        max: max == null ? null : AppVersion.parse(max),
      );

  static const any = VersionRange();

  final AppVersion? min;
  final AppVersion? max;

  bool get isAny => min == null && max == null;

  bool allows(AppVersion? version) {
    // Unknown app version: only unconstrained variants are safe.
    if (version == null) return isAny;
    if (min != null && version < min!) return false;
    if (max != null && version >= max!) return false;
    return true;
  }

  @override
  String toString() {
    if (isAny) return 'any';
    return [
      if (min != null) '>=$min',
      if (max != null) '<$max',
    ].join(' ');
  }
}
