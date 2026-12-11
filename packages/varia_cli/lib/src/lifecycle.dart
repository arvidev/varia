import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';
import 'package:yaml/yaml.dart';

import 'git.dart';
import 'imports.dart';
import 'project.dart';
import 'source_scanner.dart';

/// Who owns a variant, its ticket, when it was created and when it expires.
class Lifecycle {
  Lifecycle({
    required this.owner,
    required this.ticket,
    required this.ticketUrl,
    required this.created,
    required this.createdFromGit,
    required this.expires,
    required this.expired,
    required this.inRelease,
  });

  final String? owner;
  final String? ticket;
  final String? ticketUrl;

  /// `yyyy-mm-dd`, from the annotation or, without one, from git.
  final String? created;
  final bool createdFromGit;

  /// The annotation's `expires`, else `created + default_lifetime`.
  final String? expires;

  /// Past [expires] while still waiting to be the default or to go.
  final bool expired;

  /// Whether release builds include it (see [inReleaseBuilds]).
  final bool inRelease;

  Map<String, Object?> toJson() => {
        'owner': owner,
        'ticket': ticket,
        if (ticketUrl != null) 'ticketUrl': ticketUrl,
        'created': created,
        if (createdFromGit) 'createdFrom': 'git',
        'expires': expires,
        'expired': expired,
        'inRelease': inRelease,
      };
}

/// Whether varia_generator keeps [variant] in release builds: not while it
/// is `dev`, nor once `deprecated` unless it is the default.
bool inReleaseBuilds(SourceVariant variant) => switch (variant.status) {
      VariantStatus.dev => false,
      VariantStatus.deprecated => variant.isDefault,
      _ => true,
    };

/// Whether the project turned the release filter off (`release_filter:
/// false` for varia_generator in its build.yaml).
bool releaseFilterOff(String root) {
  final file = File(p.join(root, 'build.yaml'));
  if (!file.existsSync()) return false;
  try {
    final text = file.readAsStringSync();
    return RegExp(r'release_filter\s*:\s*false').hasMatch(text) &&
        loadYaml(text) != null;
  } on Object {
    return false;
  }
}

/// The [Lifecycle] of every variant of [scan], [today] for the expiry.
Future<Map<SourceVariant, Lifecycle>> lifecycles(
  VariaProject project,
  ProjectScan scan, {
  DateTime? today,
}) async {
  final config = project.config;
  final now = today ?? DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  final filterOff = releaseFilterOff(project.root);
  final missing = [
    for (final v in scan.variants)
      if (v.created == null) posixPath(v.path),
  ];
  final fromGit = missing.isEmpty
      ? const <String, String>{}
      : await Git(project.root).createdDates(missing);
  return {
    for (final v in scan.variants)
      v: () {
        final created = v.created ?? fromGit[posixPath(v.path)];
        final expires = v.expires ??
            switch ((created == null ? null : DateTime.tryParse(created),
                config.defaultLifetime)) {
              (final DateTime date, final Duration life) => _day(date.add(life)),
              _ => null,
            };
        final settled = v.status == VariantStatus.deprecated ||
            (v.isDefault && v.status.isShipped);
        final expiry = expires == null ? null : DateTime.tryParse(expires);
        final ticket = v.ticket;
        return Lifecycle(
          owner: v.owner ?? scan.feature(v.featureId ?? '')?.owner,
          ticket: ticket,
          ticketUrl: config.linkOf(ticket),
          created: created,
          createdFromGit: v.created == null && created != null,
          expires: expires,
          expired: !settled && expiry != null && day.isAfter(expiry),
          inRelease: filterOff || inReleaseBuilds(v),
        );
      }(),
  };
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Today as `yyyy-mm-dd`.
String today() => _day(DateTime.now());

/// What release builds would miss. `issues`: a variant an environment pins
/// that the release filter leaves out (that environment then falls back).
/// `notes`: features whose default is still dev, so they are off in release
/// builds until it ships.
({List<String> issues, List<String> notes}) releaseIssues(
    VariaProject project, ProjectScan scan) {
  if (releaseFilterOff(project.root)) return (issues: const [], notes: const []);
  final issues = <String>[];
  for (final MapEntry(key: name, value: env) in project.environments().entries) {
    for (final MapEntry(key: featureId, value: pin) in env.pins.entries) {
      if (pin is! VariantPin) continue;
      final variant = scan
          .variantsOf(featureId)
          .where((v) => v.id == pin.variantId)
          .firstOrNull;
      if (variant == null || inReleaseBuilds(variant)) continue;
      issues.add('environment "$name" pins $featureId@${variant.id}, but '
          'release builds leave it out (${variant.status.name}'
          '${variant.status == VariantStatus.deprecated ? ', not the default' : ''})');
    }
  }
  final notes = [
    for (final v in scan.variants)
      if (v.isDefault && v.status == VariantStatus.dev && v.featureId != null)
        '${v.featureId}@${v.id} is the default but still dev: release builds '
            'leave it out, so ${v.featureId} is off there until it is rollout '
            'or live',
  ];
  return (issues: issues, notes: notes);
}

/// The ticket in [branch], found with the `ticket_pattern` of [config].
String? ticketFromBranch(String? branch, VariaConfig config) =>
    branch == null ? null : RegExp(config.ticketPattern).firstMatch(branch)?[0];
