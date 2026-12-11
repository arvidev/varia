import 'dart:io';

import 'package:args/args.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';

import '../auto_variant.dart';
import '../class_edit.dart';
import '../edit_rules.dart';
import '../git.dart';
import '../imports.dart';
import '../lifecycle.dart';
import '../project.dart';
import '../source_scanner.dart';
import 'base.dart';

/// `varia check`: fails when code of a shipped variant was edited in place.
class CheckCommand extends VariaCommand {
  CheckCommand() {
    argParser
      ..addOption('base',
          help: 'Git ref to compare the working tree with. Default: where '
              'this branch left base_branch of varia.yaml (main), else HEAD.')
      ..addFlag('pr',
          negatable: false,
          help: 'Pull request moment: fetch base_branch first and compare '
              'with origin/<base_branch>, as CI sees it.')
      ..addMultiOption('hotfix',
          help: 'Accept an edit of shipped code as a fix of it: a variant '
              '(checkout@v1), one member (checkout@v1.total), the contract '
              '(checkout@contract) or a protected path '
              '(path:lib/core/api.dart, globs allowed). Also read from '
              'VARIA_HOTFIX (comma separated). Same as a // varia: hotfix '
              'comment above the edited member.')
      ..addMultiOption('allow', hide: true, help: 'Old name of --hotfix.');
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
    final git = Git(root);
    if (argResults!['pr'] as bool) {
      final branch = project.config.baseBranch;
      if (!await git.fetch(branch)) {
        out.writeln(dim('could not fetch origin $branch; using what is here'));
      }
    }
    final base = argResults!['base'] as String? ??
        await git.forkPoint(project.config.baseBranch);
    final allowed = hotfixArgs(argResults!);

    final result = await checkShippedVariants(
      project: project,
      base: base,
      allowed: allowed,
    );

    for (final note in result.notes) {
      out.writeln(dim(note));
    }
    for (final violation in result.violations) {
      out.writeln(red('✗ ${violation.label}: ${violation.reason}'));
      if (violation.paths.isNotEmpty) {
        out.writeln('    ${violation.paths.join('\n    ')}');
      }
    }
    if (result.violations.isEmpty) {
      final patterns = project.config.protectedPaths.length;
      out.writeln(green('✓ No shipped variant was edited '
          '(${result.protectedCount} protected'
          '${patterns == 0 ? '' : ', $patterns protected path patterns'}).'));
      return 0;
    }
    final variant = result.violations
        .where((v) => v.kind == ViolationKind.variant)
        .map((v) => v.variant)
        .nonNulls
        .firstOrNull;
    final path =
        result.violations.where((v) => v.kind == ViolationKind.path).firstOrNull;
    final collision = result.violations
        .any((v) => v.kind == ViolationKind.collision);
    out.writeln();
    if (variant != null) {
      out
        ..writeln('Shipped variants are immutable: users are running them.')
        ..writeln('Move the edit into a new variant automatically:')
        ..writeln('    varia fix')
        ..writeln('or create one and make the change there:')
        ..writeln('    varia variant ${variant.featureId} --from ${variant.id}')
        ..writeln('A fix of the shipped code itself (hotfix)? Write')
        ..writeln('    // varia: hotfix <why>')
        ..writeln('above each edited member, or re-run with')
        ..writeln('    --hotfix ${variant.featureId}@${variant.id}');
    }
    if (path != null) {
      out
        ..writeln('Protected paths hold code shared by shipped variants: a '
            'change there changes them too.')
        ..writeln('Add new code instead (a new file, or a new variant that '
            'uses it). Intended change? Re-run with')
        ..writeln('    --hotfix path:${path.paths.first}')
        ..writeln('and explain why in the pull request.');
    }
    if (collision) {
      out
        ..writeln('Another branch shipped the same id first. Renumber yours:')
        ..writeln('    varia fix --pr');
    }
    return 1;
  }
}

/// The values of `--hotfix` (and its old name `--allow`) plus `VARIA_HOTFIX`
/// and `VARIA_ALLOW`.
Set<String> hotfixArgs(ArgResults args) => {
      ...args['hotfix'] as List<String>,
      ...args['allow'] as List<String>,
      for (final name in ['VARIA_HOTFIX', 'VARIA_ALLOW'])
        ...?Platform.environment[name]
            ?.split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty),
    };

