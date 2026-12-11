import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../auto_variant.dart';
import '../edit_rules.dart';
import '../git.dart';
import '../lifecycle.dart';
import '../project.dart';
import 'base.dart';
import 'check.dart' show hotfixArgs;

/// `varia fix`: the auto variant, in one of three moments.
///
/// - **dev** (default): while you work. Moves edits of shipped variants into
///   a new variant against where the branch started, asks what an
///   ambiguous edit is when there is a terminal, and never stages anything.
/// - **commit** (`--commit`, the pre-commit hook of `varia init --hooks`):
///   only the staged files; stages what it moved and stops the commit so
///   you can review it.
/// - **pr** (`--pr`): before opening or updating a pull request, against
///   the latest `origin/<base_branch>`: renumbers variants another branch
///   shipped first, then moves the edits.
class FixCommand extends VariaCommand {
  FixCommand() {
    argParser
      ..addFlag('commit',
          negatable: false,
          help: 'Commit moment (pre-commit hook): only staged files; stage the '
              'result and stop the commit when something moved.')
      ..addFlag('pr',
          negatable: false,
          help: 'Pull request moment: fetch base_branch, compare with '
              'origin/<base_branch>, renumber ids another branch took first.')
      ..addOption('base',
          help: 'Git ref to compare with. Default: where this branch left '
              'base_branch of varia.yaml (main), else HEAD.')
      ..addMultiOption('new',
          help: 'An edit of an older version is a new version: checkout@v1 '
              'or checkout@v1.total. Same as // varia: new above the member.')
      ..addMultiOption('hotfix',
          help: 'An edit is a fix of the shipped code, kept where it is: '
              'checkout@v1 or checkout@v1.total. Same as // varia: hotfix.')
      ..addMultiOption('allow', hide: true, help: 'Old name of --hotfix.')
      ..addFlag('dry-run', negatable: false, help: 'Only print what would be done.')
      ..addFlag('json', negatable: false, help: 'Print the result as JSON (never asks).')
      ..addFlag('build',
          defaultsTo: true, help: 'Run build_runner after moving the edits.');
  }

  @override
  String get name => 'fix';

  @override
  String get description =>
      'Auto variant: move edits of shipped variants into a new variant '
      '(moments: while you work, --commit, --pr).';

  @override
  Future<int> run() async {
    final project = loadProject();
    final git = Git(root);
    final commit = argResults!['commit'] as bool;
    final pr = argResults!['pr'] as bool;
    final dryRun = argResults!['dry-run'] as bool;
    final json = argResults!['json'] as bool;
    if (commit && pr) usageException('Pass --commit or --pr, not both.');
    final notes = <String>[];

    if (pr && !await git.fetch(project.config.baseBranch)) {
      notes.add('could not fetch origin ${project.config.baseBranch}; using what is here');
    }
    final base = argResults!['base'] as String? ??
        await git.forkPoint(project.config.baseBranch);

    final renumbered = pr
        ? await renumberCollisions(project: project, base: base, dryRun: dryRun)
        : const <String>[];

    Set<String>? only;
    var dirty = const <String>{};
    if (commit) {
      only = await git.staged();
      dirty = (await git.unstaged()).intersection(only);
    }
    final interactive = !commit && !pr && !json && !dryRun && stdin.hasTerminal;
    final result = await autoVariant(
      project: project,
      base: base,
      dryRun: dryRun,
      ticket: ticketFromBranch(await git.branch(), project.config),
      created: today(),
      hotfix: hotfixArgs(argResults!),
      newVersion: {...argResults!['new'] as List<String>},
      ask: interactive ? _askOnTerminal : null,
      onlyPaths: only,
      dirtyPaths: dirty,
    );
    result.actions.insertAll(0, renumbered);
    result.notes.insertAll(0, notes);
    final changed = result.changed || (renumbered.isNotEmpty && !dryRun);

    if (changed && !dryRun && argResults!['build'] as bool) {
      final failure = await _build();
      if (failure != null) result.notes.add(failure);
    }
    if (changed && !dryRun && commit) {
      final generated = [
        for (final f in ['lib/varia.g.dart', manifestPath])
          if (File(p.join(root, f)).existsSync()) f,
      ];
      await git.run(['add', '-A', '--', ...result.written, ...generated],
          allowFailure: true);
    }

    if (json) {
      out.writeln(const JsonEncoder.withIndent('  ').convert({
        ...result.toJson(),
        'moment': commit ? 'commit' : pr ? 'pr' : 'dev',
        'base': base,
      }));
    } else {
      for (final note in result.notes) {
        out.writeln(dim(note));
      }
      for (final action in result.actions) {
        out.writeln(green(action));
      }
      for (final conflict in result.conflicts) {
        out.writeln(yellow('! $conflict'));
      }
      if (!changed && result.conflicts.isEmpty) {
        out.writeln(green('✓ Nothing to move: no shipped variant was edited.'));
      }
      if (changed && commit) {
        out
          ..writeln()
          ..writeln(bold('Auto variant moved edits of shipped variants into a '
              'new one (staged). Review them and commit again.'));
      }
    }
    if (result.conflicts.isNotEmpty) return 1;
    return changed && commit ? 1 : 0;
  }

  /// Asks on the terminal what an edit is.
  Future<Intent?> _askOnTerminal(FixQuestion question) async {
    final keys = {
      for (final o in question.options)
        o == Intent.newVersion ? 'n' : 'h': o,
    };
    final choices = [
      for (final MapEntry(:key, value: o) in keys.entries)
        '[$key] ${o == Intent.newVersion ? 'new version' : 'hotfix'}',
      '[s] skip',
    ];
    out
      ..writeln(bold(question.target))
      ..writeln('  ${question.why}')
      ..write('  ${choices.join('  ')}: ');
    final answer = stdin.readLineSync()?.trim().toLowerCase() ?? '';
    return keys[answer.isEmpty ? '' : answer[0]];
  }

  /// `dart run build_runner build`, when the project uses it; the failure, if
  /// any.
  Future<String?> _build() async {
    final pubspec = File(p.join(root, 'pubspec.yaml'));
    if (!pubspec.existsSync() ||
        !pubspec.readAsStringSync().contains('build_runner')) {
      return null;
    }
    final run = await Process.run(
        'dart', ['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
        workingDirectory: root, runInShell: Platform.isWindows);
    return run.exitCode == 0
        ? 'dart run build_runner build'
        : '! build_runner failed; run it yourself:\n${run.stdout}${run.stderr}';
  }
}
