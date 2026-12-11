import 'class_edit.dart';
import 'source_scanner.dart';

/// What the author of an edit to shipped code wants.
enum Intent {
  /// A new version: the edit moves into a new variant, users keep the old
  /// behavior until it rolls out.
  newVersion('new'),

  /// A fix of the shipped code itself: the edit stays where it is and
  /// reaches every version that runs that code.
  hotfix('hotfix');

  const Intent(this.word);

  final String word;

  static Intent? parse(String word) => switch (word) {
        'new' => Intent.newVersion,
        'hotfix' => Intent.hotfix,
        _ => null,
      };
}

/// `checkout@v1` (a whole variant), `checkout@v1.total` (one member) or
/// `checkout@contract`: what `--hotfix` and `--new` point at.
class EditTarget {
  EditTarget(this.featureId, this.variantId, [this.member]);

  final String featureId;
  final String variantId;
  final String? member;

  static EditTarget? parse(String text) {
    final match = RegExp(r'^([\w-]+)@(\w+)(?:\.(\w+))?$').firstMatch(text.trim());
    if (match == null) return null;
    return EditTarget(match[1]!, match[2]!, match[3]);
  }

  @override
  String toString() =>
      '$featureId@$variantId${member == null ? '' : '.$member'}';
}

/// The choices given on the command line (`--hotfix`, `--new`) or by the
/// environment (`VARIA_ALLOW`, `VARIA_HOTFIX`).
class Intents {
  Intents({Iterable<String> hotfix = const [], Iterable<String> newVersion = const []})
      : hotfix = [...hotfix.map(EditTarget.parse).nonNulls],
        newVersion = [...newVersion.map(EditTarget.parse).nonNulls],
        paths = [
          for (final t in hotfix)
            if (t.startsWith('path:')) t.substring('path:'.length),
        ];

  final List<EditTarget> hotfix;
  final List<EditTarget> newVersion;

  /// Protected paths accepted as edited (`--hotfix path:lib/core/api.dart`).
  final List<String> paths;

  static bool _matches(EditTarget t, String feature, String variant, String? member) =>
      t.featureId == feature &&
      t.variantId == variant &&
      (t.member == null || t.member == member);

  /// The whole variant is a hotfix (`--hotfix checkout@v1`).
  bool hotfixesVariant(String feature, String variant) =>
      hotfix.any((t) => t.member == null && _matches(t, feature, variant, null));

  /// What was asked for [member] of [feature]@[variant], if anything.
  Intent? of(String feature, String variant, String member) {
    if (hotfix.any((t) => _matches(t, feature, variant, member))) {
      return Intent.hotfix;
    }
    if (newVersion.any((t) => _matches(t, feature, variant, member))) {
      return Intent.newVersion;
    }
    return null;
  }
}

/// The intent of an edited [member] of a shipped variant: the tag the edit
/// added (`// varia: hotfix` above it), else what [intents] say. A tag
/// already there at the base belongs to an older change and does not count.
Intent? intentOf({
  required Intents intents,
  required String featureId,
  required String variantId,
  required ClassMemberSource member,
  required String editedSource,
  ClassMemberSource? baseMember,
  String? baseSource,
}) {
  final tag = VariaTag.of(editedSource, member);
  final old = baseMember == null || baseSource == null
      ? null
      : VariaTag.of(baseSource, baseMember);
  if (tag != null && tag.line != old?.line) return Intent.parse(tag.kind);
  return intents.of(featureId, variantId, member.name);
}

/// How an edit of a member reaches another variant.
enum Reach {
  /// The variant inherits the member as edited.
  inherits,

  /// The variant overrides the member but calls `super.<member>`, so the
  /// edit still runs inside it.
  viaSuper,
}

/// The variants of one feature as they are at the base, with the members
/// each class declares and which variant it extends: enough to know which
/// versions an edit reaches.
class FeatureChain {
  FeatureChain(Iterable<SourceVariant> variants, Map<String, String> files) {
    for (final v in variants) {
      byClass[v.className] = v;
      final source = files[v.path];
      if (source == null) continue;
      final parsed = ParsedDartFile(source);
      final cls = parsed.classNamed(v.className);
      if (cls == null) continue;
      members[v.className] = {for (final m in parsed.membersOf(cls)) m.key: m};
    }
  }

  final byClass = <String, SourceVariant>{};

  /// Class → member key → member.
  final members = <String, Map<String, ClassMemberSource>>{};

  /// [cls] and the variants above it, nearest first.
  List<String> chainOf(String? cls) {
    final chain = <String>[];
    var current = cls;
    while (current != null && byClass.containsKey(current) && !chain.contains(current)) {
      chain.add(current);
      current = byClass[current]!.parentClass;
    }
    return chain;
  }

  /// How many variants [cls] extends.
  int depth(String cls) => chainOf(cls).length - 1;

  bool declares(String cls, String name) =>
      members[cls]?.values.any((m) => m.name == name) ?? false;

  /// The variant whose code runs for `x.name` on an instance of [cls]: the
  /// nearest in its chain declaring it; `null` when none does (the contract).
  String? resolve(String? cls, String name) {
    for (final c in chainOf(cls)) {
      if (declares(c, name)) return c;
    }
    return null;
  }

  /// The variants that run [key] as declared by [edited], and how.
  Map<SourceVariant, Reach> reach(String edited, String key) {
    final reached = <SourceVariant, Reach>{};
    for (final v in byClass.values) {
      var viaSuper = false;
      for (final c in chainOf(v.className)) {
        if (c == edited) {
          reached[v] = viaSuper ? Reach.viaSuper : Reach.inherits;
          break;
        }
        final own = members[c]?[key];
        if (own == null) continue;
        if (!own.superRefs.contains(own.name)) break;
        viaSuper = true;
      }
    }
    return reached;
  }

  /// The direct children and further descendants of [cls].
  List<SourceVariant> descendants(String cls) => [
        for (final v in byClass.values)
          if (v.className != cls && chainOf(v.className).contains(cls)) v,
      ];

  /// Whether the `super.x` calls of [member], written in [from], call the
  /// same code when it moves into a class extending [into].
  bool superCallsKeep(ClassMemberSource member, {required String from, required String? into}) {
    final parent = byClass[from]?.parentClass;
    return member.superRefs.every((x) => resolve(into, x) == resolve(parent, x));
  }
}

/// The number at the end of a variant id (`v12` → 12), -1 when none.
int idNumber(String id) =>
    int.tryParse(RegExp(r'(\d+)$').firstMatch(id)?[1] ?? '') ?? -1;

/// Ids in [ids] in version order.
List<String> sortIds(Iterable<String> ids) =>
    ids.toList()..sort((a, b) => idNumber(a).compareTo(idNumber(b)));
