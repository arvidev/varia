import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart' show ImportDirective;
import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

import 'class_edit.dart';
import 'commands/check.dart';
import 'commands/fork.dart';
import 'commands/rename.dart';
import 'commands/variant.dart';
import 'edit_rules.dart';
import 'git.dart';
import 'imports.dart';
import 'project.dart';
import 'prune.dart';
import 'source_scanner.dart';

/// An edit whose meaning only its author knows: a fix of the shipped code,
/// or a new version.
class FixQuestion {
  FixQuestion(this.target, this.reach, this.options, this.why);

  /// `checkout@v1.total`: what `--new` or `--hotfix` takes.
  final String target;

  /// The shipped versions that run the edited code.
  final List<String> reach;

  /// The answers that work here.
  final List<Intent> options;
  final String why;

  Map<String, Object?> toJson() => {
        'target': target,
        'reach': reach,
        'options': [for (final o in options) o.word],
        'why': why,
      };
}

/// Asks the author of an edit what it is; `null` leaves it unanswered.
typedef AskIntent = Future<Intent?> Function(FixQuestion question);

/// What the auto variant did, or would do in a dry run.
class AutoVariantResult {
  /// One line per action, for people.
  final actions = <String>[];

  /// Edits it could not move, each with the reason and what to do.
  final conflicts = <String>[];

  /// Edits kept where they are (hotfixes) and other remarks.
  final notes = <String>[];

  /// Edits that need their author to say what they are.
  final questions = <FixQuestion>[];

  /// Files written or created (relative to the project root).
  final written = <String>{};

  /// New variants made of overrides, whose imports are pruned at the end.
  final subclassFiles = <String>[];

  bool get changed => written.isNotEmpty;

  Map<String, Object?> toJson() => {
        'ok': conflicts.isEmpty && questions.isEmpty,
        'changed': changed,
        'actions': actions,
        'notes': notes,
        'conflicts': conflicts,
        'questions': [for (final q in questions) q.toJson()],
        'written': written.toList()..sort(),
      };
}

/// **Auto variant**: moves the edits of shipped variants (as `varia check`
/// sees them against [base]) into a variant in dev, following the rules of
/// [docs/rules.md](https://varia.arvidev.com/docs/rules/):
///
/// - the change goes on top of the newest shipped variant, in one new
///   variant per feature and branch (later edits go to that same variant);
/// - an edit of an older version that newer ones also run is either a fix
///   for all of them (a hotfix, it stays) or a new version: the author says
///   which with `--hotfix`/`--new` ([hotfix], [newVersion]), a
///   `// varia: hotfix|new` comment above the member, or [ask];
/// - only methods, getters and setters move as overrides; any other change
///   of the newest variant makes the new one a copy of its file.
///
/// [onlyPaths] limits it to edits in those files (the commit moment);
/// edits in [dirtyPaths] are refused (changes not staged).
Future<AutoVariantResult> autoVariant({
  required VariaProject project,
  required String base,
  bool dryRun = false,
  String? ticket,
  String? created,
  Set<String> hotfix = const {},
  Set<String> newVersion = const {},
  AskIntent? ask,
  Set<String>? onlyPaths,
  Set<String> dirtyPaths = const {},
}) async {
  final result = AutoVariantResult();
  final root = project.root;
  final intents = Intents(hotfix: hotfix, newVersion: newVersion);
  final check =
      await checkShippedVariants(project: project, base: base, allowed: hotfix);
  final baseFiles = check.baseFiles;
  final baseScan = check.baseScan!;
  final scan = project.scan();
  final shippedKeys = {for (final v in check.protected) '${v.featureId}@${v.id}'};
  bool isShipped(SourceVariant v) => shippedKeys.contains('${v.featureId}@${v.id}');

  result.notes.addAll(check.notes.where((n) => n.startsWith('hotfix ')));
  final byFeature = <String, List<Violation>>{};
  for (final violation in check.violations) {
    if (onlyPaths != null && !violation.paths.any(onlyPaths.contains)) continue;
    final dirty = violation.paths.where(dirtyPaths.contains).toList();
    if (dirty.isNotEmpty) {
      result.conflicts.add('${violation.label}: ${dirty.join(', ')} has changes '
          'not staged; stage or stash them, then commit again');
      continue;
    }
    final variant = violation.variant;
    if (variant == null || violation.reason != 'edited in place (${variant.status.name})') {
      switch (violation.kind) {
        case ViolationKind.variant:
          result.conflicts.add('${violation.label}: ${violation.reason}; not '
              'moved automatically');
        case ViolationKind.path:
          result.conflicts.add('${violation.label}: ${violation.reason}. '
              'Shared code does not move into a variant: add new code '
              'instead, or --hotfix path:${violation.label}');
        case ViolationKind.contract:
          result.conflicts.add('${violation.label}: ${violation.reason}. Add '
              'members with a body instead, or --hotfix '
              '${violation.label.split(' ').first}@contract');
        case ViolationKind.collision:
          result.conflicts.add('${violation.label}: ${violation.reason}; '
              'varia fix --pr renumbers it');
        case ViolationKind.expired || ViolationKind.release:
          break;
      }
      continue;
    }
    (byFeature[variant.featureId!] ??= []).add(violation);
  }

  final git = Git(root);
  for (final MapEntry(key: featureId, value: violations) in byFeature.entries) {
    final feature = baseScan.feature(featureId);
    final retired = {
      ...?check.tipIds[featureId],
      if (feature != null) ...await git.retiredIds(p.dirname(feature.path)),
    };
    await _FeatureFix(
      project: project,
      featureId: featureId,
      violations: violations,
      baseFiles: baseFiles,
      baseScan: baseScan,
      scan: scan,
      isShipped: isShipped,
      intents: intents,
      ask: ask,
      result: result,
      dryRun: dryRun,
      ticket: ticket,
      created: created,
      retired: retired,
    ).run();
  }
  if (!dryRun && result.subclassFiles.isNotEmpty) {
    final analyzed = await pruneUnusedImports(root, result.subclassFiles);
    for (final path in result.subclassFiles.where((f) => !analyzed.contains(f))) {
      final file = File(p.join(root, path));
      file.writeAsStringSync(file.readAsStringSync().replaceFirst(
          '\n', '\n// Imports copied as they are; drop the unused ones.\n'
              '// ignore_for_file: unused_import\n'));
    }
  }
  return result;
}

