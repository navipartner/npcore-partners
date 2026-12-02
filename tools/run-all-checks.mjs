import { spawnSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const NPM = process.platform === 'win32' ? 'npm.cmd' : 'npm';

const explicitMode = process.env.NPR_FEATURE_MODE?.toLowerCase();
if (explicitMode && explicitMode !== 'off' && explicitMode !== 'on') {
  console.error(`Invalid NPR_FEATURE_MODE="${process.env.NPR_FEATURE_MODE}". Expected "off" or "on".`);
  process.exit(1);
}
const modes = explicitMode ? [explicitMode] : ['off', 'on'];

const steps = [
  { label: 'POS Action JS and feature checks', args: ['run', 'pos:check'], env: {} },
];

for (const mode of modes) {
  for (const script of [
    'test:action-unit',
    'test:action-integration',
    'test:playwright',
    'test:backend',
  ]) {
    steps.push({
      label: `${script} (NPR_FEATURE_MODE=${mode})`,
      args: ['run', script],
      env: { NPR_FEATURE_MODE: mode },
    });
  }
}

for (const step of steps) {
  console.log(`\n=== ${step.label} ===`);
  const res = spawnSync(NPM, step.args, {
    cwd: REPO_ROOT,
    env: { ...process.env, ...step.env },
    stdio: 'inherit',
    shell: process.platform === 'win32',
  });
  if (res.error) {
    console.error(res.error);
  }
  if (res.status !== 0) {
    process.exit(res.status ?? 1);
  }
}
