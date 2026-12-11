import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;

import 'class_edit.dart';
import 'imports.dart';
import 'project.dart';
import 'source_scanner.dart';

/// A refusal of `varia feature` / `varia adopt`, with what to do.
class MakeError implements Exception {
  MakeError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The files a change writes (relative path → content), with notes.
class MakePlan {
  final writes = <String, String>{};
  final notes = <String>[];

  /// The files whose imports may have become unused.
  final prune = <String>[];
}

/// `checkout_page` for `CheckoutPage`.
String snakeCase(String name) => name
    .replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => '_${m[1]}')
    .replaceAllMapped(RegExp(r'(?<=[A-Z])([A-Z][a-z])'), (m) => '_${m[1]}')
    .toLowerCase();

/// The import that brings `@Feature`/`@Variant` to the project at [root].
String variaImport(String root) {
  final pubspec = File(p.join(root, 'pubspec.yaml'));
  final text = pubspec.existsSync() ? pubspec.readAsStringSync() : '';
  return RegExp(r'^\s+varia_flutter\s*:', multiLine: true).hasMatch(text)
      ? 'package:varia_flutter/varia_flutter.dart'
      : 'package:varia/varia.dart';
}

/// **`varia feature`**: class [className] of [file] becomes a feature. The
/// file keeps the class name as the contract (an abstract class with its
/// public members, so every type annotation in the app still works) and
/// the implementation moves, unchanged, to `v1/` as `<Class>V1`. Code that
/// built the class directly now builds `<Class>V1`, so the app behaves the
/// same; the varia_lints warnings then point at each place that should ask
/// Varia for the feature instead.
MakePlan planFeature({
  required VariaProject project,
  required String file,
  required String className,
  String? id,
  bool live = false,
  String? created,
  String? ticket,
}) {
  final root = project.root;
  final source = File(p.join(root, file)).readAsStringSync();
  final parsed = ParsedDartFile(source);
  final cls = parsed.classNamed(className) ??
      (throw MakeError('$file has no class $className'));
  if (cls.abstractKeyword != null) {
    throw MakeError('$className is abstract; make a feature of a class that '
        'does the work (or add @Feature to it by hand)');
  }
  final metadata = [for (final m in cls.metadata) source.substring(m.offset, m.end)];
  if (metadata.any((m) => m.startsWith('@Feature') || m.startsWith('@Variant'))) {
    throw MakeError('$className is already part of a feature');
  }
  if (cls.namePart.typeParameters != null) {
    throw MakeError('$className is generic; generic features are not '
        'supported yet');
  }
  if (parsed.unit.directives.any((d) => d is PartDirective || d is PartOfDirective)) {
    throw MakeError('$file has part directives; split it first');
  }

  final featureId = id ?? snakeCase(className);
  final variantClass = '${className}V1';
  final dir = p.dirname(file);
  final stem = p.basenameWithoutExtension(file);
  final variantPath = p.basename(dir) == stem
      ? p.join(dir, 'v1', '${stem}_v1.dart')
      : p.join(dir, stem, 'v1', '${stem}_v1.dart');
  if (File(p.join(root, variantPath)).existsSync()) {
    throw MakeError('$variantPath already exists');
  }

  final members = parsed.membersOf(cls);
  final statics = {for (final m in members) if (m.isStatic) m.name};
  final ctors = members.where((m) => m.isConstructor).toList();
  final namedCtors = {
    for (final c in ctors)
      if (c.name.isNotEmpty) c.name,
  };

  // Private top-level declarations only the class uses move with it.
  final privates = _privateTopLevel(parsed);
  final classText = source.substring(cls.offset, cls.end);
  final moving = <String>{};
  final queue = _privateRefs(classText, privates.keys.toSet()).toList();
  while (queue.isNotEmpty) {
    final name = queue.removeLast();
    if (!moving.add(name)) continue;
    final decl = privates[name]!;
    queue.addAll(_privateRefs(source.substring(decl.offset, decl.end), privates.keys.toSet())
        .where((n) => !moving.contains(n)));
  }
  final staying = StringBuffer();
  for (final d in parsed.unit.declarations) {
    if (d == cls) continue;
    final names = privates.entries.where((e) => e.value == d).map((e) => e.key);
    if (names.any(moving.contains)) continue;
    staying.write(source.substring(d.offset, d.end));
  }
  final shared = moving.where((n) => RegExp('\\b$n\\b').hasMatch(staying.toString())).toList();
  if (shared.isNotEmpty) {
    throw MakeError('$className uses ${shared.join(', ')}, which other code '
        'in $file uses too; make it public or move it to its own file first');
  }

  // The contract.
  final doc = cls.documentationComment == null
      ? ''
      : '${source.substring(cls.documentationComment!.offset, cls.documentationComment!.end)}\n';
  final keptMeta = metadata.map((m) => '$m\n').join();
  final clauses = source
      .substring(cls.namePart.end, _leftBracket(cls))
      .trim();
  final contractMembers = <String>[];
  for (final m in members) {
    if (m.isStatic) {
      contractMembers.add(m.text);
    } else if (m.isConstructor) {
      continue;
    } else if (!m.isPrivate) {
      contractMembers.add(_abstractSignature(source, m));
    }
  }
  final superCtor = _contractConstructor(source, cls, className);
  final contract = '$doc$keptMeta'
      "@Feature('$featureId')\n"
      'abstract class $className${clauses.isEmpty ? '' : ' $clauses'} {\n'
      '${[
        if (superCtor != null) superCtor,
        ...contractMembers,
      ].map((m) => '  $m').join('\n\n')}\n'
      '}';

  // The first variant: the class as it was.
  String toVariant(String text) {
    // Only code, never strings or comments.
    String replace(String input, RegExp pattern, String Function(Match) by) {
      final masked = maskSource(input, strings: true);
      final hits = pattern.allMatches(masked).toList();
      var out = input;
      for (final m in hits.reversed) {
        out = out.substring(0, m.start) + by(m) + out.substring(m.end);
      }
      return out;
    }

    var out = text;
    // Constructions of the class itself become the variant.
    out = replace(out, RegExp('(?<![\\w.\$])$className(?=\\s*\\()'),
        (_) => variantClass);
    out = replace(out, RegExp('(?<![\\w.\$])$className\\.(\\w+)(?=\\s*\\()'),
        (m) => namedCtors.contains(m[1]) ? '$variantClass.${m[1]}' : m[0]!);
    // Statics stay on the contract: qualify them.
    for (final name in statics) {
      out = replace(out, RegExp('(?<![\\w.\$])$name\\b'), (_) => '$className.$name');
    }
    return out;
  }

  final variantMembers = <String>[];
  for (final m in members) {
    if (m.isStatic) continue;
    if (m.isConstructor) {
      final node = m.node as ConstructorDeclaration;
      final start = node.typeName?.offset ?? node.offset;
      var text = source.substring(m.node.offset, start) +
          variantClass +
          source.substring(start + className.length, m.node.end);
      text = toVariant(text.replaceFirst(variantClass, '\u0000'))
          .replaceFirst('\u0000', variantClass);
      variantMembers.add(text);
    } else {
      final text = toVariant(m.text);
      variantMembers.add(!m.isPrivate ? _withOverrideText(text) : text);
    }
  }
  final annotationArgs = [
    "'v1'",
    'isDefault: true',
    'status: VariantStatus.${live ? 'live' : 'dev'}',
    if (ticket != null) "ticket: '$ticket'",
    if (created != null) "created: '$created'",
  ];
  final movedText = [
    for (final d in parsed.unit.declarations)
      if (privates.entries.any((e) => e.value == d && moving.contains(e.key)))
        toVariant(source.substring(d.offset, d.end)),
  ];
  final imports = {
    for (final i in parsed.imports)
      relocateImports(parsed.importText(i), from: file, to: variantPath),
    "import '${variaImport(root)}';",
    "import '${posixPath(p.relative(file, from: p.dirname(variantPath)))}';",
  };
  final variant = '${imports.join('\n')}\n\n'
      '@Variant(${annotationArgs.join(', ')})\n'
      'class $variantClass extends $className {\n'
      '${variantMembers.map((m) => '  $m').join('\n\n')}\n'
      '}\n'
      '${movedText.map((t) => '\n$t\n').join()}';

  // The contract file: the class replaced, moved privates removed.
  final cuts = <(int, int, String)>[
    (cls.offset, cls.end, contract),
    for (final d in parsed.unit.declarations)
      if (privates.entries.any((e) => e.value == d && moving.contains(e.key)))
        (d.offset, d.end, ''),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  var contractFile = source;
  for (final (start, end, text) in cuts) {
    contractFile = contractFile.substring(0, start) + text + contractFile.substring(end);
  }
  contractFile = _ensureImport(contractFile, variaImport(root));

  final plan = MakePlan()
    ..writes[file] = contractFile.replaceAll(RegExp(r'\n{3,}'), '\n\n')
    ..writes[variantPath] = variant;
  plan.prune.addAll([file, variantPath]);
  plan.notes.add('$featureId: $className is now the contract in $file; '
      '$variantClass in $variantPath is v1 '
      '(${live ? 'live, already shipped' : 'dev'}).');

  // Code that built the class builds v1 now.
  for (final MapEntry(key: path, value: text) in project.sources().entries) {
    if (path == file || path == variantPath) continue;
    final masked = maskSource(text, strings: true);
    final hits = RegExp('(?<![\\w.\$])$className(\\.(\\w+))?(?=\\s*\\()')
        .allMatches(masked)
        .where((m) => m[2] == null || namedCtors.contains(m[2]))
        .toList();
    if (hits.isEmpty) continue;
    var updated = text;
    for (final m in hits.reversed) {
      updated = updated.substring(0, m.start) +
          variantClass +
          updated.substring(m.start + className.length);
    }
    updated = _ensureImport(
        updated, posixPath(p.relative(variantPath, from: p.dirname(path))));
    plan.writes[path] = updated;
    plan.prune.add(path);
    plan.notes.add('$path builds $variantClass directly (${hits.length}x): '
        'ask Varia instead, context.feature<$className>() or '
        'varia.get<$className>() (quick fix of varia_lints)');
  }
  return plan;
}