/// The pull request moment: variants made in this branch whose id another
/// branch shipped first get the next free id (`varia rename`).
Future<List<String>> renumberCollisions({
  required VariaProject project,
  required String base,
  bool dryRun = false,
}) async {
  final check = await checkShippedVariants(project: project, base: base);
  final baseScan = check.baseScan!;
  final git = Git(project.root);
  final done = <String>[];
  for (final violation in check.violations) {
    if (violation.kind != ViolationKind.collision) continue;
    final [featureId, id] = violation.label.split('@');
    final scan = project.scan();
    final mine = scan
        .variantsOf(featureId)
        .where((v) => v.id == id && v.path == violation.paths.first)
        .firstOrNull;
    if (mine == null || mine.status.isShipped) continue;
    final feature = baseScan.feature(featureId) ?? scan.feature(featureId);
    final newId = nextId([
      ...scan.variantsOf(featureId).map((v) => v.id),
      ...baseScan.variantsOf(featureId).map((v) => v.id),
      ...?check.tipIds[featureId],
      if (feature != null) ...await git.retiredIds(p.dirname(feature.path)),
    ]);
    final plan = planRename(
        project: project, variant: mine, featureId: featureId, newId: newId);
    done.add('${dryRun ? 'would renumber' : 'renumbered'} $featureId@$id → '
        '$featureId@$newId (${violation.reason})');
    if (!dryRun) plan.apply(project.root);
  }
  return done;
}

/// An edited member that moves into the new variant.
class _MemberMove {
  _MemberMove(this.from, this.member, this.inBase, this.editedFile, this.baseMember);

  final SourceVariant from;
  final ClassMemberSource member;
  final bool inBase;
  final ParsedDartFile editedFile;
  final ClassMemberSource? baseMember;

  String get text {
    final clean = VariaTag.strip(member.text);
    return inBase ? addOverride(clean) : clean;
  }
}

class _FeatureFix {
  _FeatureFix({
    required this.project,
    required this.featureId,
    required this.violations,
    required this.baseFiles,
    required this.baseScan,
    required this.scan,
    required this.isShipped,
    required this.intents,
    required this.ask,
    required this.result,
    required this.dryRun,
    required this.ticket,
    required this.created,
    required this.retired,
  });

  final VariaProject project;
  final String featureId;
  final List<Violation> violations;
  final Map<String, String> baseFiles;
  final ProjectScan baseScan;
  final ProjectScan scan;
  final bool Function(SourceVariant) isShipped;
  final Intents intents;
  final AskIntent? ask;
  final AutoVariantResult result;
  final bool dryRun;
  final String? ticket;
  final String? created;
  final Set<String> retired;