/// What a [Violation] is about.
enum ViolationKind {
  /// A shipped variant edited, removed or renamed in place.
  variant,

  /// A file under `protected_paths` edited or removed.
  path,

  /// A variant past its expiry (`expired: fail` in varia.yaml).
  expired,

  /// A protected environment pins a variant release builds leave out.
  release,

  /// The contract of a feature with shipped variants changed in a way that
  /// changes them too.
  contract,

  /// A variant made in this branch took an id another branch shipped first.
  collision,
}

class Violation {
  Violation(SourceVariant this.variant, String reason, this.paths)
      : pattern = null,
        kind = ViolationKind.variant,
        label = '${variant.featureId}@${variant.id}',
        reason = '$reason (${variant.status.name})';

  /// A change to a file under `protected_paths`.
  Violation.path(String path, String this.pattern, this.reason)
      : variant = null,
        kind = ViolationKind.path,
        label = path,
        paths = [path];

  /// Anything else: an expired variant, a pin release builds miss.
  Violation.other(this.kind, this.label, this.reason, {this.paths = const []})
      : variant = null,
        pattern = null;

  final ViolationKind kind;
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

  /// The shipped variants at the base (status, or a protected pin).
  final List<SourceVariant> protected = [];

  /// The base revision: its Dart files and what they declare.
  Map<String, String> baseFiles = const {};
  ProjectScan? baseScan;

  /// Variant ids by feature at the tip of base_branch (`origin/main`): ids
  /// other branches already took, which a new variant must skip.
  final Map<String, Set<String>> tipIds = {};
}

