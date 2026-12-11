// Builds website/, the site https://varia.arvidev.com, from the same sources
// as everything else: README.md and README.pt-BR.md (one page per step and
// guide), docs/ (the references) and tool/site/ (styles, script, logo). Every
// page exists in English (/...) and in Portuguese (/pt-BR/...).
//
//   dart run tool/build_site.dart          # write website/
//   dart run tool/build_site.dart --check  # fail if website/ is out of date
//                                          # or a link is broken (CI)
//
// Edit the Markdown, never website/. A new ## or ### in the README must get a
// page (or be listed in skipped) or the build fails, so the site never misses
// a section.
import 'dart:convert';
import 'dart:io';

import 'package:markdown/markdown.dart' as md;

import 'sync_readmes.dart' as readmes show normalize, transformOutsideCode;

const site = 'https://varia.arvidev.com';
const repo = 'https://github.com/arvidev/varia';
const output = 'website';

enum Lang {
  en('/', 'en'),
  pt('/pt-BR/', 'pt-BR');

  const Lang(this.prefix, this.code);
  final String prefix;
  final String code;

  String t(String en, String pt) => this == Lang.en ? en : pt;
}

/// The Markdown sources, by key: (English, Portuguese).
const sources = {
  'readme': ('README.md', 'README.pt-BR.md'),
  'cli': ('docs/cli.md', 'docs/cli.pt-BR.md'),
  'reference': ('docs/reference.md', 'docs/referencia.pt-BR.md'),
  'generator': ('docs/generator.md', 'docs/generator.pt-BR.md'),
  'lints': ('docs/lints.md', 'docs/lints.pt-BR.md'),
  'mcp': ('docs/mcp.md', 'docs/mcp.pt-BR.md'),
  'rules': ('docs/rules.md', 'docs/rules.pt-BR.md'),
  'vscode': ('docs/vscode.md', 'docs/vscode.pt-BR.md'),
};

/// README sections that are not pages: the table of contents, the parents of
/// grouped pages, and what belongs to the repository only.
const skipped = {
  'contents',
  'next-steps',
  'reference',
  'maintaining-this-repository',
  'roadmap',
  'license',
};

// ---------------------------------------------------------------------------
// Markdown documents and their headings

class Heading {
  Heading(this.line, this.level, this.text, this.slug);
  final int line;
  final int level;
  final String text;
  final String slug;

  /// The text without Markdown marks, for titles and the menu.
  String get plain => plainText(text);
}

class Doc {
  Doc(this.path) : lines = File(path).readAsStringSync().split('\n') {
    final seen = <String, int>{};
    var fence = false;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trimLeft().startsWith('```')) fence = !fence;
      if (fence) continue;
      final m = RegExp(r'^(#{1,6}) (.+?)\s*$').firstMatch(lines[i]);
      if (m == null) continue;
      final base = githubSlug(m[2]!);
      final count = seen[base] ?? 0;
      seen[base] = count + 1;
      headings.add(Heading(i, m[1]!.length, m[2]!, count == 0 ? base : '$base-$count'));
    }
  }

  final String path;
  final List<String> lines;
  final headings = <Heading>[];

  Heading heading(String slug) => headings.firstWhere((h) => h.slug == slug,
      orElse: () => throw StateError('$path has no heading #$slug'));

  /// The lines of [h] and everything under it.
  List<String> section(Heading h) {
    final next = headings
        .where((o) => o.line > h.line && o.level <= h.level)
        .map((o) => o.line)
        .firstOrNull;
    return lines.sublist(h.line, next ?? lines.length);
  }

  /// The lines of [h] before its first sub-heading.
  List<String> intro(Heading h) {
    final next = headings.where((o) => o.line > h.line).map((o) => o.line).firstOrNull;
    return lines.sublist(h.line, next ?? lines.length);
  }
}

/// The anchor GitHub gives a heading: lower case, punctuation dropped,
/// spaces as hyphens, letters with accents kept.
String githubSlug(String text) => plainText(text)
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M} _-]', unicode: true), '')
    .replaceAll(' ', '-');

/// [markdown] without links, code marks and emphasis.
String plainText(String markdown) => markdown
    .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll(RegExp(r'[`*]'), '')
    .trim();

// ---------------------------------------------------------------------------
// Pages

/// A part of a page: some lines of a source, and the heading they start with.
class Chunk {
  Chunk(this.source, this.lines, this.root);
  final String source;
  final List<String> lines;

  /// The heading of [lines], `null` for text before any heading.
  final Heading? root;
}

