import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:varia/varia.dart';

import '../../varia_cli.dart';
import 'docs.dart';
import 'explain.dart';
import 'server.dart';

final _apply = Schema.boolean(
  description: 'Write the files. Default false: a dry run that only says '
      'what would change.',
);

/// The tools over the files of the project at [root]: `varia_status`,
/// `varia_feature`, `varia_variant`, `varia_fork`, `varia_rename`,
/// `varia_check`, `varia_cleanup`, `varia_explain` and `varia_docs`.
final class ProjectToolset extends McpToolset {
  /// The tools over the project at [root], searching [docs] (the pages
  /// that ship in `varia_cli` by default).
  ProjectToolset(this.root, {DocsIndex? docs})
      : docs = docs ?? DocsIndex.packaged();

  /// The root of the project (where `varia.yaml` is).
  final String root;

  /// The pages `varia_docs` searches.
  final DocsIndex docs;

  Future<(int, String)> _run(List<String> args) async {
    final out = StringBuffer();
    final code = await runVaria(args, out: out, root: root);
    return (code, out.toString().trim());
  }

  /// Runs a command that changes files: a dry run unless `apply` is true.
  Future<Map<String, Object?>> _change(
      List<String> args, Map<String, Object?> arguments, String next) async {
    final apply = boolArg(arguments, 'apply');
    final (code, output) = await _run([...args, if (!apply) '--dry-run']);
    if (code != 0) throw McpToolError(output);
    return {
      'applied': apply,
      'output': output,
      'next': apply
          ? next
          : 'Call again with "apply": true to write the files.',
    };
  }

  VariaProject _project() => VariaProject.load(root);

