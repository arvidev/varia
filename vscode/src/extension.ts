import * as path from 'node:path';
import * as vscode from 'vscode';

import { runCli } from './cli';
import {
  FeatureInfo,
  ProjectStatus,
  RuntimeFeature,
  RuntimeFlag,
  VariantInfo,
  createdPaths,
  describeRuntimeFeature,
  describeRuntimeFlag,
  flagChoices,
  variantChoices,
  describeEnvironments,
  describeVariant,
  newestVariant,
  nextId,
  parseStatus,
  pinnedIn,
  resolveTarget,
  stripAnsi,
} from './model';
import { RuntimeConnection } from './runtime';

interface Project {
  root: string;
  status?: ProjectStatus;
  error?: string;
}

type Node =
  | { kind: 'project'; project: Project }
  | { kind: 'feature'; project: Project; feature: FeatureInfo }
  | { kind: 'variant'; project: Project; feature: FeatureInfo; variant: VariantInfo }
  | { kind: 'message'; text: string; icon: string }
  | { kind: 'runtime' }
  | { kind: 'runtimeFlags' }
  | { kind: 'runtimeFeature'; feature: RuntimeFeature }
  | { kind: 'runtimeFlag'; flag: RuntimeFlag };

const statusIcons: Record<string, string> = {
  dev: 'beaker',
  rollout: 'rocket',
  live: 'pass-filled',
  deprecated: 'archive',
};

let output: vscode.OutputChannel;

const config = () => vscode.workspace.getConfiguration('varia');
const cli = (project: Project, args: string[]) => {
  output.appendLine(`$ varia ${args.join(' ')}   (${project.root})`);
  return runCli(config().get<string>('command')!, args, project.root).then((r) => {
    output.appendLine(stripAnsi(r.output).trimEnd());
    output.appendLine('');
    return r;
  });
};

class VariaTree implements vscode.TreeDataProvider<Node> {
  projects: Project[] = [];
  private readonly changed = new vscode.EventEmitter<void>();
  readonly onDidChangeTreeData = this.changed.event;

  constructor(private readonly runtime: RuntimeConnection) {
    runtime.onDidChange(() => this.changed.fire());
  }

  async refresh(): Promise<void> {
    const files = await vscode.workspace.findFiles(
      '**/varia.yaml',
      '**/{node_modules,build,.dart_tool}/**',
    );
    this.projects = await Promise.all(
      files
        .map((f) => path.dirname(f.fsPath))
        .sort()
        .map(async (root): Promise<Project> => {
          const project: Project = { root };
          const result = await runCli(
            config().get<string>('command')!,
            ['status', '--json'],
            root,
          );
          try {
            project.status = parseStatus(result.output);
          } catch {
            project.error = stripAnsi(result.output).trim().split('\n').pop() ??
              'varia status failed';
          }
          return project;
        }),
    );
    await vscode.commands.executeCommand(
      'setContext',
      'varia.active',
      this.projects.length > 0,
    );
    this.changed.fire();
  }

  projectFor(uri: vscode.Uri): Project | undefined {
    return this.projects
      .filter((p) => uri.fsPath === p.root || uri.fsPath.startsWith(p.root + path.sep))
      .sort((a, b) => b.root.length - a.root.length)[0];
  }

  getChildren(node?: Node): Node[] {
    if (!node) {
      const runtime: Node[] = this.runtime.state ? [{ kind: 'runtime' }] : [];
      if (this.projects.length === 1) {
        return [...runtime, ...this.projectChildren(this.projects[0])];
      }
      return [...runtime, ...this.projects.map((project): Node => ({ kind: 'project', project }))];
    }
    const state = this.runtime.state;
    switch (node.kind) {
      case 'runtime':
        if (!state) return [];
        return [
          ...state.issues.map((text): Node => ({ kind: 'message', text, icon: 'warning' })),
          ...state.features.map((feature): Node => ({ kind: 'runtimeFeature', feature })),
          ...(state.flags.length ? [{ kind: 'runtimeFlags' } as Node] : []),
        ];
      case 'runtimeFlags':
        return (state?.flags ?? []).map((flag): Node => ({ kind: 'runtimeFlag', flag }));
      case 'project':
        return this.projectChildren(node.project);
      case 'feature':
        return node.feature.variants.map((variant) => ({
          kind: 'variant',
          project: node.project,
          feature: node.feature,
          variant,
        }));
      default:
        return [];
    }
  }

