import * as vscode from 'vscode';

import { RuntimeState, parseRuntimeState } from './model';

const getState = 'ext.varia.getState';

/**
 * Talks to running Dart/Flutter apps through the debug adapter's
 * `callService` request, using the `ext.varia.*` service extensions that
 * `varia_flutter` registers in debug builds.
 */
export class RuntimeConnection implements vscode.Disposable {
  /** Debug session id → isolate that registered ext.varia.getState. */
  private readonly isolates = new Map<string, string>();
  private readonly disposables: vscode.Disposable[] = [];
  private readonly changed = new vscode.EventEmitter<void>();
  readonly onDidChange = this.changed.event;
  state: RuntimeState | undefined;
  private lastJson = '';
  private timer: NodeJS.Timeout | undefined;

  constructor() {
    this.disposables.push(
      vscode.debug.onDidReceiveDebugSessionCustomEvent((e) => {
        if (e.event === 'dart.serviceExtensionAdded' && e.body?.extensionRPC === getState) {
          this.isolates.set(e.session.id, e.body.isolateId as string);
          void this.refresh();
        }
      }),
      vscode.debug.onDidStartDebugSession(() => this.schedule()),
      vscode.debug.onDidTerminateDebugSession((session) => {
        this.isolates.delete(session.id);
        void this.refresh();
      }),
      vscode.debug.onDidChangeActiveDebugSession(() => void this.refresh()),
    );
    this.schedule();
  }

  private schedule(): void {
    clearInterval(this.timer);
    this.timer = setInterval(() => void this.refresh(), 2000);
    void this.refresh();
  }

  private session(): vscode.DebugSession | undefined {
    const session = vscode.debug.activeDebugSession;
    return session && session.type === 'dart' ? session : undefined;
  }

  async refresh(): Promise<void> {
    const session = this.session();
    const state = session ? await this.call(session, getState, {}) : undefined;
    this.apply(state);
  }

  async setVariant(feature: string, variant: string): Promise<void> {
    await this.mutate('ext.varia.setVariantOverride', { feature, variant });
  }

  async setFlag(flag: string, value: string): Promise<void> {
    await this.mutate('ext.varia.setFlagOverride', { flag, value });
  }

  async clear(): Promise<void> {
    await this.mutate('ext.varia.clearOverrides', {});
  }

  private async mutate(method: string, params: Record<string, string>): Promise<void> {
    const session = this.session();
    if (!session) return;
    this.apply(await this.call(session, method, params));
  }

  private apply(state: RuntimeState | undefined): void {
    const json = JSON.stringify(state ?? null);
    if (json === this.lastJson) return;
    this.lastJson = json;
    this.state = state;
    this.changed.fire();
  }

  private async call(
    session: vscode.DebugSession,
    method: string,
    params: Record<string, string>,
  ): Promise<RuntimeState | undefined> {
    const isolateId = this.isolates.get(session.id) ?? (await this.findIsolate(session));
    if (!isolateId) return undefined;
    try {
      const body = await session.customRequest('callService', {
        method,
        params: { isolateId, ...params },
      });
      return parseRuntimeState(body);
    } catch {
      this.isolates.delete(session.id); // isolate restarted or app gone
      return undefined;
    }
  }

  /** The extension was activated after the app started: ask every isolate. */
  private async findIsolate(session: vscode.DebugSession): Promise<string | undefined> {
    try {
      const vm = await session.customRequest('callService', { method: 'getVM', params: {} });
      for (const isolate of (vm?.isolates ?? []) as { id: string }[]) {
        try {
          const body = await session.customRequest('callService', {
            method: getState,
            params: { isolateId: isolate.id },
          });
          if (parseRuntimeState(body)) {
            this.isolates.set(session.id, isolate.id);
            return isolate.id;
          }
        } catch {
          // Not this isolate.
        }
      }
    } catch {
      // Not a Dart VM session (yet).
    }
    return undefined;
  }

  dispose(): void {
    clearInterval(this.timer);
    this.changed.dispose();
    for (const d of this.disposables) d.dispose();
  }
}
