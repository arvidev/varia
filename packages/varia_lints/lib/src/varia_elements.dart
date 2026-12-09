import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';

/// The `@Feature`/`@Variant` annotation object on [element], if any.
DartObject? variaAnnotation(Element? element, String name) {
  if (element == null) return null;
  for (final annotation in element.metadata.annotations) {
    final value = annotation.computeConstantValue();
    final type = value?.type?.element;
    if (type?.name == name &&
        (type?.library?.uri.toString().startsWith('package:varia/') ?? false)) {
      return value;
    }
  }
  return null;
}

/// The `@Feature` contract a `@Variant` class belongs to.
InterfaceElement? featureOf(InterfaceElement variant) {
  for (final type in variant.allSupertypes) {
    if (variaAnnotation(type.element, 'Feature') != null) return type.element;
  }
  return null;
}

String featureId(InterfaceElement feature) =>
    variaAnnotation(feature, 'Feature')?.getField('id')?.toStringValue() ??
    feature.name ??
    '?';

/// Generated code and tests may use variants directly.
bool isExempt(RuleContext context) {
  final path = context.currentUnit?.file.path ?? '';
  return context.isInTestDirectory || path.endsWith('.g.dart');
}
