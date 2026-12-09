import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:path/path.dart' as p;

import 'varia_elements.dart';

/// `import 'features/checkout/v1/checkout_v1.dart'` from outside the feature.
class VariantImport extends AnalysisRule {
  static const code = LintCode(
    'varia_variant_import',
    "Variant '{0}' of feature '{1}' is imported from outside the feature.",
    correctionMessage:
        "Import the contract ('{2}') instead and ask Varia for the feature.",
    severity: DiagnosticSeverity.WARNING,
  );

  VariantImport()
      : super(
          name: 'varia_variant_import',
          description: 'Only the feature itself (and newer variants) may '
              'import a variant; the rest of the app uses the contract.',
        );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addImportDirective(this, _Visitor(this, context));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitImportDirective(ImportDirective node) {
    if (isExempt(context)) return;
    final library = node.libraryImport?.importedLibrary;
    final importer = context.currentUnit?.file.path;
    if (library == null || importer == null) return;
    for (final variant in library.classes) {
      final annotation = variaAnnotation(variant, 'Variant');
      if (annotation == null) continue;
      final feature = featureOf(variant);
      if (feature == null) continue;
      final variantId = annotation.getField('id')?.toStringValue();
      final variantFile = library.firstFragment.source.fullName;
      final variantDir = p.dirname(variantFile);
      // checkout/v1/checkout_v1.dart → the feature lives in checkout/.
      final featureDir =
          p.basename(variantDir) == variantId ? p.dirname(variantDir) : variantDir;
      if (p.isWithin(featureDir, importer)) continue;
      final contract = feature.library.firstFragment.source.uri;
      rule.reportAtNode(node.uri, arguments: [
        variant.name ?? '?',
        featureId(feature),
        contract,
      ]);
      return;
    }
  }
}
