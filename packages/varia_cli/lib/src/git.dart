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
