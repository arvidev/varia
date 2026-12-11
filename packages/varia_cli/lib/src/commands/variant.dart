import 'dart:io';

import 'package:path/path.dart' as p;

import '../git.dart';
import '../imports.dart';
import '../lifecycle.dart';
import '../source_scanner.dart';
import 'base.dart';

/// `varia variant checkout` copies the newest variant into a new one so the
/// change is made by addition instead of editing shipped code.
class VariantCommand extends VariaCommand {
  VariantCommand() {
    argParser
      ..addOption('from', help: 'Variant to start from (default: the newest).')
      ..addOption('id', help: 'Id of the new variant (default: next number).')
      ..addOption('flag',
          help: 'Flag that turns it on (default: <feature>_<id>).')
      ..addFlag('full',
          negatable: false,
          help: 'Copy every file of the source variant folder. By default only '
              'the entry file is copied and the rest is imported from the '
              'source variant; copy more with `varia fork <file>`.')
      ..addFlag('dry-run', negatable: false, help: 'Only print what would be done.');
  }

  @override
  String get name => 'variant';

  @override
  String get description =>
      'Create a new variant of a feature by copying an existing one.';

  @override
  String get invocation => 'varia variant <feature> [--from v1] [--id v2]';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Pass exactly one feature id.');
    final featureId = rest.single;
    final scan = loadProject().scan();
    if (scan.feature(featureId) == null) {
      usageException('Unknown feature "$featureId". Known: '
          '${scan.features.map((f) => f.id).join(', ')}');
    }
    final variants = scan.variantsOf(featureId);
    if (variants.isEmpty) usageException('Feature "$featureId" has no variants.');

    final fromId = argResults!['from'] as String?;
    final source = fromId == null
        ? variants.last
        : variants.firstWhere((v) => v.id == fromId,
            orElse: () => usageException('Unknown variant "$featureId@$fromId".'));
    final newId = (argResults!['id'] as String?) ??
        await nextFreeId(root, scan.feature(featureId)!, variants.map((v) => v.id));
    if (variants.any((v) => v.id == newId)) {
      usageException('Variant "$featureId@$newId" already exists.');
    }
    final flag = (argResults!['flag'] as String?) ?? '${featureId}_$newId';
    final ticket = ticketFromBranch(await Git(root).branch(), loadProject().config);
    final plan = planVariantCopy(
      root: root,
      source: source,
      newId: newId,
      flag: flag,
      full: argResults!['full'] as bool,
      created: today(),
      ticket: ticket,
    );

    for (final entry in plan.entries) {
      if (File(p.join(root, entry.key)).existsSync()) {
        out.writeln(red('✗ ${entry.key} already exists.'));
        return 1;
      }
    }
    final dryRun = argResults!['dry-run'] as bool;
    for (final entry in plan.entries) {
      out.writeln('${dryRun ? 'would create' : green('created')} ${entry.key}');
      if (!dryRun) {
        File(p.join(root, entry.key))
          ..createSync(recursive: true)
          ..writeAsStringSync(entry.value);
      }
    }
    out
      ..writeln()
      ..writeln('New variant ${bold('$featureId@$newId')} '
          '(copied from ${source.id}, status dev, flag "$flag").')
      ..writeln('Next:')
      ..writeln('  1. Make your change in the new files; ${source.id} stays untouched.')
      ..writeln('     Need to change a file still imported from ${source.id}? '
          'Copy it first:')
      ..writeln('     varia fork <path/in/${source.id}/file.dart>')
      ..writeln('  2. dart run build_runner build')
      ..writeln('  3. Turn it on with the "$flag" flag or the debug panel.');
    return 0;
  }
}

/// [nextId] that also skips the ids of variants deleted from the folder of
/// [feature] (found in git history): an id, and its flag, is never reused.
Future<String> nextFreeId(String root, SourceFeature feature, Iterable<String> ids) async =>
    nextId([...ids, ...await Git(root).retiredIds(p.dirname(feature.path))]);

