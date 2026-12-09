import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:varia_cli/varia_cli.dart';

late Directory repo;

void write(String path, String content) => File(p.join(repo.path, path))
  ..createSync(recursive: true)
  ..writeAsStringSync(content);

String read(String path) => File(p.join(repo.path, path)).readAsStringSync();

Future<void> git(List<String> args) async {
  final r = await Process.run('git', args, workingDirectory: repo.path);
  if (r.exitCode != 0) throw StateError('git $args: ${r.stderr}');
}

Future<(int, String)> varia(List<String> args) async {
  final out = StringBuffer();
  final code = await runVaria(args, out: out, root: repo.path);
  return (code, out.toString());
}

const feature = '''
import 'package:varia/varia.dart';

/// Example: @Variant('ignored') inside a comment must not be picked up.
@Feature('checkout', description: 'Checkout flow')
abstract interface class CheckoutEntry {
  String title();
}
''';

String v1({String status = 'live', String title = 'Classic'}) => '''
import 'package:varia/varia.dart';

import '../checkout.dart';
import 'helper.dart';

@Variant('v1', isDefault: true, status: VariantStatus.$status)
class CheckoutV1 extends CheckoutEntry {
  @override
  String title() => helper('$title');
}
''';

const v2 = '''
import 'package:varia/varia.dart';

import '../checkout.dart';

@Variant(
  'v2',
  flag: 'checkout_v2',
  minAppVersion: '4.2.0',
  requires: {'auth': ['*']},
)
class CheckoutV2 extends CheckoutEntry {
  @override
  String title() => 'One page'; // "quoted" // not a comment start
}
''';

