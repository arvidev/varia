import 'dart:convert';
import 'dart:io';

class GitException implements Exception {
  GitException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Thin wrapper over the git binary, rooted at a directory.
class Git {
  Git(this.root);

  final String root;

  Future<String> run(List<String> args, {bool allowFailure = false}) async {
    final result = await Process.run('git', args, workingDirectory: root);
    if (result.exitCode != 0 && !allowFailure) {
      throw GitException('git ${args.join(' ')} failed: ${result.stderr}');
    }
    return result.exitCode == 0 ? result.stdout as String : '';
  }

  /// Content of [path] at [ref], or `null` if it did not exist.
  Future<String?> show(String ref, String path) async {
    final result =
        await Process.run('git', ['show', '$ref:./$path'], workingDirectory: root);
    return result.exitCode == 0 ? result.stdout as String : null;
  }

  /// Paths (relative to [root]) under [dirs] at [ref] whose content
  /// matches [pattern].
  Future<List<String>> grep(String ref, String pattern, List<String> dirs) async {
    final out = await run(
      ['grep', '-l', '-E', pattern, ref, '--', ...dirs],
      allowFailure: true, // exit code 1 = no match
    );
    return out
        .split('\n')
        .where((l) => l.isNotEmpty)
        .map((l) => l.substring(l.indexOf(':') + 1))
        .toList();
  }

  /// Every file under [dirs] at [ref] (path relative to [root] → content),
  /// read with a single `git cat-file --batch` process.
  Future<Map<String, String>> readFiles(String ref, List<String> dirs) async {
    final listing = await run(['ls-tree', '-r', '-z', '--name-only', ref, '--', ...dirs]);
    final paths = listing.split('\x00').where((p) => p.isNotEmpty).toList();
    if (paths.isEmpty) return {};
    final process = await Process.start('git', ['cat-file', '--batch'],
        workingDirectory: root);
    final bytes = <int>[];
    final done = process.stdout.listen(bytes.addAll).asFuture<void>();
    process.stderr.drain<void>();
    for (final path in paths) {
      process.stdin.writeln('$ref:./$path');
    }
    await process.stdin.close();
    await done;
    await process.exitCode;

    final files = <String, String>{};
    var offset = 0;
    for (final path in paths) {
      final headerEnd = bytes.indexOf(10, offset); // '\n'
      final header = utf8.decode(bytes.sublist(offset, headerEnd)).split(' ');
      offset = headerEnd + 1;
      if (header.length < 3 || header[1] != 'blob') continue; // missing
      final size = int.parse(header[2]);
      files[path] = utf8.decode(bytes.sublist(offset, offset + size),
          allowMalformed: true);
      offset += size + 1; // content + '\n'
    }
    return files;
  }

  /// The day each of [paths] was added (`yyyy-mm-dd`), from the history;
  /// files never committed are left out.
  Future<Map<String, String>> createdDates(List<String> paths) async {
    if (paths.isEmpty) return const {};
    final out = await run([
      'log', '--diff-filter=A', '--relative', '--format=@%as', '--name-only',
      '--', ...paths,
    ], allowFailure: true);
    final dates = <String, String>{};
    String? date;
    for (final line in out.split('\n')) {
      if (line.startsWith('@')) {
        date = line.substring(1);
      } else if (line.isNotEmpty && date != null) {
        dates[line] = date; // older commits come later: the first add wins
      }
    }
    return dates;
  }

  /// The current branch, `null` when detached or outside a repository.
  Future<String?> branch() async {
    final out = (await run(['branch', '--show-current'], allowFailure: true)).trim();
    return out.isEmpty ? null : out;
  }

  /// Whether [ref] names a commit.
  Future<bool> exists(String ref) async =>
      (await run(['rev-parse', '--verify', '-q', '$ref^{commit}'],
              allowFailure: true))
          .trim()
          .isNotEmpty;

  /// Where the current branch left [baseBranch] (`origin/<baseBranch>` when
  /// it exists): the base a pull request is compared with. `HEAD` when there
  /// is no such branch.
  Future<String> forkPoint(String baseBranch) async {
    for (final ref in ['origin/$baseBranch', baseBranch]) {
      if (!await exists(ref)) continue;
      final base = (await run(['merge-base', 'HEAD', ref], allowFailure: true)).trim();
      if (base.isNotEmpty) return base;
    }
    return 'HEAD';
  }

  /// Paths staged for the next commit (relative to the root).
  Future<Set<String>> staged() async => _names(
      await run(['diff', '--cached', '--relative', '--name-only'], allowFailure: true));

  /// Paths with changes not staged yet.
  Future<Set<String>> unstaged() async =>
      _names(await run(['diff', '--relative', '--name-only'], allowFailure: true));

  static Set<String> _names(String out) =>
      {for (final l in out.split('\n')) if (l.trim().isNotEmpty) l.trim()};

  /// `git fetch origin <branch>`; whether it worked.
  Future<bool> fetch(String branch) async {
    final r = await Process.run('git', ['fetch', '-q', 'origin', branch],
        workingDirectory: root);
    return r.exitCode == 0;
  }

  /// Variant ids that once existed under [dir] and were deleted: taken from
  /// deleted paths named after them (`v2/...` or `..._v2.dart`), so a new
  /// variant never reuses the id (and flag) of an old one.
  Future<Set<String>> retiredIds(String dir) async {
    final out = await run(
        ['log', '--diff-filter=D', '--relative', '--format=', '--name-only', '--', dir],
        allowFailure: true);
    final ids = <String>{};
    for (final line in out.split('\n')) {
      for (final m in RegExp(r'(?:^|/)(v\d+)/|_(v\d+)\.dart$').allMatches(line)) {
        ids.add(m[1] ?? m[2]!);
      }
    }
    return ids;
  }

  /// Files changed between [ref] and the working tree.
  Future<List<FileChange>> diff(String ref, List<String> dirs) async {
    final out = await run(['diff', '--relative', '--name-status', '-M', ref, '--', ...dirs]);
    return [
      for (final line in out.split('\n').where((l) => l.isNotEmpty))
        FileChange.parse(line),
    ];
  }
}

class FileChange {
  FileChange(this.status, this.path, [this.newPath]);

  factory FileChange.parse(String line) {
    final parts = line.split('\t');
    return FileChange(parts[0][0], parts[1], parts.length > 2 ? parts[2] : null);
  }

  /// `A`, `M`, `D`, `R`...
  final String status;
  final String path;
  final String? newPath;

  bool get isRemoval => status == 'D' || status == 'R';
}
