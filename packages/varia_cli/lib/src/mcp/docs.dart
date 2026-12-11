import 'docs.g.dart' as generated;
import 'server.dart';

/// One section of a page of [DocsIndex]: the text under a heading.
final class DocsSection {
  /// The section [heading] of [page], with its [text].
  const DocsSection(this.page, this.heading, this.text);

  /// The page, as `guide.md` or `skills/varia/SKILL.md`.
  final String page;

  /// The heading of the section; the title of the page for the text before
  /// the first heading.
  final String heading;

  /// The text of the section, heading included.
  final String text;
}

/// The documentation of Varia and its skills, as `varia mcp` searches
/// them, split into sections at `##` and `###` headings.
final class DocsIndex {
  /// The index of [pages], by path.
  DocsIndex(Map<String, String> pages) : pages = Map.unmodifiable(pages);

  /// The pages that ship inside `varia_cli` (written by
  /// `tool/sync_readmes.dart` from README.md, docs/ and skills/).
  DocsIndex.packaged() : this(generated.docsPages);

  /// The text of each page, by path.
  final Map<String, String> pages;

  /// Every section of every page.
  late final List<DocsSection> sections = [
    for (final MapEntry(key: page, value: text) in pages.entries)
      ..._split(page, text),
  ];

  static Iterable<DocsSection> _split(String page, String text) sync* {
    final lines = text.split('\n');
    var heading = _title(text) ?? page;
    var buffer = StringBuffer();
    var fence = false;
    bool hasBody(String text) =>
        text.split('\n').any((l) => l.trim().isNotEmpty && !l.startsWith('#'));
    for (final line in lines) {
      if (line.trimLeft().startsWith('```')) fence = !fence;
      final match = fence ? null : RegExp(r'^#{2,3} (.+)$').firstMatch(line);
      if (match != null) {
        if (hasBody(buffer.toString())) {
          yield DocsSection(page, heading, buffer.toString().trim());
        }
        heading = match[1]!.trim();
        buffer = StringBuffer();
      }
      buffer.writeln(line);
    }
    if (hasBody(buffer.toString())) {
      yield DocsSection(page, heading, buffer.toString().trim());
    }
  }

  static String? _title(String text) =>
      RegExp(r'^# (.+)$', multiLine: true).firstMatch(text)?[1]?.trim();

  /// The pages and their titles.
  Map<String, Object?> index() => {
        'pages': [
          for (final MapEntry(key: page, value: text) in pages.entries)
            {'page': page, 'title': _title(text) ?? page},
        ],
        'hint': 'Search with "query", or read a page with "page".',
      };

  /// The whole [page].
  Map<String, Object?> read(String page) {
    final text = pages[page] ??
        pages[pages.keys.where((k) => k.endsWith(page)).firstOrNull];
    if (text == null) {
      throw McpToolError('no page "$page"; the pages are: '
          '${pages.keys.join(', ')}');
    }
    return {'page': page, 'text': text};
  }

  /// The [limit] sections that best match [query].
  Map<String, Object?> search(String query, {int limit = 6}) {
    final terms = query
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9_@.]+'))
        .where((t) => t.length > 1)
        .toSet();
    if (terms.isEmpty) throw const McpToolError('"query" has no words');
    final scored = <(DocsSection, int)>[];
    for (final section in sections) {
      final heading = section.heading.toLowerCase();
      final body = section.text.toLowerCase();
      var score = 0;
      var matched = 0;
      for (final term in terms) {
        final inHeading = heading.contains(term);
        final count = term.allMatches(body).length;
        if (inHeading || count > 0) matched++;
        score += (inHeading ? 10 : 0) + (count > 5 ? 5 : count);
      }
      if (score == 0) continue;
      // Sections with every word first.
      scored.add((section, score + (matched == terms.length ? 100 : 0)));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return {
      'query': query,
      'results': [
        for (final (section, _) in scored.take(limit))
          {
            'page': section.page,
            'heading': section.heading,
            'text': section.text,
          },
      ],
    };
  }
}