/// Next id after the highest numbered one: v1, v2 → v3.
String nextId(Iterable<String> ids) {
  var highest = 0;
  var prefix = 'v';
  for (final id in ids) {
    final match = RegExp(r'^(.*?)(\d+)$').firstMatch(id);
    if (match == null) continue;
    final number = int.parse(match[2]!);
    if (number >= highest) {
      highest = number;
      prefix = match[1]!;
    }
  }
  return '$prefix${highest + 1}';
}

/// New files (relative path → content) for a copy of [source] as [newId].
///
/// When the variant lives in a folder named after it (`checkout/v1/`), the
/// new one goes to a sibling folder (`checkout/v2/`) holding only the entry
/// file, which keeps importing everything else from the source variant (safe:
/// shipped variants never change). With [full], the whole folder is copied.
/// Variants not in their own folder get a copy of their file next to it.
Map<String, String> planVariantCopy({
  required String root,
  required SourceVariant source,
  required String newId,
  required String flag,
  bool full = false,
  String? created,
  String? ticket,
}) {
  final file = source.path;
  final dir = p.dirname(file);
  final folderBased = p.basename(dir) == source.id;
  final newClass = renameWithId(source.className, source.id, newId);
  final plan = <String, String>{};

  String newFileName(String path) {
    final base = p.basenameWithoutExtension(path);
    final renamed = base.contains(source.id)
        ? _replaceLast(base, source.id, newId)
        : '${base}_$newId';
    return '$renamed.dart';
  }

  final annotationFile = folderBased
      ? p.join(p.dirname(dir), newId, newFileName(file))
      : p.join(dir, newFileName(file));
  final rewritten = rewriteVariantSource(
    File(p.join(root, file)).readAsStringSync(),
    source: source,
    newId: newId,
    newClass: newClass,
    flag: flag,
    created: created,
    ticket: ticket,
  );
  plan[annotationFile] = full
      ? rewritten
      : relocateImports(rewritten, from: file, to: annotationFile);

  if (folderBased && full) {
    final others = Directory(p.join(root, dir))
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => p.relative(f.path, from: root))
        .where((f) => f != file && !f.endsWith('.g.dart'));
    for (final other in others) {
      final target = p.join(p.dirname(dir), newId, p.relative(other, from: dir));
      plan[target] = File(p.join(root, other)).readAsStringSync();
    }
  }
  return plan;
}

/// Copies the variant source with a new class name and a fresh annotation.
String rewriteVariantSource(
  String content, {
  required SourceVariant source,
  required String newId,
  required String newClass,
  required String flag,
  String? created,
  String? ticket,
}) {
  final args = [
    "'$newId'",
    "flag: '$flag'",
    if (source.minAppVersion != null) "minAppVersion: '${source.minAppVersion}'",
    if (source.maxAppVersion != null) "maxAppVersion: '${source.maxAppVersion}'",
    if (source.requiresSource != null) 'requires: ${source.requiresSource}',
    if (source.owner != null) "owner: '${source.owner}'",
    if (ticket != null) "ticket: '$ticket'",
    if (created != null) "created: '$created'",
  ];
  final annotation = args.join(', ').length > 60
      ? '@Variant(\n  ${args.join(',\n  ')},\n)'
      : '@Variant(${args.join(', ')})';
  final rewritten = content.substring(0, source.annotationStart) +
      annotation +
      content.substring(source.annotationEnd);
  return rewritten.replaceAll(
      RegExp('\\b${RegExp.escape(source.className)}\\b'), newClass);
}

/// CheckoutV1 + v1→v2 = CheckoutV2; Checkout + v1→v2 = CheckoutV2.
String renameWithId(String className, String oldId, String newId) {
  String capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
  final oldCap = capitalize(oldId);
  if (className.endsWith(oldCap)) {
    return className.substring(0, className.length - oldCap.length) + capitalize(newId);
  }
  if (className.contains(oldCap)) return _replaceLast(className, oldCap, capitalize(newId));
  return '$className${capitalize(newId)}';
}

String _replaceLast(String input, String from, String to) {
  final index = input.lastIndexOf(from);
  return input.substring(0, index) + to + input.substring(index + from.length);
}