Future<CheckResult> checkShippedVariants({
  required VariaProject project,
  required String base,
  Set<String> allowed = const {},
  DateTime? today,
}) async {
  final git = Git(project.root);
  final config = project.config;
  final result = CheckResult();
  final intents = Intents(hotfix: allowed);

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
  result
    ..baseFiles = baseFiles
    ..baseScan = baseScan;
  final scan = project.scan();
  final chains = <String, FeatureChain>{};
  FeatureChain chainOf(String featureId) => chains[featureId] ??=
      FeatureChain(baseScan.variantsOf(featureId), baseFiles);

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
    final featureId = variant.featureId;
    if (featureId == null) continue;
    result
      ..protectedCount += 1
      ..protected.add(variant);
    final key = '$featureId@${variant.id}';
    final dir = p.dirname(variant.path);
    final folderBased = p.basename(dir) == variant.id;
    final now = scan
        .variantsOf(featureId)
        .where((v) => v.className == variant.className)
        .firstOrNull;

    final touched = <String>[];
    String? reason;

    final change = changeByPath[variant.path];
    if (change != null && change.isRemoval && now != null && now.path != variant.path) {
      // Moved or renamed: fine while the code and the id stay the same.
      final moved = _moved(variant, now, changes, baseFiles, project.root);
      if (moved.isEmpty && now.id == variant.id && now.flag == variant.flag) {
        result.notes.add('moved $key to ${now.path}');
        continue;
      }
      reason = now.id != variant.id
          ? 'id changed from ${variant.id} to ${now.id}'
          : now.flag != variant.flag
              ? 'flag changed from ${variant.flag} to ${now.flag}'
              : 'moved and edited';
      touched.addAll(moved.isEmpty ? [variant.path] : moved);
    } else if (change != null && change.isRemoval) {
      final unused = !(currentPins[featureId]?.contains(variant.id) ?? false);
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
      final before = baseFiles[variant.path]!;
      if (_withoutAnnotations(before) != _withoutAnnotations(current) &&
          !_importsFollowMoves(before, current, variant.path, baseFiles, project.root)) {
        if (_isFlattened(variant, current, baseScan, baseFiles)) {
          result.notes.add('flattened $key: the same code, no longer '
              'extending ${variant.parentClass}');
        } else {
          reason = 'edited in place';
          touched.add(variant.path);
        }
      }
      // The annotation: lifecycle and owner may change, never what users
      // and remote config depend on.
      if (now != null && now.path == variant.path) {
        final annotation = now.id != variant.id
            ? 'id changed from ${variant.id} to ${now.id}'
            : now.flag != variant.flag
                ? 'flag changed from ${variant.flag} to ${now.flag}'
                : variant.status.isShipped && now.status == VariantStatus.dev
                    ? 'moved back to dev: release builds would drop it'
                    : null;
        if (annotation != null) {
          reason = reason == null ? annotation : '$reason; $annotation';
          if (touched.isEmpty) touched.add(variant.path);
        }
      }
    }

    if (folderBased && (change == null || !change.isRemoval || now?.path == variant.path)) {
      final removingDeprecated = variant.status == VariantStatus.deprecated &&
          change != null &&
          change.isRemoval;
      for (final c in changes) {
        if (c.path == variant.path || !p.isWithin(dir, c.path)) continue;
        if (c.status == 'A' || removingDeprecated) continue;
        final before = baseFiles[c.path];
        final after = _readIfExists(p.join(project.root, c.path));
        if (before != null && after != null && normalizeCode(before) == normalizeCode(after)) {
          continue;
        }
        reason ??= 'edited in place';
        touched.add(c.path);
      }
    }

    if (reason == null) continue;
    if (allowed.contains(key) || intents.hotfixesVariant(featureId, variant.id)) {
      result.notes.add('hotfix $key (${touched.join(', ')})');
      continue;
    }
    if (reason == 'edited in place' && touched.length == 1 && touched.single == variant.path) {
      final hotfix = _hotfixedMembers(
          variant, baseFiles[variant.path]!, project.root, intents, chainOf(featureId),
          isProtected);
      if (hotfix != null) {
        result.notes.add('hotfix $key: $hotfix');
        continue;
      }
    }
    result.violations.add(Violation(variant, reason, touched));
  }

  // The contract of features with shipped variants: adding is fine,
  // changing what the shipped variants implement or call is not.
  final shippedFeatures = {for (final v in result.protected) v.featureId};
  for (final feature in baseScan.features) {
    if (!shippedFeatures.contains(feature.id)) continue;
    final key = '${feature.id}@contract';
    final source = baseFiles[feature.path];
    if (source == null || !changeByPath.containsKey(feature.path)) continue;
    final current = _readIfExists(p.join(project.root, feature.path));
    final problems = _contractChanges(source, current, feature.typeName);
    if (problems.isEmpty) continue;
    if (allowed.contains(key)) {
      result.notes.add('hotfix $key: ${problems.join('; ')}');
      continue;
    }
    result.violations.add(Violation.other(
      ViolationKind.contract,
      '${feature.id} (contract)',
      '${problems.join('; ')}: the shipped variants implement it',
      paths: [feature.path],
    ));
  }

  // Shared code listed in protected_paths.
  if (config.protectedPaths.isNotEmpty) {
    final patterns = [for (final p in config.protectedPaths) Glob(p)];
    final allowedPaths = [for (final a in intents.paths) Glob(a)];
    final reported = {for (final v in result.violations) ...v.paths};
    for (final change in await git.diff(base, const [])) {
      if (change.status == 'A' || reported.contains(change.path)) continue;
      final path = posixPath(change.path);
      final pattern = patterns.where((g) => g.matches(path)).firstOrNull;
      if (pattern == null) continue;
      if (allowedPaths.any((g) => g.matches(path))) {
        result.notes.add('hotfix of protected path $path');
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

  // Variants made in this branch: an id another branch took first (at the
  // tip of base_branch, newer than where this branch started), and chains
  // grown long.
  ProjectScan tipScan = baseScan;
  for (final ref in ['origin/${config.baseBranch}', config.baseBranch]) {
    if (!await git.exists(ref)) continue;
    tipScan = ProjectScan({
      for (final MapEntry(key: path, value: content)
          in (await git.readFiles(ref, config.sourceDirs)).entries)
        if (path.endsWith('.dart') && !path.endsWith('.g.dart')) path: content,
    });
    break;
  }
  for (final v in tipScan.variants) {
    if (v.featureId != null) (result.tipIds[v.featureId!] ??= {}).add(v.id);
  }
  for (final v in scan.variants) {
    final featureId = v.featureId;
    if (featureId == null) continue;
    bool mine(ProjectScan s) =>
        !s.variantsOf(featureId).any((b) => b.className == v.className);
    if (!mine(baseScan) || !mine(tipScan)) continue;
    final taken = tipScan.variantsOf(featureId).where((b) => b.id == v.id).firstOrNull;
    if (taken != null) {
      result.violations.add(Violation.other(
        ViolationKind.collision,
        '$featureId@${v.id}',
        'id already taken on ${config.baseBranch} by ${taken.className} '
            '(another branch merged it first)',
        paths: [v.path],
      ));
    }
  }
  final byClass = {for (final v in scan.variants) v.className: v};
  for (final v in scan.variants) {
    final chain = <String>[];
    var parent = v.parentClass;
    while (parent != null && byClass[parent] != null && !chain.contains(parent)) {
      chain.add(byClass[parent]!.id);
      parent = byClass[parent]!.parentClass;
    }
    if (chain.length >= 3) {
      result.notes.add('${v.featureId}@${v.id} extends ${chain.length} '
          'variants (${chain.reversed.join(' ← ')} ← ${v.id}); consider '
          'varia flatten ${v.featureId} ${v.id}');
    }
  }

  // Lifecycle of the current code: expired variants and what release builds
  // would miss.
  final lives = await lifecycles(project, scan, today: today);
  for (final MapEntry(key: v, value: life) in lives.entries) {
    if (!life.expired) continue;
    final label = '${v.featureId}@${v.id}';
    final reason = 'expired on ${life.expires}'
        '${life.owner == null ? '' : ', owner ${life.owner}'}'
        '${life.ticket == null ? '' : ', ${life.ticket}'}: make it the '
        'default or deprecate it';
    if (config.expired == 'fail' && !allowed.contains(label)) {
      result.violations.add(Violation.other(ViolationKind.expired, label, reason));
    } else {
      result.notes.add('! $label $reason');
    }
  }
  final release = releaseIssues(project, scan);
  for (final issue in release.issues) {
    final protected = config.protectedEnvironments
        .any((env) => issue.startsWith('environment "$env"'));
    if (protected) {
      result.violations.add(Violation.other(ViolationKind.release,
          'release', issue));
    } else {
      result.notes.add('! $issue');
    }
  }
  return result;
}

/// Files of [variant] that changed when it moved to [now] (its folder, if
/// it has one): empty when the move kept the code as it was.
List<String> _moved(SourceVariant variant, SourceVariant now, List<FileChange> changes,
    Map<String, String> baseFiles, String root) {
  final dir = p.dirname(variant.path);
  final folderBased = p.basename(dir) == variant.id;
  final newDir = p.dirname(now.path);
  final pairs = <String, String>{variant.path: now.path};
  if (folderBased) {
    for (final c in changes) {
      if (c.path == variant.path || !p.isWithin(dir, c.path) || !c.isRemoval) continue;
      pairs[c.path] = p.join(newDir, p.relative(c.path, from: dir));
    }
  }
  return [
    for (final MapEntry(key: from, value: to) in pairs.entries)
      if (!_sameCode(baseFiles[from], _readIfExists(p.join(root, to)))) from,
  ];
}

/// Whether [before] and [current] (a file at [path]) differ only in
/// imports that now point at moved files with the same code.
bool _importsFollowMoves(String before, String current, String path,
    Map<String, String> baseFiles, String root) {
  final importLine = RegExp(r'''^\s*import\s+['"]([^'"]+)['"][^;]*;''', multiLine: true);
  String strip(String s) => normalizeCode(_withoutAnnotations(s.replaceAll(importLine, '')));
  if (strip(before) != strip(current)) return false;
  Set<String> targets(String s) => {
        for (final m in importLine.allMatches(s))
          if (!m[1]!.contains(':')) posixPath(p.normalize(p.join(p.dirname(path), m[1]!))),
      };
  final gone = targets(before).difference(targets(current));
  final added = targets(current).difference(targets(before));
  if (gone.length != added.length) return false;
  return gone.every((old) =>
      added.any((now) => _sameCode(baseFiles[old], _readIfExists(p.join(root, now)))));
}

/// Same code apart from imports (a moved file points at others differently),
/// formatting and comments.
bool _sameCode(String? a, String? b) {
  if (a == null || b == null) return false;
  String strip(String s) => s.replaceAll(RegExp(r'''^\s*import\s+['"][^;]*;''', multiLine: true), '');
  return normalizeCode(strip(a)) == normalizeCode(strip(b));
}

/// When every member [variant] edited is declared a hotfix (a
/// `// varia: hotfix` comment added above it, or `--hotfix`), what the fix
/// changes and which versions it reaches; else `null`.
String? _hotfixedMembers(SourceVariant variant, String base, String root, Intents intents,
    FeatureChain chain, bool Function(SourceVariant) isProtected) {
  final current = _readIfExists(p.join(root, variant.path));
  if (current == null) return null;
  final diff = MemberDiff.of(base, current, variant.className);
  if (diff == null || diff.changed.isEmpty) return null;
  final baseFile = ParsedDartFile(base);
  final baseClass = baseFile.classNamed(variant.className);
  final baseMembers = {
    if (baseClass != null)
      for (final m in baseFile.membersOf(baseClass)) m.key: m,
  };
  final parts = <String>[];
  for (final m in diff.changed) {
    final intent = intentOf(
      intents: intents,
      featureId: variant.featureId!,
      variantId: variant.id,
      member: m,
      editedSource: current,
      baseMember: baseMembers[m.key],
      baseSource: base,
    );
    if (intent != Intent.hotfix) return null;
    final reached = sortIds([
      for (final v in chain.reach(variant.className, m.key).keys)
        if (isProtected(v)) v.id,
    ]);
    parts.add('${m.name} (reaches ${reached.join(', ')})');
  }
  return parts.join(', ');
}

/// What changed in the contract [className] that its shipped variants
/// would feel: removed or changed members, new abstract ones, a new
/// declaration. Added members with a body are fine.
List<String> _contractChanges(String base, String? current, String className) {
  if (current == null) return ['the contract was removed'];
  final b = ParsedDartFile(base);
  final c = ParsedDartFile(current);
  final bc = b.classNamed(className);
  final cc = c.classNamed(className);
  if (bc == null) return const [];
  if (cc == null) return ['$className was removed'];
  final problems = <String>[];
  if (normalizeCode(b.headerOf(bc)) != normalizeCode(c.headerOf(cc))) {
    problems.add('the class declaration changed');
  }
  final before = {for (final m in b.membersOf(bc)) m.key: m};
  final after = {for (final m in c.membersOf(cc)) m.key: m};
  for (final MapEntry(:key, value: m) in before.entries) {
    final now = after[key];
    if (now == null) {
      problems.add('${m.name} removed');
    } else if (normalizeCode(now.text) != normalizeCode(m.text)) {
      problems.add('${m.name} changed');
    }
  }
  for (final MapEntry(:key, value: m) in after.entries) {
    if (!before.containsKey(key) && m.isAbstract) {
      problems.add('new abstract ${m.name} (give it a body, so the shipped '
          'variants keep compiling)');
    }
  }
  return problems;
}

/// Whether [current] is [variant] (which extended another variant at the
/// base) flattened into a copy of that variant: the same code, allowed.
bool _isFlattened(SourceVariant variant, String current, ProjectScan baseScan,
    Map<String, String> baseFiles) {
  final parentClass = variant.parentClass;
  if (parentClass == null) return false;
  final parent =
      baseScan.variants.where((v) => v.className == parentClass).firstOrNull;
  final parentSource = parent == null ? null : baseFiles[parent.path];
  if (parent == null || parentSource == null) return false;
  try {
    final flattened = flattenVariant(
      variant: variant,
      variantSource: baseFiles[variant.path]!,
      parent: parent,
      parentSource: parentSource,
    );
    return _withoutAnnotations(flattened) == _withoutAnnotations(current);
  } on Object {
    return false;
  }
}

String? _readIfExists(String path) {
  final file = File(path);
  return file.existsSync() ? file.readAsStringSync() : null;
}

/// File content with every `@Variant(...)` removed, without comments or
/// formatting: what may not change. The annotation is checked on its own.
String _withoutAnnotations(String source) {
  final variants = SourceScanner().scan('', source).variants.reversed;
  var stripped = source;
  for (final v in variants) {
    stripped = stripped.substring(0, v.annotationStart) +
        stripped.substring(v.annotationEnd);
  }
  return normalizeCode(stripped);
}
