import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import 'varia_elements.dart';

/// `CheckoutV1()` in app code: the variant can't be switched anymore.
class DirectVariantUse extends AnalysisRule {
  static const code = LintCode(
    'varia_direct_variant_use',
    "'{0}' is a variant of '{1}' and shouldn't be created directly.",
    correctionMessage:
        'Ask Varia for the feature: context.feature<{1}>() or varia.get<{1}>().',
    severity: DiagnosticSeverity.WARNING,
  );

  DirectVariantUse()
      : super(
          name: 'varia_direct_variant_use',
          description: 'Variants must be obtained through Varia, otherwise '
              'flags, environments and overrides cannot switch them.',
        );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _Visitor(this, context);
    registry
      ..addInstanceCreationExpression(this, visitor)
      ..addConstructorReference(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final AnalysisRule rule;
  final RuleContext context;

  void _check(AstNode node, ConstructorElement? constructor) {
    if (constructor == null || isExempt(context)) return;
    final variant = constructor.enclosingElement;
    if (variaAnnotation(variant, 'Variant') == null) return;
    final feature = featureOf(variant);
    rule.reportAtNode(node, arguments: [
      variant.name ?? '?',
      feature?.name ?? 'the feature',
    ]);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) =>
      _check(node.constructorName, node.constructorName.element);

  @override
  void visitConstructorReference(ConstructorReference node) =>
      _check(node, node.constructorName.element);
}
