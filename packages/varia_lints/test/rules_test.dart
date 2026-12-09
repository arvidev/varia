import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';
import 'package:varia_lints/src/direct_variant_use.dart';
import 'package:varia_lints/src/prefer_extends.dart';
import 'package:varia_lints/src/raw_flag_read.dart';
import 'package:varia_lints/src/variant_import.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(DirectVariantUseTest);
    defineReflectiveTests(VariantImportTest);
    defineReflectiveTests(RawFlagReadTest);
    defineReflectiveTests(PreferExtendsTest);
  });
}

/// Minimal stand-ins for package:varia and a flag SDK.
mixin VariaPackages on AnalysisRuleTest {
  void addVaria() {
    newPackage('varia').addFile('lib/varia.dart', r'''
class Feature { final String id; const Feature(this.id); }
class Variant { final String id; const Variant(this.id); }
class FlagAdapter {
  FlagAdapter({required bool? Function(String) read});
}
''');
  }

  /// lib/features/checkout/{checkout.dart, v1/checkout_v1.dart}
  void addCheckout() {
    newFile('$testPackageLibPath/features/checkout/checkout.dart', r'''
import 'package:varia/varia.dart';
@Feature('checkout')
abstract class CheckoutEntry { String title(); }
''');
    newFile('$testPackageLibPath/features/checkout/v1/checkout_v1.dart', r'''
import 'package:varia/varia.dart';
import '../checkout.dart';
@Variant('v1')
class CheckoutV1 extends CheckoutEntry {
  @override
  String title() => 'v1';
}
''');
  }
}

@reflectiveTest
class DirectVariantUseTest extends AnalysisRuleTest with VariaPackages {
  @override
  void setUp() {
    rule = DirectVariantUse();
    addVaria();
    super.setUp();
    addCheckout();
  }

  Future<void> test_creating_a_variant() async {
    await assertDiagnostics(r'''
import 'features/checkout/v1/checkout_v1.dart';
String f() => CheckoutV1().title();
''', [lint(62, 10)]);
  }

  Future<void> test_tear_off() async {
    await assertDiagnostics(r'''
import 'features/checkout/v1/checkout_v1.dart';
final f = CheckoutV1.new;
''', [lint(58, 14)]);
  }

  Future<void> test_ordinary_class() async {
    await assertNoDiagnostics(r'''
class Cart {}
final c = Cart();
''');
  }
}

@reflectiveTest
class VariantImportTest extends AnalysisRuleTest with VariaPackages {
  @override
  void setUp() {
    rule = VariantImport();
    addVaria();
    super.setUp();
    addCheckout();
  }

  Future<void> test_import_from_outside_the_feature() async {
    await assertDiagnostics(r'''
// ignore: unused_import
import 'features/checkout/v1/checkout_v1.dart';
''', [lint(32, 39)]);
  }

  Future<void> test_contract_import_is_fine() async {
    await assertNoDiagnostics(r'''
// ignore: unused_import
import 'features/checkout/checkout.dart';
''');
  }

  Future<void> test_newer_variant_may_import_older_one() async {
    final v2 = newFile('$testPackageLibPath/features/checkout/v2/checkout_v2.dart', r'''
// ignore: unused_import
import '../v1/checkout_v1.dart';
''');
    await assertNoDiagnosticsInFile(v2.path);
  }
}

@reflectiveTest
class RawFlagReadTest extends AnalysisRuleTest with VariaPackages {
  @override
  void setUp() {
    rule = RawFlagRead();
    addVaria();
    newPackage('firebase_remote_config').addFile('lib/firebase_remote_config.dart', r'''
class FirebaseRemoteConfig {
  bool getBool(String key) => false;
  String get appName => '';
}
''');
    super.setUp();
  }

  Future<void> test_direct_read() async {
    await assertDiagnostics(r'''
import 'package:firebase_remote_config/firebase_remote_config.dart';
bool f(FirebaseRemoteConfig rc) => rc.getBool('new_checkout');
''', [lint(107, 7)]);
  }

  Future<void> test_inside_flag_adapter() async {
    await assertNoDiagnostics(r'''
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:varia/varia.dart';
FlagAdapter f(FirebaseRemoteConfig rc) =>
    FlagAdapter(read: (flag) => rc.getBool(flag));
''');
  }
}

@reflectiveTest
class PreferExtendsTest extends AnalysisRuleTest with VariaPackages {
  @override
  void setUp() {
    rule = PreferExtends();
    addVaria();
    super.setUp();
    addCheckout();
  }

  Future<void> test_implements() async {
    await assertDiagnostics(r'''
import 'package:varia/varia.dart';
import 'features/checkout/checkout.dart';
@Variant('v9')
class CheckoutV9 implements CheckoutEntry {
  @override
  String title() => 'v9';
}
''', [lint(120, 13)]);
  }

  Future<void> test_extends() async {
    await assertNoDiagnostics(r'''
import 'package:varia/varia.dart';
import 'features/checkout/checkout.dart';
@Variant('v9')
class CheckoutV9 extends CheckoutEntry {
  @override
  String title() => 'v9';
}
''');
  }
}