void main() {
  setUp(() async {
    repo = await Directory.systemTemp.createTemp('varia_cli_test');
    write('varia.yaml', 'protected_environments: [prd]\n');
    write('varia/environments/dev.yaml', 'name: dev\n');
    write('varia/environments/prd.yaml',
        'name: prd\nfeatures:\n  checkout: v1\n');
    write('lib/features/checkout/checkout.dart', feature);
    write('lib/features/checkout/v1/checkout_v1.dart', v1());
    write('lib/features/checkout/v1/helper.dart',
        'String helper(String s) => s;\n');
    write('lib/features/checkout/v2/checkout_v2.dart', v2);
    await git(['init', '-q']);
    await git(['config', 'user.email', 'test@example.com']);
    await git(['config', 'user.name', 'test']);
    await git(['add', '.']);
    await git(['commit', '-qm', 'init']);
  });

  tearDown(() => repo.delete(recursive: true));

  group('scanner', () {
    test('finds features and variants, ignoring comments', () {
      final scan = VariaProject.load(repo.path).scan();
      expect(scan.features.map((f) => f.id), ['checkout']);
      final variants = scan.variantsOf('checkout');
      expect(variants.map((v) => v.id), ['v1', 'v2']);
      expect(variants.first.isDefault, isTrue);
      expect(variants.last.flag, 'checkout_v2');
      expect(variants.last.minAppVersion, '4.2.0');
      expect(variants.last.requiresSource, "{'auth': ['*']}");
      expect(scan.warnings, isEmpty);
    });
  });

  test('status --json describes features, variants and environments',
      () async {
    final (code, out) = await varia(['status', '--json']);
    expect(code, 0, reason: out);
    final json = jsonDecode(out) as Map<String, Object?>;
    expect(json['environments'], ['dev', 'prd']);
    final feature = (json['features'] as List).single as Map<String, Object?>;
    expect(feature['id'], 'checkout');
    expect(feature['environments'], {'dev': 'auto', 'prd': 'v1'});
    final variants = (feature['variants'] as List).cast<Map<String, Object?>>();
    expect(variants.map((v) => v['id']), ['v1', 'v2']);
    expect(variants.first['status'], 'live');
    expect(variants.last['path'], 'lib/features/checkout/v2/checkout_v2.dart');
  });

  test('variants that extend the contract are found and scaffolded',
      () async {
    write('lib/features/checkout/v2/checkout_v2.dart',
        v2.replaceFirst('implements CheckoutEntry', 'extends CheckoutEntry'));
    final scan = VariaProject.load(repo.path).scan();
    expect(scan.variantsOf('checkout').map((v) => v.id), ['v1', 'v2']);
    expect(scan.warnings, isEmpty);
    final (code, out) = await varia(['variant', 'checkout']);
    expect(code, 0, reason: out);
    expect(read('lib/features/checkout/v3/checkout_v3.dart'),
        contains('class CheckoutV3 extends CheckoutEntry'));
  });

  group('check', () {
    test('passes with no changes', () async {
      final (code, out) = await varia(['check']);
      expect(code, 0, reason: out);
      expect(out, contains('1 protected'));
    });

    test('fails when a shipped variant is edited in place', () async {
      write('lib/features/checkout/v1/checkout_v1.dart', v1(title: 'Edited'));
      final (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('checkout@v1: edited in place'));
      expect(out, contains('varia variant checkout --from v1'));
    });

    test('fails when a file in the shipped variant folder changes', () async {
      write('lib/features/checkout/v1/helper.dart',
          'String helper(String s) => s.toUpperCase();\n');
      final (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('lib/features/checkout/v1/helper.dart'));
    });

    test('allows lifecycle changes in the annotation', () async {
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1(status: 'deprecated'));
      final (code, out) = await varia(['check']);
      expect(code, 0, reason: out);
    });

    test('allows editing variants still in dev', () async {
      write('lib/features/checkout/v2/checkout_v2.dart',
          v2.replaceAll('One page', 'Single page'));
      final (code, out) = await varia(['check']);
      expect(code, 0, reason: out);
    });

    test('pinned in a protected environment protects a dev variant', () async {
      write('varia/environments/prd.yaml',
          'name: prd\nfeatures:\n  checkout: v2\n');
      await git(['commit', '-qam', 'pin v2']);
      write('lib/features/checkout/v2/checkout_v2.dart',
          v2.replaceAll('One page', 'Single page'));
      final (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('checkout@v2: edited in place (dev)'));
    });

    test('--allow accepts a hotfix', () async {
      write('lib/features/checkout/v1/checkout_v1.dart', v1(title: 'Fixed'));
      final (code, out) = await varia(['check', '--allow', 'checkout@v1']);
      expect(code, 0, reason: out);
      expect(out, contains('allowed edit to checkout@v1'));
    });

    test('removing a live variant fails, a deprecated one passes', () async {
      Directory(p.join(repo.path, 'lib/features/checkout/v1'))
          .deleteSync(recursive: true);
      var (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('removed without being deprecated first'));

      await git(['checkout', '--', '.']);
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1(status: 'deprecated'));
      write('varia/environments/prd.yaml', 'name: prd\n');
      await git(['commit', '-qam', 'deprecate v1']);
      Directory(p.join(repo.path, 'lib/features/checkout/v1'))
          .deleteSync(recursive: true);
      (code, out) = await varia(['check']);
      expect(code, 0, reason: out);
      expect(out, contains('removed deprecated variant checkout@v1'));
    });
  });

  group('variant', () {
    test('copies the newest variant to the next id', () async {
      final (code, out) = await varia(['variant', 'checkout']);
      expect(code, 0, reason: out);
      final created = read('lib/features/checkout/v3/checkout_v3.dart');
      expect(created, contains('class CheckoutV3 extends CheckoutEntry'));
      expect(created, contains("@Variant(\n  'v3',\n  flag: 'checkout_v3',"));
      expect(created, contains("minAppVersion: '4.2.0'"));
      expect(created, contains("requires: {'auth': ['*']}"));
      expect(created, isNot(contains('CheckoutV2')));
      // The source variant is untouched.
      expect(read('lib/features/checkout/v2/checkout_v2.dart'), v2);
    });

    test('by default copies only the entry file and imports the rest',
        () async {
      final (code, out) = await varia(['variant', 'checkout', '--from', 'v1']);
      expect(code, 0, reason: out);
      final created = read('lib/features/checkout/v3/checkout_v3.dart');
      expect(created, contains("@Variant('v3', flag: 'checkout_v3')"));
      expect(created, contains('class CheckoutV3'));
      expect(created, isNot(contains('isDefault')));
      expect(created, contains("import '../v1/helper.dart';"));
      expect(created, contains("import '../checkout.dart';"));
      expect(File(p.join(repo.path, 'lib/features/checkout/v3/helper.dart'))
          .existsSync(), isFalse);

      // A new variant does not trip the check.
      final (checkCode, checkOut) = await varia(['check']);
      expect(checkCode, 0, reason: checkOut);
    });

    test('--full copies the whole variant folder', () async {
      final (code, out) =
          await varia(['variant', 'checkout', '--from', 'v1', '--full']);
      expect(code, 0, reason: out);
      expect(read('lib/features/checkout/v3/checkout_v3.dart'),
          contains("import 'helper.dart';"));
      expect(read('lib/features/checkout/v3/helper.dart'),
          contains('String helper'));
    });

    test('rejects unknown features', () async {
      final (code, out) = await varia(['variant', 'nope']);
      expect(code, 64);
      expect(out, contains('Unknown feature "nope"'));
    });
  });

  group('fork', () {
    setUp(() async {
      write('lib/features/checkout/v1/format.dart',
          "String format(String s) => '[\$s]';\n");
      write('lib/features/checkout/v1/helper.dart',
          "import 'format.dart';\n\nString helper(String s) => format(s);\n");
      await git(['add', '.']);
      await git(['commit', '-qm', 'more v1 files']);
      await varia(['variant', 'checkout', '--from', 'v1']); // thin v3
    });

    test('copies a file into the newest variant and repoints imports',
        () async {
      final (code, out) =
          await varia(['fork', 'lib/features/checkout/v1/helper.dart']);
      expect(code, 0, reason: out);
      expect(out, contains('created lib/features/checkout/v3/helper.dart'));
      expect(out, contains('updated lib/features/checkout/v3/checkout_v3.dart'));
      expect(read('lib/features/checkout/v3/checkout_v3.dart'),
          contains("import 'helper.dart';"));
      // The copy keeps using v1's format.dart until that is forked too.
      expect(read('lib/features/checkout/v3/helper.dart'),
          contains("import '../v1/format.dart';"));
      // v1 untouched.
      final (checkCode, checkOut) = await varia(['check']);
      expect(checkCode, 0, reason: checkOut);
    });

    test('warns about source files that still import the original', () async {
      final (code, out) =
          await varia(['fork', 'lib/features/checkout/v1/format.dart']);
      expect(code, 0, reason: out);
      expect(out, contains('still import the original'));
      expect(out, contains('varia fork lib/features/checkout/v1/helper.dart'));
    });

    test('second fork redirects to files already copied', () async {
      await varia(['fork', 'lib/features/checkout/v1/format.dart']);
      await varia(['fork', 'lib/features/checkout/v1/helper.dart']);
      expect(read('lib/features/checkout/v3/helper.dart'),
          contains("import 'format.dart';"));
    });

    test('check blocks removing a variant that a newer one imports',
        () async {
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1(status: 'deprecated'));
      write('varia/environments/prd.yaml', 'name: prd\n');
      await git(['add', '.']);
      await git(['commit', '-qm', 'deprecate v1, add thin v3']);
      Directory(p.join(repo.path, 'lib/features/checkout/v1'))
          .deleteSync(recursive: true);
      var (code, out) = await varia(['check']);
      expect(code, 1);
      expect(out, contains('still imported'));
      expect(out, contains('lib/features/checkout/v3/checkout_v3.dart'));

      // After absorbing the files, removal is fine.
      await git(['checkout', '--', '.']);
      await varia(['fork', 'lib/features/checkout/v1/format.dart']);
      await varia(['fork', 'lib/features/checkout/v1/helper.dart']);
      Directory(p.join(repo.path, 'lib/features/checkout/v1'))
          .deleteSync(recursive: true);
      (code, out) = await varia(['check']);
      expect(code, 0, reason: out);
    });

    test('refuses shipped targets and files outside variants', () async {
      var (code, out) = await varia(
          ['fork', 'lib/features/checkout/v1/helper.dart', '--into', 'v1']);
      expect(code, 64);
      expect(out, contains('already belongs to v1'));
      (code, out) = await varia(['fork', 'lib/features/checkout/checkout.dart']);
      expect(code, 64);
      expect(out, contains('not inside a variant folder'));
    });
  });

  group('rename', () {
    test('renames folder, class, annotation, flag, imports and environments',
        () async {
      await varia(['variant', 'checkout', '--from', 'v1']); // v3 (dev)
      write('lib/features/checkout/v3/widgets/badge.dart',
          'String badge() => "new";\n');
      write('lib/features/checkout/other.dart',
          "import 'v3/widgets/badge.dart';\n\nString x() => badge();\n");
      write('varia/environments/dev.yaml',
          'name: dev\nfeatures:\n  checkout: v3  # testing\nflags:\n  checkout_v3: true\n');

      final (code, out) = await varia(['rename', 'checkout', 'v3', 'v4']);
      expect(code, 0, reason: out);
      expect(Directory(p.join(repo.path, 'lib/features/checkout/v3')).existsSync(),
          isFalse);
      final entry = read('lib/features/checkout/v4/checkout_v4.dart');
      expect(entry, contains("@Variant('v4', flag: 'checkout_v4')"));
      expect(entry, contains('class CheckoutV4 extends CheckoutEntry'));
      expect(entry, contains("import '../v1/helper.dart';"));
      expect(read('lib/features/checkout/v4/widgets/badge.dart'),
          contains('badge()'));
      expect(read('lib/features/checkout/other.dart'),
          contains("import 'v4/widgets/badge.dart';"));
      final dev = read('varia/environments/dev.yaml');
      expect(dev, contains('checkout: v4  # testing'));
      expect(dev, contains('checkout_v4: true'));
      final scan = VariaProject.load(repo.path).scan();
      expect(scan.variantsOf('checkout').map((v) => v.id), ['v1', 'v2', 'v4']);
    });

    test('refuses shipped variants and existing ids', () async {
      var (code, out) = await varia(['rename', 'checkout', 'v1', 'v9']);
      expect(code, 64);
      expect(out, contains('already shipped'));
      (code, out) = await varia(['rename', 'checkout', 'v2', 'v1']);
      expect(code, 64);
      expect(out, contains('already exists'));
    });

    test('--dry-run changes nothing', () async {
      final (code, out) =
          await varia(['rename', 'checkout', 'v2', 'v7', '--dry-run']);
      expect(code, 0, reason: out);
      expect(out, contains('would move   lib/features/checkout/v2/checkout_v2.dart'
          ' → lib/features/checkout/v7/checkout_v7.dart'));
      expect(File(p.join(repo.path, 'lib/features/checkout/v2/checkout_v2.dart'))
          .existsSync(), isTrue);
    });
  });

  group('report', () {
    List<(String, String)> cells(String html, String feature, String env) {
      final section = html.substring(html.indexOf('id="$feature"'));
      final row = RegExp('<tr><th>$env</th>(.*?)</tr>', dotAll: true)
          .firstMatch(section)![1]!;
      return [
        for (final m in RegExp(r'<b>([^<]+)</b><span>([^<]+)</span>')
            .allMatches(row))
          (m[1]!, m[2]!),
      ];
    }

    test('matrix uses the real resolver per environment and app version',
        () async {
      write('lib/features/checkout/v2/checkout_v2.dart',
          v2.replaceFirst("  requires: {'auth': ['*']},\n", ''));
      write('varia/environments/dev.yaml',
          'name: dev\nflags:\n  checkout_v2: true\n');
      final (code, out) = await varia(['report', '--out', 'r.html']);
      expect(code, 0, reason: out);
      expect(out, contains('1 features × 2 environments × 2 app versions'));
      final html = read('r.html');
      expect(html, contains('<th>4.1.0</th>'));
      expect(cells(html, 'checkout', 'dev'),
          [('v1', 'default'), ('v2', 'flag')]);
      expect(cells(html, 'checkout', 'prd'),
          [('v1', 'pinned'), ('v1', 'pinned')]);
    });

    test('--versions and requires are honoured', () async {
      write('varia/environments/dev.yaml',
          'name: dev\nflags:\n  checkout_v2: true\n');
      final (code, _) =
          await varia(['report', '--out', 'r.html', '--versions', '5.0.0']);
      expect(code, 0);
      // v2 requires an unknown feature, so it is skipped even with its flag.
      expect(cells(read('r.html'), 'checkout', 'dev'), [('v1', 'default')]);
      expect(read('r.html'), contains('{&#39;auth&#39;: [&#39;*&#39;]}'));
    });
  });

  group('cleanup', () {
    test('nothing to do on a fresh project', () async {
      final (code, out) = await varia(['cleanup']);
      expect(code, 0);
      expect(out, contains('Nothing to clean up'));
    });

    test('reports blocked, deletable and deprecatable variants', () async {
      // v1 deprecated but pinned in prd → blocked.
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1(status: 'deprecated'));
      var (_, out) = await varia(['cleanup']);
      expect(out, contains('blocked   checkout@v1  still pinned in prd'));

      // prd moves to v2 (live); v1 is the default → still blocked.
      write('lib/features/checkout/v2/checkout_v2.dart',
          v2.replaceFirst("'v2',", "'v2',\n  isDefault: true,\n  status: VariantStatus.live,"));
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1(status: 'deprecated').replaceFirst('isDefault: true, ', ''));
      write('varia/environments/prd.yaml',
          'name: prd\nfeatures:\n  checkout: v2\n');
      (_, out) = await varia(['cleanup']);
      expect(out, contains('delete    checkout@v1  remove lib/features/checkout/v1'));
    });

    test('suggests deprecating live variants no protected env uses',
        () async {
      write('lib/features/checkout/v2/checkout_v2.dart',
          v2.replaceFirst("'v2',", "'v2',\n  status: VariantStatus.live,"));
      write('lib/features/checkout/v1/checkout_v1.dart',
          v1().replaceFirst('isDefault: true, ', ''));
      write('varia/environments/prd.yaml',
          'name: prd\nfeatures:\n  checkout: v2\n');
      var (_, out) = await varia(['cleanup']);
      expect(out, contains('deprecate checkout@v1'));

      // Pinning the older one must not suggest deprecating the newer one.
      write('varia/environments/prd.yaml',
          'name: prd\nfeatures:\n  checkout: v1\n');
      (_, out) = await varia(['cleanup']);
      expect(out, contains('Nothing to clean up'));
    });
  });

  group('helpers', () {
    test('relocateImports', () {
      const src = "import 'a.dart';\nimport '../b.dart';\n"
          "import 'package:x/y.dart';\n";
      expect(
        relocateImports(src, from: 'lib/f/v1/e.dart', to: 'lib/f/v2/e.dart'),
        "import '../v1/a.dart';\nimport '../b.dart';\n"
        "import 'package:x/y.dart';\n",
      );
    });

    test('nextId', () {
      expect(nextId(['v1', 'v2']), 'v3');
      expect(nextId(['v9', 'v10']), 'v11');
      expect(nextId(['classic']), 'v1');
    });

    test('renameWithId', () {
      expect(renameWithId('CheckoutV1', 'v1', 'v2'), 'CheckoutV2');
      expect(renameWithId('CheckoutV1Screen', 'v1', 'v2'), 'CheckoutV2Screen');
      expect(renameWithId('Checkout', 'v1', 'v2'), 'CheckoutV2');
    });
  });
}
