import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';

import '../git.dart';
import '../imports.dart';
import '../project.dart';
import '../source_scanner.dart';
import 'base.dart';

/// `varia check`: fails when code of a shipped variant was edited in place.
class CheckCommand extends VariaCommand {
  CheckCommand() {
    argParser
      ..addOption('base',
          defaultsTo: 'HEAD',
          help: 'Git ref to compare the working tree with '
              '(in CI: origin/main or the PR target).')
      ..addMultiOption('allow',
          help: 'Accept edits to a shipped variant (--allow checkout@v1) or '
              'to protected paths (--allow path:lib/core/api.dart, globs '
              'allowed). For real hotfixes; explain why in the PR. '
              'Also read from VARIA_ALLOW (comma separated).');
  }

  @override
  String get name => 'check';

  @override
  String get description =>
      'Fail if a shipped variant (status != dev, or pinned in a protected '
      'environment) was edited instead of getting a new variant.';

  @override
  Future<int> run() async {
    final project = loadProject();
    final allowed = {
      ...argResults!['allow'] as List<String>,
      ...?Platform.environment['VARIA_ALLOW']
          ?.split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty),
    };
    final result = await checkShippedVariants(
      project: project,
      base: argResults!['base'] as String,
      allowed: allowed,
    );

    for (final note in result.notes) {
      out.writeln(dim(note));
    }
    for (final violation in result.violations) {
      out
        ..writeln(red('✗ ${violation.label}: ${violation.reason}'))
        ..writeln('    ${violation.paths.join('\n    ')}');
    }
    if (result.violations.isEmpty) {
      final patterns = project.config.protectedPaths.length;
      out.writeln(green('✓ No shipped variant was edited '
          '(${result.protectedCount} protected'
          '${patterns == 0 ? '' : ', $patterns protected path patterns'}).'));
      return 0;
    }
    final variant =
        result.violations.map((v) => v.variant).nonNulls.firstOrNull;
    final path = result.violations.where((v) => v.variant == null).firstOrNull;
    out.writeln();
    if (variant != null) {
      out
        ..writeln('Shipped variants are immutable: users are running them.')
        ..writeln('Create a new variant and make the change there:')
        ..writeln('    varia variant ${variant.featureId} --from ${variant.id}')
        ..writeln('Fixing a bug in shipped code (hotfix)? Re-run with')
        ..writeln('    --allow ${variant.featureId}@${variant.id}')
        ..writeln('and explain why in the pull request.');
    }
    if (path != null) {
      out
        ..writeln('Protected paths hold code shared by shipped variants: a '
            'change there changes them too.')
        ..writeln('Add new code instead (a new file, or a new variant that '
            'uses it). Intended change? Re-run with')
        ..writeln('    --allow path:${path.paths.first}')
        ..writeln('and explain why in the pull request.');
    }
    return 1;
  }
}

class Violation {
  Violation(SourceVariant this.variant, String reason, this.paths)
      : pattern = null,
        label = '${variant.featureId}@${variant.id}',
        reason = '$reason (${variant.status.name})';

  /// A change to a file under `protected_paths`.
  Violation.path(String path, String this.pattern, this.reason)
      : variant = null,
        label = path,
        paths = [path];

  final SourceVariant? variant;
  final String? pattern;
  final String label;
  final String reason;
  final List<String> paths;
}

class CheckResult {
  final List<Violation> violations = [];
  final List<String> notes = [];
  int protectedCount = 0;
}