/// What a page shows, chosen in the English source and found in the
/// Portuguese one at the same position.
sealed class Pick {
  const Pick(this.key);
  final String key;
}

/// A whole file.
class WholeFile extends Pick {
  const WholeFile(super.key);
}

/// A heading of the README and what is under it.
class Section extends Pick {
  const Section(this.slug, {this.introOnly = false}) : super('readme');
  final String slug;
  final bool introOnly;
}

/// The README before its first ## heading.
class Preamble extends Pick {
  const Preamble() : super('readme');
}

class PageSpec {
  const PageSpec(this.path, this.picks, {this.title, this.group});
  final String path;
  final List<Pick> picks;

  /// A title instead of the first heading, (English, Portuguese).
  final (String, String)? title;

  /// The menu group, (English, Portuguese).
  final (String, String)? group;
}

const start = ('1. Start', '1. Começo');
const steps = ('2. Step by step', '2. Passo a passo');
const contract = ('3. Changing the contract', '3. Mudando o contrato');
const guides = ('4. Guides', '4. Guias');
const referenceGroup = ('5. Reference', '5. Referência');

const stepPages = {
  '1-install': 'install',
  '2-set-up-environments': 'environments',
  '3-create-your-first-feature': 'first-feature',
  '4-generate-the-registry': 'generate',
  '5-use-it-in-the-app': 'use',
  '6-ship-v1': 'ship',
  '7-change-something-create-v2': 'create-v2',
  '8-try-v2': 'try-v2',
  '9-protect-it-in-ci': 'ci',
  '10-release-to-production': 'release',
  '11-delete-the-old-version': 'delete',
};

const guidePages = {
  'remote-flags-any-service': 'remote-flags',
  'analytics-which-version-each-user-saw': 'analytics',
  'versions-with-dependencies-repositories-services-controllers': 'dependencies',
  'a-version-that-needs-another-feature': 'requires',
  'minimum-app-version': 'app-version',
  'debug-panel-choices-that-survive-restarts': 'persistent-overrides',
  'vs-code-extension-features-and-the-running-app': 'vscode',
  'editor-warnings-analyzer-plugin': 'editor-warnings',
  'report-what-runs-where': 'report',
  'two-branches-created-the-same-version': 'conflicts',
  'auto-variant-edit-and-let-varia-make-the-version': 'auto-variant',
  'command-order-while-you-work': 'command-order',
  'owner-ticket-and-expiry': 'owner-and-expiry',
  'what-release-builds-include': 'release-builds',
  'turn-an-existing-class-into-a-feature': 'existing-class',
  'ai-agents-mcp': 'ai-agents',
  'example-app': 'example',
};

final docsPages = [
  PageSpec('docs/', [
    Preamble(),
    Section('the-4-concepts'),
    Section('why-this-exists'),
    Section('step-by-step', introOnly: true),
  ], title: ('Introduction', 'Introdução'), group: start),
  PageSpec('docs/packages/', [Section('packages')], group: start),
  for (final MapEntry(:key, :value) in stepPages.entries)
    PageSpec('docs/step-by-step/$value/', [Section(key)], group: steps),
  PageSpec('docs/contract/', [Section('when-the-contract-changes')],
      group: contract),
  for (final MapEntry(:key, :value) in guidePages.entries)
    PageSpec('docs/guides/$value/', [Section(key)], group: guides),
  PageSpec('docs/reference/', [WholeFile('reference')], group: referenceGroup),
  PageSpec('docs/rules/', [WholeFile('rules')],
      title: ('Edit rules', 'Regras de edição'), group: referenceGroup),
];

final toolsPages = [
  PageSpec('tools/cli/', [WholeFile('cli')],
      title: ('varia (CLI)', 'varia (CLI)')),
  PageSpec('tools/mcp/', [WholeFile('mcp')],
      title: ('varia mcp (AI agents)', 'varia mcp (agentes de IA)')),
  PageSpec('tools/generator/', [WholeFile('generator')],
      title: ('varia_generator', 'varia_generator')),
  PageSpec('tools/lints/', [WholeFile('lints')],
      title: ('varia_lints', 'varia_lints')),
  PageSpec('tools/vscode/', [WholeFile('vscode')],
      title: ('VS Code extension', 'Extensão do VS Code')),
];

/// A page, built: its URL path, title and HTML of the article.
class Page {
  Page(this.lang, this.path, this.title, this.article, this.group);
  final Lang lang;
  final String path;
  final String title;
  String article;
  final (String, String)? group;
}

// ---------------------------------------------------------------------------
// Build

late Map<String, (Doc, Doc)> docs;

