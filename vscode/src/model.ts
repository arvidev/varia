// Pure logic (no `vscode` import) so it can be unit tested with node:test.

export type VariantStatus = 'dev' | 'rollout' | 'live' | 'deprecated';

export interface VariantInfo {
  id: string;
  className: string;
  path: string;
  status: VariantStatus;
  flag: string | null;
  isDefault: boolean;
  minAppVersion: string | null;
  maxAppVersion: string | null;
  owner?: string | null;
  ticket?: string | null;
  expires?: string | null;
  expired?: boolean;
  inRelease?: boolean;
}

export interface FeatureInfo {
  id: string;
  description: string | null;
  type: string;
  path: string;
  environments: Record<string, string>;
  variants: VariantInfo[];
}

export interface ProjectStatus {
  environments: string[];
  protectedEnvironments: string[];
  features: FeatureInfo[];
  issues: string[];
}

export interface Target {
  feature: string;
  /** Variant the right-clicked path belongs to, if any. */
  from?: string;
}

export function parseStatus(json: string): ProjectStatus {
  const start = json.indexOf('{');
  if (start < 0) throw new Error('varia status returned no JSON');
  return JSON.parse(json.slice(start)) as ProjectStatus;
}

const toPosix = (p: string) => p.replace(/\\/g, '/').replace(/\/+$/, '');
const dirname = (p: string) => {
  const i = p.lastIndexOf('/');
  return i < 0 ? '' : p.slice(0, i);
};
const basename = (p: string) => p.slice(p.lastIndexOf('/') + 1);
const inside = (path: string, dir: string) =>
  path === dir || path.startsWith(dir + '/');

/** Whether a variant lives in a folder named after it (`checkout/v1/`). */
export function variantFolder(variant: VariantInfo): string | undefined {
  const dir = dirname(toPosix(variant.path));
  return basename(dir) === variant.id ? dir : undefined;
}

/**
 * Which feature (and variant) a path relative to the project root belongs to:
 * a variant file or folder first, then the feature's folder.
 */
export function resolveTarget(
  status: ProjectStatus,
  relativePath: string,
): Target | undefined {
  const path = toPosix(relativePath);
  for (const feature of status.features) {
    for (const variant of feature.variants) {
      const folder = variantFolder(variant);
      if (toPosix(variant.path) === path || (folder && inside(path, folder))) {
        return { feature: feature.id, from: variant.id };
      }
    }
  }
  for (const feature of status.features) {
    const featureFile = toPosix(feature.path);
    if (path === featureFile || inside(path, dirname(featureFile))) {
      return { feature: feature.id };
    }
  }
  return undefined;
}

/** Natural order so that v2 < v10. */
export function naturalCompare(a: string, b: string): number {
  return a.localeCompare(b, undefined, { numeric: true });
}

/** Next id after the highest numbered one: v1, v2 → v3. */
export function nextId(ids: string[]): string {
  let highest = 0;
  let prefix = 'v';
  for (const id of ids) {
    const match = /^(.*?)(\d+)$/.exec(id);
    if (!match) continue;
    const n = Number(match[2]);
    if (n >= highest) {
      highest = n;
      prefix = match[1];
    }
  }
  return `${prefix}${highest + 1}`;
}

export function newestVariant(feature: FeatureInfo): VariantInfo | undefined {
  return [...feature.variants].sort((a, b) => naturalCompare(a.id, b.id)).pop();
}

/** One-line summary shown next to a variant in the tree. */
export function describeVariant(variant: VariantInfo): string {
  return [
    variant.status,
    variant.isDefault ? 'default' : undefined,
    variant.flag ? `flag ${variant.flag}` : undefined,
    variant.minAppVersion ? `app ≥${variant.minAppVersion}` : undefined,
    variant.maxAppVersion ? `app <${variant.maxAppVersion}` : undefined,
    variant.owner ?? undefined,
    variant.ticket ?? undefined,
    variant.expired ? `expired ${variant.expires}` : undefined,
    variant.inRelease === false ? 'not in release' : undefined,
  ]
    .filter(Boolean)
    .join(' · ');
}

/** The class declared at or before [offset] of a Dart [source]. */
export function classAtOffset(source: string, offset: number): string | undefined {
  const pattern =
    /(?:^|\n)[ \t]*(?:(?:abstract|base|final|sealed|interface|mixin)\s+)*class\s+([A-Za-z_]\w*)/g;
  let found: string | undefined;
  for (const match of source.matchAll(pattern)) {
    if ((match.index ?? 0) > offset) break;
    found = match[1];
  }
  return found;
}