  String get root => project.root;
  String read(String path) => File(p.join(root, path)).readAsStringSync();

  Future<Intent?> _ask(FixQuestion question) async {
    final answer = await ask?.call(question);
    if (answer == null || !question.options.contains(answer)) {
      result.questions.add(question);
      return null;
    }
    return answer;
  }

  Future<void> run() async {
    final atBase = baseScan.variantsOf(featureId);
    final chain = FeatureChain(atBase, baseFiles);
    final shipped = atBase.where(isShipped).toList()
      ..sort((a, b) => idNumber(a.id).compareTo(idNumber(b.id)));
    final newest = shipped.last;
    final target = (scan
            .variantsOf(featureId)
            .where((v) =>
                v.status == VariantStatus.dev &&
                !atBase.any((b) => b.className == v.className))
            .toList()
          ..sort((a, b) => idNumber(a.id).compareTo(idNumber(b.id))))
        .lastOrNull;

    final moves = <_MemberMove>[];
    final keep = <String, List<ClassMemberSource>>{}; // path → hotfix members
    final problems = <String>[];
    final asked = result.questions.length;
    SourceVariant? copyOf; // the newest, changed beyond its methods

    outer:
    for (final violation in violations) {
      final edited = violation.variant!;
      final label = '$featureId@${edited.id}';
      if (edited.status == VariantStatus.deprecated) {
        problems.add('$label is deprecated: it gets no new version. A fix of '
            'it is a hotfix: // varia: hotfix above the member, or '
            'varia fix --hotfix $label');
        continue;
      }
      final isNewest = edited.className == newest.className;
      final alone = violations.length == 1;
      final entryOnly =
          violation.paths.length == 1 && violation.paths.single == edited.path;
      final file = File(p.join(root, edited.path));
      if (!file.existsSync()) {
        problems.add('$label: its file moved; move the edit by hand');
        continue;
      }
      final current = file.readAsStringSync();
      final base = baseFiles[edited.path]!;
      final reasons = <String>[];
      final diff = entryOnly
          ? MemberDiff.of(base, current, edited.className, reasons: reasons)
          : null;
      if (diff == null) {
        if (isNewest && alone) {
          copyOf = edited;
          continue;
        }
        final why = reasons.firstOrNull ?? 'files besides the class changed';
        final children = [
          for (final v in chain.descendants(edited.className))
            if (isShipped(v)) v.id,
        ];
        problems.add(children.isNotEmpty
            ? '$label: $why, and ${sortIds(children).join(', ')} extend it: a '
                'copy would lose what they change. Make the change in '
                '${newest.id} (varia fix moves it), or varia flatten first'
            : '$label: $why, and ${newest.id} does not run this code. A fix '
                'of ${edited.id}: --hotfix $label. A new version from it: '
                'varia variant $featureId --from ${edited.id}');
        continue;
      }
      final baseFile = ParsedDartFile(base);
      final baseClass = baseFile.classNamed(edited.className)!;
      final baseMembers = {for (final m in baseFile.membersOf(baseClass)) m.key: m};

      for (final m in diff.changed) {
        final where = '$label.${m.name}';
        final intent = intentOf(
          intents: intents,
          featureId: featureId,
          variantId: edited.id,
          member: m,
          editedSource: current,
          baseMember: baseMembers[m.key],
          baseSource: base,
        );
        final reach = chain.reach(edited.className, m.key);
        final reached = sortIds([
          for (final v in reach.keys)
            if (isShipped(v)) v.id,
        ]);
        if (intent == Intent.hotfix) {
          (keep[edited.path] ??= []).add(m);
          continue;
        }
        Intent? decided;
        if (isNewest) {
          decided = Intent.newVersion;
        } else if (reach[newest] == Reach.inherits) {
          decided = intent ??
              await _ask(FixQuestion(where, reached, Intent.values,
                  '${m.name} of ${edited.id} also runs in ${reached.where((id) => id != edited.id).join(', ')}: '
                  'a fix for ${reached.join(', ')} (hotfix), or a new version '
                  'on top of ${newest.id} (new)?'));
        } else if (reach[newest] == Reach.viaSuper) {
          problems.add('$where: ${newest.id} overrides ${m.name} and calls '
              'super.${m.name}, so the edit runs inside ${newest.id} too, and '
              'a new variant cannot change only that part. Make the change in '
              '${newest.id} (varia fix moves it), or --hotfix $where to fix '
              '${reached.join(', ')}');
          continue;
        } else {
          final portable = _portable(chain, newest, edited, m.key);
          final own = chain.declares(newest.className, m.name);
          if (intent == Intent.newVersion && portable) {
            decided = Intent.newVersion;
          } else if (intent == Intent.newVersion) {
            problems.add('$where: ${newest.id} ${own ? 'has its own ${m.name}' : 'does not extend ${edited.id}'}; '
                'make the change in ${newest.id}, or start from ${edited.id}: '
                'varia variant $featureId --from ${edited.id}');
            continue;
          } else {
            decided = await _ask(FixQuestion(
                where,
                reached,
                [Intent.hotfix, if (portable) Intent.newVersion],
                '${newest.id} does not run ${m.name} of ${edited.id} '
                '(${own ? 'it has its own' : 'it does not extend ${edited.id}'}): '
                'a fix of ${reached.join(', ')} (hotfix)'
                '${portable ? ', or the same change on top of ${newest.id}, whose ${m.name} is the same code (new)' : ''}?'));
          }
        }
        if (decided == null) continue;
        if (decided == Intent.hotfix) {
          (keep[edited.path] ??= []).add(m);
          continue;
        }
        final into = target != null ? target.parentClass : newest.className;
        if (!chain.superCallsKeep(m, from: edited.className, into: into)) {
          if (isNewest && alone && target == null) {
            copyOf = edited;
            moves.clear();
            keep.clear();
            break outer;
          }
          problems.add('$where calls ${m.superRefs.map((x) => 'super.$x').join(', ')}, '
              'which in the new variant would run other code; make the '
              'change by hand: varia variant $featureId --from ${edited.id}');
          continue;
        }
        moves.add(_MemberMove(edited, m, diff.inBase.contains(m.key),
            diff.editedFile, baseMembers[m.key]));
      }
    }

    // Two versions edited the same member: which one wins is not ours to say.
    final byKey = <String, Set<String>>{};
    for (final m in moves) {
      (byKey[m.member.key] ??= {}).add(m.from.id);
    }
    for (final MapEntry(:key, value: ids) in byKey.entries) {
      if (ids.length > 1) {
        problems.add('$featureId: ${key.split(':').last} was edited in '
            '${sortIds(ids).join(' and ')}; keep the edit in one of them');
      }
    }
    final unanswered = result.questions.sublist(asked);
    for (final q in unanswered) {
      result.conflicts.add('${q.target}: ${q.why} Answer with '
          '${q.options.map((o) => '--${o.word} ${q.target}').join(' or ')}, '
          'or a // varia: ${q.options.map((o) => o.word).join('|')} comment '
          'above it');
    }
    if (problems.isNotEmpty || unanswered.isNotEmpty) {
      result.conflicts.addAll(problems);
      return;
    }

    for (final MapEntry(key: path, value: members) in keep.entries) {
      final variant = violations.firstWhere((v) => v.variant!.path == path).variant!;
      result.notes.add('hotfix $featureId@${variant.id}: '
          '${members.map((m) => m.name).join(', ')} stay${members.length == 1 ? 's' : ''} '
          '(reach${members.length == 1 ? 'es' : ''} '
          '${sortIds({for (final m in members) for (final v in chain.reach(variant.className, m.key).keys) if (isShipped(v)) v.id}).join(', ')})');
    }

    final copied = copyOf;
    if (copied != null) {
      _copyNewest(copied, target, atBase);
      return;
    }
    if (moves.isEmpty) return;
    final made = target == null
        ? _newSubclass(newest, moves, atBase)
        : _intoTarget(target, moves);
    if (made == null) return;
    for (final edited in {for (final m in moves) m.from}) {
      final kept = keep[edited.path];
      final base = baseFiles[edited.path]!;
      _write(
          edited.path,
          kept == null
              ? base
              : _applyMembers(base, edited.className, kept,
                  ParsedDartFile(read(edited.path)), edited.path, edited.path),
          'restore');
    }
    final from = sortIds({for (final m in moves) m.from.id}).map((id) => '$featureId@$id');
    result.actions.add('moved the edits of ${from.join(', ')} into ${made.label}'
        '${target == null ? ' (new)' : ''}');
    _turnOn(project, made.flag, made.label, result, dryRun);
  }