  private projectChildren(project: Project): Node[] {
    if (project.error) return [{ kind: 'message', text: project.error, icon: 'error' }];
    const status = project.status!;
    return [
      ...status.issues.map((text): Node => ({ kind: 'message', text, icon: 'warning' })),
      ...status.features.map((feature): Node => ({ kind: 'feature', project, feature })),
    ];
  }

  getTreeItem(node: Node): vscode.TreeItem {
    switch (node.kind) {
      case 'project': {
        const item = new vscode.TreeItem(
          path.basename(node.project.root),
          vscode.TreeItemCollapsibleState.Expanded,
        );
        item.iconPath = new vscode.ThemeIcon('package');
        item.tooltip = node.project.root;
        return item;
      }
      case 'feature': {
        const item = new vscode.TreeItem(
          node.feature.id,
          vscode.TreeItemCollapsibleState.Collapsed,
        );
        item.description = describeEnvironments(node.feature);
        item.tooltip = new vscode.MarkdownString(
          `**${node.feature.id}** · \`${node.feature.type}\`\n\n` +
            `${node.feature.description ?? ''}\n\n${node.feature.path}`,
        );
        item.iconPath = new vscode.ThemeIcon('symbol-interface');
        item.contextValue = 'feature';
        return item;
      }
      case 'variant': {
        const { variant, feature } = node;
        const pins = pinnedIn(feature, variant.id);
        const item = new vscode.TreeItem(variant.id);
        item.description =
          describeVariant(variant) + (pins.length ? ` · pinned in ${pins.join(', ')}` : '');
        item.tooltip = `${variant.className}\n${variant.path}`;
        item.iconPath = new vscode.ThemeIcon(statusIcons[variant.status] ?? 'circle-outline');
        item.contextValue = `variant.${variant.status}`;
        item.command = {
          command: 'varia.openVariant',
          title: 'Open',
          arguments: [path.join(node.project.root, variant.path)],
        };
        return item;
      }
      case 'message': {
        const item = new vscode.TreeItem(node.text);
        item.iconPath = new vscode.ThemeIcon(node.icon);
        return item;
      }
      case 'runtime': {
        const state = this.runtime.state!;
        const item = new vscode.TreeItem('Running app', vscode.TreeItemCollapsibleState.Expanded);
        item.description = `env ${state.environment} · app ${state.appVersion ?? '?'}`;
        item.iconPath = new vscode.ThemeIcon('debug-alt', new vscode.ThemeColor('debugIcon.startForeground'));
        item.tooltip = 'Live state of the app in the active debug session. Click a feature or flag to override it.';
        item.contextValue = 'runtime';
        return item;
      }
      case 'runtimeFlags': {
        const item = new vscode.TreeItem('Flags', vscode.TreeItemCollapsibleState.Collapsed);
        item.iconPath = new vscode.ThemeIcon('settings');
        return item;
      }
      case 'runtimeFeature': {
        const { feature } = node;
        const item = new vscode.TreeItem(feature.id);
        item.description = describeRuntimeFeature(feature);
        item.tooltip = new vscode.MarkdownString(
          [`**${feature.id}** → \`${feature.active ?? 'off'}\``, '', ...feature.trace.map((t) => `- ${t}`)].join('\n'),
        );
        item.iconPath = new vscode.ThemeIcon(
          feature.active == null ? 'circle-slash' : feature.override != null ? 'pinned' : 'pass',
        );
        item.contextValue = 'runtimeFeature';
        item.command = { command: 'varia.runtime.setVariant', title: 'Override', arguments: [node] };
        return item;
      }
      case 'runtimeFlag': {
        const { flag } = node;
        const item = new vscode.TreeItem(flag.name);
        item.description = describeRuntimeFlag(flag);
        item.iconPath = new vscode.ThemeIcon(flag.value ? 'pass-filled' : 'circle-large-outline');
        item.contextValue = 'runtimeFlag';
        item.command = { command: 'varia.runtime.setFlag', title: 'Override', arguments: [node] };
        return item;
      }
    }
  }
}

