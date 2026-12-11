import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';

import '../lifecycle.dart';
import '../project.dart';
import '../source_scanner.dart';
import 'base.dart';

/// `varia report`: HTML page with what runs where: feature × environment ×
/// app version, computed with the same resolver the app uses.
class ReportCommand extends VariaCommand {
  ReportCommand() {
    argParser
      ..addOption('out', defaultsTo: 'varia-report.html', help: 'Output file.')
      ..addOption('versions',
          help: 'App versions to show, comma separated '
              '(default: every minAppVersion/maxAppVersion in the code).');
  }

  @override
  String get name => 'report';

  @override
  String get description =>
      'Write an HTML report: which version of each feature runs in each '
      'environment and app version.';

  @override
  Future<int> run() async {
    final project = loadProject();
    final versions = (argResults!['versions'] as String?)
        ?.split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList();
    final report = await buildReport(project, versions: versions);
    final file = File(p.join(root, argResults!['out'] as String))
      ..createSync(recursive: true)
      ..writeAsStringSync(report.toHtml());
    out
      ..writeln(green('created ${p.relative(file.path, from: root)}'))
      ..writeln('${report.features.length} features × '
          '${report.environments.length} environments × '
          '${report.versions.length} app versions.');
    return 0;
  }
}

class ReportCell {
  ReportCell(this.variant, this.reason, this.trace);
  final String? variant;
  final String reason;
  final List<String> trace;
}

class ReportFeature {
  ReportFeature(this.source, this.variants, this.cells);
  final SourceFeature source;
  final List<SourceVariant> variants;

  /// environment → app version → cell
  final Map<String, Map<String, ReportCell>> cells;

  /// Variants with a flag: remote flags may switch to them in `auto`.
  List<SourceVariant> get flagged => variants.where((v) => v.flag != null).toList();
}

class Report {
  Report(this.environments, this.versions, this.features, this.warnings,
      [this.lives = const {}]);
  final List<String> environments;
  final List<String> versions;
  final List<ReportFeature> features;
  final List<String> warnings;

  /// Owner, ticket, dates and release inclusion of each variant.
  final Map<SourceVariant, Lifecycle> lives;

  String toHtml() {
    final h = const HtmlEscape();
    final b = StringBuffer()
      ..writeln('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">')
      ..writeln('<meta name="viewport" content="width=device-width,initial-scale=1">')
      ..writeln('<title>Varia report</title><style>$_css</style></head><body>')
      ..writeln('<h1>Varia report</h1>')
      ..writeln('<p class="note">Computed from the code and the environment files '
          'only. Features marked <b>auto</b> can still be switched by remote '
          'flags at runtime; the flags that would do it are listed below each '
          'table.</p>');
    for (final warning in warnings) {
      b.writeln('<p class="warn">⚠ ${h.convert(warning)}</p>');
    }

    // Overview: feature × environment, newest app version.
    final latest = versions.last;
    b
      ..writeln('<h2>Overview <small>(app $latest)</small></h2>')
      ..writeln('<table><thead><tr><th>Feature</th>');
    for (final env in environments) {
      b.writeln('<th>${h.convert(env)}</th>');
    }
    b.writeln('</tr></thead><tbody>');
    for (final f in features) {
      b.writeln('<tr><th><a href="#${h.convert(f.source.id)}">'
          '${h.convert(f.source.id)}</a></th>');
      for (final env in environments) {
        b.writeln(_cell(f.cells[env]![latest]!, h));
      }
      b.writeln('</tr>');
    }
    b.writeln('</tbody></table>');

    // Per feature: environment × app version.
    for (final f in features) {
      b
        ..writeln('<h2 id="${h.convert(f.source.id)}">${h.convert(f.source.id)}'
            '${f.source.description == null ? '' : ' <small>${h.convert(f.source.description!)}</small>'}</h2>')
        ..writeln('<table class="variants"><thead><tr><th>Variant</th><th>Status</th>'
            '<th>Flag</th><th>App versions</th><th>Requires</th><th>Owner</th>'
            '<th>Ticket</th><th>Expires</th><th>Release</th></tr></thead><tbody>');
      for (final v in f.variants) {
        final range = [
          if (v.minAppVersion != null) '≥ ${v.minAppVersion}',
          if (v.maxAppVersion != null) '< ${v.maxAppVersion}',
        ].join(', ');
        b.writeln('<tr><td><b>${h.convert(v.id)}</b>${v.isDefault ? ' ★' : ''}</td>'
            '<td><span class="status ${v.status.name}">${v.status.name}</span></td>'
            '<td>${h.convert(v.flag ?? '-')}</td>'
            '<td>${h.convert(range.isEmpty ? 'any' : range)}</td>'
            '<td><code>${h.convert(v.requiresSource?.replaceAll(RegExp(r'\s+'), ' ').replaceAllMapped(RegExp(r',\s*([}\]])'), (m) => m[1]!) ?? '-')}</code></td>'
            '${_lifeCells(lives[v], h)}</tr>');
      }
      b
        ..writeln('</tbody></table>')
        ..writeln('<table><thead><tr><th>Environment \\ app</th>');
      for (final version in versions) {
        b.writeln('<th>${h.convert(version)}</th>');
      }
      b.writeln('</tr></thead><tbody>');
      for (final env in environments) {
        b.writeln('<tr><th>${h.convert(env)}</th>');
        for (final version in versions) {
          b.writeln(_cell(f.cells[env]![version]!, h));
        }
        b.writeln('</tr>');
      }
      b.writeln('</tbody></table>');
      if (f.flagged.isNotEmpty) {
        b.writeln('<p class="note">Remote flags: '
            '${f.flagged.map((v) => '<code>${h.convert(v.flag!)}</code> → ${h.convert(v.id)}').join(', ')}</p>');
      }
    }
    b.writeln('</body></html>');
    return b.toString();
  }

  static String _cell(ReportCell cell, HtmlEscape h) {
    final label = cell.variant ?? 'off';
    return '<td class="${cell.variant == null ? 'off' : cell.reason}" '
        'title="${h.convert(cell.trace.join('\n'))}"><b>${h.convert(label)}</b>'
        '<span>${h.convert(_reasonLabel(cell))}</span></td>';
  }

  static String _reasonLabel(ReportCell cell) {
    final off = cell.variant == null;
    return switch (cell.reason) {
      'environment' => off ? 'turned off' : 'pinned',
      'fallback' => off ? 'nothing on' : 'default',
      final reason => reason,
    };
  }

  static const _css = '''
body{font:14px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;margin:32px;color:#1f2328;max-width:1100px}
h1{margin:0 0 8px}h2{margin-top:36px}small{color:#59636e;font-weight:normal}
table{border-collapse:collapse;margin:8px 0}th,td{border:1px solid #d1d9e0;padding:6px 12px;text-align:left;vertical-align:top}
thead th{background:#f6f8fa}td span{display:block;font-size:11px;color:#59636e}
td.flag{background:#e7f3ff}td.environment{background:#fff8e1}td.fallback{background:#f6f8fa}td.override{background:#f3e8ff}td.off{background:#fdecea;color:#8b1a1a}
.status{border-radius:10px;padding:1px 8px;font-size:12px}.dev{background:#e3f2fd}.rollout{background:#fff3cd}.live{background:#d4edda}.deprecated{background:#eee;color:#666}
.note{color:#59636e}.warn{color:#9a6700}code{font-size:12px}
''';
}

