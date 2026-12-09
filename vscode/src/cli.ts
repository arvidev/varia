import { execFile } from 'node:child_process';

import { splitCommand } from './model';

export interface CliResult {
  code: number;
  output: string;
}

/** Runs the varia CLI in [cwd]. Never rejects: failures come back as code. */
export function runCli(
  command: string,
  args: string[],
  cwd: string,
): Promise<CliResult> {
  const [executable, ...base] = splitCommand(command);
  return new Promise((resolve) => {
    execFile(
      executable,
      [...base, ...args],
      { cwd, maxBuffer: 10 * 1024 * 1024, env: { ...process.env, NO_COLOR: '1' } },
      (error, stdout, stderr) => {
        const code =
          error == null ? 0 : typeof error.code === 'number' ? error.code : 1;
        resolve({ code, output: `${stdout}${stderr}` });
      },
    );
  });
}
