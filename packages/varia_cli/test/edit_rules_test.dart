import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:varia_cli/varia_cli.dart';

/// The rules of docs/rules.md: what happens to each kind of edit of shipped
/// code, and what the author can choose.
late Directory repo;

void write(String path, String content) => File(p.join(repo.path, path))
  ..createSync(recursive: true)
  ..writeAsStringSync(content);

String read(String path) => File(p.join(repo.path, path)).readAsStringSync();

bool exists(String path) => File(p.join(repo.path, path)).existsSync();

Future<String> git(List<String> args) async {
  final r = await Process.run('git', args, workingDirectory: repo.path);
  if (r.exitCode != 0) throw StateError('git $args: ${r.stderr}');
  return r.stdout as String;
}

Future<(int, String)> varia(List<String> args) async {
  final out = StringBuffer();
  final code = await runVaria(args, out: out, root: repo.path);
  return (code, out.toString());
}

const contractPath = 'lib/features/checkout/checkout.dart';
String vPath(int n) => 'lib/features/checkout/v$n/checkout_v$n.dart';

const contract = '''
import 'package:varia/varia.dart';

@Feature('checkout')
abstract class Checkout {
  String title();
  int total();
}
''';

/// A variant `v<n>` extending [parent] (another variant, or the contract)
/// with [body].
String variant(int n, String status, String body, {String? parent, bool isDefault = false}) {
  final base = parent == null ? 'Checkout' : 'CheckoutV${parent.substring(1)}';
  final import = parent == null ? "import '../checkout.dart';" : "import '../$parent/checkout_$parent.dart';";
  return '''
import 'package:varia/varia.dart';

$import

@Variant('v$n', flag: 'checkout_v$n', status: VariantStatus.$status${isDefault ? ', isDefault: true' : ''})
class CheckoutV$n extends $base {
$body
}
''';
}

const v1Body = '''
  @override
  String title() => 'v1';

  @override
  int total() => 10;''';

/// Commits [files] on main and starts a branch.
Future<void> base(Map<String, String> files) async {
  write('varia.yaml', 'protected_environments: [prd]\n');
  write('varia/environments/dev.yaml', 'name: dev\nfeatures: {}\nflags: {}\n');
  write('varia/environments/prd.yaml', 'name: prd\nfeatures: {}\n');
  write(contractPath, contract);
  files.forEach(write);
  await git(['init', '-q', '-b', 'main']);
  await git(['config', 'user.email', 'test@example.com']);
  await git(['config', 'user.name', 'test']);
  await git(['add', '.']);
  await git(['commit', '-qm', 'init']);
  await git(['checkout', '-qb', 'feature/PAY-9']);
}

/// v1 (live) ← v2 (live, default): v2 overrides title, inherits total.
Future<void> chain() => base({
      vPath(1): variant(1, 'live', v1Body),
      vPath(2): variant(2, 'live', "  @override\n  String title() => 'v2';",
          parent: 'v1', isDefault: true),
    });

