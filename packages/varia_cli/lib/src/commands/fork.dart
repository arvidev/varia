import 'dart:io';

import 'package:path/path.dart' as p;

import '../imports.dart';
import 'base.dart';

/// `varia fork lib/.../v1/widgets/card.dart` copies one file of a variant
/// into a newer variant (that still imports it) so it can be changed there.
class ForkCommand extends VariaCommand {
  ForkCommand() {
    argParser
      ..addOption('into',
          help: 'Target variant id (default: the newest variant of the feature).')
      ..addFlag('dry-run', negatable: false, help: 'Only print what would be done.');
  }

  @override
  String get name => 'fork';

  @override
  String get description =>
      'Copy one file from a variant into a newer variant, to change it there.';

  @override
  String get invocation => 'varia fork <file> [--into v2] [--dry-run]';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Pass exactly one file.');
    final path = p.isAbsolute(rest.single)
        ? p.relative(rest.single, from: root)
        : p.normalize(rest.single);
    if (!File(p.join(root, path)).existsSync()) {
      usageException('File not found: $path');
    }

    final project = loadProject();
    final scan = project.scan();
    final source = scan.variants.where((v) {
      final dir = p.dirname(v.path);
      return p.basename(dir) == v.id && isInside(path, dir);
    }).firstOrNull;
    if (source == null || source.featureId == null) {
      usageException('$path is not inside a variant folder (e.g. checkout/v1/).');
    }
    final variants = scan.variantsOf(source.featureId!);
    final intoId = argResults!['into'] as String? ?? variants.last.id;
    final target = variants.where((v) => v.id == intoId).firstOrNull;
    if (target == null) {
      usageException('Unknown variant "${source.featureId}@$intoId".');
    }
    if (target.id == source.id) {
      usageException('$path already belongs to ${target.id}. '
          'Create a new variant first: varia variant ${source.featureId}');
    }
    if (target.status.isShipped) {
      usageException('${source.featureId}@${target.id} is already shipped '
          '(${target.status.name}); fork into a variant still in dev.');
    }
    final sourceDir = p.dirname(source.path);
    final targetDir = p.dirname(target.path);
    if (p.basename(targetDir) != target.id) {
      usageException('${target.id} is not in its own folder ($targetDir).');
    }

    final dryRun = argResults!['dry-run'] as bool;
    final result = forkFile(
      root: root,
      path: path,
      sourceDir: sourceDir,
      targetDir: targetDir,
      sources: project.sources(),
      write: !dryRun,
    );
    if (result == null) {
      out.writeln(red('✗ ${p.join(targetDir, p.relative(path, from: sourceDir))} '
          'already exists.'));
      return 1;
    }
    final (created, updatedVerb) =
        dryRun ? ('would create', 'would update') : ('created', 'updated');
    out.writeln(green('$created ${result.created}'));
    for (final updated in result.updated) {
      out.writeln('$updatedVerb $updated');
    }
    if (result.stillUsingOriginal.isNotEmpty) {
      out
        ..writeln()
        ..writeln(yellow('These ${source.id} files used by ${target.id} still '
            'import the original:'));
      for (final file in result.stillUsingOriginal) {
        out.writeln('    $file   →  varia fork $file');
      }
    }
    return 0;
  }
}

class ForkResult {
  ForkResult(this.created, this.updated, this.stillUsingOriginal);
  final String created;
  final List<String> updated;
  final List<String> stillUsingOriginal;
}

/// Copies [path] (inside [sourceDir]) to the same place inside [targetDir]
/// and points the target variant's imports at the copy. Returns `null` if
/// the copy already exists. [sources] maps every project file to its content.
/// With [write] false nothing is written: the result says what would be.
ForkResult? forkFile({
  required String root,
  required String path,
  required String sourceDir,
  required String targetDir,
  required Map<String, String> sources,
  bool write = true,
}) {
  final relative = p.relative(path, from: sourceDir);
  final newPath = p.join(targetDir, relative);
  if (File(p.join(root, newPath)).existsSync()) return null;

  // Files of the source variant already copied into the target.
  final redirects = <String, String>{path: newPath};
  for (final file in sources.keys) {
    if (!isInside(file, sourceDir)) continue;
    final copy = p.join(targetDir, p.relative(file, from: sourceDir));
    if (sources.containsKey(copy)) redirects[file] = copy;
  }

  final content = File(p.join(root, path)).readAsStringSync();
  final forked =
      relocateImports(content, from: path, to: newPath, redirects: redirects);
  if (write) {
    File(p.join(root, newPath))
      ..createSync(recursive: true)
      ..writeAsStringSync(forked);
  }

  final updated = <String>[];
  for (final MapEntry(key: file, value: text) in sources.entries) {
    if (!isInside(file, targetDir)) continue;
    final rewritten =
        relocateImports(text, from: file, to: file, redirects: {path: newPath});
    if (rewritten != text) {
      if (write) File(p.join(root, file)).writeAsStringSync(rewritten);
      updated.add(file);
    }
  }

  // Source-variant files the target still reaches that import the original.
  final reached = <String>{};
  final queue = [
    for (final file in sources.keys)
      if (isInside(file, targetDir)) file,
    newPath,
  ];
  while (queue.isNotEmpty) {
    final file = queue.removeLast();
    final text = file == newPath ? forked : sources[_key(sources, file)];
    if (text == null) continue;
    for (final imported in relativeImportsOf(text, file)) {
      final key = _key(sources, imported);
      if (key == null || !isInside(key, sourceDir) || !reached.add(key)) continue;
      queue.add(key);
    }
  }
  final still = [
    for (final file in reached)
      if (relativeImportsOf(sources[file]!, file).contains(posixPath(path))) file,
  ]..sort();

  return ForkResult(newPath, updated, still);
}

String? _key(Map<String, String> sources, String posix) {
  for (final key in sources.keys) {
    if (posixPath(key) == posix) return key;
  }
  return null;
}

/// Files that import (relatively) something inside [dir].
List<String> importersOf(String dir, Map<String, String> sources) => [
      for (final MapEntry(key: file, value: text) in sources.entries)
        if (!isInside(file, dir) &&
            relativeImportsOf(text, file).any((t) => isInside(t, dir)))
          file,
    ]..sort();

