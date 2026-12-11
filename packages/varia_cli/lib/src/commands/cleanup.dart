import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';

import '../imports.dart';
import '../project.dart';
import '../source_scanner.dart';
import 'base.dart';

/// `varia cleanup`: which variants can be deleted, and which could be
/// deprecated.
class CleanupCommand extends VariaCommand {
  @override
  String get name => 'cleanup';

  @override
  String get description =>
      'List deprecated variants that are safe to delete and live variants '
      'no protected environment uses anymore.';

  @override
  Future<int> run() async {
    final report = cleanupReport(loadProject());
    if (report.isEmpty) {
      out.writeln(green('✓ Nothing to clean up.'));
      return 0;
    }
    for (final item in report) {
      final label = switch (item.kind) {
        CleanupKind.delete => green('delete   '),
        CleanupKind.blocked => yellow('blocked  '),
        CleanupKind.deprecate => cyan('deprecate'),
      };
      out.writeln('$label ${item.key}  ${dim(item.detail)}');
    }
    return 0;
  }
}

enum CleanupKind { delete, blocked, deprecate }

class CleanupItem {
  CleanupItem(this.kind, this.key, this.detail);
  final CleanupKind kind;
  final String key;
  final String detail;
}

List<CleanupItem> cleanupReport(VariaProject project) {
  final sources = project.sources();
  final scan = ProjectScan(sources);
  final environments = project.environments();
  final protected = project.config.protectedEnvironments
      .where(environments.containsKey)
      .toList();
  final items = <CleanupItem>[];

  for (final variant in scan.variants) {
    final featureId = variant.featureId;
    if (featureId == null) continue;
    final key = '$featureId@${variant.id}';
    final pinnedIn = [
      for (final MapEntry(key: name, value: env) in environments.entries)
        if (_pins(env, featureId, variant.id)) name,
    ];

    if (variant.status == VariantStatus.deprecated) {
      final location = _location(variant);
      final importers = [
        for (final MapEntry(key: file, value: text) in sources.entries)
          if (!isInside(file, location) &&
              file != variant.path &&
              relativeImportsOf(text, file).any(
                  (t) => t == posixPath(location) || isInside(t, location)))
            file,
      ]..sort();
      if (pinnedIn.isNotEmpty) {
        items.add(CleanupItem(CleanupKind.blocked, key,
            'still pinned in ${pinnedIn.join(', ')}'));
      } else if (variant.isDefault) {
        items.add(CleanupItem(CleanupKind.blocked, key,
            'is the default; make a newer variant the default first'));
      } else if (scan.variants.any((o) => o.parentClass == variant.className)) {
        final child = scan.variants.firstWhere((o) => o.parentClass == variant.className);
        items.add(CleanupItem(CleanupKind.blocked, key,
            '${child.featureId}@${child.id} extends it; run varia flatten '
            '${child.featureId} ${child.id} first'));
      } else if (importers.isNotEmpty) {
        items.add(CleanupItem(CleanupKind.blocked, key,
            'imported by ${importers.join(', ')} ; absorb with varia fork'));
      } else {
        items.add(CleanupItem(CleanupKind.delete, key, 'remove $location'));
      }
      continue;
    }

    // Shipped, and every protected environment pins a newer variant.
    bool pinsNewer(String env) {
      final pin = environments[env]!.pinFor(featureId);
      return pin is VariantPin && naturalCompare(pin.variantId, variant.id) > 0;
    }

    if (variant.status.isShipped &&
        !variant.isDefault &&
        pinnedIn.isEmpty &&
        protected.isNotEmpty &&
        protected.every(pinsNewer)) {
      items.add(CleanupItem(CleanupKind.deprecate, key,
          '${protected.join(', ')} pin${protected.length == 1 ? 's' : ''} a '
          'newer variant; set status: VariantStatus.deprecated'));
    }
  }
  return items;
}

bool _pins(VariaEnvironment env, String featureId, String variantId) {
  final pin = env.pinFor(featureId);
  return pin is VariantPin && pin.variantId == variantId;
}

/// The variant's folder if it has one, otherwise its file.
String _location(SourceVariant variant) {
  final dir = p.dirname(variant.path);
  return p.basename(dir) == variant.id ? dir : variant.path;
}
