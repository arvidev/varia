import 'dart:convert';

import 'package:varia/varia.dart';

import '../lifecycle.dart';
import '../project.dart';
import 'base.dart';

class StatusCommand extends VariaCommand {
  StatusCommand() {
    argParser.addFlag('json',
        negatable: false, help: 'Machine readable output (used by editors).');
  }

  @override
  String get name => 'status';

  @override
  String get description =>
      'Show every feature, its variants and what each environment uses.';

  @override
  Future<int> run() async {
    final project = loadProject();
    final scan = project.scan();
    final manifestState = project.manifest(project.sources()).state;
    final environments = project.environments();
    final release = releaseIssues(project, scan);
    final lives = await lifecycles(project, scan);
    final issues = [
      ...scan.warnings,
      ..._environmentIssues(scan, environments),
      ...release.issues,
    ];
    final notes = [
      ...release.notes,
      for (final MapEntry(key: v, value: life) in lives.entries)
        if (life.expired)
          '${v.featureId}@${v.id} expired on ${life.expires}'
              '${life.owner == null ? '' : ' (owner ${life.owner})'}: make it '
              'the default or deprecate it',
    ];

    if (argResults!['json'] as bool) {
      out.writeln(const JsonEncoder.withIndent('  ').convert({
        'environments': environments.keys.toList(),
        'manifest': manifestState.name,
        'protectedEnvironments': project.config.protectedEnvironments,
        'features': [
          for (final feature in scan.features)
            {
              'id': feature.id,
              'description': feature.description,
              'owner': feature.owner,
              'type': feature.typeName,
              'path': feature.path,
              'environments': {
                for (final MapEntry(key: name, value: env)
                    in environments.entries)
                  name: env.pinFor(feature.id).toString(),
              },
              'variants': [
                for (final v in scan.variantsOf(feature.id))
                  {
                    'id': v.id,
                    'className': v.className,
                    'path': v.path,
                    'status': v.status.name,
                    'flag': v.flag,
                    'isDefault': v.isDefault,
                    'minAppVersion': v.minAppVersion,
                    'maxAppVersion': v.maxAppVersion,
                    if (v.parentClass != null) 'extends': v.parentClass,
                    ...lives[v]!.toJson(),
                  },
              ],
            },
        ],
        'issues': issues,
        'notes': notes,
      }));
      return 0;
    }

    if (scan.features.isEmpty) {
      out.writeln('No @Feature found in ${project.config.sourceDirs.join(', ')}.');
      return 0;
    }

    for (final feature in scan.features) {
      out.writeln('${bold(feature.id)}'
          '${feature.description == null ? '' : '  ${dim(feature.description!)}'}');
      final variants = scan.variantsOf(feature.id);
      for (final v in variants) {
        final life = lives[v]!;
        final details = [
          if (life.owner != null) life.owner!,
          if (life.ticket != null) life.ticket!,
          if (life.expires != null)
            life.expired ? red('expired ${life.expires}') : 'until ${life.expires}',
          if (!life.inRelease) dim('not in release'),
          if (v.flag != null) 'flag ${v.flag}',
          if (v.minAppVersion != null) 'app >=${v.minAppVersion}',
          if (v.maxAppVersion != null) 'app <${v.maxAppVersion}',
          if (v.requiresSource != null)
            'requires ${v.requiresSource!.replaceAll(RegExp(r'\s+'), ' ').replaceAllMapped(RegExp(r',\s*([}\]])'), (m) => m[1]!)}',
        ].join(', ');
        out.writeln('  ${(v.id + (v.isDefault ? ' ★' : '')).padRight(8)}'
            '${_status(v.status).padRight(20)}'
            '${details.isEmpty ? dim(v.path) : details}');
      }
      if (variants.isEmpty) out.writeln('  ${yellow('no variants')}');
      if (environments.isNotEmpty) {
        final pins = environments.entries
            .map((e) => '${e.key}=${e.value.pinFor(feature.id)}')
            .join('  ');
        out.writeln('  ${dim('environments:')} $pins');
      }
      out.writeln();
    }

    for (final issue in issues) {
      out.writeln(yellow('! $issue'));
    }
    for (final note in notes) {
      out.writeln(dim('· $note'));
    }
    return issues.isEmpty ? 0 : 1;
  }

  String _status(VariantStatus status) => switch (status) {
        VariantStatus.dev => cyan('dev'),
        VariantStatus.rollout => yellow('rollout'),
        VariantStatus.live => green('live'),
        VariantStatus.deprecated => dim('deprecated'),
      };

  Iterable<String> _environmentIssues(
      ProjectScan scan, Map<String, VariaEnvironment> environments) sync* {
    for (final MapEntry(key: name, value: env) in environments.entries) {
      for (final MapEntry(key: featureId, value: pin) in env.pins.entries) {
        if (scan.feature(featureId) == null) {
          yield 'environment "$name" pins unknown feature "$featureId"';
        } else if (pin is VariantPin &&
            !scan.variantsOf(featureId).any((v) => v.id == pin.variantId)) {
          yield 'environment "$name" pins unknown variant '
              '"$featureId@${pin.variantId}"';
        }
      }
    }
  }
}

