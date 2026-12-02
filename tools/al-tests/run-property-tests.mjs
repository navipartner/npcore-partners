import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { readLatestBcVersion } from './read-bc-versions.mjs';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

const args = process.argv.slice(2);
const featureMode = (process.env.NPR_FEATURE_MODE || 'off').toLowerCase();
if (featureMode !== 'off' && featureMode !== 'on') {
  console.error(`Invalid NPR_FEATURE_MODE="${featureMode}". Expected "off" or "on".`);
  process.exit(1);
}

// Dedicated al-runner property test runners inside property-tests/ (87001=off, 87002=on).
const testRunnerId = featureMode === 'on' ? '87002' : '87001';
let defaultBcVersion;
try {
  defaultBcVersion = readLatestBcVersion();
} catch {
  const appJson = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'Application/app.json'), 'utf8'));
  defaultBcVersion = String(appJson.application ?? '27.0.0.0').split('.')[0];
}
const bcVersion = process.env.AL_RUNNER_BC_VERSION || defaultBcVersion;

const outDir = path.join(REPO_ROOT, 'test-results', `property-al-${featureMode}`);
fs.mkdirSync(outDir, { recursive: true });
const jsonOut = path.join(outDir, 'results.json');
const junitOut = path.join(outDir, 'junit.xml');
for (const f of [jsonOut, junitOut]) {
  if (fs.existsSync(f)) fs.unlinkSync(f);
}

function parseSeedValue(raw, label) {
  const s = String(raw).trim();
  if (!/^\d+$/.test(s)) {
    console.error(`[property-al-tests] Invalid ${label}="${raw}". Expected an integer from 0 to 2147483647.`);
    process.exit(1);
  }
  const n = Number(s);
  if (!Number.isSafeInteger(n) || n < 0 || n > 2147483647) {
    console.error(`[property-al-tests] Out-of-range ${label}="${raw}". Expected 0 to 2147483647.`);
    process.exit(1);
  }
  return String(n);
}

let hasSeedArg = false;
let effectiveSeed = null;
let seedSource = 'generated';
for (let i = 0; i < args.length; i += 1) {
  const a = args[i];
  if (a === '--seed') {
    hasSeedArg = true;
    if (i + 1 < args.length) {
      effectiveSeed = parseSeedValue(args[i + 1], '--seed');
      seedSource = 'cli';
    }
    break;
  }
  if (a.startsWith('--seed=')) {
    hasSeedArg = true;
    effectiveSeed = parseSeedValue(a.slice('--seed='.length), '--seed');
    seedSource = 'cli';
    break;
  }
}
if (!hasSeedArg) {
  const envSeed = process.env.AL_RUNNER_SEED || process.env.ALRUNNER_SEED;
  if (envSeed !== undefined && envSeed !== '') {
    effectiveSeed = parseSeedValue(envSeed, 'AL_RUNNER_SEED');
    seedSource = 'env';
  } else {
    effectiveSeed = String(crypto.randomInt(0, 2147483648));
    seedSource = 'generated';
  }
}

const hasTimeoutArg = args.some(
  (a) => a === '--test-timeout-secs' || a.startsWith('--test-timeout-secs=')
);

const runnerArgs = [
  'test',
  path.join(REPO_ROOT, 'Application'),
  path.join(REPO_ROOT, 'property-tests'),
  '--bc-version',
  bcVersion,
  '--test-data',
  '--test-runner',
  testRunnerId,
  ...(hasSeedArg ? [] : ['--seed', effectiveSeed]),
  ...(hasTimeoutArg ? [] : ['--test-timeout-secs', '120']),
  '--output-json',
  jsonOut,
  '--junit',
  junitOut,
  ...args,
];

console.log(
  `[property-al-tests] Running al-runner (BC ${bcVersion}, features=${featureMode}, runner=${testRunnerId}, seed=${effectiveSeed} [${seedSource}])...`
);
const res = spawnSync('al-runner', runnerArgs, { cwd: REPO_ROOT, stdio: 'inherit' });

if (
  res.error ||
  res.signal ||
  ![0, 1, 7, 8].includes(res.status) ||
  !fs.existsSync(jsonOut)
) {
  console.error(
    `[property-al-tests] Fatal al-runner exit (status=${res.status}, signal=${res.signal ?? 'none'}, error=${res.error?.message ?? 'none'}) or missing output JSON (${jsonOut}).`
  );
  process.exit(res.status || 1);
}

const report = JSON.parse(fs.readFileSync(jsonOut, 'utf8'));
const tests = report.tests ?? [];
const isPassed = (t) => t.status === 'pass' || t.status === 'passed';
const isFailed = (t) => t.status === 'fail' || t.status === 'failed';
const passed = tests.filter(isPassed);
const failed = tests.filter(isFailed);
const notRun = tests.filter((t) => !isPassed(t) && !isFailed(t));

const testId = (t) => `${t.codeunitId ?? t.codeunit}.${t.method ?? t.name}`;
const testMsg = (t) => t.message || t.error || t.reason || '';
const reportedSeed = report.seed ?? effectiveSeed;

console.log(
  `[property-al-tests] Summary (features=${featureMode}, seed=${reportedSeed}): ${passed.length} passed, ${failed.length} failed, ${notRun.length} not run. Reports: ${path.relative(REPO_ROOT, jsonOut)}, ${path.relative(REPO_ROOT, junitOut)}`
);

if (passed.length === 0) {
  console.error('[property-al-tests] Zero property tests passed! Failing check.');
  process.exit(1);
}

if (failed.length > 0) {
  console.error('\nProperty test invariant failures:');
  for (const t of failed) {
    console.error(`  ${testId(t)}: ${testMsg(t)}`);
  }
}

if (notRun.length > 0) {
  console.error('\nProperty tests that did not run (refused / timed out):');
  for (const t of notRun) {
    console.error(`  ${testId(t)} [${t.status ?? 'unknown'}]: ${testMsg(t)}`);
  }
}

if (failed.length > 0 || notRun.length > 0) {
  const firstProblem = failed[0] || notRun[0];
  if (firstProblem) {
    const cu = firstProblem.codeunitId ?? firstProblem.codeunit;
    const method = firstProblem.method ?? firstProblem.name;
    console.error(
      `\n[property-al-tests] Replay & debug first failure with:\n  al-runner test Application property-tests --bc-version ${bcVersion} --test-data --test-runner ${testRunnerId} --seed ${reportedSeed} --explain Codeunit${cu}.${method}`
    );
  }
  process.exit(1);
}

if (res.status !== 0) {
  console.error(
    `[property-al-tests] al-runner exited with status ${res.status} despite no failed/not-run entries in JSON report.`
  );
  process.exit(res.status || 1);
}