/// **`varia adopt`**: class [className] of [file] becomes a variant of
/// feature [featureId] where it is: it extends the contract and gets
/// `@Variant` with the next id.
MakePlan planAdopt({
  required VariaProject project,
  required String file,
  required String className,
  required String featureId,
  String? id,
  bool live = false,
  String? created,
  String? ticket,
  required String Function(Iterable<String>) nextId,
}) {
  final root = project.root;
  final scan = project.scan();
  final feature = scan.feature(featureId) ??
      (throw MakeError('unknown feature "$featureId"; the features are: '
          '${scan.features.map((f) => f.id).join(', ')}'));
  final source = File(p.join(root, file)).readAsStringSync();
  final parsed = ParsedDartFile(source);
  final cls = parsed.classNamed(className) ??
      (throw MakeError('$file has no class $className'));
  if (cls.metadata.any((m) => source.substring(m.offset, m.end).startsWith('@Variant'))) {
    throw MakeError('$className is already a variant');
  }
  if (cls.abstractKeyword != null) throw MakeError('$className is abstract');
  final variants = scan.variantsOf(featureId);
  final newId = id ?? nextId(variants.map((v) => v.id));
  if (variants.any((v) => v.id == newId)) {
    throw MakeError('$featureId@$newId already exists');
  }

  final contract = feature.typeName;
  final variantClasses = {for (final v in variants) v.className};
  final edits = <(int, int, String)>[];
  final extendsClause = cls.extendsClause;
  final implementsClause = cls.implementsClause;
  if (extendsClause != null) {
    final superName = extendsClause.superclass.name.lexeme;
    if (superName != contract && !variantClasses.contains(superName)) {
      throw MakeError('$className extends $superName; a variant extends the '
          'contract $contract (or another variant of $featureId)');
    }
  } else {
    final interfaces = implementsClause?.interfaces ?? const <NamedType>[];
    final kept = [
      for (final t in interfaces)
        if (t.name.lexeme != contract) source.substring(t.offset, t.end),
    ];
    if (implementsClause != null) {
      edits.add((
        implementsClause.offset,
        implementsClause.end,
        kept.isEmpty ? '' : 'implements ${kept.join(', ')}',
      ));
    }
    final at = cls.withClause?.offset ?? implementsClause?.offset ?? _leftBracket(cls);
    edits.add((at, at, 'extends $contract '));
  }

  // @override on what the contract declares.
  final contractFile = ParsedDartFile(File(p.join(root, feature.path)).readAsStringSync());
  final contractClass = contractFile.classNamed(contract);
  final declared = contractClass == null
      ? const <String>{}
      : {for (final m in contractFile.membersOf(contractClass)) m.key};
  for (final m in parsed.membersOf(cls)) {
    if (m.isConstructor || m.isStatic || !declared.contains(m.key)) continue;
    if (RegExp(r'@override\b').hasMatch(m.text)) continue;
    edits.add((m.node.offset, m.node.offset, '@override\n  '));
  }

  final args = [
    "'$newId'",
    "flag: '${featureId}_$newId'",
    'status: VariantStatus.${live ? 'live' : 'dev'}',
    if (ticket != null) "ticket: '$ticket'",
    if (created != null) "created: '$created'",
  ];
  final classStart = cls.firstTokenAfterCommentAndMetadata.offset;
  edits.add((classStart, classStart, '@Variant(${args.join(', ')})\n'));

  edits.sort((a, b) => b.$1.compareTo(a.$1) != 0 ? b.$1.compareTo(a.$1) : 0);
  var text = source;
  for (final (start, end, replacement) in edits) {
    text = text.substring(0, start) + replacement + text.substring(end);
  }
  text = text.replaceAll(RegExp(r' +\{'), ' {').replaceAll(RegExp(r'  +extends'), ' extends');
  text = _ensureImport(text, variaImport(root));
  text = _ensureImport(
      text, posixPath(p.relative(feature.path, from: p.dirname(file))));
  final plan = MakePlan()..writes[file] = text;
  plan.prune.add(file);
  plan.notes.add('$featureId@$newId: $className now extends $contract '
      '(flag ${featureId}_$newId, ${live ? 'live' : 'dev'}).');
  return plan;
}