void main() {
  setUp(() async {
    repo = await Directory.systemTemp.createTemp('varia_rules_test');
  });
  tearDown(() => repo.delete(recursive: true));

  group('an edit of an older version that the newest inherits', () {
    setUp(chain);
    void editTotal([String tag = '']) => write(vPath(1),
        read(vPath(1)).replaceFirst('  @override\n  int total() => 10;',
            '$tag  @override\n  int total() => 12;'));

    test('asks: a fix for all, or a new version', () async {
      editTotal();
      final (code, out) = await varia(['fix', '--no-build', '--json']);
      expect(code, 1, reason: out);
      final json = jsonDecode(out) as Map<String, Object?>;
      final question = (json['questions'] as List).single as Map;
      expect(question['target'], 'checkout@v1.total');
      expect(question['reach'], ['v1', 'v2']);
      expect(question['options'], ['new', 'hotfix']);
      expect(exists(vPath(3)), isFalse);
    });

    test('--new makes it a new version on top of the newest', () async {
      editTotal();
      final (code, out) =
          await varia(['fix', '--no-build', '--new', 'checkout@v1.total']);
      expect(code, 0, reason: out);
      expect(out, contains('checkout@v3 overrides total (from v1) on top of v2'));
      final v3 = read(vPath(3));
      expect(v3, contains('class CheckoutV3 extends CheckoutV2 {'));
      expect(v3, contains('int total() => 12;'));
      expect(read(vPath(1)), contains('int total() => 10;'), reason: 'restored');
    });

    test('a // varia: new comment does the same, and does not move along',
        () async {
      editTotal('  // varia: new\n');
      final (code, out) = await varia(['fix', '--no-build']);
      expect(code, 0, reason: out);
      expect(read(vPath(3)), contains('int total() => 12;'));
      expect(read(vPath(3)), isNot(contains('varia: new')));
    });

    test('a // varia: hotfix comment keeps it, and check accepts it', () async {
      editTotal('  // varia: hotfix PAY-1 wrong total\n');
      final (code, out) = await varia(['fix', '--no-build']);
      expect(code, 0, reason: out);
      expect(exists(vPath(3)), isFalse);
      expect(read(vPath(1)), contains('int total() => 12;'));
      final (checkCode, check) = await varia(['check']);
      expect(checkCode, 0, reason: check);
      expect(check, contains('hotfix checkout@v1: total (reaches v1, v2)'));
    });

    test('a hotfix comment already there before does not count again',
        () async {
      editTotal('  // varia: hotfix PAY-1\n');
      await git(['commit', '-qam', 'hotfix']);
      await git(['checkout', '-q', 'main']);
      await git(['merge', '-q', 'feature/PAY-9']);
      await git(['checkout', '-qb', 'feature/PAY-10']);
      write(vPath(1), read(vPath(1)).replaceFirst('=> 12;', '=> 13;'));
      final (code, out) = await varia(['check']);
      expect(code, 1, reason: out);
    });
  });

  test('a method the newest overrides on its own: only a hotfix fits',
      () async {
    await base({
      vPath(1): variant(1, 'live', v1Body),
      vPath(2): variant(2, 'live', '  @override\n  int total() => 20;', parent: 'v1'),
    });
    write(vPath(1), read(vPath(1)).replaceFirst('=> 10;', '=> 11;'));
    final (code, out) = await varia(['fix', '--no-build', '--json']);
    expect(code, 1);
    final question = ((jsonDecode(out) as Map)['questions'] as List).single as Map;
    expect(question['options'], ['hotfix']);
    expect(question['reach'], ['v1']);
    final (newCode, newOut) =
        await varia(['fix', '--no-build', '--new', 'checkout@v1.total']);
    expect(newCode, 1);
    expect(newOut, contains('v2 has its own total'));
  });

  test('a flat newest with the same code takes the change with --new',
      () async {
    await base({
      vPath(1): variant(1, 'live', v1Body),
      vPath(2): variant(2, 'live', v1Body.replaceFirst("'v1'", "'v2'")),
    });
    write(vPath(1), read(vPath(1)).replaceFirst('=> 10;', '=> 11;'));
    final (code, out) =
        await varia(['fix', '--no-build', '--new', 'checkout@v1.total']);
    expect(code, 0, reason: out);
    expect(read(vPath(3)), contains('class CheckoutV3 extends CheckoutV2 {'));
    expect(read(vPath(3)), contains('int total() => 11;'));
  });

  test('the newest calls super: a new variant cannot reach that part',
      () async {
    await base({
      vPath(1): variant(1, 'live', v1Body),
      vPath(2): variant(2, 'live',
          '  @override\n  int total() => super.total() + 1;', parent: 'v1'),
    });
    write(vPath(1), read(vPath(1)).replaceFirst('=> 10;', '=> 11;'));
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 1);
    expect(out, contains('v2 overrides total and calls super.total'));
    final (hotfix, _) =
        await varia(['fix', '--no-build', '--hotfix', 'checkout@v1.total']);
    expect(hotfix, 0);
  });

  test('an edit of the newest calling super of itself becomes a copy',
      () async {
    await base({
      vPath(1): variant(1, 'live', v1Body),
      vPath(2): variant(2, 'live',
          '  @override\n  int total() => super.total() + 1;', parent: 'v1'),
    });
    write(vPath(2), read(vPath(2)).replaceFirst('+ 1', '+ 2'));
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 0, reason: out);
    expect(out, contains('checkout@v3 is a copy of v2'));
    expect(read(vPath(3)), contains('class CheckoutV3 extends CheckoutV1 {'));
    expect(read(vPath(3)), contains('super.total() + 2'));
  });

  test('edits of several versions go into one new variant', () async {
    await chain();
    write(vPath(1), read(vPath(1)).replaceFirst('=> 10;', '=> 11;'));
    write(vPath(2), read(vPath(2)).replaceFirst("=> 'v2'", "=> 'v2!'"));
    final (code, out) =
        await varia(['fix', '--no-build', '--new', 'checkout@v1']);
    expect(code, 0, reason: out);
    final v3 = read(vPath(3));
    expect(v3, contains("String title() => 'v2!';"));
    expect(v3, contains('int total() => 11;'));
    expect(out, contains('moved the edits of checkout@v1, checkout@v2 into checkout@v3 (new)'));
  });

  test('the same member edited in two versions is a conflict', () async {
    await base({
      vPath(1): variant(1, 'live', v1Body),
      vPath(2): variant(2, 'live', v1Body.replaceFirst("'v1'", "'v2'")),
    });
    write(vPath(1), read(vPath(1)).replaceFirst('=> 10;', '=> 11;'));
    write(vPath(2), read(vPath(2)).replaceFirst('=> 10;', '=> 12;'));
    final (code, out) =
        await varia(['fix', '--no-build', '--new', 'checkout@v1']);
    expect(code, 1);
    expect(out, contains('checkout: total was edited in v1 and v2; keep the edit in one of them'));
    expect(exists(vPath(3)), isFalse);
  });

  test('a deprecated variant gets no new version', () async {
    await base({
      vPath(1): variant(1, 'deprecated', v1Body),
      vPath(2): variant(2, 'live', v1Body, isDefault: true),
    });
    write('varia/environments/prd.yaml', 'name: prd\nfeatures:\n  checkout: v1\n');
    await git(['commit', '-qam', 'pin']);
    write(vPath(1), read(vPath(1)).replaceFirst('=> 10;', '=> 11;'));
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 1);
    expect(out, contains('checkout@v1 is deprecated: it gets no new version'));
  });

  test('a new variant skips ids deleted before', () async {
    await base({vPath(1): variant(1, 'live', v1Body)});
    write(vPath(2), variant(2, 'dev', '', parent: 'v1'));
    await git(['add', '.']);
    await git(['commit', '-qm', 'v2']);
    await git(['rm', '-q', vPath(2)]);
    await git(['commit', '-qm', 'drop v2']);
    final (code, out) = await varia(['variant', 'checkout']);
    expect(code, 0, reason: out);
    expect(exists(vPath(3)), isTrue);
  });

  group('check', () {
    setUp(chain);

    test('formatting and comments are not edits', () async {
      write(vPath(1), read(vPath(1))
          .replaceFirst('int total() => 10;', '// the total\n  int total() =>\n      10;'));
      final (code, out) = await varia(['check']);
      expect(code, 0, reason: out);
    });

    test('owner and expiry may change; id, flag and back to dev may not',
        () async {
      write(vPath(1), read(vPath(1)).replaceFirst('status: VariantStatus.live',
          "status: VariantStatus.live, owner: 'team-b', expires: '2030-01-01'"));
      expect((await varia(['check'])).$1, 0);
      write(vPath(1), read(vPath(1)).replaceFirst("flag: 'checkout_v1'", "flag: 'pay_v1'"));
      final (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('flag changed from checkout_v1 to pay_v1'));
      write(vPath(1), read(vPath(1))
          .replaceFirst("flag: 'pay_v1'", "flag: 'checkout_v1'")
          .replaceFirst('VariantStatus.live', 'VariantStatus.dev'));
      final (dev, devOut) = await varia(['check']);
      expect(dev, 1);
      expect(devOut, contains('moved back to dev'));
    });

    test('moving or renaming a file keeps the variant', () async {
      const moved = 'lib/features/checkout/v1/pay_v1.dart';
      await git(['mv', vPath(1), moved]);
      write(vPath(2), read(vPath(2)).replaceFirst('../v1/checkout_v1.dart', '../v1/pay_v1.dart'));
      final (code, out) = await varia(['check']);
      expect(code, 0, reason: out);
      expect(out, contains('moved checkout@v1 to $moved'));
      write(moved, read(moved).replaceFirst('=> 10;', '=> 11;'));
      final (edited, _) = await varia(['check']);
      expect(edited, 1, reason: 'moved and edited');
    });

    test('the contract: a member with a body is fine, an abstract one is not',
        () async {
      write(contractPath, contract.replaceFirst('int total();',
          "int total();\n  String note() => '';"));
      expect((await varia(['check'])).$1, 0);
      write(contractPath, contract.replaceFirst('int total();', 'int total();\n  String note();'));
      final (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('checkout (contract): new abstract note'));
      final (hotfix, _) = await varia(['check', '--hotfix', 'checkout@contract']);
      expect(hotfix, 0);
    });
  });

  test('fix --pr renumbers a variant whose id another branch took first',
      () async {
    await chain();
    // Another branch merges v3 into main after this branch started.
    await git(['checkout', '-qb', 'other', 'main']);
    write('lib/features/checkout/v3/checkout_v3_other.dart',
        variant(3, 'dev', '', parent: 'v2').replaceFirst('class CheckoutV3', 'class CheckoutOtherV3'));
    await git(['add', '.']);
    await git(['commit', '-qm', 'other v3']);
    await git(['checkout', '-q', 'main']);
    await git(['merge', '-q', 'other']);
    await git(['checkout', '-q', 'feature/PAY-9']);
    write(vPath(3), variant(3, 'dev', '', parent: 'v2'));

    final (code, out) = await varia(['check']);
    expect(code, 1);
    expect(out, contains('checkout@v3: id already taken on main by CheckoutOtherV3'));
    final (fix, fixOut) = await varia(['fix', '--pr', '--no-build']);
    expect(fix, 0, reason: fixOut);
    expect(fixOut, contains('renumbered checkout@v3 → checkout@v4'));
    expect(exists(vPath(4)), isTrue);
  });
}