async function pickProject(tree: VariaTree): Promise<Project | undefined> {
  if (tree.projects.length <= 1) return tree.projects[0];
  const picked = await vscode.window.showQuickPick(
    tree.projects.map((p) => ({ label: path.basename(p.root), description: p.root, p })),
    { placeHolder: 'Varia project' },
  );
  return picked?.p;
}

async function openFile(file: string): Promise<void> {
  await vscode.window.showTextDocument(vscode.Uri.file(file));
}

async function newVariant(tree: VariaTree, arg?: unknown): Promise<void> {
  let project: Project | undefined;
  let featureId: string | undefined;
  let from: string | undefined;

  if (arg instanceof vscode.Uri) {
    project = tree.projectFor(arg);
    if (!project?.status) {
      return void vscode.window.showErrorMessage('This file is not inside a Varia project.');
    }
    const target = resolveTarget(project.status, path.relative(project.root, arg.fsPath));
    if (!target) {
      return void vscode.window.showErrorMessage(
        'Not inside a feature or variant folder. Right-click a feature folder, ' +
          'a variant folder (e.g. checkout/v1) or one of their files.',
      );
    }
    featureId = target.feature;
    from = target.from;
  } else if (arg && typeof arg === 'object' && 'kind' in arg) {
    const node = arg as Node;
    if (node.kind === 'feature' || node.kind === 'variant') {
      project = node.project;
      featureId = node.feature.id;
      from = node.kind === 'variant' ? node.variant.id : undefined;
    }
  }

  project ??= await pickProject(tree);
  if (!project?.status) return;
  if (!featureId) {
    const picked = await vscode.window.showQuickPick(
      project.status.features.map((f) => ({ label: f.id, description: f.description ?? '' })),
      { placeHolder: 'Feature to add a variant to' },
    );
    featureId = picked?.label;
  }
  const feature = project.status.features.find((f) => f.id === featureId);
  if (!feature) return;
  from ??= newestVariant(feature)?.id;
  if (!from) return;

  const ids = feature.variants.map((v) => v.id);
  const id = await vscode.window.showInputBox({
    title: `New variant of ${feature.id} (from ${from})`,
    value: nextId(ids),
    validateInput: (value) =>
      !/^[A-Za-z0-9_]+$/.test(value)
        ? 'Use letters, numbers and _'
        : ids.includes(value)
          ? `${feature.id}@${value} already exists`
          : undefined,
  });
  if (!id) return;

  const mode = await vscode.window.showQuickPick(
    [
      {
        label: 'Entry file only',
        description: 'recommended',
        detail: `Everything else is imported from ${from}; copy files later with "Fork into Newer Variant".`,
        full: false,
      },
      {
        label: 'Copy the whole folder',
        detail: `Duplicates every file of ${from}.`,
        full: true,
      },
    ],
    { title: `How to create ${feature.id}@${id}` },
  );
  if (!mode) return;

  const result = await cli(project, [
    'variant',
    feature.id,
    '--from',
    from,
    '--id',
    id,
    ...(mode.full ? ['--full'] : []),
  ]);
  if (result.code !== 0) {
    output.show(true);
    return void vscode.window.showErrorMessage(`varia variant failed: ${lastLine(result.output)}`);
  }
  const created = createdPaths(result.output);
  if (created.length) await openFile(path.join(project.root, created[0]));
  await tree.refresh();
  await offerBuildRunner(project, `${feature.id}@${id} created (flag ${feature.id}_${id}).`);
}

async function fork(tree: VariaTree, uri?: vscode.Uri): Promise<void> {
  uri ??= vscode.window.activeTextEditor?.document.uri;
  if (!uri) return;
  const project = tree.projectFor(uri);
  if (!project) {
    return void vscode.window.showErrorMessage('This file is not inside a Varia project.');
  }
  const result = await cli(project, ['fork', path.relative(project.root, uri.fsPath)]);
  if (result.code !== 0) {
    output.show(true);
    return void vscode.window.showErrorMessage(`varia fork failed: ${lastLine(result.output)}`);
  }
  const created = createdPaths(result.output);
  if (created.length) await openFile(path.join(project.root, created[0]));
  await tree.refresh();
  if (result.output.includes('still import the original')) {
    const choice = await vscode.window.showWarningMessage(
      'Other files of the old variant still import the original. See the Varia output.',
      'Show',
    );
    if (choice) output.show(true);
  }
}