/// Where each source file and heading lives on the site:
/// `README.md#1-install` → `/docs/step-by-step/install/`.
final anchors = <String, String>{};

/// Every file the site needs, by path inside website/.
final files = <String, List<int>>{};

final problems = <String>[];

void main(List<String> args) {
  final check = args.contains('--check');
  final root = File.fromUri(Platform.script).parent.parent.path;
  Directory.current = root;

  docs = {
    for (final MapEntry(:key, value: (en, pt)) in sources.entries)
      key: (Doc(en), Doc(pt)),
  };
  final (readmeEn, readmePt) = docs['readme']!;
  final structure = readmeEn.headings.map((h) => h.level).join();
  if (structure != readmePt.headings.map((h) => h.level).join()) {
    fail('README.md and README.pt-BR.md have different headings; keep them '
        'in the same order.');
  }
  _checkCoverage(readmeEn);

  final specs = [...docsPages, ...toolsPages];
  // First every anchor, so pages can link to pages built after them.
  for (final spec in specs) {
    for (final lang in Lang.values) {
      _register(spec, lang);
    }
  }
  for (final lang in Lang.values) {
    final source = lang == Lang.en ? 'README.md' : 'README.pt-BR.md';
    anchors.putIfAbsent(source, () => '${lang.prefix}docs/');
    anchors['$source#${_readmeSlug(lang, 'next-steps')}'] =
        '${lang.prefix}docs/guides/remote-flags/';
    anchors['$source#${_readmeSlug(lang, 'reference')}'] =
        '${lang.prefix}docs/reference/';
  }

  final pages = <Page>[
    for (final lang in Lang.values)
      for (final spec in specs) _build(spec, lang),
  ];
  for (final lang in Lang.values) {
    // The step list at the end of the introduction.
    final intro = pages.firstWhere((p) => p.lang == lang && p.path == 'docs/');
    intro.article += '<ol>${[
      for (final p in pages.where((p) => p.lang == lang && p.group == steps))
        '<li><a href="${lang.prefix}${p.path}">${escape(p.title.replaceFirst(RegExp(r'^\d+\. '), ''))}</a></li>',
    ].join()}</ol>\n';
  }

  for (final page in pages) {
    files['${page.lang.prefix.substring(1)}${page.path}index.html'] =
        utf8.encode(_html(page.lang, page.path, page.title, page.article,
            layout: true));
  }
  for (final lang in Lang.values) {
    files['${lang.prefix.substring(1)}index.html'] = utf8.encode(_home(lang));
    files['${lang.prefix.substring(1)}tools/index.html'] =
        utf8.encode(_toolsIndex(lang));
  }
  files['404.html'] = utf8.encode(_notFound());
  files['assets/nav.js'] = utf8.encode(_nav(pages));
  files['assets/site.css'] = File('tool/site/site.css').readAsBytesSync();
  files['assets/site.js'] = File('tool/site/site.js').readAsBytesSync();
  files['assets/logo.svg'] = File('tool/site/logo.svg').readAsBytesSync();
  files['favicon.svg'] = File('tool/site/logo.svg').readAsBytesSync();
  for (final image in Directory('docs/images').listSync().whereType<File>()) {
    files['assets/images/${image.uri.pathSegments.last}'] = image.readAsBytesSync();
  }
  files['.htaccess'] = utf8.encode('''
# The site is plain files: every page is a folder with an index.html and
# every link ends with "/", so no rewrite is needed.
DirectoryIndex index.html
ErrorDocument 404 /404.html
''');
  files['robots.txt'] = utf8.encode('User-agent: *\nAllow: /\nSitemap: $site/sitemap.xml\n');
  files['sitemap.xml'] = utf8.encode(_sitemap());

  _checkLinks();
  if (problems.isNotEmpty) {
    for (final problem in problems) {
      stderr.writeln('✗ $problem');
    }
    exit(1);
  }

  if (check) {
    final stale = _compare();
    if (stale.isNotEmpty) {
      for (final path in stale) {
        stderr.writeln('$output/$path is out of date');
      }
      stderr.writeln('run dart run tool/build_site.dart');
      exit(1);
    }
    stdout.writeln('website/ is up to date (${files.length} files)');
    return;
  }
  final dir = Directory(output);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  for (final MapEntry(:key, :value) in files.entries) {
    File('$output/$key')
      ..createSync(recursive: true)
      ..writeAsBytesSync(value);
  }
  stdout.writeln('wrote $output/ (${files.length} files, '
      '${pages.length + 4} pages)');
}

Never fail(String message) {
  stderr.writeln('✗ $message');
  exit(1);
}

