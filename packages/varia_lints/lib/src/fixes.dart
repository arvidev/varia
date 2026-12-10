import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';

import 'varia_elements.dart';

/// Fix for `varia_prefer_extends`: `implements Contract` → `extends Contract`.
class UseExtends extends ResolvedCorrectionProducer {
  UseExtends({required super.context});

  static const _kind = FixKind(
    'varia.fix.useExtends',
    DartFixKindPriority.standard,
    "Use 'extends {0}'",
  );

  String _contract = '';

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.automatically;

  @override
  FixKind get fixKind => _kind;

  @override
  List<String> get fixArguments => [_contract];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final type = node;
    if (type is! NamedType) return;
    final declaration = type.thisOrAncestorOfType<ClassDeclaration>();
    final implementsClause = declaration?.implementsClause;
    // A class can extend only one type.
    if (declaration == null ||
        implementsClause == null ||
        declaration.extendsClause != null) {
      return;
    }
    _contract = type.toSource();
    final interfaces = implementsClause.interfaces;
    await builder.addDartFileEdit(file, (builder) {
      if (interfaces.length == 1) {
        builder.addSimpleReplacement(
            range.node(implementsClause), 'extends $_contract');
      } else {
        builder
          ..addDeletion(range.nodeInList(interfaces, type))
          ..addSimpleInsertion(implementsClause.offset, 'extends $_contract ');
      }
    });
  }
}

/// Fix for `varia_direct_variant_use`: `CheckoutV1()` →
/// `context.feature<CheckoutEntry>()` (or `varia.get<CheckoutEntry>()`).
class AskVaria extends ResolvedCorrectionProducer {
  AskVaria({required super.context});

  static const _kind = FixKind(
    'varia.fix.askVaria',
    DartFixKindPriority.standard,
    "Ask Varia for '{0}'",
  );

  String _feature = '';

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.automatically;

  @override
  FixKind get fixKind => _kind;

  @override
  List<String> get fixArguments => [_feature];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final creation = node.thisOrAncestorOfType<InstanceCreationExpression>();
    final variant = creation?.constructorName.element?.enclosingElement;
    if (creation == null || variant == null) return;
    final feature = featureOf(variant);
    if (feature == null) return;
    final access = _accessIn(creation);
    if (access == null) return;
    _feature = feature.name ?? '';

    await builder.addDartFileEdit(file, (builder) {
      builder.addReplacement(range.node(creation), (b) {
        b.write(access.receiver);
        b.write(access.viaContext ? '.feature<' : '.get<');
        b.writeType(feature.thisType);
        b.write('>()');
      });
      if (access.viaContext) {
        builder.importLibrary(Uri.parse('package:varia_flutter/varia_flutter.dart'));
      }
    });
  }

  /// A `BuildContext` (parameter, or `context` inside a `State`) or a `Varia`
  /// (parameter or field) visible at [node].
  ({String receiver, bool viaContext})? _accessIn(AstNode node) {
    String? varia;
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      final parameters = switch (n) {
        FunctionExpression(:final parameters) => parameters,
        MethodDeclaration(:final parameters) => parameters,
        _ => null,
      };
      for (final p in parameters?.parameters ?? const <FormalParameter>[]) {
        final type = p.declaredFragment?.element.type;
        final name = p.name?.lexeme;
        // `_` is a wildcard and cannot be referenced.
        if (name == null || name == '_' || type == null) continue;
        if (_named(type, 'BuildContext')) return (receiver: name, viaContext: true);
        if (_named(type, 'Varia')) varia ??= name;
      }
      if (n is ClassDeclaration) {
        final element = n.declaredFragment?.element;
        if (element != null &&
            element.allSupertypes.any((t) => t.element.name == 'State')) {
          return (receiver: 'context', viaContext: true);
        }
        for (final field in element?.fields ?? const <FieldElement>[]) {
          if (_named(field.type, 'Varia')) varia ??= field.name;
        }
      }
    }
    return varia == null ? null : (receiver: varia, viaContext: false);
  }

  static bool _named(DartType type, String name) => type.element?.name == name;
}
