import 'dart:io';

import 'package:path/path.dart' as p;

import '../imports.dart';
import '../project.dart';
import '../source_scanner.dart';
import 'base.dart';
import 'variant.dart' show renameWithId;

/// `varia rename checkout v3 v4` renames a variant still in development:
/// folder, files, class, annotation id, default flag, imports pointing at it
/// and environment files. Used when two branches created the same id.
class RenameCommand extends VariaCommand {
  RenameCommand() {
    argParser
      ..addOption('flag',
          help: 'New flag name (default: renamed only if it was '
              '<feature>_<old id>).')
      ..addFlag('dry-run', negatable: false, help: 'Only print what would be done.');
  }

  @override
  String get name => 'rename';

  @override
  String get description =>
      'Rename a variant still in dev (e.g. two branches both created v3).';

  @override
  String get invocation => 'varia rename <feature> <old id> <new id>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 3) usageException('Pass <feature> <old id> <new id>.');
    final [featureId, oldId, newId] = rest;
    if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(newId) ||
        newId == 'off' ||
        newId == 'auto') {
      usageException('Invalid variant id "$newId".');
    }
    final project = loadProject();
    final scan = project.scan();
    final variants = scan.variantsOf(featureId);
    if (scan.feature(featureId) == null) {
      usageException('Unknown feature "$featureId".');
    }
    final variant = variants.where((v) => v.id == oldId).firstOrNull;
    if (variant == null) usageException('Unknown variant "$featureId@$oldId".');
    if (variants.any((v) => v.id == newId)) {
      usageException('"$featureId@$newId" already exists.');
    }
    if (!variant.idIsLiteral) {
      usageException('$featureId@$oldId takes its id from an expression in '
          '${variant.path}; rename it there (and the folder) by hand.');
    }
    if (variant.status.isShipped) {
      usageException('$featureId@$oldId is already shipped '
          '(${variant.status.name}): users depend on its id and flag. '
          'Only variants in dev can be renamed.');
    }

    final plan = planRename(
      project: project,
      variant: variant,
      featureId: featureId,
      newId: newId,
      newFlag: argResults!['flag'] as String?,
    );
    final dryRun = argResults!['dry-run'] as bool;
    for (final change in plan.describe()) {
      out.writeln(dryRun ? 'would $change' : change);
    }
    if (!dryRun) plan.apply(project.root);
    out
      ..writeln()
      ..writeln('${dryRun ? 'Would rename' : 'Renamed'} '
          '${bold('$featureId@$oldId')} → ${bold('$featureId@$newId')}. '
          'Next: dart run build_runner build');
    return 0;
  }
}

class RenamePlan {
  /// Old relative path → new relative path, for files that move.
  final Map<String, String> moves = {};

  /// Relative path (after moves) → new content.
  final Map<String, String> writes = {};
  String? oldDir;

  List<String> describe() => [
        for (final MapEntry(key: from, value: to) in moves.entries)
          if (from != to) 'move   $from → $to',
        for (final path in writes.keys)
          if (!moves.containsValue(path)) 'update $path',
      ];

  void apply(String root) {
    for (final MapEntry(key: from, value: to) in moves.entries) {
      final target = File(p.join(root, to))..parent.createSync(recursive: true);
      File(p.join(root, from)).renameSync(target.path);
    }
    for (final MapEntry(key: path, value: content) in writes.entries) {
      File(p.join(root, path)).writeAsStringSync(content);
    }
    final dir = oldDir;
    if (dir != null) {
      final old = Directory(p.join(root, dir));
      if (old.existsSync() && old.listSync(recursive: true).whereType<File>().isEmpty) {
        old.deleteSync(recursive: true);
      }
    }
  }
}

RenamePlan planRename({
  required VariaProject project,
  required SourceVariant variant,
  required String featureId,
  required String newId,
  String? newFlag,
}) {
  final oldId = variant.id;
  final sources = project.sources();
  final plan = RenamePlan();
  final dir = p.dirname(variant.path);
  final folderBased = p.basename(dir) == oldId;
  final newClass = renameWithId(variant.className, oldId, newId);
  final flag = newFlag ??
      (variant.flag == '${featureId}_$oldId' ? '${featureId}_$newId' : variant.flag);

  String renamedFile(String path) {
    final base = p.basenameWithoutExtension(path);
    final index = base.lastIndexOf(oldId);
    if (index < 0) return path;
    final renamed = base.substring(0, index) + newId + base.substring(index + oldId.length);
    return p.join(p.dirname(path), '$renamed${p.extension(path)}');
  }

  // 1. Files that move.
  if (folderBased) {
    plan.oldDir = dir;
    final newDir = p.join(p.dirname(dir), newId);
    for (final file in sources.keys.where((f) => isInside(f, dir))) {
      final inside = p.join(newDir, p.relative(file, from: dir));
      plan.moves[file] = file == variant.path ? renamedFile(inside) : inside;
    }
  } else {
    plan.moves[variant.path] = renamedFile(variant.path);
  }

  // 2. Content: class name and annotation in the variant's own file, and
  // relative imports everywhere that point at moved files.
  for (final MapEntry(key: file, value: text) in sources.entries) {
    final newPath = plan.moves[file] ?? file;
    var content = text;
    if (file == variant.path) {
      content = _rewriteAnnotation(content, variant, newId, flag);
    }
    if (plan.moves.containsKey(file)) {
      content = content.replaceAll(
          RegExp('\\b${RegExp.escape(variant.className)}\\b'), newClass);
    }
    content = relocateImports(content,
        from: file, to: newPath, redirects: plan.moves);
    if (content != text || newPath != file) plan.writes[newPath] = content;
  }

  // 3. Environment files: pins and flag values.
  final envDir = Directory(p.join(project.root, project.config.environmentsDir));
  if (envDir.existsSync()) {
    for (final env in envDir.listSync().whereType<File>()) {
      if (!env.path.endsWith('.yaml') && !env.path.endsWith('.yml')) continue;
      final text = env.readAsStringSync();
      var content = text.replaceAllMapped(
        RegExp('^(\\s*${RegExp.escape(featureId)}\\s*:\\s*)${RegExp.escape(oldId)}(\\s*(#.*)?)\$',
            multiLine: true),
        (m) => '${m[1]}$newId${m[2]}',
      );
      final oldFlag = variant.flag;
      if (oldFlag != null && flag != null && oldFlag != flag) {
        content = content.replaceAllMapped(
          RegExp('^(\\s*)${RegExp.escape(oldFlag)}(\\s*:)', multiLine: true),
          (m) => '${m[1]}$flag${m[2]}',
        );
      }
      if (content != text) {
        plan.writes[p.relative(env.path, from: project.root)] = content;
      }
    }
  }
  return plan;
}

String _rewriteAnnotation(
    String content, SourceVariant variant, String newId, String? flag) {
  var args = variant.args.replaceFirstMapped(
    RegExp(r'''^(\s*r?)(['"])([^'"]*)\2'''),
    (m) => '${m[1]}${m[2]}$newId${m[2]}',
  );
  if (flag != null && variant.flag != null && flag != variant.flag) {
    args = args.replaceFirstMapped(
      RegExp('''(\\bflag\\s*:\\s*r?)(['"])${RegExp.escape(variant.flag!)}\\2'''),
      (m) => '${m[1]}${m[2]}$flag${m[2]}',
    );
  }
  final open = content.indexOf('(', variant.annotationStart);
  return content.substring(0, open + 1) +
      args +
      content.substring(variant.annotationEnd - 1);
}