Future<CheckResult> checkShippedVariants({
  required VariaProject project,
  required String base,
  Set<String> allowed = const {},
}) async {
  final git = Git(project.root);
  final config = project.config;
  final result = CheckResult();

  // Shipped state = the base revision, resolved with its manifest when that
  // manifest matches the base sources.
  final baseFiles = {
    for (final MapEntry(key: path, value: content)
        in (await git.readFiles(base, config.sourceDirs)).entries)
      if (path.endsWith('.dart') && !path.endsWith('.g.dart')) path: content,
  };
  final baseManifest = VariaManifest.tryParse(await git.show(base, manifestPath));
  final usable = baseManifest != null && baseManifest.isFreshFor(baseFiles);
  if (baseManifest != null && !usable) {
    result.notes.add('$manifestPath at $base is out of date; variants with '
        'constant ids are not checked');
  }
  final baseScan = ProjectScan(baseFiles, manifest: usable ? baseManifest : null);

  final protectedPins = <String, Set<String>>{}; // feature → variant ids
  for (final env in config.protectedEnvironments) {
    final envPath = p.join(config.environmentsDir, '$env.yaml');
    final source = await git.show(base, envPath) ??
        _readIfExists(p.join(project.root, envPath));
    if (source == null) continue;
    VariaEnvironment.parse(source, fallbackName: env).pins.forEach((f, pin) {
      if (pin is VariantPin) {
        (protectedPins[f] ??= {}).add(pin.variantId);
      }
    });
  }
  final currentPins = <String, Set<String>>{};
  for (final env in project.environments().values) {
    env.pins.forEach((f, pin) {
      if (pin is VariantPin) (currentPins[f] ??= {}).add(pin.variantId);
    });
  }

  bool isProtected(SourceVariant v) =>
      v.status.isShipped || (protectedPins[v.featureId]?.contains(v.id) ?? false);

  Map<String, String>? currentSources;

  final changes = await git.diff(base, config.sourceDirs);
  final changeByPath = {for (final c in changes) c.path: c};

  for (final variant in baseScan.variants.where(isProtected)) {
    if (variant.featureId == null) continue;
    result.protectedCount++;
    final key = '${variant.featureId}@${variant.id}';
    final dir = p.dirname(variant.path);
    final folderBased = p.basename(dir) == variant.id;

    final touched = <String>[];
    String? reason;

    final change = changeByPath[variant.path];
    if (change != null && change.isRemoval) {
      final unused = !(currentPins[variant.featureId]?.contains(variant.id) ?? false);
      currentSources ??= project.sources();
      final removed = folderBased ? dir : variant.path;
      final importers = [
        for (final MapEntry(key: file, value: text) in currentSources.entries)
          if (relativeImportsOf(text, file).any((t) =>
              t == posixPath(removed) || isInside(t, removed)))
            file,
      ]..sort();
      if (variant.status == VariantStatus.deprecated &&
          unused &&
          importers.isEmpty) {
        result.notes.add('removed deprecated variant $key');
        continue;
      }
      if (importers.isNotEmpty) {
        result.violations.add(Violation(
          variant,
          'removed but still imported; copy what is needed with varia fork',
          importers,
        ));
        continue;
      }
      reason = variant.status == VariantStatus.deprecated
          ? 'removed while still pinned in an environment'
          : 'removed without being deprecated first';
      touched.add(variant.path);
    } else if (change != null) {
      final current = _readIfExists(p.join(project.root, variant.path)) ?? '';
      if (_withoutAnnotations(baseFiles[variant.path]!) !=
          _withoutAnnotations(current)) {
        reason = 'edited in place';
        touched.add(variant.path);
      }
    }

    if (folderBased) {
      final removingDeprecated = variant.status == VariantStatus.deprecated &&
          change != null &&
          change.isRemoval;
      for (final c in changes) {
        if (c.path == variant.path || !p.isWithin(dir, c.path)) continue;
        if (c.status == 'A' || removingDeprecated) continue;
        reason ??= 'edited in place';
        touched.add(c.path);
      }
    }

    if (reason == null) continue;
    if (allowed.contains(key)) {
      result.notes.add('allowed edit to $key (${touched.join(', ')})');
      continue;
    }
    result.violations.add(Violation(variant, reason, touched));
  }

  // Shared code listed in protected_paths.
  if (config.protectedPaths.isNotEmpty) {
    final patterns = [for (final p in config.protectedPaths) Glob(p)];
    final allowedPaths = [
      for (final a in allowed)
        if (a.startsWith('path:')) Glob(a.substring('path:'.length)),
    ];
    final reported = {for (final v in result.violations) ...v.paths};
    for (final change in await git.diff(base, const [])) {
      if (change.status == 'A' || reported.contains(change.path)) continue;
      final path = posixPath(change.path);
      final pattern = patterns.where((g) => g.matches(path)).firstOrNull;
      if (pattern == null) continue;
      if (allowedPaths.any((g) => g.matches(path))) {
        result.notes.add('allowed edit to protected path $path');
        continue;
      }
      result.violations.add(Violation.path(
        path,
        pattern.pattern,
        change.isRemoval
            ? 'protected path removed (protected_paths: ${pattern.pattern})'
            : 'protected path edited (protected_paths: ${pattern.pattern})',
      ));
    }
  }
  return result;
}

String? _readIfExists(String path) {
  final file = File(path);
  return file.existsSync() ? file.readAsStringSync() : null;
}

/// File content with every `@Variant(...)` removed and whitespace collapsed,
/// so lifecycle changes (dev → rollout → live → deprecated) are allowed.
String _withoutAnnotations(String source) {
  final variants = SourceScanner().scan('', source).variants.reversed;
  var stripped = source;
  for (final v in variants) {
    stripped = stripped.substring(0, v.annotationStart) +
        stripped.substring(v.annotationEnd);
  }
  return maskSource(stripped, strings: false).replaceAll(RegExp(r'\s+'), ' ').trim();
}
