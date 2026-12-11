import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:varia_cli/varia_cli.dart';

late Directory repo;

void write(String path, String content) => File(p.join(repo.path, path))
  ..createSync(recursive: true)
  ..writeAsStringSync(content);

String read(String path) => File(p.join(repo.path, path)).readAsStringSync();

Future<(int, String)> varia(List<String> args) async {
  final out = StringBuffer();
  final code = await runVaria(args, out: out, root: repo.path);
  return (code, out.toString());
}

const service = r'''
import 'dart:convert';

/// Charges the customer.
class PaymentService {
  PaymentService(this.gateway, {this.retries = 2});

  static const currency = 'BRL';

  final String gateway;
  final int retries;
  int _calls = 0;

  /// Pays [cents].
  Future<String> pay(int cents) async {
    _calls++;
    return jsonEncode({'gateway': gateway, 'currency': currency, 'fee': _fee(cents)});
  }

  int get calls => _calls;

  PaymentService copy() => PaymentService(gateway);
}

int _fee(int cents) => cents ~/ 100;
''';

void main() {
  setUp(() async {
    repo = await Directory.systemTemp.createTemp('varia_make_test');
    write('pubspec.yaml', 'name: app\ndependencies:\n  varia_flutter: ^0.0.5\n');
    write('lib/services/payment_service.dart', service);
    write('lib/main.dart', "import 'services/payment_service.dart';\n\n"
        "final service = PaymentService('stripe');\n"
        'final currency = PaymentService.currency;\n');
  });

  tearDown(() => repo.delete(recursive: true));

  test('feature: the class becomes the contract and its code v1', () async {
    final (code, out) = await varia([
      'feature', 'lib/services/payment_service.dart', 'PaymentService',
      '--id', 'payment', '--live',
    ]);
    expect(code, 0, reason: out);
    final contract = read('lib/services/payment_service.dart');
    expect(contract, contains("import 'package:varia_flutter/varia_flutter.dart';"));
    expect(contract, contains("/// Charges the customer.\n@Feature('payment')\nabstract class PaymentService {"));
    expect(contract, contains("static const currency = 'BRL';"));
    expect(contract, contains('abstract final String gateway;'));
    expect(contract, contains('/// Pays [cents].\n  Future<String> pay(int cents);'));
    expect(contract, contains('int get calls;'));
    expect(contract, isNot(contains('_calls')));
    expect(contract, isNot(contains('_fee')));

    final v1 = read('lib/services/payment_service/v1/payment_service_v1.dart');
    expect(v1, contains("import '../../payment_service.dart';"));
    expect(v1, contains("@Variant('v1', isDefault: true, status: VariantStatus.live, created: '"));
    expect(v1, contains('class PaymentServiceV1 extends PaymentService {'));
    expect(v1, contains('PaymentServiceV1(this.gateway, {this.retries = 2});'));
    expect(v1, contains('@override\n  final String gateway;'));
    expect(v1, contains('/// Pays [cents].\n  @override\n  Future<String> pay'));
    expect(v1, contains("'currency': PaymentService.currency"));
    expect(v1, contains('PaymentService copy() => PaymentServiceV1(gateway);'));
    expect(v1, contains('int _fee(int cents)'));

    final main = read('lib/main.dart');
    expect(main, contains("final service = PaymentServiceV1('stripe');"));
    expect(main, contains('PaymentService.currency'), reason: 'statics stay');
    expect(main, contains("import 'services/payment_service/v1/payment_service_v1.dart';"));
    expect(out, contains('lib/main.dart builds PaymentServiceV1 directly (1x)'));

    final scan = VariaProject.load(repo.path).scan();
    expect(scan.features.single.id, 'payment');
    expect(scan.variantsOf('payment').single.status.name, 'live');
  });

  test('feature: dry run writes nothing; refusals explain', () async {
    final (code, out) = await varia([
      'feature', 'lib/services/payment_service.dart', 'PaymentService', '--dry-run',
    ]);
    expect(code, 0, reason: out);
    expect(out, contains('would create lib/services/payment_service/v1/payment_service_v1.dart'));
    expect(read('lib/services/payment_service.dart'), service);

    write('lib/services/payment_service.dart', '$service\nint other() => _fee(1);\n');
    final (shared, why) = await varia(
        ['feature', 'lib/services/payment_service.dart', 'PaymentService']);
    expect(shared, 1);
    expect(why, contains('uses _fee, which other code in lib/services/payment_service.dart uses too'));

    final (missing, none) = await varia(
        ['feature', 'lib/services/payment_service.dart', 'Nope']);
    expect(missing, 1);
    expect(none, contains('has no class Nope'));
  });

  test('adopt: a class implementing the contract becomes the next variant',
      () async {
    await varia(['feature', 'lib/services/payment_service.dart', 'PaymentService',
        '--id', 'payment', '--live']);
    write('lib/services/fake_payment.dart', '''
import 'payment_service.dart';

class FakePayment implements PaymentService {
  @override
  String get gateway => 'fake';
  @override
  int get retries => 0;
  Future<String> pay(int cents) async => 'ok';
  @override
  int get calls => 0;
  @override
  PaymentService copy() => this;
}
''');
    final (code, out) = await varia([
      'adopt', 'lib/services/fake_payment.dart', 'FakePayment', '--feature', 'payment',
    ]);
    expect(code, 0, reason: out);
    final fake = read('lib/services/fake_payment.dart');
    expect(fake, contains("@Variant('v2', flag: 'payment_v2', status: VariantStatus.dev, created: '"));
    expect(fake, contains('class FakePayment extends PaymentService {'));
    expect(fake, contains('@override\n  Future<String> pay'));
    expect(fake, contains("import 'package:varia_flutter/varia_flutter.dart';"));
    final scan = VariaProject.load(repo.path).scan();
    expect(scan.variantsOf('payment').map((v) => v.id), ['v1', 'v2']);
  });

  test('adopt: refuses a class that extends something else', () async {
    await varia(['feature', 'lib/services/payment_service.dart', 'PaymentService',
        '--id', 'payment']);
    write('lib/other.dart', 'class Base {}\nclass Other extends Base {}\n');
    final (code, out) = await varia(
        ['adopt', 'lib/other.dart', 'Other', '--feature', 'payment']);
    expect(code, 1);
    expect(out, contains('Other extends Base; a variant extends the contract PaymentService'));
    final (unknown, why) = await varia(
        ['adopt', 'lib/other.dart', 'Other', '--feature', 'nope']);
    expect(unknown, 1);
    expect(why, contains('unknown feature "nope"'));
  });
}
