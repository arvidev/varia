import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:path/path.dart' as p;

import 'class_edit.dart';

/// Removes the imports the analyzer reports as unused in [paths] (relative
/// to [root]), resolving them against the project's packages. Returns the
/// files it could analyze; files it could not (no `dart pub get` yet, no
/// analyzer) are left as they are.
Future<Set<String>> pruneUnusedImports(String root, List<String> paths) async {
  final done = <String>{};
  if (paths.isEmpty) return done;
  final absolute = {
    for (final path in paths) path: p.normalize(p.absolute(p.join(root, path))),
  };
  try {
    final collection = AnalysisContextCollection(
      includedPaths: absolute.values.toList(),
    );
    for (final MapEntry(key: path, value: file) in absolute.entries) {
      final result =
          await collection.contextFor(file).currentSession.getErrors(file);
      if (result is! ErrorsResult) continue;
      final unused = [
        for (final d in result.diagnostics)
          if (d.diagnosticCode.lowerCaseName == 'unused_import') d.offset,
      ];
      done.add(path);
      if (unused.isEmpty) continue;
      final source = File(file).readAsStringSync();
      final parsed = ParsedDartFile(source);
      final cuts = [
        for (final i in parsed.imports)
          if (unused.any((o) => o >= i.offset && o < i.end)) (i.offset, i.end),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      var text = source;
      for (final (start, end) in cuts) {
        final lineEnd = end < text.length && text[end] == '\n' ? end + 1 : end;
        text = text.substring(0, start) + text.substring(lineEnd);
      }
      File(file).writeAsStringSync(text);
    }
    await collection.dispose();
  } on Object {
    // Without a resolvable project the imports stay; the generated files
    // say so.
  }
  return done;
}
