import 'package:path/path.dart' as p;

final _directive = RegExp(
  r'''^(\s*(?:import|export|part)\s+)(['"])([^'"]+)\2''',
  multiLine: true,
);

final _posix = p.Context(style: p.Style.posix);

String _toPosix(String path) => p.split(path).join('/');

/// Rewrites relative `import`/`export`/`part` URIs of a file moving from
/// [from] to [to] (paths relative to the project root) so they keep pointing
/// at the same files. [redirects] maps an original target to a new one (used
/// when a file was copied into the new variant).
String relocateImports(
  String content, {
  required String from,
  required String to,
  Map<String, String> redirects = const {},
}) {
  final fromDir = _posix.dirname(_toPosix(from));
  final toDir = _posix.dirname(_toPosix(to));
  final posixRedirects = {
    for (final e in redirects.entries) _toPosix(e.key): _toPosix(e.value),
  };
  return content.replaceAllMapped(_directive, (m) {
    final uri = m[3]!;
    if (uri.contains(':')) return m[0]!; // package:, dart:
    var target = _posix.normalize(_posix.join(fromDir, uri));
    target = posixRedirects[target] ?? target;
    final relocated = _posix.relative(target, from: toDir);
    return '${m[1]}${m[2]}$relocated${m[2]}';
  });
}

/// Files (relative to the project root) that [path] imports relatively.
Set<String> relativeImportsOf(String content, String path) {
  final dir = _posix.dirname(_toPosix(path));
  return {
    for (final m in _directive.allMatches(content))
      if (!m[3]!.contains(':')) _posix.normalize(_posix.join(dir, m[3]!)),
  };
}

/// Whether [path] is inside [dir] (both relative to the project root).
bool isInside(String path, String dir) =>
    _posix.isWithin(_toPosix(dir), _toPosix(path));

String posixPath(String path) => _toPosix(path);
