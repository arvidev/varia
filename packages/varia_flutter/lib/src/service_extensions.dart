import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:varia/varia.dart';

/// VM service extensions that let editors (the Varia VS Code extension)
/// inspect and control the running app. Registered by [VariaScope] in debug
/// and profile builds only.
///
/// - `ext.varia.getState`: environment, app version, every feature with its
///   active variant, reason and trace, and every flag with value and source.
/// - `ext.varia.setVariantOverride` `{feature, variant}`: `variant` empty
///   clears the override; `off` turns the feature off.
/// - `ext.varia.setFlagOverride` `{flag, value}`: `true`, `false` or empty.
/// - `ext.varia.clearOverrides`.
abstract final class VariaServiceExtensions {
  static const prefix = 'ext.varia.';
  static const methods = [
    'getState',
    'setVariantOverride',
    'setFlagOverride',
    'clearOverrides',
  ];

  static Varia? _current;
  static bool _registered = false;

  /// Makes [varia] the instance editors talk to.
  static void attach(Varia varia) {
    if (kReleaseMode) return;
    _current = varia;
    if (_registered) return;
    _registered = true;
    for (final method in methods) {
      developer.registerExtension('$prefix$method', (_, params) async {
        try {
          return developer.ServiceExtensionResponse.result(
              jsonEncode(handle(method, params)));
        } on Object catch (error) {
          return developer.ServiceExtensionResponse.error(
            developer.ServiceExtensionResponse.extensionError,
            error.toString(),
          );
        }
      });
    }
  }

  static void detach(Varia varia) {
    if (identical(_current, varia)) _current = null;
  }

  /// Runs one extension method. Public for tests.
  @visibleForTesting
  static Map<String, Object?> handle(String method, Map<String, String> params) {
    final varia = _current;
    if (varia == null) return {'attached': false};
    switch (method) {
      case 'getState':
        return state(varia);
      case 'setVariantOverride':
        final feature = params['feature'];
        if (feature == null) throw ArgumentError('feature is required');
        varia.feature(feature); // throws for unknown features
        final variant = params['variant'];
        varia.overrides
            .setVariant(feature, variant == null || variant.isEmpty ? null : variant);
        return state(varia);
      case 'setFlagOverride':
        final flag = params['flag'];
        if (flag == null) throw ArgumentError('flag is required');
        varia.overrides.setFlag(flag, switch (params['value']) {
          'true' => true,
          'false' => false,
          _ => null,
        });
        return state(varia);
      case 'clearOverrides':
        varia.overrides.clear();
        return state(varia);
      default:
        throw ArgumentError('Unknown method $method');
    }
  }

  /// JSON snapshot of [varia].
  static Map<String, Object?> state(Varia varia) => {
        'attached': true,
        'environment': varia.environment.name,
        'appVersion': varia.appVersion?.toString(),
        'features': [
          for (final feature in varia.features.toList()
            ..sort((a, b) => a.id.compareTo(b.id)))
            () {
              final resolution = varia.resolve(feature.id);
              return {
                'id': feature.id,
                'description': feature.description,
                'owner': feature.owner,
                'active': resolution.variantId,
                'reason': resolution.reason.name,
                'trace': resolution.trace,
                'override': varia.overrides.variantFor(feature.id),
                'variants': [
                  for (final v in feature.variants)
                    {
                      'id': v.id,
                      'status': v.status.name,
                      'flag': v.flag,
                      'isDefault': v.isDefault,
                      'owner': v.owner ?? feature.owner,
                      'ticket': v.ticket,
                    },
                ],
              };
            }(),
        ],
        'flags': [
          for (final flag in varia.allFlags)
            () {
              final (value, source) = varia.flagState(flag);
              return {
                'name': flag,
                'value': value,
                'source': source.name,
                'override': varia.overrides.flag(flag),
              };
            }(),
        ],
        'issues': varia.validate(),
      };
}