/// Every ## and ### of the README is on a page or deliberately skipped.
void _checkCoverage(Doc readme) {
  final used = {
    for (final spec in [...docsPages, ...toolsPages])
      for (final pick in spec.picks)
        if (pick is Section) pick.slug,
  };
  for (final h in readme.headings.where((h) => h.level == 2 || h.level == 3)) {
    if (used.contains(h.slug) || skipped.contains(h.slug)) continue;
    // A heading inside a page's section is covered by it.
    final parent = readme.headings
        .where((o) => o.line < h.line && o.level < h.level)
        .lastOrNull;
    if (parent != null && used.contains(parent.slug) &&
        !(parent.slug == 'step-by-step')) {
      continue;
    }
    problems.add('README.md: "${h.text}" (#${h.slug}) is on no page of the '
        'site; add it to tool/build_site.dart');
  }
}

/// The source chunks of [spec] in [lang].
List<Chunk> _chunks(PageSpec spec, Lang lang) => [
      for (final pick in spec.picks)
        () {
          final (en, pt) = docs[pick.key]!;
          final doc = lang == Lang.en ? en : pt;
          switch (pick) {
            case WholeFile():
              return Chunk(doc.path, doc.lines, doc.headings.first);
            case Preamble():
              final first = doc.headings.firstWhere((h) => h.level == 2);
              return Chunk(doc.path, doc.lines.sublist(1, first.line), null);
            case Section(:final slug, :final introOnly):
              final h = doc.headings[en.headings.indexOf(en.heading(slug))];
              return Chunk(doc.path, introOnly ? doc.intro(h) : doc.section(h), h);
          }
        }(),
    ];

String _title(PageSpec spec, Lang lang, List<Chunk> chunks) {
  if (spec.title case (final en, final pt)) return lang.t(en, pt);
  return chunks.first.root!.plain;
}

void _register(PageSpec spec, Lang lang) {
  final url = '${lang.prefix}${spec.path}';
  for (final (i, chunk) in _chunks(spec, lang).indexed) {
    final root = chunk.root;
    if (spec.picks[i] is WholeFile) anchors[chunk.source] = url;
    if (root == null) continue;
    final doc = _doc(chunk.source);
    final end = root.line + chunk.lines.length;
    for (final h in doc.headings.where((h) => h.line >= root.line && h.line < end)) {
      final isTitle = h == root &&
          ((i == 0 && spec.title == null) || spec.picks[i] is WholeFile);
      anchors['${chunk.source}#${h.slug}'] = isTitle ? url : '$url#${h.slug}';
    }
  }
}

/// The parsed source at [path].
Doc _doc(String path) => docs.values
    .expand((d) => [d.$1, d.$2])
    .firstWhere((d) => d.path == path);

/// The slug, in [lang], of the README heading whose English slug is [slug].
String _readmeSlug(Lang lang, String slug) {
  final (en, pt) = docs['readme']!;
  return (lang == Lang.en ? en : pt).headings[en.headings.indexOf(en.heading(slug))].slug;
}