async function offerBuildRunner(project: Project, message: string): Promise<void> {
  if (!config().get<boolean>('runBuildRunner')) {
    return void vscode.window.showInformationMessage(message);
  }
  const choice = await vscode.window.showInformationMessage(message, 'Run build_runner');
  if (!choice) return;
  const terminal = vscode.window.createTerminal({ name: 'varia build_runner', cwd: project.root });
  terminal.show();
  terminal.sendText('dart run build_runner build');
}

async function check(tree: VariaTree): Promise<void> {
  const project = await pickProject(tree);
  if (!project) return;
  const result = await cli(project, ['check']);
  if (result.code === 0) {
    vscode.window.showInformationMessage(lastLine(result.output));
  } else {
    output.show(true);
    vscode.window.showWarningMessage('A shipped variant was edited. See the Varia output.');
  }
}

async function cleanup(tree: VariaTree): Promise<void> {
  const project = await pickProject(tree);
  if (!project) return;
  await cli(project, ['cleanup']);
  output.show(true);
}

async function init(tree: VariaTree): Promise<void> {
  const folder = await vscode.window.showWorkspaceFolderPick({
    placeHolder: 'Flutter/Dart project to set up',
  });
  if (!folder) return;
  await cli({ root: folder.uri.fsPath }, ['init']);
  output.show(true);
  await tree.refresh();
}

async function overrideVariant(runtime: RuntimeConnection, node?: Node): Promise<void> {
  if (node?.kind !== 'runtimeFeature') return;
  const picked = await vscode.window.showQuickPick(variantChoices(node.feature), {
    title: `${node.feature.id} in the running app`,
    placeHolder: `Active: ${node.feature.active ?? 'off'} (${node.feature.reason})`,
  });
  if (picked) await runtime.setVariant(node.feature.id, picked.value);
}

async function overrideFlag(runtime: RuntimeConnection, node?: Node): Promise<void> {
  if (node?.kind !== 'runtimeFlag') return;
  const picked = await vscode.window.showQuickPick(flagChoices(node.flag), {
    title: `${node.flag.name} in the running app`,
    placeHolder: `Now: ${node.flag.value ? 'on' : 'off'} (${node.flag.source})`,
  });
  if (picked) await runtime.setFlag(node.flag.name, picked.value);
}

function lastLine(text: string): string {
  return stripAnsi(text).trim().split('\n').filter(Boolean).pop() ?? '';
}

export function activate(context: vscode.ExtensionContext): void {
  output = vscode.window.createOutputChannel('Varia');
  const runtime = new RuntimeConnection();
  const tree = new VariaTree(runtime);
  let timer: NodeJS.Timeout | undefined;
  const scheduleRefresh = () => {
    clearTimeout(timer);
    timer = setTimeout(() => void tree.refresh(), 1500);
  };
  const watcher = vscode.workspace.createFileSystemWatcher('**/*.{dart,yaml,yml}');

  context.subscriptions.push(
    output,
    runtime,
    vscode.commands.registerCommand('varia.runtime.setVariant', (node?: Node) => overrideVariant(runtime, node)),
    vscode.commands.registerCommand('varia.runtime.setFlag', (node?: Node) => overrideFlag(runtime, node)),
    vscode.commands.registerCommand('varia.runtime.clear', () => runtime.clear()),
    watcher,
    watcher.onDidChange(scheduleRefresh),
    watcher.onDidCreate(scheduleRefresh),
    watcher.onDidDelete(scheduleRefresh),
    vscode.window.registerTreeDataProvider('varia.features', tree),
    vscode.commands.registerCommand('varia.refresh', () => tree.refresh()),
    vscode.commands.registerCommand('varia.newVariant', (arg?: unknown) => newVariant(tree, arg)),
    vscode.commands.registerCommand('varia.fork', (uri?: vscode.Uri) => fork(tree, uri)),
    vscode.commands.registerCommand('varia.check', () => check(tree)),
    vscode.commands.registerCommand('varia.cleanup', () => cleanup(tree)),
    vscode.commands.registerCommand('varia.init', () => init(tree)),
    vscode.commands.registerCommand('varia.openVariant', (file: string) => openFile(file)),
  );
  void tree.refresh();
}

export function deactivate(): void {}