String _lifeCells(Lifecycle? life, HtmlEscape h) {
  if (life == null) return '<td>-</td><td>-</td><td>-</td><td>-</td>';
  final ticket = life.ticket == null
      ? '-'
      : life.ticketUrl == null
          ? h.convert(life.ticket!)
          : '<a href="${h.convert(life.ticketUrl!)}">${h.convert(life.ticket!)}</a>';
  final expires = life.expires == null
      ? '-'
      : life.expired
          ? '<span class="warn">${h.convert(life.expires!)} (expired)</span>'
          : h.convert(life.expires!);
  return '<td>${h.convert(life.owner ?? '-')}</td><td>$ticket</td>'
      '<td>$expires</td><td>${life.inRelease ? 'yes' : 'no'}</td>';
}

Future<Report> buildReport(VariaProject project, {List<String>? versions}) async {
  final scan = project.scan();
  final lives = await lifecycles(project, scan);
  final environments = project.environments();
  final appVersions = versions ?? _versionsInCode(scan);
  final definitions = [
    for (final feature in scan.features)
      if (scan.variantsOf(feature.id).isNotEmpty)
        FeatureDefinition<Object>(feature.id, variants: [
          for (final v in scan.variantsOf(feature.id))
            VariantDefinition<Object>(
              v.id,
              (_) => const Object(),
              flag: v.flag,
              minAppVersion: v.minAppVersion,
              maxAppVersion: v.maxAppVersion,
              isDefault: v.isDefault,
              status: v.status,
              requires: v.requires,
            ),
        ]),
  ];

  final features = <ReportFeature>[];
  for (final feature in scan.features) {
    final variants = scan.variantsOf(feature.id);
    if (variants.isEmpty) continue;
    final cells = <String, Map<String, ReportCell>>{};
    for (final MapEntry(key: name, value: env) in environments.entries) {
      cells[name] = {};
      for (final version in appVersions) {
        // The same resolver the app uses; remote flags are unknown here.
        final resolution = Varia(
          features: definitions,
          environment: env,
          appVersion: version == 'any' ? null : version,
        ).resolve(feature.id);
        cells[name]![version] = ReportCell(
            resolution.variantId, resolution.reason.name, resolution.trace);
      }
    }
    features.add(ReportFeature(feature, variants, cells));
  }
  return Report(
      environments.keys.toList(), appVersions, features, scan.warnings, lives);
}

List<String> _versionsInCode(ProjectScan scan) {
  final versions = <AppVersion>{};
  for (final v in scan.variants) {
    for (final raw in [v.minAppVersion, v.maxAppVersion]) {
      final parsed = AppVersion.tryParse(raw);
      if (parsed != null) versions.add(parsed);
    }
  }
  if (versions.isEmpty) return ['any'];
  final sorted = versions.toList()..sort();
  // One version below the lowest boundary, then each boundary.
  final first = sorted.first;
  final below = first.patch > 0
      ? AppVersion(first.major, first.minor, first.patch - 1)
      : first.minor > 0
          ? AppVersion(first.major, first.minor - 1)
          : first.major > 0
              ? AppVersion(first.major - 1, 99)
              : null;
  return [if (below != null) '$below', for (final v in sorted) '$v'];
}
