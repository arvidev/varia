import 'dart:io';

import 'package:path/path.dart' as p;

import '../git.dart';
import '../lifecycle.dart';
import '../make_feature.dart';
import '../prune.dart';
import 'base.dart';
import 'variant.dart' show nextId;

/// Shared by `feature` and `adopt`: options, writing the plan, the report.
abstract class _MakeCommand extends VariaCommand {
  _MakeCommand() {
    argParser
      ..addOption('id', help: 'The id (default: from the class name).')
      ..addFlag('live',
          negatable: false,
          help: 'The class already runs in production: mark the variant live '
              '(protected by varia check). Default: dev.')
      ..addFlag('dry-run', negatable: false, help: 'Only print what would be done.');
  }

  (String, String) fileAndClass() {
    final rest = argResults!.rest;
    if (rest.length != 2) usageException('Pass <file> <Class>.');
    final path = p.isAbsolute(rest[0])
        ? p.relative(rest[0], from: root)
        : p.normalize(rest[0]);
    if (!File(p.join(root, path)).existsSync()) usageException('File not found: $path');
    return (path, rest[1]);
  }

  Future<int> apply(MakePlan Function() make) async {
    final MakePlan plan;
    try {
      plan = make();
    } on MakeError catch (error) {
      out.writeln(red('✗ ${error.message}'));
      return 1;
    }
    final dryRun = argResults!['dry-run'] as bool;
    for (final path in plan.writes.keys) {
      final existed = File(p.join(root, path)).existsSync();
      final verb = existed ? 'update' : 'create';
      out.writeln(dryRun ? 'would $verb $path' : green('${verb}d $path'));
      if (dryRun) continue;
      File(p.join(root, path))
        ..createSync(recursive: true)
        ..writeAsStringSync(plan.writes[path]!);
    }
    if (!dryRun) await pruneUnusedImports(root, plan.prune);
    out.writeln();
    for (final note in plan.notes) {
      out.writeln(note);
    }
    if (!dryRun) {
      out.writeln(dim('Next: dart run build_runner build'));
    }
    return 0;
  }

  Future<String?> ticket() async =>
      ticketFromBranch(await Git(root).branch(), loadProject().config);
}

/// `varia feature lib/payment_service.dart PaymentService`: a class becomes a
/// feature (the contract stays in the file) with its code as v1.
class FeatureCommand extends _MakeCommand {
  @override
  String get name => 'feature';

  @override
  String get description =>
      'Turn a class into a feature: the file keeps the class as the contract '
      'and its code becomes v1.';

  @override
  String get invocation => 'varia feature <file> <Class> [--id payment] [--live]';

  @override
  Future<int> run() async {
    final (file, className) = fileAndClass();
    final ticketId = await ticket();
    return apply(() => planFeature(
          project: loadProject(),
          file: file,
          className: className,
          id: argResults!['id'] as String?,
          live: argResults!['live'] as bool,
          created: today(),
          ticket: ticketId,
        ));
  }
}

/// `varia adopt lib/fake_payment.dart FakePayment --feature payment`: a
/// class becomes a variant of a feature, where it is.
class AdoptCommand extends _MakeCommand {
  AdoptCommand() {
    argParser.addOption('feature', help: 'The feature it becomes a variant of.');
  }

  @override
  String get name => 'adopt';

  @override
  String get description =>
      'Turn a class into a variant of a feature: it extends the contract and '
      'gets @Variant with the next id.';

  @override
  String get invocation => 'varia adopt <file> <Class> --feature <id> [--id v3] [--live]';

  @override
  Future<int> run() async {
    final (file, className) = fileAndClass();
    final feature = argResults!['feature'] as String? ??
        usageException('Pass --feature <id>.');
    final ticketId = await ticket();
    return apply(() => planAdopt(
          project: loadProject(),
          file: file,
          className: className,
          featureId: feature,
          id: argResults!['id'] as String?,
          live: argResults!['live'] as bool,
          created: today(),
          ticket: ticketId,
          nextId: nextId,
        ));
  }
}
