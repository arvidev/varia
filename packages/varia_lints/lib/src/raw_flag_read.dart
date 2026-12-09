import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import 'varia_elements.dart';

/// `remoteConfig.getBool('new_checkout')` in app code: an `if` on a flag
/// instead of a switchable variant.
class RawFlagRead extends AnalysisRule {
  static const code = LintCode(
    'varia_raw_flag_read',
    "Flag read directly from '{0}'.",
    correctionMessage: 'Put the code that depends on it in a variant and let '
        'Varia pick it; connect the flag service once with FlagAdapter.',
    severity: DiagnosticSeverity.WARNING,
  );

  RawFlagRead()
      : super(
          name: 'varia_raw_flag_read',
          description: 'Flags should reach the app only through Varia '
              '(FlagAdapter), so environments, overrides and app-version '
              'rules apply.',
        );

  /// Flag SDK package → methods that read a flag.
  static const sdks = {
    'firebase_remote_config': {'getBool', 'getValue', 'getString', 'getInt', 'getDouble', 'getAll'},
    'unleash_proxy_client_flutter': {'isEnabled', 'getVariant'},
    'flagsmith': {'hasFeatureFlag', 'getFeatureFlagValue', 'isFeatureFlagEnabled'},
    'growthbook_sdk_flutter': {'feature', 'isOn', 'getFeatureValue'},
    'launchdarkly_flutter_client_sdk': {'boolVariation', 'stringVariation', 'jsonVariation'},
    'statsig': {'checkGate', 'getExperiment', 'getConfig'},
    'configcat_client': {'getValue'},
    'posthog_flutter': {'isFeatureEnabled', 'getFeatureFlag'},
    'openfeature_dart_server_sdk': {'getBooleanValue', 'getBooleanDetails'},
  };

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    registry.addMethodInvocation(this, _Visitor(this, context));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule, this.context);

  final AnalysisRule rule;
  final RuleContext context;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (isExempt(context)) return;
    final element = node.methodName.element;
    final uri = element?.library?.uri;
    if (uri == null || uri.scheme != 'package') return;
    final package = uri.pathSegments.first;
    final methods = RawFlagRead.sdks[package];
    if (methods == null || !methods.contains(node.methodName.name)) return;
    if (_insideFlagAdapter(node)) return;
    rule.reportAtNode(node.methodName, arguments: [package]);
  }

  /// Reads inside `FlagAdapter(read: ...)` are the one allowed place.
  bool _insideFlagAdapter(AstNode node) {
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is InstanceCreationExpression) {
        final type = n.constructorName.type.element;
        if (type?.name == 'FlagAdapter' &&
            (type?.library?.uri.toString().startsWith('package:varia/') ?? false)) {
          return true;
        }
      }
    }
    return false;
  }
}
