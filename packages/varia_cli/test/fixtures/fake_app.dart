// A stand-in for a Flutter app with VariaScope: registers the ext.varia.*
// service extensions with the same answers, and runs until killed.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

String? override;
bool? flag;

Map<String, Object?> state() => {
      'attached': true,
      'environment': 'dev',
      'appVersion': '1.0.0',
      'features': [
        {
          'id': 'checkout',
          'active': override ?? (flag == true ? 'v2' : 'v1'),
          'reason': override != null
              ? 'override'
              : (flag == true ? 'flag' : 'fallback'),
          'override': override,
        },
      ],
      'flags': [
        {'name': 'checkout_v2', 'value': flag ?? false, 'override': flag},
      ],
    };

void main() {
  developer.registerExtension('ext.varia.getState',
      (_, __) async => developer.ServiceExtensionResponse.result(jsonEncode(state())));
  developer.registerExtension('ext.varia.setVariantOverride', (_, params) async {
    if (params['feature'] != 'checkout') {
      return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          'Unknown feature ${params['feature']}');
    }
    final variant = params['variant'];
    override = variant == null || variant.isEmpty ? null : variant;
    return developer.ServiceExtensionResponse.result(jsonEncode(state()));
  });
  developer.registerExtension('ext.varia.setFlagOverride', (_, params) async {
    flag = switch (params['value']) { 'true' => true, 'false' => false, _ => null };
    return developer.ServiceExtensionResponse.result(jsonEncode(state()));
  });
  developer.registerExtension('ext.varia.clearOverrides', (_, __) async {
    override = null;
    flag = null;
    return developer.ServiceExtensionResponse.result(jsonEncode(state()));
  });
  print('ready');
  Timer.periodic(const Duration(seconds: 1), (_) {});
}
