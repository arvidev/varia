import 'dart:convert';

import 'package:varia/varia.dart' show VariantStatus;

/// A `@Feature` found in source.
class SourceFeature {
  SourceFeature({
    required this.id,
    required this.typeName,
    required this.path,
    this.description,
    this.owner,
    this.idIsLiteral = true,
  });

  /// The id; for a non-literal id (a constant) the expression, until the
  /// manifest resolves it.
  final String id;

  /// Whether the id is a string literal in the source.
  final bool idIsLiteral;
  final String typeName;
  final String path;
  final String? description;

  /// The team or person that owns the feature.
  final String? owner;
}

/// A `@Variant` found in source.
class SourceVariant {
  SourceVariant({
    required this.id,
    required this.className,
    required this.supertypes,
    required this.path,
    required this.annotationStart,
    required this.annotationEnd,
    required this.args,
    this.flag,
    this.minAppVersion,
    this.maxAppVersion,
    this.isDefault = false,
    this.status = VariantStatus.dev,
    this.requiresSource,
    Map<String, List<String>>? requires,
    this.idIsLiteral = true,
    this.featureId,
    this.owner,
    this.ticket,
    this.created,
    this.expires,
  }) : requires = requires ?? parseRequiresSource(requiresSource);

  /// The id; for a non-literal id (`@Variant(kV2)`) the expression, until the
  /// manifest resolves it.
  final String id;

  /// Whether the id is a string literal in the source (needed by `rename`).
  final bool idIsLiteral;
  final String className;
  final List<String> supertypes;
  final String path;

  /// Offsets of the whole `@Variant(...)` annotation in the file.
  final int annotationStart;
  final int annotationEnd;

  /// Raw source of the annotation arguments.
  final String args;
  final String? flag;
  final String? minAppVersion;
  final String? maxAppVersion;
  final bool isDefault;
  final VariantStatus status;

  /// Raw source of the `requires: {...}` map, if any.
  final String? requiresSource;

  /// Parsed `requires` (from the source literal or the manifest).
  final Map<String, List<String>> requires;

  /// Filled in by [ProjectScan] once features are known.
  String? featureId;

  /// Who owns it, when the annotation says (else the feature owner).
  final String? owner;

  /// The ticket of the change, as `PAY-123`.
  final String? ticket;

  /// `created:` of the annotation, `yyyy-mm-dd`.
  final String? created;

  /// `expires:` of the annotation, `yyyy-mm-dd`.
  final String? expires;

  /// The variant class this one extends (a variant made of overrides), set
  /// by [ProjectScan]; `null` when it extends the contract.
  String? parentClass;

  /// This variant with the values the generator resolved (constants included).
  SourceVariant resolved({
    required String id,
    required String featureId,
    String? flag,
    String? minAppVersion,
    String? maxAppVersion,
    required bool isDefault,
    required VariantStatus status,
    required Map<String, List<String>> requires,
    String? owner,
    String? ticket,
    String? created,
    String? expires,
  }) =>
      SourceVariant(
        id: id,
        className: className,
        supertypes: supertypes,
        path: path,
        annotationStart: annotationStart,
        annotationEnd: annotationEnd,
        args: args,
        flag: flag,
        minAppVersion: minAppVersion,
        maxAppVersion: maxAppVersion,
        isDefault: isDefault,
        status: status,
        requiresSource: requiresSource,
        requires: requires,
        idIsLiteral: idIsLiteral,
        featureId: featureId,
        owner: owner,
        ticket: ticket,
        created: created,
        expires: expires,
      );
}

/// `{'checkout': ['v2', 'v3']}` → map; empty when absent or not a literal.
Map<String, List<String>> parseRequiresSource(String? source) {
  if (source == null) return const {};
  try {
    final json = source
        .replaceAll("'", '"')
        .replaceAllMapped(RegExp(r',\s*([}\]])'), (m) => m[1]!);
    final decoded = jsonDecode(json) as Map<String, Object?>;
    return {
      for (final e in decoded.entries)
        e.key: [for (final v in e.value! as List<Object?>) '$v'],
    };
  } on Object {
    return const {};
  }
}

/// Lightweight, dependency-free scanner for `@Feature` / `@Variant`.
///
/// It is syntactic (no type resolution) so it runs in milliseconds over any
/// revision of the code, including old git revisions.
class SourceScanner {
  static final _annotation = RegExp(r'@(?:\w+\.)?(Feature|Variant)\s*\(');
  static final _classHeader = RegExp(
    r'\s*(?:@[\w.]+(?:\s*\([^()]*\))?\s*)*'
    r'(?:(?:abstract|base|interface|final|sealed|mixin)\s+)*'
    r'class\s+(\w+)([^{]*)\{',
  );

