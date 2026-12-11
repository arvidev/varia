import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import 'source_scanner.dart' show maskSource;

/// One member of a class, as written: methods, getters, setters, fields and
/// constructors, each with its doc comment and annotations.
class ClassMemberSource {
  ClassMemberSource(this.key, this.name, this.text, this.node);

  /// `m:build`, `get:title`, `set:title`, `field:count`, `new:` or
  /// `new:named`: what identifies the member inside the class.
  final String key;
  final String name;
  final String text;
  final ClassMember node;

  bool get isConstructor => node is ConstructorDeclaration;
  bool get isField => node is FieldDeclaration;
  bool get isStatic => switch (node) {
        MethodDeclaration(:final isStatic) => isStatic,
        FieldDeclaration(:final staticKeyword) => staticKeyword != null,
        _ => false,
      };
  bool get isPrivate => name.startsWith('_');

  /// A method, getter or setter without a body (abstract).
  bool get isAbstract => switch (node) {
        MethodDeclaration(:final body, :final externalKeyword) =>
          body is EmptyFunctionBody && externalKeyword == null,
        _ => false,
      };

  /// The members of the parent class this one reaches with `super.x`.
  Set<String> get superRefs => {
        for (final m in RegExp(r'\bsuper\s*\.\s*(\w+)')
            .allMatches(maskSource(text, strings: true)))
          m[1]!,
      };
}

/// [source] without comments, whitespace or trailing commas: two versions
/// that differ only in formatting (`dart format`) or comments are equal.
String normalizeCode(String source) => maskSource(source, strings: false)
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(RegExp(r',(?=[)\]}])'), '');

/// A `// varia: hotfix` or `// varia: new` comment on a member: what its
/// author wants done with the edit (a fix of the shipped code, or a new
/// version).
class VariaTag {
  VariaTag(this.kind, this.line);

  /// `hotfix` or `new`.
  final String kind;

  /// The comment as written, trimmed.
  final String line;

  static final pattern =
      RegExp(r'^[ \t]*//[ \t]*varia:[ \t]*(hotfix|new)\b[^\n]*\n?', multiLine: true);

  /// The tag of [member] in [source]: in the comment lines right above it or
  /// between its doc comment and its declaration.
  static VariaTag? of(String source, ClassMemberSource member) {
    final inside = pattern.firstMatch(member.text);
    if (inside != null) return VariaTag(inside[1]!, inside[0]!.trim());
    final lines = source.substring(0, member.node.offset).split('\n');
    for (var i = lines.length - 2; i >= 0; i--) {
      final line = lines[i].trim();
      if (!line.startsWith('//')) break;
      final match = pattern.firstMatch(line);
      if (match != null) return VariaTag(match[1]!, line);
    }
    return null;
  }

  /// [text] (a member) without its tag.
  static String strip(String text) => text.replaceAll(pattern, '');
}

/// A Dart file parsed for editing: its classes, imports and the private
/// names it declares.
class ParsedDartFile {
  ParsedDartFile(this.source)
      : unit = parseString(content: source, throwIfDiagnostics: false).unit;

  final String source;
  final CompilationUnit unit;

  ClassDeclaration? classNamed(String name) => unit.declarations
      .whereType<ClassDeclaration>()
      .where((c) => c.namePart.typeName.lexeme == name)
      .firstOrNull;

  List<ImportDirective> get imports =>
      unit.directives.whereType<ImportDirective>().toList();

  /// The text of [directive] with the `// ignore:` comment right above it,
  /// if any.
  String importText(ImportDirective directive) {
    final text = source.substring(directive.offset, directive.end);
    final before = source.substring(0, directive.offset);
    final lines = before.split('\n');
    if (lines.length >= 2 && RegExp(r'^\s*// ignore').hasMatch(lines[lines.length - 2])) {
      return '${lines[lines.length - 2].trim()}\n$text';
    }
    return text;
  }

  /// Private names declared at the top level or in any class of the file.
  Set<String> get privateNames {
    final names = <String>{};
    for (final d in unit.declarations) {
      switch (d) {
        case ClassDeclaration():
          names.add(d.namePart.typeName.lexeme);
          for (final m in membersOf(d)) {
            names.add(m.name);
          }
        case FunctionDeclaration():
          names.add(d.name.lexeme);
        case TopLevelVariableDeclaration():
          names.addAll(d.variables.variables.map((v) => v.name.lexeme));
        case EnumDeclaration():
          names.add(d.namePart.typeName.lexeme);
        case MixinDeclaration():
          names.add(d.name.lexeme);
        case ExtensionDeclaration():
          if (d.name != null) names.add(d.name!.lexeme);
        case TypeAlias():
          names.add(d.name.lexeme);
        default:
      }
    }
    return names.where((n) => n.startsWith('_')).toSet();
  }

  /// The members of [cls], in order.
  List<ClassMemberSource> membersOf(ClassDeclaration cls) => [
        for (final member in cls.body.members)
          for (final (key, name) in _keys(member))
            ClassMemberSource(
                key, name, source.substring(member.offset, member.end), member),
      ];

  static List<(String, String)> _keys(ClassMember member) => switch (member) {
        MethodDeclaration(:final name, :final isGetter, :final isSetter) => [
            ('${isGetter ? 'get' : isSetter ? 'set' : 'm'}:${name.lexeme}', name.lexeme)
          ],
        FieldDeclaration(:final fields) => [
            for (final v in fields.variables) ('field:${v.name.lexeme}', v.name.lexeme)
          ],
        ConstructorDeclaration(:final name) => [
            ('new:${name?.lexeme ?? ''}', name?.lexeme ?? '')
          ],
        _ => const [],
      };