  @override
  List<McpTool> get tools => [
        McpTool(
          Tool(
            name: 'varia_status',
            description:
                'Every feature of the project: its contract (type, file), '
                'its variants (id, class, file, status, flag, default, app '
                'version range) and what each environment pins; the state '
                'of lib/varia.manifest.json (fresh, stale, missing) and '
                'the issues found.',
            inputSchema: _empty,
            annotations: ToolAnnotations.readOnly,
          ),
          (_) async {
            final (code, output) = await _run(['status', '--json']);
            if (code != 0) throw McpToolError(output);
            return {
              'project': root,
              ...(jsonDecode(output) as Map<String, Object?>),
            };
          },
        ),
        McpTool(
          Tool(
            name: 'varia_feature',
            description:
                'One feature in detail: the contract file, every variant '
                'with its folder, status, whether it is shipped (and so '
                'must not be edited), flag, app versions, requires and the '
                'environments that pin it; the files outside the feature '
                'that import a variant directly (they should ask Varia for '
                'the contract); and the id the next variant would get.',
            inputSchema: Schema.object(
              properties: {
                'feature': Schema.string(description: 'The feature id.'),
              },
              required: ['feature'],
            ),
            annotations: ToolAnnotations.readOnly,
          ),
          (arguments) => _feature(requiredText(arguments, 'feature')),
        ),
        McpTool(
          Tool(
            name: 'varia_variant',
            description:
                'Creates the next variant of a feature by addition: a new '
                'folder (v3/) with a class that extends the contract, '
                'copied from the newest variant (or "from"), with status '
                'dev and a flag. Thin by default (only the entry file, the '
                'rest still imported from the old variant); "full" copies '
                'the whole folder. Use it instead of editing a shipped '
                'variant. Dry run unless "apply": true.',
            inputSchema: Schema.object(
              properties: {
                'feature': Schema.string(description: 'The feature id.'),
                'from': Schema.string(
                    description: 'The variant to start from (default: the '
                        'newest).'),
                'id': Schema.string(
                    description: 'The id of the new variant (default: the '
                        'next number, as v3).'),
                'flag': Schema.string(
                    description: 'Its flag (default: <feature>_<id>).'),
                'full': Schema.boolean(
                    description: 'Copy the whole folder of the variant.'),
                'apply': _apply,
              },
              required: ['feature'],
            ),
          ),
          (arguments) {
            final feature = requiredText(arguments, 'feature');
            return _change([
              'variant',
              feature,
              for (final option in ['from', 'id', 'flag'])
                if (textArg(arguments, option) case final value?)
                  '--$option=$value',
              if (boolArg(arguments, 'full')) '--full',
            ], arguments,
                'Edit the new variant, then run dart run build_runner build '
                'and varia_check. To change a file the new variant still '
                'imports from the old one, varia_fork it first.');
          },
        ),
        McpTool(
          Tool(
            name: 'varia_fork',
            description:
                'Copies one file of an older variant into a newer one that '
                'still imports it (default: the newest variant) and points '
                'the imports of the newer variant at the copy, so the file '
                'can be changed there without touching the shipped one. '
                'Dry run unless "apply": true.',
            inputSchema: Schema.object(
              properties: {
                'file': Schema.string(
                    description: 'The file to copy, relative to the project '
                        '(as lib/features/checkout/v1/widgets/card.dart).'),
                'into': Schema.string(
                    description: 'The variant that gets the copy (default: '
                        'the newest; it must still be dev).'),
                'apply': _apply,
              },
              required: ['file'],
            ),
          ),
          (arguments) => _change([
            'fork',
            requiredText(arguments, 'file'),
            if (textArg(arguments, 'into') case final into?) '--into=$into',
          ], arguments,
              'Change the copy, then run varia_check.'),
        ),
        McpTool(
          Tool(
            name: 'varia_rename',
            description:
                'Renames a variant id everywhere: the annotation, the '
                'folder, the files and classes named after it, the flag '
                'when it follows <feature>_<id>, environment pins and '
                'imports. Refuses ids written as constants. Dry run unless '
                '"apply": true.',
            inputSchema: Schema.object(
              properties: {
                'feature': Schema.string(description: 'The feature id.'),
                'from': Schema.string(description: 'The current id.'),
                'to': Schema.string(description: 'The new id.'),
                'flag': Schema.string(description: 'A new flag name.'),
                'apply': _apply,
              },
              required: ['feature', 'from', 'to'],
            ),
            annotations: const ToolAnnotations(destructiveHint: true),
          ),
          (arguments) => _change([
            'rename',
            requiredText(arguments, 'feature'),
            requiredText(arguments, 'from'),
            requiredText(arguments, 'to'),
            if (textArg(arguments, 'flag') case final flag?) '--flag=$flag',
          ], arguments,
              'Run dart run build_runner build and varia_check.'),
        ),
        McpTool(
          Tool(
            name: 'varia_check',
            description:
                'What CI checks (varia check): compares the working tree '
                'with where the branch left base_branch and lists every '
                'shipped variant edited, removed or renamed in place, '
                'contract changes that reach shipped variants, edited files '
                'under protected_paths and ids another branch took first, '
                'each with the fix. Run it after every change; "ok": true '
                'means CI passes.',
            inputSchema: Schema.object(
              properties: {
                'base': Schema.string(
                    description: 'The git ref to compare with (default: where '
                        'the branch left base_branch of varia.yaml).'),
                'pr': Schema.boolean(
                    description: 'Fetch base_branch first and compare with '
                        'origin/<base_branch>, as CI does on a pull request.'),
                'hotfix': Schema.strings(
                    description: 'Edits accepted as fixes of shipped code: '
                        'checkout@v1, checkout@v1.total, checkout@contract or '
                        'path:lib/core/api.dart. Only when the user said the '
                        'edit is a fix of what users run.'),
              },
            ),
            annotations: ToolAnnotations.readOnly,
          ),
          _check,
        ),
        McpTool(
          Tool(
            name: 'varia_fix',
            description:
                'Auto variant (varia fix): moves the edits of shipped '
                'variants into a variant in dev instead of failing, on top '
                'of the newest shipped variant, one new variant per branch '
                '(later edits go to that same one). Methods move as '
                'overrides; other changes of the newest make a copy. An '
                'edit of an older version that newer ones also run is '
                'either a fix for all of them (hotfix: it stays) or a new '
                'version: those come back in "questions", and only the user '
                'can answer. Ask them (show "why" and "reach"), then call '
                'again with "new" or "hotfix". Never answer for them. Dry '
                'run unless "apply": true. Moments: "dev" (default, while '
                'working), "commit" (staged files only), "pr" (against the '
                'latest origin/<base_branch>, renumbering ids another branch '
                'took first).',
            inputSchema: Schema.object(
              properties: {
                'moment': Schema.string(
                    values: ['dev', 'commit', 'pr'],
                    description: 'When it runs (default dev).'),
                'new': Schema.strings(
                    description: 'Edits that are a new version, as the user '
                        'answered: checkout@v1.total or checkout@v1.'),
                'hotfix': Schema.strings(
                    description: 'Edits that are a fix of the shipped code, '
                        'as the user answered: checkout@v1.total or '
                        'checkout@v1.'),
                'base': Schema.string(
                    description: 'The git ref to compare with (default: where '
                        'the branch left base_branch of varia.yaml).'),
                'apply': _apply,
              },
            ),
          ),
          (arguments) async {
            final apply = boolArg(arguments, 'apply');
            final moment = textArg(arguments, 'moment') ?? 'dev';
            final (_, output) = await _run([
              'fix', '--json', '--no-build',
              if (!apply) '--dry-run',
              if (moment != 'dev') '--$moment',
              if (textArg(arguments, 'base') case final base?) '--base=$base',
              for (final t in _texts(arguments, 'new')) '--new=$t',
              for (final t in _texts(arguments, 'hotfix')) '--hotfix=$t',
            ]);
            final Map<String, Object?> result;
            try {
              result = (jsonDecode(output) as Map).cast<String, Object?>();
            } on FormatException {
              throw McpToolError(output);
            }
            final questions = result['questions'] as List? ?? const [];
            return {
              'applied': apply,
              ...result,
              'next': questions.isNotEmpty
                  ? 'Ask the user what each edit in "questions" is (a fix for '
                      'the versions in "reach", or a new version), then call '
                      'again with "new" or "hotfix".'
                  : apply
                      ? 'Run dart run build_runner build, review the new '
                          'variant and run varia_check.'
                      : 'Call again with "apply": true to move the edits.',
            };
          },
        ),
        McpTool(
          Tool(
            name: 'varia_flatten',
            description:
                'Turns a variant that extends another variant (made by the '
                'auto variant) into a standalone copy with its overrides, '
                'so the older one can be deleted. The code does the same, '
                'so varia_check accepts it even on a shipped variant. Dry '
                'run unless "apply": true.',
            inputSchema: Schema.object(
              properties: {
                'feature': Schema.string(description: 'The feature id.'),
                'variant': Schema.string(description: 'The variant id.'),
                'apply': _apply,
              },
              required: ['feature', 'variant'],
            ),
          ),
          (arguments) => _change([
            'flatten',
            requiredText(arguments, 'feature'),
            requiredText(arguments, 'variant'),
          ], arguments, 'Run dart run build_runner build and varia_check.'),
        ),
        McpTool(
          Tool(
            name: 'varia_make_feature',
            description:
                'Turns a class into a feature: its file keeps the class name '
                'as the contract (an abstract class with the public members) '
                'and the code moves unchanged to v1/ as <Class>V1. Code that '
                'built the class builds <Class>V1, so the app behaves the '
                'same; then replace those with context.feature<T>() or '
                'varia.get<T>(). "live" when the class already runs in '
                'production. Dry run unless "apply": true.',
            inputSchema: Schema.object(
              properties: {
                'file': Schema.string(description: 'The file of the class.'),
                'class': Schema.string(description: 'The class name.'),
                'id': Schema.string(
                    description: 'The feature id (default: from the class).'),
                'live': Schema.boolean(
                    description: 'The class already runs in production.'),
                'apply': _apply,
              },
              required: ['file', 'class'],
            ),
          ),
          (arguments) => _change([
            'feature',
            requiredText(arguments, 'file'),
            requiredText(arguments, 'class'),
            if (textArg(arguments, 'id') case final id?) '--id=$id',
            if (boolArg(arguments, 'live')) '--live',
          ], arguments,
              'Run dart run build_runner build; replace the direct uses of '
              'the variant it lists by context.feature<T>() or varia.get<T>().'),
        ),
        McpTool(
          Tool(
            name: 'varia_adopt',
            description:
                'Turns an existing class into a variant of a feature, where '
                'it is: it extends the contract (instead of implementing '
                'it) and gets @Variant with the next id and a flag. Dry run '
                'unless "apply": true.',
            inputSchema: Schema.object(
              properties: {
                'file': Schema.string(description: 'The file of the class.'),
                'class': Schema.string(description: 'The class name.'),
                'feature': Schema.string(description: 'The feature id.'),
                'id': Schema.string(
                    description: 'The variant id (default: the next number).'),
                'live': Schema.boolean(
                    description: 'The class already runs in production.'),
                'apply': _apply,
              },
              required: ['file', 'class', 'feature'],
            ),
          ),
          (arguments) => _change([
            'adopt',
            requiredText(arguments, 'file'),
            requiredText(arguments, 'class'),
            '--feature=${requiredText(arguments, 'feature')}',
            if (textArg(arguments, 'id') case final id?) '--id=$id',
            if (boolArg(arguments, 'live')) '--live',
          ], arguments, 'Run dart run build_runner build and varia_check.'),
        ),
        McpTool(
          Tool(
            name: 'varia_cleanup',
            description:
                'Variants that can go: deprecated ones safe to delete (with '
                'the folder to remove), deprecated ones still blocked (and '
                'why), and live ones no protected environment uses anymore, '
                'which can be marked deprecated.',
            inputSchema: _empty,
            annotations: ToolAnnotations.readOnly,
          ),
          (_) => {
            'items': [
              for (final item in cleanupReport(_project()))
                {
                  'kind': item.kind.name,
                  'variant': item.key,
                  'detail': item.detail,
                },
            ],
          },
        ),
        McpTool(
          Tool(
            name: 'varia_explain',
            description:
                'Explains a rule or concept of Varia: a lint '
                '(varia_direct_variant_use, varia_variant_import, '
                'varia_raw_flag_read, varia_prefer_extends), a result of '
                'varia_check (shipped-variant-edited, protected-path-edited, '
                'manifest-stale...) or a concept (resolution, status, '
                'environments, flags, requires). Without "topic", lists '
                'every topic.',
            inputSchema: Schema.object(
              properties: {
                'topic': Schema.string(
                    description: 'A lint, check result or concept.'),
              },
            ),
            annotations: ToolAnnotations.readOnly,
          ),
          (arguments) => explain(textArg(arguments, 'topic')),
        ),
        McpTool(
          Tool(
            name: 'varia_docs',
            description:
                'Searches the documentation of Varia (the guide, the '
                'reference of the API, the CLI, the generator, the lints, '
                'the MCP server) and its skills. With "query", the best '
                'sections; with "page", the whole page.',
            inputSchema: Schema.object(
              properties: {
                'query': Schema.string(
                    description: 'Words to look for, as "remote flags" or '
                        'minAppVersion.'),
                'page': Schema.string(
                    description: 'A page to read whole, as a "page" of a '
                        'result (guide.md, docs/cli.md...).'),
              },
            ),
            annotations: ToolAnnotations.readOnly,
          ),
          (arguments) {
            final page = textArg(arguments, 'page');
            if (page != null) return docs.read(page);
            final query = textArg(arguments, 'query');
            if (query == null) return docs.index();
            return docs.search(query);
          },
        ),
      ];