int _leftBracket(ClassDeclaration cls) => switch (cls.body) {
      BlockClassBody(:final leftBracket) => leftBracket.offset,
      _ => cls.body.offset,
    };

/// Private top-level names of [file] and their declarations.
Map<String, CompilationUnitMember> _privateTopLevel(ParsedDartFile file) {
  final out = <String, CompilationUnitMember>{};
  for (final d in file.unit.declarations) {
    final names = switch (d) {
      ClassDeclaration() => [d.namePart.typeName.lexeme],
      EnumDeclaration() => [d.namePart.typeName.lexeme],
      MixinDeclaration() => [d.name.lexeme],
      FunctionDeclaration() => [d.name.lexeme],
      TypeAlias() => [d.name.lexeme],
      TopLevelVariableDeclaration() => [
          for (final v in d.variables.variables) v.name.lexeme
        ],
      ExtensionDeclaration() => [if (d.name != null) d.name!.lexeme],
      _ => const <String>[],
    };
    for (final n in names) {
      if (n.startsWith('_')) out[n] = d;
    }
  }
  return out;
}

Iterable<String> _privateRefs(String text, Set<String> names) => RegExp(r'\b_\w+')
    .allMatches(text)
    .map((m) => m[0]!)
    .where(names.contains)
    .toSet();