  /// The text between `class` and `{` of [cls] (name, type parameters,
  /// extends, with, implements), whitespace collapsed.
  String headerOf(ClassDeclaration cls) => source
      .substring(cls.classKeyword.offset, _leftBracket(cls))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  int _leftBracket(ClassDeclaration cls) => switch (cls.body) {
        BlockClassBody(:final leftBracket) => leftBracket.offset,
        _ => cls.body.offset,
      };

  /// Offset just before the closing `}` of [cls].
  int closingBracketOf(ClassDeclaration cls) => switch (cls.body) {
        BlockClassBody(:final rightBracket) => rightBracket.offset,
        _ => cls.end - 1,
      };

  /// The file without [cls], its imports and its annotations, whitespace
  /// collapsed: what must stay equal for a change to be "inside the class".
  String outside(ClassDeclaration cls) {
    final cut = <(int, int)>[
      (cls.offset, cls.end),
      for (final i in imports) (i.offset, i.end),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    var text = source;
    for (final (start, end) in cut) {
      text = text.substring(0, start) + text.substring(end);
    }
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

/// What changed in class [className] between [base] and [edited], when the
/// change can become a subclass that overrides it: only methods, getters
/// and setters changed or were added, none of them private, static or
/// using a private name of the file, and nothing else in the file changed
/// (imports may). `null` otherwise, with the reason in [reasons].
class MemberDiff {
  MemberDiff(this.changed, this.inBase, this.editedFile, this.cls);

  /// The members to put in the subclass, as edited.
  final List<ClassMemberSource> changed;

  /// Keys of the members that exist in the base class (they need
  /// `@override` in a subclass).
  final Set<String> inBase;

  final ParsedDartFile editedFile;
  final ClassDeclaration cls;

  static MemberDiff? of(String base, String edited, String className,
      {List<String>? reasons}) {
    void why(String reason) => reasons?.add(reason);
    final b = ParsedDartFile(base);
    final e = ParsedDartFile(edited);
    final bc = b.classNamed(className);
    final ec = e.classNamed(className);
    if (bc == null || ec == null) {
      why('$className not found');
      return null;
    }
    if (normalizeCode(_withoutVariant(b.outside(bc))) !=
        normalizeCode(_withoutVariant(e.outside(ec)))) {
      why('code outside the class changed');
      return null;
    }
    if (bc.namePart.typeParameters != null) {
      why('$className is generic');
      return null;
    }
    if (normalizeCode(b.headerOf(bc)) != normalizeCode(e.headerOf(ec))) {
      why('the class declaration changed');
      return null;
    }
    final baseMembers = {for (final m in b.membersOf(bc)) m.key: m};
    final editedMembers = {for (final m in e.membersOf(ec)) m.key: m};
    if (baseMembers.keys.any((k) => !editedMembers.containsKey(k))) {
      why('a member was removed');
      return null;
    }
    final changed = [
      for (final m in editedMembers.values)
        if (baseMembers[m.key] == null ||
            normalizeCode(baseMembers[m.key]!.text) != normalizeCode(m.text))
          m,
    ];
    final privates = e.privateNames;
    for (final m in changed) {
      if (m.isConstructor || m.isField) {
        why('${m.isConstructor ? 'a constructor' : 'field ${m.name}'} changed');
        return null;
      }
      if (m.isStatic) {
        why('static ${m.name} changed');
        return null;
      }
      if (m.isPrivate) {
        why('private ${m.name} changed');
        return null;
      }
      final used = RegExp(r'\b_[A-Za-z0-9]\w*')
          .allMatches(m.text)
          .map((x) => x[0]!)
          .where(privates.contains)
          .toSet();
      if (used.isNotEmpty) {
        why('${m.name} uses ${used.join(', ')}, private to the file');
        return null;
      }
    }
    return MemberDiff(changed, baseMembers.keys.toSet(), e, ec);
  }

  static String _withoutVariant(String text) =>
      text.replaceAll(RegExp(r'@Variant\s*\([^)]*\)'), '');
}

/// [member] with `@override` in front when it has none.
String withOverride(ClassMemberSource member) => addOverride(member.text);

/// [text] (a class member) with `@override` after its doc comment, when it
/// has none.
String addOverride(String text) {
  if (RegExp(r'@override\b').hasMatch(text)) return text;
  final doc = RegExp(r'^(?:\s*///[^\n]*\n)+\s*').firstMatch(text);
  if (doc == null) return '@override\n  $text';
  return '${text.substring(0, doc.end)}@override\n  ${text.substring(doc.end)}';
}

/// The super-parameter constructor a subclass of [cls] needs so the
/// generator can still fill its dependencies, or `null` when the unnamed
/// constructor of [cls] takes nothing.
String? superConstructor(ParsedDartFile file, ClassDeclaration cls, String newClass) {
  final ctor = cls.body.members
      .whereType<ConstructorDeclaration>()
      .where((c) => c.name == null && c.factoryKeyword == null)
      .firstOrNull;
  if (ctor == null) return null;
  final params = ctor.parameters.parameters;
  if (params.isEmpty) return null;
  final positional = <String>[];
  final optional = <String>[];
  final named = <String>[];
  for (final param in params) {
    final name = param.name?.lexeme;
    if (name == null) return null;
    if (param.isRequiredPositional) {
      positional.add('super.$name');
    } else if (param.isOptionalPositional) {
      optional.add('super.$name');
    } else if (param.isRequiredNamed) {
      named.add('required super.$name');
    } else {
      named.add('super.$name');
    }
  }
  final parts = [
    ...positional,
    if (optional.isNotEmpty) '[${optional.join(', ')}]',
    if (named.isNotEmpty) '{${named.join(', ')}}',
  ];
  return '$newClass(${parts.join(', ')});';
}