  Future<Map<String, Object?>> _feature(String id) async {
    final project = _project();
    final scan = project.scan();
    final lives = await lifecycles(project, scan);
    final feature = scan.feature(id);
    if (feature == null) {
      throw McpToolError('unknown feature "$id"; the features are: '
          '${scan.features.map((f) => f.id).join(', ')}');
    }
    final environments = project.environments();
    final protectedEnvs = project.config.protectedEnvironments.toSet();
    final variants = scan.variantsOf(id);
    final sources = project.sources();
    List<String> pinnedIn(SourceVariant v) => [
          for (final MapEntry(key: name, value: env) in environments.entries)
            if (env.pinFor(id) case VariantPin(:final variantId)
                when variantId == v.id)
              name,
        ];
    final folders = {
      for (final v in variants)
        if (p.basename(p.dirname(v.path)) == v.id) p.dirname(v.path),
    };
    final featureDir = p.dirname(feature.path);
    return {
      'id': feature.id,
      'description': feature.description,
      'owner': feature.owner,
      'type': feature.typeName,
      'path': feature.path,
      'environments': {
        for (final MapEntry(key: name, value: env) in environments.entries)
          name: env.pinFor(id).toString(),
      },
      'variants': [
        for (final v in variants)
          () {
            final pins = pinnedIn(v);
            final shipped = v.status.isShipped ||
                pins.any(protectedEnvs.contains);
            final folder = p.dirname(v.path);
            return {
              'id': v.id,
              'className': v.className,
              'path': v.path,
              'folder': p.basename(folder) == v.id ? folder : null,
              'status': v.status.name,
              'shipped': shipped,
              if (shipped)
                'protectedBecause': v.status.isShipped
                    ? 'status ${v.status.name}'
                    : 'pinned in ${pins.where(protectedEnvs.contains).join(', ')}',
              'flag': v.flag,
              'isDefault': v.isDefault,
              'minAppVersion': v.minAppVersion,
              'maxAppVersion': v.maxAppVersion,
              'requires': v.requires,
              'pinnedIn': pins,
              if (v.parentClass != null) 'extends': v.parentClass,
              ...lives[v]!.toJson(),
            };
          }(),
      ],
      'directImports': [
        for (final folder in folders)
          for (final file in importersOf(folder, sources))
            if (!isInside(file, featureDir) && !folders.any((f) => isInside(file, f)))
              {'file': file, 'imports': folder},
      ],
      'nextVariant': await nextFreeId(project.root, feature, variants.map((v) => v.id)),
      'warnings': scan.warnings,
    };
  }