/// `Type name(params);` for a method, getter or setter; `abstract final
/// Type name;` for a field.
String _abstractSignature(String source, ClassMemberSource m) {
  final node = m.node;
  if (node is MethodDeclaration) {
    final head = source.substring(node.offset, node.body.offset).trimRight();
    return '$head;';
  }
  if (node is FieldDeclaration) {
    final list = node.fields;
    final type = list.type == null ? 'dynamic' : source.substring(list.type!.offset, list.type!.end);
    final doc = node.documentationComment == null
        ? ''
        : '${source.substring(node.documentationComment!.offset, node.documentationComment!.end)}\n  ';
    final finalWord = list.isFinal || list.isConst ? 'final ' : '';
    return '${doc}abstract $finalWord$type ${m.name};';
  }
  return m.text;
}

/// The constructor the contract needs so the variant's constructor still
/// works: `const` when it was, with its `super.` parameters.
String? _contractConstructor(String source, ClassDeclaration cls, String name) {
  final ctor = cls.body.members
      .whereType<ConstructorDeclaration>()
      .where((c) => c.name == null && c.factoryKeyword == null)
      .firstOrNull;
  if (ctor == null) return null;
  final positional = <String>[];
  final optional = <String>[];
  final named = <String>[];
  for (final param in ctor.parameters.parameters) {
    final text = source.substring(param.offset, param.end);
    if (!text.contains('super.')) continue;
    if (param.isRequiredPositional) {
      positional.add(text);
    } else if (param.isOptionalPositional) {
      optional.add(text);
    } else {
      named.add(text);
    }
  }
  final isConst = ctor.constKeyword != null;
  if (!isConst && positional.isEmpty && optional.isEmpty && named.isEmpty) {
    return null;
  }
  final parts = [
    ...positional,
    if (optional.isNotEmpty) '[${optional.join(', ')}]',
    if (named.isNotEmpty) '{${named.join(', ')}}',
  ];
  return '${isConst ? 'const ' : ''}$name(${parts.join(', ')});';
}

String _withOverrideText(String text) => addOverride(text);

/// [source] with `import '[uri]';` after its last import, if missing.
String _ensureImport(String source, String uri) {
  final parsed = ParsedDartFile(source);
  if (parsed.imports.any((i) => i.uri.stringValue == uri)) return source;
  final line = "import '$uri';";
  final imports = parsed.imports;
  if (imports.isEmpty) {
    final libraryEnd = parsed.unit.directives.whereType<LibraryDirective>().firstOrNull?.end;
    if (libraryEnd != null) {
      return '${source.substring(0, libraryEnd)}\n\n$line${source.substring(libraryEnd)}';
    }
    return '$line\n\n$source';
  }
  final at = imports.last.end;
  return '${source.substring(0, at)}\n$line${source.substring(at)}';
}