Page _build(PageSpec spec, Lang lang) {
  final chunks = _chunks(spec, lang);
  final title = _title(spec, lang, chunks);
  final markdown = StringBuffer();
  final ids = <String>[];
  if (spec.title != null) {
    markdown.writeln('# $title\n');
    ids.add(githubSlug(title));
  }
  for (final (i, chunk) in chunks.indexed) {
    final root = chunk.root;
    // A whole file under a title of the site: its own title goes, its ##
    // stay h2.
    final dropTitle = spec.title != null && spec.picks[i] is WholeFile;
    final target = i == 0 && spec.title == null ? 1 : 2;
    final shift = root == null || dropTitle ? 0 : target - root.level;
    final doc = _doc(chunk.source);
    // The preamble starts right after the title line.
    final start = root?.line ?? 1;
    var fence = false;
    final lines = <String>[];
    for (final (j, line) in chunk.lines.indexed) {
      if (line.trimLeft().startsWith('```')) fence = !fence;
      // The link to the other language: the header of the site has it.
      if (!fence && RegExp(r'^> (🇧🇷|🇺🇸)').hasMatch(line)) continue;
      final m = fence ? null : RegExp(r'^(#{1,6}) (.+)$').firstMatch(line);
      if (m != null) {
        final heading = doc.headings.firstWhere((h) => h.line == start + j);
        if (dropTitle && heading == root) continue;
        ids.add(heading.slug);
        final level = (m[1]!.length + shift).clamp(1, 6);
        lines.add('${'#' * level} ${m[2]}');
      } else {
        lines.add(line);
      }
    }
    markdown
      ..writeln(_links(lines.join('\n'), chunk.source))
      ..writeln();
  }
  var html = md.markdownToHtml(markdown.toString(),
      extensionSet: md.ExtensionSet.gitHubFlavored);
  var next = 0;
  html = html.replaceAllMapped(RegExp(r'<h([1-6])>'), (m) {
    final id = next < ids.length ? ids[next++] : null;
    return id == null ? m[0]! : '<h${m[1]} id="$id">';
  });
  if (next != ids.length) {
    problems.add('${spec.path}: ${ids.length} headings, $next rendered');
  }
  return Page(lang, spec.path, title, html, spec.group);
}

/// Points the links of [markdown] (from the file [source]) at the pages of
/// the site; the rest at GitHub.
String _links(String markdown, String source) {
  final dir = source.contains('/') ? source.substring(0, source.lastIndexOf('/')) : '';

  String resolve(String target) {
    if (target.startsWith('http') || target.startsWith('mailto:')) return target;
    final hash = target.indexOf('#');
    final pathPart = hash < 0 ? target : target.substring(0, hash);
    final anchor = hash < 0 ? '' : target.substring(hash + 1);
    final path = pathPart.isEmpty
        ? source
        : readmes.normalize(dir.isEmpty ? pathPart : '$dir/$pathPart');
    if (path.startsWith('docs/images/')) {
      return '/assets/images/${path.substring('docs/images/'.length)}';
    }
    final key = anchor.isEmpty ? path : '$path#$anchor';
    final url = anchors[key];
    if (url != null) return url;
    if (anchor.isNotEmpty && anchors[path] != null) {
      problems.add('$source: link to $key, a section the site does not have');
      return '${anchors[path]}#$anchor';
    }
    if (anchors.containsKey(path)) return anchors[path]!;
    if (path.endsWith('.md') && anchor.isNotEmpty && sources.values
        .any((s) => s.$1 == path || s.$2 == path)) {
      problems.add('$source: link to $key, a section the site does not have');
    }
    final kind = Directory(path).existsSync() ? 'tree' : 'blob';
    return '$repo/$kind/main/$path${anchor.isEmpty ? '' : '#$anchor'}';
  }

  return readmes.transformOutsideCode(
      markdown,
      (text) => text
          .replaceAllMapped(RegExp(r'(!?)\]\(([^)\s]+)\)'),
              (m) => '${m[1]}](${resolve(m[2]!)})')
          .replaceAllMapped(
              RegExp(r'src="([^"]+)"'), (m) => 'src="${resolve(m[1]!)}"'));
}

// ---------------------------------------------------------------------------
// HTML

String escape(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// The first paragraph of [article], as plain text, for search engines.
String _description(String article) {
  final p = RegExp(r'<p>([\s\S]*?)</p>').firstMatch(article)?[1] ?? '';
  var text = p
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.length > 160) {
    text = '${text.substring(0, text.lastIndexOf(' ', 157))}…';
  }
  return text;
}

String _html(Lang lang, String path, String title, String body,
    {bool layout = false, String? description}) {
  final other = lang == Lang.en ? Lang.pt : Lang.en;
  return '''
<!doctype html>
<html lang="${lang.code}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escape(title)}${path.isEmpty ? '' : ' · Varia'}</title>
<meta name="description" content="${escape(description ?? _description(body))}">
<link rel="canonical" href="$site${lang.prefix}$path">
<link rel="alternate" hreflang="${lang.code}" href="$site${lang.prefix}$path">
<link rel="alternate" hreflang="${other.code}" href="$site${other.prefix}$path">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/assets/site.css">
<script src="/assets/nav.js" defer></script>
<script src="/assets/site.js" defer></script>
</head>
<body>
${layout ? '<div class="layout">\n<main class="content">\n<article>\n$body</article>\n</main>\n</div>' : body}
</body>
</html>
''';
}

String _nav(List<Page> pages) {
  Map<String, Object?> item(Page en) {
    final pt = pages.firstWhere((p) => p.lang == Lang.pt && p.path == en.path);
    return {'path': en.path, 'en': en.title, 'pt': pt.title};
  }

  final english = pages.where((p) => p.lang == Lang.en).toList();
  final groups = <(String, String), List<Map<String, Object?>>>{};
  for (final page in english.where((p) => p.path.startsWith('docs/'))) {
    groups.putIfAbsent(page.group!, () => []).add(item(page));
  }
  final nav = {
    'docs': [
      for (final MapEntry(key: (en, pt), :value) in groups.entries)
        {'title': {'en': en, 'pt': pt}, 'items': value},
    ],
    'tools': [
      {
        'title': {'en': 'Tools', 'pt': 'Ferramentas'},
        'items': [
          {'path': 'tools/', 'en': 'Overview', 'pt': 'Visão geral'},
          for (final page in english.where((p) => p.path.startsWith('tools/')))
            item(page),
        ],
      },
    ],
  };
  return '''
// Generated by tool/build_site.dart. The menu of each part of the site, in
// reading order; every path exists in English (/<path>) and Portuguese
// (/pt-BR/<path>).
window.VARIA_NAV = ${const JsonEncoder.withIndent('  ').convert(nav)};
''';
}

String _code(String lang, String code, {String? label}) =>
    '<pre${label == null ? '' : ' data-label="${escape(label)}"'}><code class="language-$lang">\n${escape(code)}\n</code></pre>';

String _home(Lang lang) {
  final t = lang.t;
  final p = lang.prefix;
  final body = '''
<main class="home">
<section class="hero">
  <img src="/assets/logo.svg" alt="" width="96" height="96">
  <div>
    <h1>Varia</h1>
    <p>${t('Change by addition, not by replacement.', 'Mude adicionando, não substituindo.')}</p>
  </div>
</section>
<p class="intro">${t(
      'Feature variants for Flutter and Dart. Code that already shipped is <strong>never edited</strong>: every change is a new version next to it (<code>v1</code>, <code>v2</code>, <code>v3</code>…), and you choose which one runs per environment, remote flag, app version or from the in-app debug panel. A version that misbehaves is turned off with its flag, without a store release.',
      'Versões de features para Flutter e Dart. Código que já foi para produção <strong>não é editado</strong>: cada mudança é uma versão nova ao lado (<code>v1</code>, <code>v2</code>, <code>v3</code>…), e você escolhe qual roda por ambiente, flag remota, versão do app ou pelo painel de debug dentro do app. Uma versão com problema é desligada pela flag, sem nova publicação na loja.')}</p>
<div class="actions">
  <a class="button primary" href="${p}docs/step-by-step/install/">${t('Get started', 'Começar')}</a>
  <a class="button" href="${p}docs/">${t('Read the docs', 'Ler a documentação')}</a>
  <a class="button" href="${p}tools/">${t('Tools', 'Ferramentas')}</a>
</div>
<h2>${t('The same change, two ways', 'A mesma mudança, de dois jeitos')}</h2>
<p class="section-lead">${t('The welcome message must change. On the left, what usually happens: the shipped file is edited, every user gets it at once and there is no way back but a new release. On the right, with Varia: v1 stays as it shipped and v2 is added next to it, behind a flag.', 'A mensagem de boas-vindas precisa mudar. À esquerda, o que costuma acontecer: o arquivo publicado é editado, todo mundo recebe de uma vez e só uma nova versão na loja desfaz. À direita, com o Varia: a v1 fica como foi publicada e a v2 entra ao lado, atrás de uma flag.')}</p>
<div class="compare">
${_code('dart', '''
// lib/welcome.dart, edited in place
class Welcome extends StatelessWidget {
  const Welcome({super.key});

  @override
  Widget build(BuildContext context) =>
      const Text('Good to see you again!');
      // was: const Text('Welcome!')
}''', label: '<span class="compare-label old"><span class="dot"></span>${t('Replacing', 'Substituindo')} · lib/welcome.dart</span>')}
${_code('dart', '''
// v1/welcome_v1.dart stays untouched.
@Variant('v2', flag: 'welcome_v2')
class WelcomeV2 extends Welcome {
  @override
  Widget build(BuildContext context) =>
      const Text('Good to see you again!');
}

// Anywhere in the app:
context.feature<Welcome>().build(context);''', label: '<span class="compare-label varia"><span class="dot"></span>Varia · lib/features/welcome/v2/welcome_v2.dart</span>')}
</div>
<ul class="section-lead">
  <li>${t('<code>varia variant welcome</code> creates v2 from v1; <code>varia check</code> fails in CI if someone edits v1 instead.', '<code>varia variant welcome</code> cria a v2 a partir da v1; <code>varia check</code> falha no CI se alguém editar a v1 em vez disso.')}</li>
  <li>${t('v2 runs where its flag is on: in dev, for QA from the debug panel, for 5% of users through your flag service.', 'A v2 roda onde a flag estiver ligada: em dev, para o QA pelo painel de debug, para 5% dos usuários pelo seu serviço de flags.')}</li>
  <li>${t('When v2 is fine, production pins it; v1 is deprecated and, later, deleted.', 'Quando a v2 estiver boa, produção fixa ela; a v1 vira deprecated e, depois, é apagada.')}</li>
</ul>
<h2>${t('The debug panel', 'O painel de debug')}</h2>
<p class="section-lead">${t('Every feature and flag of the app, which version runs and why. Tap to switch, on that device only; hidden in release builds.', 'Todas as features e flags do app, qual versão roda e por quê. Toque para trocar, só naquele aparelho; some nos builds de release.')}</p>
<div class="shots">
  <img src="/assets/images/app-home.png" alt="${t('App with the panel handle on the right edge', 'App com a alça do painel na borda direita')}" width="230">
  <img src="/assets/images/debug-panel.png" alt="${t('Panel listing features and flags', 'Painel com features e flags')}" width="230">
  <img src="/assets/images/debug-panel-override.png" alt="${t('A feature overridden in the panel', 'Uma feature forçada no painel')}" width="230">
</div>
<h2>${t('What comes with it', 'O que vem junto')}</h2>
<div class="cards">
  <a href="${p}docs/step-by-step/use/"><strong>varia_flutter</strong><span>${t('VariaScope, context.feature&lt;T&gt;(), FeatureBuilder and the debug panel.', 'VariaScope, context.feature&lt;T&gt;(), FeatureBuilder e o painel de debug.')}</span></a>
  <a href="${p}tools/generator/"><strong>varia_generator</strong><span>${t('Writes the registry of features from the annotations.', 'Escreve o registro de features a partir das anotações.')}</span></a>
  <a href="${p}tools/cli/"><strong>varia</strong><span>${t('The CLI: new variants, fork, rename, check in CI, cleanup, report.', 'O CLI: versões novas, fork, rename, check no CI, cleanup, report.')}</span></a>
  <a href="${p}tools/lints/"><strong>varia_lints</strong><span>${t('Editor warnings and quick fixes when code bypasses Varia.', 'Avisos e correções no editor quando o código contorna o Varia.')}</span></a>
  <a href="${p}tools/vscode/"><strong>${t('VS Code extension', 'Extensão do VS Code')}</strong><span>${t('Features, new variants and the running app, in the sidebar.', 'Features, versões novas e o app rodando, na barra lateral.')}</span></a>
  <a href="${p}tools/mcp/"><strong>varia mcp</strong><span>${t('The tools of Varia for AI agents: they add versions instead of editing shipped code.', 'As ferramentas do Varia para agentes de IA: eles adicionam versões em vez de editar código publicado.')}</span></a>
</div>
<h2>${t('For AI agents too', 'Para agentes de IA também')}</h2>
<p class="section-lead">${t('Register <code>varia mcp</code> in Claude Code, Cursor, Copilot or Codex: the agent sees which versions are shipped, creates the next one, runs the same check as CI and switches versions in the running app.', 'Registre o <code>varia mcp</code> no Claude Code, Cursor, Copilot ou Codex: o agente vê quais versões já foram publicadas, cria a próxima, roda a mesma verificação do CI e troca versões no app rodando.')}</p>
${_code('json', '{"mcpServers": {"varia": {"command": "dart", "args": ["run", "varia_cli:varia", "mcp"]}}}', label: '.mcp.json · ${t('root of the app', 'raiz do app')}')}
</main>''';
  return _html(lang, '', t('Varia · Feature variants for Flutter', 'Varia · Versões de features para Flutter'), body,
      description: t(
          'Feature variants for Flutter and Dart: change by addition, not by replacement. Switch versions by environment, remote flag, app version or debug panel.',
          'Versões de features para Flutter e Dart: mude adicionando, não substituindo. Troque versões por ambiente, flag remota, versão do app ou painel de debug.'));
}

String _toolsIndex(Lang lang) {
  final t = lang.t;
  final p = lang.prefix;
  final body = '''
<h1>${t('Tools', 'Ferramentas')}</h1>
<p class="lead">${t('What helps you create versions, keep shipped code untouched and see what runs. The guide shows each one where it is used; these pages have every option.', 'O que ajuda a criar versões, manter intacto o código publicado e ver o que roda. O guia mostra cada uma onde é usada; estas páginas têm todas as opções.')}</p>
<table><tbody>
<tr><td><a href="${p}tools/cli/"><code>varia</code></a></td><td>${t('the CLI: <code>init</code>, <code>status</code>, <code>variant</code>, <code>fork</code>, <code>rename</code>, <code>check</code>, <code>cleanup</code>, <code>report</code>', 'o CLI: <code>init</code>, <code>status</code>, <code>variant</code>, <code>fork</code>, <code>rename</code>, <code>check</code>, <code>cleanup</code>, <code>report</code>')}</td></tr>
<tr><td><a href="${p}tools/mcp/"><code>varia mcp</code></a></td><td>${t('the tools of Varia for AI agents', 'as ferramentas do Varia para agentes de IA')}</td></tr>
<tr><td><a href="${p}tools/generator/"><code>varia_generator</code></a></td><td>${t('writes <code>lib/varia.g.dart</code> and <code>lib/varia.manifest.json</code>', 'escreve <code>lib/varia.g.dart</code> e <code>lib/varia.manifest.json</code>')}</td></tr>
<tr><td><a href="${p}tools/lints/"><code>varia_lints</code></a></td><td>${t('warnings and quick fixes in the editor', 'avisos e correções no editor')}</td></tr>
<tr><td><a href="${p}tools/vscode/">${t('VS Code extension', 'Extensão do VS Code')}</a></td><td>${t('features, new variants and the running app', 'features, versões novas e o app rodando')}</td></tr>
</tbody></table>
<h2 id="packages">${t('On pub.dev', 'No pub.dev')}</h2>
<p>${t('Every package, with the whole guide on its page:', 'Todos os pacotes, com o guia completo na página de cada um:')} ${[
    for (final name in ['varia', 'varia_flutter', 'varia_generator', 'varia_cli', 'varia_lints'])
      '<a href="https://pub.dev/packages/$name"><code>$name</code></a>',
  ].join(', ')}.</p>
''';
  return _html(lang, 'tools/', t('Tools', 'Ferramentas'), body, layout: true);
}

String _notFound() => _html(Lang.en, '404.html', 'Page not found', '''
<main class="home">
<h1>Page not found</h1>
<p class="intro">This page does not exist. <span lang="pt-BR">Esta página não existe.</span></p>
<div class="actions"><a class="button primary" href="/">Varia</a><a class="button" href="/docs/">Docs</a><a class="button" href="/pt-BR/docs/">Documentação</a></div>
</main>''', description: 'Page not found');

String _sitemap() {
  final paths = files.keys
      .where((k) => k.endsWith('index.html'))
      .map((k) => k.substring(0, k.length - 'index.html'.length))
      .toList()
    ..sort();
  return '''
<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${paths.map((p) => '  <url><loc>$site/$p</loc></url>').join('\n')}
</urlset>
''';
}

// ---------------------------------------------------------------------------
// Checks

/// Every link and file a page points to with a root path exists, and so does
/// the section of every #anchor.
void _checkLinks() {
  final ids = <String, Set<String>>{};
  for (final MapEntry(:key, :value) in files.entries) {
    if (!key.endsWith('.html')) continue;
    ids[key] = {
      for (final m in RegExp(r'\bid="([^"]+)"').allMatches(utf8.decode(value))) m[1]!,
    };
  }
  String? file(String url) {
    final clean = Uri.decodeFull(url.split('#').first.split('?').first).substring(1);
    if (clean.isEmpty || clean.endsWith('/')) {
      final index = '${clean}index.html';
      return files.containsKey(index) ? index : null;
    }
    return files.containsKey(clean) ? clean : null;
  }

  for (final MapEntry(:key, :value) in files.entries) {
    if (!key.endsWith('.html')) continue;
    final html = utf8.decode(value);
    for (final m in RegExp(r'\b(?:href|src)="(/[^"]*|#[^"]*)"').allMatches(html)) {
      final url = m[1]!;
      final target = url.startsWith('#') ? key : file(url);
      if (target == null) {
        problems.add('$key: $url does not exist');
        continue;
      }
      final hash = url.indexOf('#');
      if (hash >= 0) {
        final anchor = Uri.decodeComponent(url.substring(hash + 1));
        if (anchor.isNotEmpty && !(ids[target]?.contains(anchor) ?? false)) {
          problems.add('$key: $url points to a missing section');
        }
      }
    }
  }
}

/// The paths of website/ that differ from [files], or are missing or extra.
List<String> _compare() {
  final dir = Directory(output);
  final onDisk = dir.existsSync()
      ? {
          for (final f in dir.listSync(recursive: true).whereType<File>())
            f.path.substring(output.length + 1).replaceAll(r'\', '/'),
        }
      : <String>{};
  return [
    for (final MapEntry(:key, :value) in files.entries)
      if (!onDisk.contains(key) ||
          !_same(File('$output/$key').readAsBytesSync(), value))
        key,
    for (final path in onDisk)
      if (!files.containsKey(path) && !path.endsWith('.DS_Store')) path,
  ]..sort();
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
