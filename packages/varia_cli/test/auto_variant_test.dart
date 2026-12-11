import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:varia_cli/varia_cli.dart';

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

const contract = '''
import 'package:varia/varia.dart';

@Feature('checkout', owner: 'payments')
abstract class Checkout {
  String title();
  String subtitle() => '';
}
''';

const v1 = '''
import 'package:varia/varia.dart';

import '../checkout.dart';
import 'helper.dart';

@Variant('v1', isDefault: true, status: VariantStatus.live)
class CheckoutV1 extends Checkout {
  CheckoutV1(this.api);

  final Object api;

  @override
  String title() => helper('Pay');

  @override
  String subtitle() => 'Secure';

  String _secret() => 'x';

  String usesSecret() => _secret();
}
''';

const v1Path = 'lib/features/checkout/v1/checkout_v1.dart';
const v2Path = 'lib/features/checkout/v2/checkout_v2.dart';

void main() {
  setUp(() async {
    repo = await Directory.systemTemp.createTemp('varia_auto_test');
    write('varia.yaml', 'protected_environments: [prd]\n');
    write('varia/environments/dev.yaml', 'name: dev\nfeatures: {}\nflags: {}\n');
    write('varia/environments/prd.yaml', 'name: prd\nfeatures:\n  checkout: v1\n');
    write('lib/features/checkout/checkout.dart', contract);
    write(v1Path, v1);
    write('lib/features/checkout/v1/helper.dart', 'String helper(String s) => s;\n');
    await git(['init', '-q', '-b', 'main']);
    await git(['config', 'user.email', 'test@example.com']);
    await git(['config', 'user.name', 'test']);
    await git(['add', '.']);
    await git(['commit', '-qm', 'init']);
    await git(['checkout', '-qb', 'feature/PAY-42-green']);
  });

  tearDown(() => repo.delete(recursive: true));

  test('an edited method becomes a new variant that overrides it', () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 0, reason: out);
    expect(out, contains('checkout@v2 overrides title (from v1) on top of v1'));
    expect(read(v1Path), v1, reason: 'v1 goes back to the base');
    final v2 = read(v2Path);
    expect(v2, contains("import '../v1/checkout_v1.dart';"));
    expect(v2, contains("import '../v1/helper.dart';"));
    expect(v2, contains("'v2',\n  flag: 'checkout_v2',\n  ticket: 'PAY-42',\n  created: '"));
    expect(v2, contains('class CheckoutV2 extends CheckoutV1 {'));
    expect(v2, contains('CheckoutV2(super.api);'));
    expect(v2, contains("@override\n  String title() => helper('Pay now');"));
    expect(v2, isNot(contains('subtitle')));
    expect(read('varia/environments/dev.yaml'), contains('checkout_v2: true'));

    final scan = VariaProject.load(repo.path).scan();
    final variant = scan.variantsOf('checkout').last;
    expect(variant.id, 'v2');
    expect(variant.parentClass, 'CheckoutV1');
  });

  test('later edits in the same branch go to the same variant', () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    await varia(['fix', '--no-build']);
    await git(['add', '.']);
    await git(['commit', '-qm', 'v2']);

    write(v1Path, v1.replaceFirst("'Secure'", "'Safe'"));
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 0, reason: out);
    expect(out, contains('moved the edits of checkout@v1 into checkout@v2'));
    expect(exists('lib/features/checkout/v3/checkout_v3.dart'), isFalse);
    final v2 = read(v2Path);
    expect(v2, contains("helper('Pay now')"));
    expect(v2, contains("String subtitle() => 'Safe';"));
    expect(read(v1Path), v1);
  });

  test('editing again what the branch variant already changed is a conflict',
      () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    await varia(['fix', '--no-build']);
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Buy')"));
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 1);
    expect(out, contains('checkout@v1.title: already changed in checkout@v2; edit it there'));
    expect(read(v1Path), contains("helper('Buy')"), reason: 'left as edited');
  });

  test('a change that needs private names becomes a copy', () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", 'helper(_secret())'));
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 0, reason: out);
    expect(out, contains('is a copy of v1 (title uses _secret, private to the file)'));
    final v2 = read(v2Path);
    expect(v2, contains('class CheckoutV2 extends Checkout {'));
    expect(v2, contains('helper(_secret())'));
    expect(v2, contains("import '../v1/helper.dart';"));
    expect(read(v1Path), v1);
  });

  test('an edited helper file is forked into the new variant', () async {
    write('lib/features/checkout/v1/helper.dart', "String helper(String s) => '[\$s]';\n");
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 0, reason: out);
    expect(read('lib/features/checkout/v2/helper.dart'), contains("'[\$s]'"));
    expect(read(v2Path), contains("import 'helper.dart';"));
    expect(read('lib/features/checkout/v1/helper.dart'), 'String helper(String s) => s;\n');
  });

  test('a branch variant made of overrides is flattened for a helper edit',
      () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    await varia(['fix', '--no-build']);
    write('lib/features/checkout/v1/helper.dart', "String helper(String s) => '[\$s]';\n");
    final (code, out) = await varia(['fix', '--no-build']);
    expect(code, 0, reason: out);
    expect(out, contains('checkout@v2 is now a copy of v1 (flattened)'));
    final v2 = read(v2Path);
    expect(v2, contains('class CheckoutV2 extends Checkout {'));
    expect(v2, contains("helper('Pay now')"));
    expect(v2, contains("import 'helper.dart';"));
    expect(read('lib/features/checkout/v2/helper.dart'), contains("'[\$s]'"));
  });

  test('dry run writes nothing', () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    final (code, out) = await varia(['fix', '--dry-run']);
    expect(code, 0, reason: out);
    expect(out, contains('would create $v2Path'));
    expect(exists(v2Path), isFalse);
    expect(read(v1Path), contains('Pay now'));
  });

  test('the hook stages the move and stops the commit', () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    final (unstaged, skipped) = await varia(['fix', '--commit', '--no-build']);
    expect(unstaged, 0, reason: 'only staged files count: $skipped');
    await git(['add', v1Path]);
    final (code, out) = await varia(['fix', '--commit', '--no-build']);
    expect(code, 1);
    expect(out, contains('Review them and commit again'));
    final staged = await git(['diff', '--cached', '--name-only']);
    expect(staged, contains(v2Path));
    expect(staged, contains('varia/environments/dev.yaml'));
    final (again, _) = await varia(['fix', '--commit', '--no-build']);
    expect(again, 0, reason: 'nothing left to move');
  });

  test('init --hooks installs the pre-commit hook once', () async {
    final (code, out) = await varia(['init', '--hooks']);
    expect(code, 0);
    expect(out, contains('created .git/hooks/pre-commit'));
    expect(read('.git/hooks/pre-commit'), contains('varia fix --commit'));
    final (_, again) = await varia(['init', '--hooks']);
    expect(again, contains('exists  .git/hooks/pre-commit'));
  });

  test('flatten makes a copy that check accepts on a shipped variant',
      () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    await varia(['fix', '--no-build']);
    write(v2Path, read(v2Path).replaceFirst("flag: 'checkout_v2',", "flag: 'checkout_v2',\n  status: VariantStatus.live,"));
    await git(['add', '.']);
    await git(['commit', '-qm', 'v2 live']);
    await git(['checkout', '-q', 'main']);
    await git(['merge', '-q', 'feature/PAY-42-green']);

    final (cleanCode, cleanup) = await varia(['cleanup']);
    expect(cleanCode, 0);
    expect(cleanup, isNot(contains('extends it')), reason: 'v1 is not deprecated');

    final (code, out) = await varia(['flatten', 'checkout', 'v2']);
    expect(code, 0, reason: out);
    expect(read(v2Path), contains('class CheckoutV2 extends Checkout {'));
    expect(read(v2Path), contains("helper('Pay now')"));
    expect(read(v2Path), contains('CheckoutV2(this.api);'));
    final (checkCode, check) = await varia(['check']);
    expect(checkCode, 0, reason: check);
    expect(check, contains('flattened checkout@v2'));
  });

  test('cleanup says to flatten a variant that extends a deprecated one',
      () async {
    write(v1Path, v1.replaceFirst("helper('Pay')", "helper('Pay now')"));
    await varia(['fix', '--no-build']);
    write(v1Path, v1.replaceFirst('isDefault: true, status: VariantStatus.live',
        'status: VariantStatus.deprecated'));
    write('varia/environments/prd.yaml', 'name: prd\nfeatures:\n  checkout: v2\n');
    final (_, out) = await varia(['cleanup']);
    expect(out, contains('checkout@v2 extends it; run varia flatten checkout v2 first'));
  });

  group('lifecycle', () {
    test('owner, ticket, created and expiry show in status', () async {
      write('varia.yaml',
          'protected_environments: [prd]\ndefault_lifetime: 30d\n'
          'ticket_url: https://jira.example.com/browse/{ticket}\n');
      write(v2Path, '''
import 'package:varia/varia.dart';
import '../checkout.dart';

@Variant('v2', flag: 'checkout_v2', status: VariantStatus.rollout, ticket: 'PAY-7', created: '2020-01-01')
class CheckoutV2 extends Checkout {
  @override
  String title() => 'v2';
}
''');
      final (code, out) = await varia(['status', '--json']);
      expect(code, 0, reason: out);
      expect(out, contains('"owner": "payments"'));
      expect(out, contains('"ticketUrl": "https://jira.example.com/browse/PAY-7"'));
      expect(out, contains('"expires": "2020-01-31"'));
      expect(out, contains('"expired": true'));
      expect(out, contains('"createdFrom": "git"'), reason: 'v1 has no created');
      final (_, text) = await varia(['status']);
      expect(text, contains('expired 2020-01-31'));
      expect(text, contains('checkout@v2 expired on 2020-01-31'));
    });

    test('expired: fail makes check fail', () async {
      write('varia.yaml',
          'protected_environments: [prd]\nexpired: fail\n');
      write(v2Path, '''
import 'package:varia/varia.dart';
import '../checkout.dart';

@Variant('v2', flag: 'checkout_v2', expires: '2020-01-01')
class CheckoutV2 extends Checkout {
  @override
  String title() => 'v2';
}
''');
      final (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('✗ checkout@v2: expired on 2020-01-01, owner payments'));
    });

    test('a protected environment pinning a dev variant fails check', () async {
      write(v2Path, '''
import 'package:varia/varia.dart';
import '../checkout.dart';

@Variant('v2', flag: 'checkout_v2')
class CheckoutV2 extends Checkout {
  @override
  String title() => 'v2';
}
''');
      write('varia/environments/prd.yaml', 'name: prd\nfeatures:\n  checkout: v2\n');
      final (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('environment "prd" pins checkout@v2, but release builds leave it out (dev)'));
      write('build.yaml', 'targets:\n  \$default:\n    builders:\n      varia_generator:registry:\n        options:\n          release_filter: false\n');
      final (off, _) = await varia(['check']);
      expect(off, 0);
    });

    test('variant fills created and the ticket of the branch', () async {
      final (code, out) = await varia(['variant', 'checkout']);
      expect(code, 0, reason: out);
      expect(read(v2Path), contains("ticket: 'PAY-42',\n  created: '"));
    });
  });
}
