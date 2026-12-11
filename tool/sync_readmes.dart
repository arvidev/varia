// Generates packages/<name>/README.md (the page shown on pub.dev) from the
// repository documentation: a short intro for the package, the complete guide
// (README.md) and the reference that belongs to the package (docs/*.md).
// Also writes packages/varia_cli/lib/src/mcp/docs.g.dart: the version of
// varia_cli and the pages and skills `varia mcp` serves (varia_docs) and
// `varia init --skills` writes.
//
//   dart run tool/sync_readmes.dart          # write the READMEs
//   dart run tool/sync_readmes.dart --check  # fail if any is out of date (CI)
//
// Edit README.md and docs/, never the generated package READMEs.
import 'dart:io';

const repo = 'https://github.com/arvidev/varia';
const raw = 'https://raw.githubusercontent.com/arvidev/varia/main';

class Package {
  const Package(this.name, this.intro, this.install, this.references);

  final String name;
  final String intro;
  final String install;

  /// Files under docs/ appended after the guide.
  final List<String> references;
}

const packages = [
  Package(
    'varia',
    'The pure Dart core of **Varia**: annotations, the resolver, environments, '
        'flags and overrides. Flutter apps depend on '
        '[varia_flutter](https://pub.dev/packages/varia_flutter), which '
        'includes it; use `varia` directly in pure Dart code (servers, CLIs, '
        'shared domain packages).',
    'dart pub add varia',
    ['docs/reference.md'],
  ),
  Package(
    'varia_flutter',
    'Flutter bindings for **Varia**: `VariaScope`, `context.feature<T>()`, '
        '`FeatureBuilder`, the in-app debug panel and the live view used by '
        'the VS Code extension. This is the package your app depends on.',
    'flutter pub add varia_flutter dev:build_runner dev:varia_generator dev:varia_cli',
    ['docs/reference.md'],
  ),
  Package(
    'varia_generator',
    '`build_runner` generator for **Varia**: reads every `@Feature` and '
        '`@Variant` and writes `lib/varia.g.dart`, the list of features you '
        'pass to `Varia`.',
    'flutter pub add dev:build_runner dev:varia_generator',
    ['docs/generator.md'],
  ),
  Package(
    'varia_cli',
    'The `varia` command: create variants by addition (`variant`, `fork`, '
        '`rename`), protect shipped variants in CI (`check`), and see what '
        'runs where (`status`, `report`, `cleanup`).',
    'flutter pub add dev:varia_cli   # or: dart pub global activate varia_cli',
    ['docs/cli.md', 'docs/rules.md', 'docs/mcp.md'],
  ),
  Package(
    'varia_lints',
    'Analyzer plugin for **Varia**: warnings in the editor and in '
        '`flutter analyze` when code creates or imports variants directly or '
        'reads flags straight from a flag SDK.',
    '# analysis_options.yaml (root of the app)\nplugins:\n  varia_lints: ^0.0.5',
    ['docs/lints.md'],
  ),
];

void main(List<String> args) {
  final check = args.contains('--check');
  final root = File.fromUri(Platform.script).parent.parent.path;
  Directory.current = root;
  var outdated = 0;

  for (final package in packages) {
    final file = File('packages/${package.name}/README.md');
    final content = build(package);
    final current = file.existsSync() ? file.readAsStringSync() : '';
    if (current == content) continue;
    if (check) {
      stderr.writeln('${file.path} is out of date: run dart run tool/sync_readmes.dart');
      outdated++;
    } else {
      file.writeAsStringSync(content);
      stdout.writeln('wrote ${file.path}');
    }
  }
  final docs = File(docsFile);
  final content = buildDocs();
  if ((docs.existsSync() ? docs.readAsStringSync() : '') != content) {
    if (check) {
      stderr.writeln('${docs.path} is out of date: run dart run tool/sync_readmes.dart');
      outdated++;
    } else {
      docs.writeAsStringSync(content);
      stdout.writeln('wrote ${docs.path}');
    }
  }
  if (outdated > 0) exit(1);
  if (check) stdout.writeln('package READMEs are up to date');
}

const docsFile = 'packages/varia_cli/lib/src/mcp/docs.g.dart';

/// The pages of varia_docs (path in the index → file in the repository).
const docsPages = {
  'guide.md': 'README.md',
  'docs/reference.md': 'docs/reference.md',
  'docs/cli.md': 'docs/cli.md',
  'docs/generator.md': 'docs/generator.md',
  'docs/lints.md': 'docs/lints.md',
  'docs/mcp.md': 'docs/mcp.md',
  'docs/rules.md': 'docs/rules.md',
};

