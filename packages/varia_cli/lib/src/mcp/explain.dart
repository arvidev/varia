import 'server.dart';

/// One topic of `varia_explain`.
final class _Topic {
  const _Topic(this.kind, this.summary, this.fix);

  final String kind;
  final String summary;
  final String fix;
}

const _topics = <String, _Topic>{
  // Lints of varia_lints.
  'varia_direct_variant_use': _Topic(
    'lint (warning)',
    'Code outside the feature creates a variant class directly '
        '(CheckoutV1()). Then Varia cannot switch it: environments, flags, '
        'overrides and the debug panel stop working for that call.',
    'Ask Varia for the contract: context.feature<CheckoutEntry>() in a '
        'widget, varia.get<CheckoutEntry>() elsewhere. The quick fix of the '
        'editor does it.',
  ),
  'varia_variant_import': _Topic(
    'lint (warning)',
    'A file outside the feature imports a file of a variant (v1/...). Only '
        'the generated registry (lib/varia.g.dart) and the variants of the '
        'same feature may import variants.',
    'Import the contract (the file with @Feature) and ask Varia for it.',
  ),
  'varia_raw_flag_read': _Topic(
    'lint (warning)',
    'A flag is read straight from a flag SDK (Firebase Remote Config, '
        'LaunchDarkly, Unleash...) outside a FlagAdapter: an if on a flag '
        'replaces code instead of adding a variant.',
    'Put the code behind the flag in a variant with flag: "<name>" and '
        'connect the SDK once with FlagAdapter(read: ..., changes: ...).',
  ),
  'varia_prefer_extends': _Topic(
    'lint (opt-in)',
    'A variant implements its contract. With implements, a new method in '
        'the contract breaks every variant; with extends, the contract can '
        'gain a method with a default body and shipped variants stay '
        'untouched.',
    "Use 'extends <Contract>' (quick fix) and make the contract an abstract "
        'class.',
  ),
  // Results of varia check.
  'shipped-variant-edited': _Topic(
    'varia check',
    'A file of a shipped variant changed. A variant is shipped when its '
        'status is rollout, live or deprecated, or when a protected '
        'environment (protected_environments of varia.yaml, prd by default) '
        'pins it. Users are running it, so it is immutable.',
    'Call varia_fix: it moves the edit into a new variant on top of the '
        'newest shipped one. Or undo it and use varia_variant. A fix of '
        'what users run (hotfix), only when the user says so: a '
        '// varia: hotfix <why> comment above the edited member, or '
        '"hotfix": ["feature@id.member"].',
  ),
  'shipped-variant-removed': _Topic(
    'varia check',
    'A shipped variant was deleted while still pinned, still the default or '
        'still imported, or before it was deprecated.',
    'Mark it status: VariantStatus.deprecated first, move every pin and '
        'the default to a newer variant, copy what newer variants import '
        'from it with varia_fork, then delete it (varia_cleanup says when).',
  ),
  'protected-path-edited': _Topic(
    'varia check',
    'A file under protected_paths of varia.yaml (code shared by shipped '
        'variants, as lib/core/**) was edited or deleted. A change there '
        'changes every variant that uses it. New files there are fine.',
    'Add the new code in a new file, or copy the file into a new variant '
        'and change the copy. An intended change passes with --hotfix '
        'path:<file>.',
  ),
  'manifest-stale': _Topic(
    'varia status / check',
    'lib/varia.manifest.json does not match the sources: annotations '
        'changed since the last build. Variants whose id or flag is a '
        'constant (@Variant(kV2)) cannot be resolved meanwhile.',
    'Run dart run build_runner build and commit lib/varia.g.dart and '
        'lib/varia.manifest.json together.',
  ),
  'manifest-missing': _Topic(
    'varia status / check',
    'There is no lib/varia.manifest.json: varia_generator writes it with '
        'lib/varia.g.dart. Without it the CLI reads only literal ids.',
    'Run dart run build_runner build and commit both files.',
  ),
  // Concepts.
  'resolution': _Topic(
    'concept',
    'How Varia picks the variant of a feature, first match wins: 1. a debug '
        'override (debug panel, VS Code, varia_set_variant); 2. the pin of '
        'the environment (a variant id, or off; auto moves on); 3. the flags, '
        'newest variant first, skipping a variant outside its app version '
        'range or whose requires is not met; 4. the default variant '
        '(isDefault); otherwise the feature is off. The reason is override, '
        'environment, flag or fallback.',
    'varia_app_state shows the active variant, the reason and the trace of '
        'each feature in the running app.',
  ),
  'status': _Topic(
    'concept',
    'VariantStatus of a variant: dev (still being written, may be edited), '
        'rollout (shipping behind its flag), live (shipped to everyone), '
        'deprecated (on its way out). Every status but dev is shipped and '
        'protected by varia check.',
    'Change the status in the annotation as the variant moves on; never '
        'go back to dev to edit it.',
  ),
  'environments': _Topic(
    'concept',
    'varia/environments/<name>.yaml (dev, stg, prd...) pins features '
        '(feature: auto | off | v2) and gives static flag values (flags:). '
        'A variant pinned in a protected environment is shipped.',
    'Pin a variant to release it in that environment; auto lets flags '
        'decide.',
  ),
  'flags': _Topic(
    'concept',
    'A variant with flag: "checkout_v2" runs when that flag is on. The value '
        'comes from a debug override, then the FlagAdapter of the app '
        '(remote flags), then the flags: of the environment, else false.',
    'Never read the flag in code (varia_raw_flag_read); the variant is the '
        'code behind the flag.',
  ),
  'requires': _Topic(
    'concept',
    "requires: {'auth': ['v2']} makes a variant run only when feature auth "
        "resolves to v2 ('*' means any variant, the feature just on). "
        'Otherwise resolution goes on to the next candidate.',
    'Use it when a variant depends on a variant of another feature.',
  ),
  'contract-changed': _Topic(
    'varia check',
    'The contract (@Feature class) of a feature with shipped variants '
        'changed in a way they feel: a member removed or changed, a new '
        'abstract member (every shipped variant would have to implement '
        'it), or the class declaration.',
    'Add new members with a body (a default), keep existing ones as they '
        'are. A change the user asked for: "hotfix": ["feature@contract"].',
  ),
  'id-collision': _Topic(
    'varia check',
    'A variant made in this branch has an id another branch merged into '
        'base_branch first.',
    'varia_fix with "moment": "pr" renumbers this branch\'s variant to the '
        'next free id (ids are never reused, not even deleted ones).',
  ),
  'hotfix-or-new': _Topic(
    'rule',
    'An edit of an older shipped version that newer versions also run '
        '(they inherit the member, or call super) means one of two things: '
        'a fix for all of them (hotfix: the edit stays and reaches every '
        'version listed in "reach"), or a new version (the edit moves into '
        'a new variant on top of the newest). Only its author knows which. '
        'An edit of the newest is a new version unless marked hotfix.',
    'Ask the user. Then pass "new" or "hotfix" to varia_fix, or write '
        '// varia: new or // varia: hotfix <why> above the member.',
  ),
  'moments': _Topic(
    'concept',
    'varia fix runs at three moments: dev (while working, against where '
        'the branch started; asks on a terminal), commit (the pre-commit '
        'hook of varia init --hooks: staged files only, stages the result '
        'and stops the commit to review it) and pr (fetches base_branch, '
        'compares with origin/<base_branch>, renumbers ids another branch '
        'took first). varia check is the gate CI runs; varia check --pr '
        'fetches first.',
    'While working: varia_fix. Before a pull request: varia_fix with '
        '"moment": "pr", then varia_check with "pr": true.',
  ),
  'thin-and-full': _Topic(
    'concept',
    'varia variant makes a thin variant by default: only the entry file is '
        'copied, the rest still imported from the older variant. --full '
        'copies the whole folder. varia fork copies one more file later.',
    'Start thin, then varia_fork each file the new variant needs to change.',
  ),
};

/// What `varia_explain` answers about [topic]; every topic when `null`.
Map<String, Object?> explain(String? topic) {
  if (topic == null) {
    return {
      'topics': {
        for (final MapEntry(:key, :value) in _topics.entries) key: value.kind,
      },
    };
  }
  final key = topic.toLowerCase().replaceAll(' ', '-');
  final found = _topics[key] ??
      _topics.entries
          .where((e) => e.key.contains(key) || key.contains(e.key))
          .firstOrNull
          ?.value;
  if (found == null) {
    throw McpToolError('unknown topic "$topic"; the topics are: '
        '${_topics.keys.join(', ')}. varia_docs searches everything else.');
  }
  final name = _topics.entries.firstWhere((e) => e.value == found).key;
  return {
    'topic': name,
    'kind': found.kind,
    'summary': found.summary,
    'fix': found.fix,
  };
}