/** `checkout_page` for `CheckoutPage`. */
export function snakeCase(name: string): string {
  return name
    .replace(/([a-z0-9])([A-Z])/g, '$1_$2')
    .replace(/([A-Z])([A-Z][a-z])/g, '$1_$2')
    .toLowerCase();
}

export function describeEnvironments(feature: FeatureInfo): string {
  return Object.entries(feature.environments)
    .map(([env, pin]) => `${env}=${pin}`)
    .join('  ');
}

/** Environments that pin this variant. */
export function pinnedIn(feature: FeatureInfo, variantId: string): string[] {
  return Object.entries(feature.environments)
    .filter(([, pin]) => pin === variantId)
    .map(([env]) => env);
}

// eslint-disable-next-line no-control-regex
const ansi = /\x1b\[[0-9;]*m/g;

/** Paths reported as `created <path>` by the CLI. */
export function createdPaths(output: string): string[] {
  return output
    .replace(ansi, '')
    .split('\n')
    .map((line) => /^created\s+(.+)$/.exec(line.trim())?.[1])
    .filter((p): p is string => Boolean(p));
}

export function stripAnsi(text: string): string {
  return text.replace(ansi, '');
}

/** Splits the `varia.command` setting into executable + args. */
export function splitCommand(command: string): string[] {
  return command.match(/"[^"]*"|'[^']*'|\S+/g)?.map((part) =>
    part.replace(/^["']|["']$/g, ''),
  ) ?? [];
}

// ---------------------------------------------------------------------------
// Running app (ext.varia.* service extensions)

export interface RuntimeVariant {
  id: string;
  status: VariantStatus;
  flag: string | null;
  isDefault: boolean;
}

export interface RuntimeFeature {
  id: string;
  description: string | null;
  active: string | null;
  reason: 'override' | 'environment' | 'flag' | 'fallback';
  trace: string[];
  override: string | null;
  variants: RuntimeVariant[];
}

export interface RuntimeFlag {
  name: string;
  value: boolean;
  source: 'override' | 'provider' | 'environment' | 'none';
  override: boolean | null;
}

export interface RuntimeState {
  attached: boolean;
  environment: string;
  appVersion: string | null;
  features: RuntimeFeature[];
  flags: RuntimeFlag[];
  issues: string[];
}

/** Reads the body of a `callService` response (extra VM fields ignored). */
export function parseRuntimeState(body: unknown): RuntimeState | undefined {
  if (!body || typeof body !== 'object') return undefined;
  const state = body as Partial<RuntimeState>;
  if (!state.attached || !Array.isArray(state.features)) return undefined;
  return {
    attached: true,
    environment: state.environment ?? '?',
    appVersion: state.appVersion ?? null,
    features: state.features,
    flags: state.flags ?? [],
    issues: state.issues ?? [],
  };
}

export function describeRuntimeFeature(feature: RuntimeFeature): string {
  const active = feature.active ?? 'off';
  return feature.override != null ? `${active} · override` : `${active} · ${feature.reason}`;
}

export function describeRuntimeFlag(flag: RuntimeFlag): string {
  return `${flag.value ? 'on' : 'off'} · ${flag.source}`;
}

export interface Choice {
  label: string;
  description?: string;
  /** Value sent to the app: '' clears the override. */
  value: string;
  picked: boolean;
}

/** Quick pick entries to override a feature in the running app. */
export function variantChoices(feature: RuntimeFeature): Choice[] {
  return [
    { label: 'auto', description: 'no override', value: '', picked: feature.override == null },
    ...feature.variants.map((v) => ({
      label: v.id,
      description: [v.status, v.isDefault ? 'default' : '', v.flag ? `flag ${v.flag}` : '']
        .filter(Boolean)
        .join(' · '),
      value: v.id,
      picked: feature.override === v.id,
    })),
    { label: 'off', description: 'turn the feature off', value: 'off', picked: feature.override === 'off' },
  ];
}

export function flagChoices(flag: RuntimeFlag): Choice[] {
  return [
    { label: 'auto', description: 'no override', value: '', picked: flag.override == null },
    { label: 'on', value: 'true', picked: flag.override === true },
    { label: 'off', value: 'false', picked: flag.override === false },
  ];
}