String buildDocs() {
  final version = RegExp(r'^version: (\S+)$', multiLine: true)
      .firstMatch(File('packages/varia_cli/pubspec.yaml').readAsStringSync())![1]!;
  final skills = {
    for (final file in Directory('skills').listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path)))
      if (file.path.endsWith('.md'))
        file.path.substring('skills/'.length).replaceAll(r'\', '/'):
            file.readAsStringSync(),
  };
  final pages = {
    for (final MapEntry(:key, :value) in docsPages.entries)
      key: File(value).readAsStringSync(),
    for (final MapEntry(:key, :value) in skills.entries) 'skills/$key': value,
  };
  String entries(Map<String, String> map) => [
        for (final MapEntry(:key, :value) in map.entries)
          '  ${dartString(key)}: ${dartString(value)},\n',
      ].join();
  return '''
// Generated by tool/sync_readmes.dart from README.md, docs/ and skills/.
// Do not edit.

/// The version of varia_cli.
const packageVersion = '$version';

/// The pages `varia_docs` searches, by path.
const docsPages = <String, String>{
${entries(pages)}};

/// The skills `varia init --skills` writes, by path under the skills folder.
const skillFiles = <String, String>{
${entries(skills)}};
''';
}

/// [text] as a Dart string literal: a raw multi-line string when it can be.
String dartString(String text) {
  if (!text.contains('\n')) {
    return "'${text.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";
  }
  if (!text.contains("'''") && !text.endsWith("'")) return "r'''\n$text'''";
  return "'${text.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$').replaceAll('\n', r'\n')}'";
}

String build(Package package) {
  final installLang = package.install.startsWith('#') ? 'yaml' : 'bash';
  final references = [
    for (final path in package.references)
      demote(absoluteLinks(File(path).readAsStringSync(), path)),
  ];
  return '''
<!-- Generated by tool/sync_readmes.dart from README.md and docs/. Do not edit. -->

# ${package.name}

${package.intro}

```$installLang
${package.install}
```

This page has the **complete Varia guide**, followed by the reference for
`${package.name}`. Source, issues and the Portuguese version:
[$repo]($repo).

---

${demote(absoluteLinks(File('README.md').readAsStringSync(), 'README.md'))}
---

${references.join('\n---\n\n')}''';
}

/// Rewrites relative links and images so they work outside the repository.
/// Links to the guide's own sections stay as in-page anchors.
String absoluteLinks(String markdown, String sourcePath) {
  final dir = sourcePath.contains('/')
      ? sourcePath.substring(0, sourcePath.lastIndexOf('/'))
      : '';

  String resolve(String target, {required bool image}) {
    if (target.startsWith('http') ||
        target.startsWith('#') ||
        target.startsWith('mailto:')) {
      return target;
    }
    final hash = target.indexOf('#');
    final pathPart = hash < 0 ? target : target.substring(0, hash);
    final anchor = hash < 0 ? '' : target.substring(hash);
    final path = normalize(dir.isEmpty ? pathPart : '$dir/$pathPart');
    if (image || RegExp(r'\.(png|jpe?g|gif|svg)$').hasMatch(path)) {
      return '$raw/$path';
    }
    if (path == 'README.md' && anchor.isNotEmpty) return anchor; // same page
    if (Directory(path).existsSync()) return '$repo/tree/main/$path$anchor';
    return '$repo/blob/main/$path$anchor';
  }

  return transformOutsideCode(markdown, (text) => text
      .replaceAllMapped(RegExp(r'(!?)\]\(([^)\s]+)\)'),
          (m) => '${m[1]}](${resolve(m[2]!, image: m[1] == '!')})')
      .replaceAllMapped(RegExp(r'src="([^"]+)"'),
          (m) => 'src="${resolve(m[1]!, image: true)}"'));
}

/// Pushes every heading one level down so the page keeps a single H1.
String demote(String markdown) => transformOutsideCode(
      markdown,
      (text) => text.replaceAllMapped(
          RegExp(r'^(#{1,5}) ', multiLine: true), (m) => '#${m[1]} '),
    );

/// Applies [transform] to the text between fenced code blocks only.
String transformOutsideCode(String markdown, String Function(String) transform) {
  final out = StringBuffer();
  final chunk = StringBuffer();
  var inFence = false;
  for (final line in markdown.split('\n')) {
    final fence = line.trimLeft().startsWith('```');
    if (!inFence && fence) {
      out.write(transform(chunk.toString()));
      chunk.clear();
      inFence = true;
      out.writeln(line);
    } else if (inFence) {
      out.writeln(line);
      if (fence) inFence = false;
    } else {
      chunk.writeln(line);
    }
  }
  out.write(transform(chunk.toString()));
  final result = out.toString();
  return markdown.endsWith('\n') ? result : result.substring(0, result.length - 1);
}

String normalize(String path) {
  final parts = <String>[];
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
}