  ({List<SourceFeature> features, List<SourceVariant> variants}) scan(
      String path, String source) {
    final code = maskSource(source, strings: false);
    final structure = maskSource(source, strings: true);
    final features = <SourceFeature>[];
    final variants = <SourceVariant>[];

    for (final match in _annotation.allMatches(structure)) {
      final open = match.end - 1;
      final close = matchingClose(structure, open, '(', ')');
      if (close == null) continue;
      final args = code.substring(open + 1, close);
      final header = _classHeader.matchAsPrefix(structure, close + 1);
      if (header == null) continue;
      final className = header[1]!;
      final literal = _positionalString(args);
      final id = literal ?? _positionalExpression(args);
      if (id == null) continue;

      if (match[1] == 'Feature') {
        features.add(SourceFeature(
          id: id,
          typeName: className,
          path: path,
          description: _namedString(args, 'description'),
          owner: _namedString(args, 'owner'),
          idIsLiteral: literal != null,
        ));
      } else {
        final status = RegExp(r'\bstatus\s*:\s*(?:\w+\.)?VariantStatus\.(\w+)')
            .firstMatch(args)?[1];
        variants.add(SourceVariant(
          id: id,
          className: className,
          supertypes: _supertypes(code.substring(header.start, header.end)),
          path: path,
          annotationStart: match.start,
          annotationEnd: close + 1,
          args: args,
          flag: _namedString(args, 'flag'),
          minAppVersion: _namedString(args, 'minAppVersion'),
          maxAppVersion: _namedString(args, 'maxAppVersion'),
          isDefault: RegExp(r'\bisDefault\s*:\s*true\b').hasMatch(args),
          status: VariantStatus.values.firstWhere(
            (s) => s.name == status,
            orElse: () => VariantStatus.dev,
          ),
          requiresSource: _requires(args),
          idIsLiteral: literal != null,
          owner: _namedString(args, 'owner'),
          ticket: _namedString(args, 'ticket'),
          created: _namedString(args, 'created'),
          expires: _namedString(args, 'expires'),
        ));
      }
    }
    return (features: features, variants: variants);
  }

  static String? _positionalString(String args) =>
      RegExp(r'''^\s*r?(['"])(.*?)\1\s*(,|$)''', dotAll: true).firstMatch(args)?[2];

  /// First positional argument as written (`kV2`, `Ids.v2`), if not named.
  static String? _positionalExpression(String args) {
    final first = args.split(',').first.trim();
    if (first.isEmpty || RegExp(r'^\w+\s*:').hasMatch(first)) return null;
    return first;
  }

  static String? _namedString(String args, String name) =>
      RegExp('\\b$name\\s*:\\s*r?([\'"])(.*?)\\1', dotAll: true)
          .firstMatch(args)?[2];

  static String? _requires(String args) {
    final match = RegExp(r'\brequires\s*:\s*(?:const\s*)?').firstMatch(args);
    if (match == null) return null;
    final open = args.indexOf('{', match.end);
    if (open != match.end) return null;
    final close = matchingClose(maskSource(args, strings: true), open, '{', '}');
    return close == null ? null : args.substring(open, close + 1);
  }

  static List<String> _supertypes(String header) {
    final types = <String>[];
    for (final keyword in ['extends', 'implements', 'with']) {
      final match = RegExp('\\b$keyword\\s+(.+?)(?=\\b(?:extends|implements|with)\\b|\\{|\$)',
              dotAll: true)
          .firstMatch(header);
      if (match == null) continue;
      types.addAll(_splitTopLevel(match[1]!).map((t) {
        final noGenerics = t.split('<').first.trim();
        return noGenerics.split('.').last;
      }).where((t) => t.isNotEmpty));
    }
    return types;
  }

  static List<String> _splitTopLevel(String input) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < input.length; i++) {
      final c = input[i];
      if (c == '<') depth++;
      if (c == '>') depth--;
      if (c == ',' && depth == 0) {
        parts.add(input.substring(start, i));
        start = i + 1;
      }
    }
    parts.add(input.substring(start));
    return parts;
  }
}

/// Index of the bracket closing the one at [open], or `null`.
int? matchingClose(String text, int open, String openChar, String closeChar) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if (c == openChar) depth++;
    if (c == closeChar) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return null;
}

/// Returns [source] with comments blanked out (and, if [strings], the
/// contents of string literals replaced by `_`), keeping every offset intact.
String maskSource(String source, {required bool strings}) {
  final out = StringBuffer();
  final length = source.length;
  var i = 0;
  String blank(String c) => c == '\n' ? '\n' : ' ';

  while (i < length) {
    final c = source[i];
    final next = i + 1 < length ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      while (i < length && source[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }
    if (c == '/' && next == '*') {
      var depth = 0;
      while (i < length) {
        if (source.startsWith('/*', i)) {
          depth++;
          out.write('  ');
          i += 2;
        } else if (source.startsWith('*/', i)) {
          depth--;
          out.write('  ');
          i += 2;
          if (depth == 0) break;
        } else {
          out.write(blank(source[i]));
          i++;
        }
      }
      continue;
    }
    if (c == '"' || c == "'") {
      final raw = i > 0 && source[i - 1] == 'r';
      final triple = source.startsWith(c * 3, i);
      final quote = triple ? c * 3 : c;
      out.write(quote);
      i += quote.length;
      while (i < length) {
        if (!raw && source[i] == r'\') {
          final n = i + 1 < length ? 2 : 1;
          out.write(strings ? '_' * n : source.substring(i, i + n));
          i += n;
          continue;
        }
        if (source.startsWith(quote, i)) {
          out.write(quote);
          i += quote.length;
          break;
        }
        if (!triple && source[i] == '\n') break;
        out.write(strings ? (source[i] == '\n' ? '\n' : '_') : source[i]);
        i++;
      }
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}
