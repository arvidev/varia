import 'dart:io';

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
          help: 'Accept edits to a shipped variant, e.g. --allow checkout@v1 '
              '(for real hotfixes; explain why in the PR). '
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
      final key = '${violation.variant.featureId}@${violation.variant.id}';
      out
        ..writeln(red('✗ $key: ${violation.reason} (${violation.variant.status.name})'))
        ..writeln('    ${violation.paths.join('\n    ')}');
    }
    if (result.violations.isEmpty) {
      out.writeln(green('✓ No shipped variant was edited '
          '(${result.protectedCount} protected).'));
      return 0;
    }
    final first = result.violations.first.variant;
    out
      ..writeln()
      ..writeln('Shipped variants are immutable: users are running them.')
      ..writeln('Create a new variant and make the change there:')
      ..writeln('    varia variant ${first.featureId} --from ${first.id}')
      ..writeln('Fixing a bug in shipped code (hotfix)? Re-run with')
      ..writeln('    --allow ${first.featureId}@${first.id}')
      ..writeln('and explain why in the pull request.');
    return 1;
  }
}

class Violation {
  Violation(this.variant, this.reason, this.paths);
  final SourceVariant variant;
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

  // Shipped state = the base revision.
  final baseFiles = <String, String>{};
  for (final path in await git.grep(
      base, r'@(\w+\.)?(Feature|Variant)\s*\(', config.sourceDirs)) {
    if (path.endsWith('.g.dart')) continue;
    final content = await git.show(base, path);
    if (content != null) baseFiles[path] = content;
  }
  final baseScan = ProjectScan(baseFiles);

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