  Future<Map<String, Object?>> _check(Map<String, Object?> arguments) async {
    final project = _project();
    final git = Git(project.root);
    if (boolArg(arguments, 'pr')) await git.fetch(project.config.baseBranch);
    final base = textArg(arguments, 'base') ??
        await git.forkPoint(project.config.baseBranch);
    final CheckResult result;
    try {
      result = await checkShippedVariants(
        project: project,
        base: base,
        allowed: {..._texts(arguments, 'hotfix'), ..._texts(arguments, 'allow')},
      );
    } on Object catch (error) {
      throw McpToolError('varia check failed at $base: $error');
    }
    return {
      'ok': result.violations.isEmpty,
      'base': base,
      'protectedVariants': result.protectedCount,
      'protectedPathPatterns': project.config.protectedPaths,
      'violations': [
        for (final violation in result.violations)
          if (violation.variant case final variant?)
            {
              'kind': 'variant',
              'variant': violation.label,
              'reason': violation.reason,
              'files': violation.paths,
              'fix': 'Undo the change to ${violation.label} (git checkout '
                  '$base -- <files>) and make it in a new variant: '
                  'varia_variant with feature "${variant.featureId}" and '
                  'from "${variant.id}", or call varia_fix. Only when the '
                  'user says it fixes what users run: "hotfix": '
                  '["${violation.label}"].',
            }
          else if (violation.kind == ViolationKind.path)
            {
              'kind': 'path',
              'path': violation.label,
              'reason': violation.reason,
              'fix': 'Undo the change to ${violation.label} and add the '
                  'new code in a new file (or in a new variant that uses '
                  'it). Only a change the user asked for may pass '
                  '"hotfix": ["path:${violation.label}"].',
            }
          else
            {
              'kind': violation.kind.name,
              'label': violation.label,
              'reason': violation.reason,
              'files': violation.paths,
              'fix': switch (violation.kind) {
                ViolationKind.contract => 'Give new members a body and keep '
                    'existing ones as they were; a change the user asked '
                    'for: "hotfix": ["${violation.label.split(' ').first}@contract"].',
                ViolationKind.collision =>
                  'Another branch took the id first: varia_fix with '
                      '"moment": "pr" renumbers this one.',
                _ => 'See varia_explain.',
              },
            },
      ],
      'notes': result.notes,
    };
  }
}

final _empty = Schema.object();

/// The texts of a list argument [name].
List<String> _texts(Map<String, Object?> arguments, String name) {
  final value = arguments[name];
  if (value == null) return const [];
  if (value is! List || value.any((v) => v is! String)) {
    throw McpToolError('"$name" must be a list of texts');
  }
  return value.cast<String>();
}