  void _write(String path, String content, String action) {
    final past = switch (action) {
      'create' => 'created',
      'update' => 'updated',
      'restore' => 'restored',
      _ => action,
    };
    result.actions.add('${dryRun ? 'would $action' : past} $path');
    result.written.add(path);
    if (dryRun) return;
    File(p.join(root, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  String _newId(List<SourceVariant> atBase) => nextId([
        ...scan.variantsOf(featureId).map((v) => v.id),
        ...atBase.map((v) => v.id),
        ...retired,
      ]);

  /// Where a new variant [newId] goes: next to [like], in the same layout
  /// (its own `vN/` folder, or a file beside it).
  static String newPathLike(SourceVariant like, String newId) {
    final entry = like.path;
    final folder = p.basename(p.dirname(entry)) == like.id;
    final base = p.basenameWithoutExtension(entry);
    final fileName = '${base.contains(like.id) ? _replaceLast(base, like.id, newId) : '${base}_$newId'}.dart';
    return folder
        ? p.join(p.dirname(p.dirname(entry)), newId, fileName)
        : p.join(p.dirname(entry), fileName);
  }

  /// A new variant extending [newest] that overrides the moved members.
  _Target? _newSubclass(SourceVariant newest, List<_MemberMove> moves,
      List<SourceVariant> atBase) {
    final newId = _newId(atBase);
    final flag = '${featureId}_$newId';
    final label = '$featureId@$newId';
    final newClass = renameWithId(newest.className, newest.id, newId);
    final newPath = newPathLike(newest, newId);
    if (File(p.join(root, newPath)).existsSync()) {
      result.conflicts.add('$label: $newPath already exists');
      return null;
    }
    final seen = <String>{};
    final imports = <String>[];
    for (final m in moves) {
      for (final i in m.editedFile.imports) {
        final line = relocateImports(m.editedFile.importText(i), from: m.from.path, to: newPath);
        if (seen.add(_importKey(i, m.from.path))) imports.add(line);
      }
    }
    imports.add("import '${posixPath(p.relative(newest.path, from: p.dirname(newPath)))}';");
    final newestFile = ParsedDartFile(baseFiles[newest.path]!);
    final ctor = superConstructor(newestFile, newestFile.classNamed(newest.className)!, newClass);
    final args = annotationArgs(newest, newId, flag,
        owner: moves.first.from.owner ?? newest.owner, ticket: ticket, created: created);
    final annotation = args.join(', ').length > 60
        ? '@Variant(\n  ${args.join(',\n  ')},\n)'
        : '@Variant(${args.join(', ')})';
    final members = [
      if (ctor != null) ctor,
      for (final m in moves) m.text,
    ];
    final from = sortIds({for (final m in moves) m.from.id});
    _write(newPath, '''
// Made by varia fix (auto variant): ${newest.id} with the edited members of ${from.join(', ')}.
${imports.join('\n')}

$annotation
class $newClass extends ${newest.className} {
  ${members.join('\n\n  ')}
}
''', 'create');
    result.subclassFiles.add(newPath);
    result.actions.add('$label overrides ${moves.map((m) => '${m.member.name} (from ${m.from.id})').join(', ')} '
        'on top of ${newest.id}');
    return (label: label, flag: flag);
  }

  /// [target], the dev variant this branch already made, gets the moved
  /// members: added as overrides, or in place of its own copy of them while
  /// that copy is still the shipped code.
  _Target? _intoTarget(SourceVariant target, List<_MemberMove> moves) {
    final label = '$featureId@${target.id}';
    final source = read(target.path);
    final file = ParsedDartFile(source);
    final cls = file.classNamed(target.className);
    if (cls == null) {
      result.conflicts.add('$label: ${target.className} not found in ${target.path}');
      return null;
    }
    final own = {for (final m in file.membersOf(cls)) m.key: m};
    final edits = <(int, int, String)>[];
    final appended = <String>[];
    for (final m in moves) {
      final mine = own[m.member.key];
      if (mine == null) {
        appended.add('\n  ${m.text}\n');
        continue;
      }
      final old = m.baseMember;
      String renamed(String text) => text.replaceAll(
          RegExp('\\b${RegExp.escape(m.from.className)}\\b'), target.className);
      if (old == null || normalizeCode(mine.text) != normalizeCode(renamed(old.text))) {
        result.conflicts.add('$featureId@${m.from.id}.${m.member.name}: already '
            'changed in $label; edit it there');
        return null;
      }
      edits.add((mine.node.offset, mine.node.end, VariaTag.strip(m.member.text)));
    }
    var text = source;
    final at = file.closingBracketOf(cls);
    text = text.substring(0, at) + appended.join() + text.substring(at);
    edits.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (start, end, replacement) in edits) {
      text = text.substring(0, start) + replacement + text.substring(end);
    }
    for (final m in moves) {
      text = _withImports(text, target.path, m.editedFile, m.from.path);
    }
    _write(target.path, text, 'update');
    return (label: label, flag: target.flag);
  }

  /// The newest variant changed beyond its methods: the new variant (or the
  /// one of this branch) becomes a copy of its file.
  void _copyNewest(SourceVariant newest, SourceVariant? target, List<SourceVariant> atBase) {
    final current = scan
        .variantsOf(featureId)
        .where((v) => v.className == newest.className)
        .firstOrNull;
    final violation = violations.single;
    if (current == null) {
      result.conflicts.add('$featureId@${newest.id}: its file moved; move the edit by hand');
      return;
    }
    final move = _Move(
      project: project,
      featureId: featureId,
      shipped: newest,
      current: current,
      baseFiles: baseFiles,
      touched: violation.paths,
      result: result,
      dryRun: dryRun,
    );
    final made = target == null
        ? move.intoNew(newId: _newId(atBase), ticket: ticket, created: created)
        : move.intoExisting(target);
    if (made != null) _turnOn(project, made.flag, made.label, result, dryRun);
  }
}

/// Whether the edit of [key] in [edited] can be made on top of [newest]:
/// [newest] has its own copy of the member, the same code as [edited] had.
bool _portable(FeatureChain chain, SourceVariant newest, SourceVariant edited, String key) {
  final theirs = chain.members[newest.className]?[key];
  final mine = chain.members[edited.className]?[key];
  if (theirs == null || mine == null) return false;
  String plain(String text, String cls) =>
      normalizeCode(text.replaceAll(RegExp('\\b${RegExp.escape(cls)}\\b'), '#'));
  return plain(theirs.text, newest.className) == plain(mine.text, edited.className);
}

String _importKey(ImportDirective i, String from) {
  final uri = i.uri.stringValue ?? '';
  return uri.contains(':') ? uri : posixPath(p.normalize(p.join(p.dirname(from), uri)));
}

/// The new or updated variant of a move: its label and flag.
typedef _Target = ({String label, String? flag});

class _Move {
  _Move({
    required this.project,
    required this.featureId,
    required this.shipped,
    required this.current,
    required this.baseFiles,
    required this.touched,
    required this.result,
    required this.dryRun,
  });

  final VariaProject project;
  final String featureId;

  /// The shipped variant as it is at the base.
  final SourceVariant shipped;

  /// The same variant in the working tree (with the edits).
  final SourceVariant current;
  final Map<String, String> baseFiles;
  final List<String> touched;
  final AutoVariantResult result;
  final bool dryRun;

  String get root => project.root;
  String get entry => shipped.path;
  bool get entryTouched => touched.contains(entry);
  List<String> get otherFiles => [for (final t in touched) if (t != entry) t];
  String get shippedLabel => '$featureId@${shipped.id}';

  String read(String path) => File(p.join(root, path)).readAsStringSync();

  void write(String path, String content, String action) {
    result.actions.add('${dryRun ? 'would $action' : _past(action)} $path');
    result.written.add(path);
    if (dryRun) return;
    File(p.join(root, path))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  static String _past(String action) => switch (action) {
        'create' => 'created',
        'update' => 'updated',
        'restore' => 'restored',
        _ => action,
      };

  void restore(Iterable<String> paths) {
    for (final path in paths) {
      final content = baseFiles[path];
      if (content != null) write(path, content, 'restore');
    }
  }

  /// A new variant [newId]: a copy of the shipped entry file with the
  /// edits, the other edited files forked into it.
  _Target? intoNew({required String newId, String? ticket, String? created}) {
    final flag = '${featureId}_$newId';
    final newPath = _FeatureFix.newPathLike(shipped, newId);
    if (File(p.join(root, newPath)).existsSync()) {
      result.conflicts.add('$featureId@$newId: $newPath already exists');
      return null;
    }
    final label = '$featureId@$newId';
    final reasons = <String>[];
    if (entryTouched && otherFiles.isEmpty) {
      MemberDiff.of(baseFiles[entry]!, read(entry), shipped.className, reasons: reasons);
    }
    final plan = planVariantCopy(
      root: root,
      source: current,
      newId: newId,
      flag: flag,
      created: created,
      ticket: ticket,
    );
    for (final MapEntry(key: path, value: content) in plan.entries) {
      write(path, content, 'create');
    }
    result.actions.add('$label is a copy of ${shipped.id}'
        '${reasons.isEmpty ? '' : ' (${reasons.first})'}');
    if (!_forkOthers(p.dirname(newPath), {...project.sources(), ...plan})) {
      return null;
    }
    restore(touched);
    result.actions.add('moved the edits of $shippedLabel into $label (new)');
    return (label: label, flag: flag);
  }

  /// [target], a dev variant this branch already made, gets the other
  /// edited files of the newest shipped variant. A change of its entry file
  /// beyond its methods has to be made in [target] by hand.
  _Target? intoExisting(SourceVariant target) {
    final label = '$featureId@${target.id}';
    if (entryTouched) {
      result.conflicts.add('$shippedLabel: more than its methods changed; '
          'make the change in ${target.path} by hand');
      return null;
    }
    if (target.parentClass == shipped.className) {
      // Overrides cannot reach the other files: make it a copy first.
      final flattened = flattenVariant(
        variant: target,
        variantSource: read(target.path),
        parent: current,
        parentSource: baseFiles[entry]!,
      );
      write(target.path, flattened, 'update');
      result.actions.add('$label is now a copy of ${shipped.id} (flattened)');
    }
    if (!_forkOthers(p.dirname(target.path), project.sources(), existing: true)) {
      return null;
    }
    restore(touched);
    result.actions.add('moved the edits of $shippedLabel into $label');
    return (label: label, flag: target.flag);
  }

  /// Copies the other edited files of the shipped variant into [targetDir]
  /// (as `varia fork`), or updates copies made before when they still match
  /// the base.
  bool _forkOthers(String targetDir, Map<String, String> sources,
      {bool existing = false}) {
    final sourceDir = p.dirname(entry);
    for (final path in otherFiles) {
      final copy = p.join(targetDir, p.relative(path, from: sourceDir));
      final copyFile = File(p.join(root, copy));
      if (copyFile.existsSync()) {
        final expected = relocateImports(baseFiles[path] ?? '', from: path, to: copy);
        if (copyFile.readAsStringSync() != expected) {
          result.conflicts.add('$path: ${p.basename(targetDir)} already changed '
              'its copy $copy; make the change there by hand');
          return false;
        }
        write(copy, relocateImports(read(path), from: path, to: copy), 'update');
        continue;
      }
      if (dryRun) {
        result.actions.add('would create $copy (fork of $path)');
        result.written.add(copy);
        continue;
      }
      final fork = forkFile(
        root: root,
        path: path,
        sourceDir: sourceDir,
        targetDir: targetDir,
        sources: sources,
      );
      if (fork == null) return false;
      result.written
        ..add(fork.created)
        ..addAll(fork.updated);
      result.actions.add('created ${fork.created} (fork of $path)');
    }
    return true;
  }
}

/// The `@Variant` arguments of a new variant [id] made from [like]: its
/// app versions and `requires`, plus who owns it, the ticket and the date.
List<String> annotationArgs(SourceVariant like, String id, String flag,
        {String? owner, String? ticket, String? created}) =>
    [
      "'$id'",
      "flag: '$flag'",
      if (like.minAppVersion != null) "minAppVersion: '${like.minAppVersion}'",
      if (like.maxAppVersion != null) "maxAppVersion: '${like.maxAppVersion}'",
      if (like.requiresSource != null) 'requires: ${like.requiresSource}',
      if (owner != null) "owner: '$owner'",
      if (ticket != null) "ticket: '$ticket'",
      if (created != null) "created: '$created'",
    ];

/// [source] (the file of [className] at [path]) with [members] in place of
/// its own (or added), plus the imports of [edited] (a file at [editedPath])
/// they need: the base of a shipped variant with its hotfixes kept.
String _applyMembers(String source, String className, List<ClassMemberSource> members,
    ParsedDartFile edited, String path, String editedPath) {
  final file = ParsedDartFile(source);
  final cls = file.classNamed(className)!;
  final own = {for (final m in file.membersOf(cls)) m.key: m};
  final edits = <(int, int, String)>[];
  final appended = <String>[];
  for (final m in members) {
    final mine = own[m.key];
    if (mine == null) {
      appended.add('\n  ${m.text}\n');
    } else {
      edits.add((mine.node.offset, mine.node.end, m.text));
    }
  }
  var text = source;
  final at = file.closingBracketOf(cls);
  text = text.substring(0, at) + appended.join() + text.substring(at);
  edits.sort((a, b) => b.$1.compareTo(a.$1));
  for (final (start, end, replacement) in edits) {
    text = text.substring(0, start) + replacement + text.substring(end);
  }
  return _withImports(text, path, edited, editedPath);
}

/// [source] (a file at [path]) plus the imports of [edited] (a file at
/// [editedPath]) it lacks, relocated.
String _withImports(String source, String path, ParsedDartFile edited, String editedPath) {
  final have = {for (final i in ParsedDartFile(source).imports) _importKey(i, path)};
  final missing = <String>[];
  for (final i in edited.imports) {
    final key = _importKey(i, editedPath);
    if (have.contains(key) || key == posixPath(path)) continue;
    have.add(key);
    missing.add(relocateImports(edited.importText(i), from: editedPath, to: path));
  }
  if (missing.isEmpty) return source;
  final imports = ParsedDartFile(source).imports;
  final at = imports.isEmpty ? 0 : imports.last.end;
  return '${source.substring(0, at)}\n${missing.join('\n')}${source.substring(at)}';
}

String _replaceLast(String input, String from, String to) {
  final index = input.lastIndexOf(from);
  return input.substring(0, index) + to + input.substring(index + from.length);
}

/// Turns [flag] on in the dev environment, so whoever made the edit sees it.
void _turnOn(VariaProject project, String? flag, String label,
    AutoVariantResult result, bool dryRun) {
  if (flag == null) return;
  final envName = project.config.devEnvironment;
  final path = p.join(project.config.environmentsDir, '$envName.yaml');
  final file = File(p.join(project.root, path));
  if (!file.existsSync()) {
    result.actions.add('turn $label on with the "$flag" flag (no $path)');
    return;
  }
  final text = file.readAsStringSync();
  final doc = loadYaml(text);
  final flags = doc is YamlMap ? doc['flags'] : null;
  if (flags is YamlMap && flags[flag] == true) return;
  final editor = YamlEditor(text);
  if (flags is YamlMap) {
    editor.update(['flags', flag], true);
  } else {
    editor.update(['flags'], {flag: true});
  }
  result.actions.add('${dryRun ? 'would turn' : 'turned'} on "$flag" in $path');
  result.written.add(path);
  if (!dryRun) file.writeAsStringSync(editor.toString());
}

/// [variantSource] of [variant], a variant that extends [parent], made a
/// copy of [parentSource] with its own annotation, name and members: the
/// same code, no longer extending another variant (so [parent] can go).
String flattenVariant({
  required SourceVariant variant,
  required String variantSource,
  required SourceVariant parent,
  required String parentSource,
}) {
  final parentScan = SourceScanner().scan(parent.path, parentSource).variants
      .firstWhere((v) => v.className == parent.className);
  final annotation = variantSource.substring(variant.annotationStart, variant.annotationEnd);
  var text = parentSource.substring(0, parentScan.annotationStart) +
      annotation +
      parentSource.substring(parentScan.annotationEnd);
  text = text.replaceAll(
      RegExp('\\b${RegExp.escape(parent.className)}\\b'), variant.className);
  text = relocateImports(text, from: parent.path, to: variant.path);

  final own = ParsedDartFile(variantSource);
  final ownClass = own.classNamed(variant.className)!;
  final ownMembers = [
    for (final m in own.membersOf(ownClass))
      if (!m.isConstructor) m,
  ];
  final copy = ParsedDartFile(text);
  final copyClass = copy.classNamed(variant.className)!;
  final copyMembers = {for (final m in copy.membersOf(copyClass)) m.key: m};
  final edits = <(int, int, String)>[];
  final appended = <String>[];
  for (final m in ownMembers) {
    final there = copyMembers[m.key];
    if (there == null) {
      appended.add('\n  ${m.text}\n');
    } else {
      edits.add((there.node.offset, there.node.end, m.text));
    }
  }
  final at = copy.closingBracketOf(copyClass);
  text = text.substring(0, at) + appended.join() + text.substring(at);
  edits.sort((a, b) => b.$1.compareTo(a.$1));
  for (final (start, end, replacement) in edits) {
    text = text.substring(0, start) + replacement + text.substring(end);
  }

  // The imports the overrides needed, without the one of the parent.
  final parentFile = posixPath(parent.path);
  final have = ParsedDartFile(text).imports.map((i) => i.uri.stringValue).toSet();
  final extra = [
    for (final i in own.imports)
      if (!have.contains(i.uri.stringValue) &&
          !(i.uri.stringValue != null &&
              !i.uri.stringValue!.contains(':') &&
              posixPath(p.normalize(p.join(p.dirname(variant.path), i.uri.stringValue!))) ==
                  parentFile))
        variantSource.substring(i.offset, i.end),
  ];
  if (extra.isNotEmpty) {
    final imports = ParsedDartFile(text).imports;
    final where = imports.isEmpty ? 0 : imports.last.end;
    text = '${text.substring(0, where)}\n${extra.join('\n')}${text.substring(where)}';
  }
  return text;
}
