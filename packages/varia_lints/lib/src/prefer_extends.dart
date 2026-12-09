import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'varia_elements.dart';

/// `class CheckoutV2 implements CheckoutEntry`: the contract can't gain
/// methods with a default body without editing this (shipped) variant.
class PreferExtends extends AnalysisRule {
  static const code = LintCode(
    'varia_prefer_extends',
    "Variant implements the contract '{0}'.",
    correctionMessage: "Use 'extends {0}' so the contract can gain methods "
        'with a default body without editing this variant.',
  );

  PreferExtends()
      : super(
          name: 'varia_prefer_extends',
          description: 'Variants should extend their contract, not implement '
              'it.',
        );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addClassDeclaration(this, _Visitor(this));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final AnalysisRule rule;

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final element = node.declaredFragment?.element;
    if (variaAnnotation(element, 'Variant') == null) return;
    for (final type in node.implementsClause?.interfaces ?? const <NamedType>[]) {
      final target = type.element;
      if (variaAnnotation(target, 'Feature') != null) {
        rule.reportAtNode(type, arguments: [target!.name ?? '?']);
      }
    }
  }
}
