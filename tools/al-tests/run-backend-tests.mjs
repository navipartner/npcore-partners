import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { readBcVersions } from './read-bc-versions.mjs';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const BASELINE_PATH = path.join(REPO_ROOT, 'backend-tests', 'al-runner-baseline.json');

const args = process.argv.slice(2);
const updateBaseline = args.includes('--update-baseline');
const featureMode = (process.env.NPR_FEATURE_MODE || 'off').toLowerCase();
if (featureMode !== 'off' && featureMode !== 'on') {
  console.error(`Invalid NPR_FEATURE_MODE="${featureMode}". Expected "off" or "on".`);
  process.exit(1);
}

// Dedicated al-runner PR CI test runners (keeps protected real-BC runners 85185/85187 untouched).
const testRunnerId = featureMode === 'on' ? '85664' : '85663';
const appJson = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'Application/app.json'), 'utf8'));
const bcVerParts = String(appJson.application ?? '27.0.0.0').split('.');
// Pass BC version (e.g. "27.5", "28.5", "29.0") so al-runner resolves a probed build whose
// Feature Key rows and platform artifact are measured in al-runner.
const defaultBcMajor = bcVerParts[0];
let defaultBcVersion = defaultBcMajor;
try {
  const matched = readBcVersions().find((entry) => entry.bc === defaultBcMajor);
  if (matched?.al_runner) defaultBcVersion = matched.al_runner;
} catch {
  // Fall back to Application/app.json major version.
}
const bcVersion = process.env.AL_RUNNER_BC_VERSION || defaultBcVersion;
const bcMajor = String(bcVersion).split('.')[0];

const outDir = path.join(REPO_ROOT, 'test-results', `backend-al-bc${bcVersion}-${featureMode}`);
fs.mkdirSync(outDir, { recursive: true });
const jsonOut = path.join(outDir, 'results.json');
const junitOut = path.join(outDir, 'junit.xml');
for (const f of [jsonOut, junitOut]) {
  if (fs.existsSync(f)) fs.unlinkSync(f);
}

/**
 * Normalizes dynamic values (GUIDs, timestamps, random numbers) out of test failure/refusal
 * messages so baseline matching catches genuine new regressions on already-baselined tests.
 */
function normalizeErrorSignature(raw) {
  return String(raw || '')
    .replace(/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/g, '<GUID>')
    .replace(/\b\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?Z?\b/g, '<DATETIME>')
    .replace(/\b[0-9a-f]{20}\b/g, '<HEX20>')
    .replace(
      /\b([A-Z0-9]{3}) > [0-9A-F]{3} \([0-9A-F]{8}\) (?:\d{2}\/\d{2}\/\d{2}|\d{4}-\d{2}-\d{2})\b/g,
      (_, orig) => `${orig === 'AGP' ? 'AGP' : '<HEX3>'} > <HEX3> (<HEX8>) <DATE>`
    )
    .replace(/The time zone ID '[^']+'/g, "The time zone ID '<TZ>'")
    .replace(/\b[A-Z]{2,5}\d{5,}\b/g, '<CODE>')
    .replace(/\b\d{5,}\b/g, '<NUM>')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 260)
    .trim();
}

function matchesBaselineEntry(actualMsg, expectedEntry) {
  if (!expectedEntry) return false;
  if (typeof expectedEntry === 'string') {
    const actualNorm = normalizeErrorSignature(actualMsg);
    const expectedNorm = normalizeErrorSignature(expectedEntry);
    return Boolean(expectedNorm) && actualNorm === expectedNorm;
  }
  if (Array.isArray(expectedEntry)) {
    return expectedEntry.some((candidate) => matchesBaselineEntry(actualMsg, candidate));
  }
  return false;
}

function evalPreprocessorExpr(expr, activeSymbols) {
  const tokens = expr.match(/\(|\)|\b(?:and|or|not)\b|[A-Za-z0-9_]+/gi) ?? [];
  let pos = 0;
  function parseOr() {
    let val = parseAnd();
    while (pos < tokens.length && tokens[pos].toLowerCase() === 'or') {
      pos += 1;
      val = parseAnd() || val;
    }
    return val;
  }
  function parseAnd() {
    let val = parseNot();
    while (pos < tokens.length && tokens[pos].toLowerCase() === 'and') {
      pos += 1;
      val = parseNot() && val;
    }
    return val;
  }
  function parseNot() {
    if (pos < tokens.length && tokens[pos].toLowerCase() === 'not') {
      pos += 1;
      return !parseNot();
    }
    if (pos < tokens.length && tokens[pos] === '(') {
      pos += 1;
      const val = parseOr();
      if (pos < tokens.length && tokens[pos] === ')') pos += 1;
      return val;
    }
    if (pos < tokens.length) {
      const sym = tokens[pos++].toUpperCase();
      return activeSymbols.has(sym);
    }
    return false;
  }
  return parseOr();
}

function preprocessAlSource(rawText, activeSymbols) {
  const stack = [];
  const out = [];
  const isActive = () => stack.every((frame) => frame.active);
  for (const line of rawText.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (/^#if\b/i.test(trimmed)) {
      const parentActive = isActive();
      const cond = parentActive && evalPreprocessorExpr(trimmed.slice(3).trim(), activeSymbols);
      stack.push({ parentActive, matched: cond, active: cond });
      continue;
    }
    if (/^#elif\b/i.test(trimmed)) {
      const top = stack[stack.length - 1];
      if (top) {
        const cond = top.parentActive && !top.matched && evalPreprocessorExpr(trimmed.slice(5).trim(), activeSymbols);
        top.active = cond;
        if (cond) top.matched = true;
      }
      continue;
    }
    if (/^#else\b/i.test(trimmed)) {
      const top = stack[stack.length - 1];
      if (top) {
        top.active = top.parentActive && !top.matched;
        top.matched = true;
      }
      continue;
    }
    if (/^#endif\b/i.test(trimmed)) {
      stack.pop();
      continue;
    }
    if (isActive()) out.push(line);
  }
  return out.join('\n');
}

function discoverExpectedTests(testSrcDir, majorVersion) {
  const activeSymbols = new Set([`BC${majorVersion}`, `BC${majorVersion}00`]);
  const expectedByCodeunit = new Map();

  function walk(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const fullPath = path.join(dir, entry.name);
      if (entry.isDirectory()) {
        walk(fullPath);
        continue;
      }
      if (!entry.name.toLowerCase().endsWith('.al')) continue;
      const raw = fs.readFileSync(fullPath, 'utf8').replace(/^\uFEFF/, '');
      const preprocessed = preprocessAlSource(raw, activeSymbols);
      const clean = preprocessed.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
      const cuMatch = /\bcodeunit\s+(\d+)\b/i.exec(clean);
      if (!cuMatch || !/\bSubtype\s*=\s*Test\b/i.test(clean)) continue;
      const cuId = cuMatch[1];
      const testRe =
        /\[Test\]\s*(?:\[[^\]]+\]\s*)*(?:(?:internal|local)\s+)?procedure\s+(?:"([^"]+)"|(\w+))\s*\(/gi;
      let m;
      while ((m = testRe.exec(clean)) !== null) {
        const methodName = m[1] || m[2];
        if (!expectedByCodeunit.has(cuId)) expectedByCodeunit.set(cuId, []);
        expectedByCodeunit.get(cuId).push(`${cuId}.${methodName}`);
      }
    }
  }

  walk(testSrcDir);
  return expectedByCodeunit;
}

const extraArgs = args.filter((a) => a !== '--update-baseline');
const filterFlags = ['--codeunit', '--filter', '--test', '--test-exact', '--exclude-test', '--affected'];
const isFiltered = extraArgs.some((a) =>
  filterFlags.some((flag) => a === flag || a.startsWith(`${flag}=`))
);
if (updateBaseline && isFiltered) {
  console.error(
    '[backend-al-tests] Refusing to run --update-baseline with filter flags (--codeunit/--test/--filter/--exclude-test/--affected); run the full suite to update al-runner-baseline.json.'
  );
  process.exit(1);
}
function parseSeedValue(raw, label) {
  const s = String(raw).trim();
  if (!/^\d+$/.test(s)) {
    console.error(`[backend-al-tests] Invalid ${label}="${raw}". Expected an integer from 0 to 2147483647.`);
    process.exit(1);
  }
  const n = Number(s);
  if (!Number.isSafeInteger(n) || n < 0 || n > 2147483647) {
    console.error(`[backend-al-tests] Out-of-range ${label}="${raw}". Expected 0 to 2147483647.`);
    process.exit(1);
  }
  return String(n);
}

let hasSeedArg = false;
let effectiveSeed = null;
let seedSource = 'generated';
for (let i = 0; i < extraArgs.length; i += 1) {
  const a = extraArgs[i];
  if (a === '--seed') {
    hasSeedArg = true;
    if (i + 1 < extraArgs.length) {
      effectiveSeed = parseSeedValue(extraArgs[i + 1], '--seed');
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

const runnerArgs = [
  'test',
  path.join(REPO_ROOT, 'Application'),
  path.join(REPO_ROOT, 'backend-tests'),
  '--bc-version',
  bcVersion,
  '--test-data',
  '--test-runner',
  testRunnerId,
  ...(hasSeedArg ? [] : ['--seed', effectiveSeed]),
  '--output-json',
  jsonOut,
  '--junit',
  junitOut,
  ...extraArgs,
];

console.log(
  `[backend-al-tests] Running al-runner (BC ${bcVersion}, features=${featureMode}, runner=${testRunnerId}, seed=${effectiveSeed} [${seedSource}])...`
);
const res = spawnSync('al-runner', runnerArgs, { cwd: REPO_ROOT, stdio: 'inherit' });

if (
  res.error ||
  res.signal ||
  ![0, 1, 7].includes(res.status) ||
  !fs.existsSync(jsonOut)
) {
  console.error(
    `[backend-al-tests] Fatal al-runner exit (status=${res.status}, signal=${res.signal ?? 'none'}, error=${res.error?.message ?? 'none'}) or missing output JSON (${jsonOut}).`
  );
  process.exit(res.status || 1);
}

const report = JSON.parse(fs.readFileSync(jsonOut, 'utf8'));
const tests = report.tests ?? [];
const passed = tests.filter((t) => t.status === 'pass' || t.status === 'passed');
const failed = tests.filter((t) => t.status === 'fail' || t.status === 'failed');
const notRun = tests.filter(
  (t) =>
    t.status === 'error' ||
    t.status === 'not_run' ||
    t.status === 'notRun' ||
    t.status === 'skipped'
);

const testId = (t) => `${t.codeunitId ?? t.codeunit}.${t.method ?? t.name}`;
const testMsg = (t) => t.message || t.error || t.reason || '';

if (passed.length === 0) {
  console.error('[backend-al-tests] Zero tests passed! Failing check.');
  process.exit(1);
}

if (updateBaseline) {
  const existing = fs.existsSync(BASELINE_PATH)
    ? JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8'))
    : { description: '', runnerVersion: '', modes: {} };

  existing.description =
    'Known al-runner platform refusals (status=error) and environment-specific pre-existing failures tracked per feature mode (off/on) with optional bcOverrides per BC major version. Any NEW failure, changed error signature, or NEW refusal fails PR CI; real-BC container CI runs the full suite without this baseline.';
  existing.runnerVersion =
    report.runnerVersion || report.version || existing.runnerVersion || '3.0.0-alpha.14';
  existing.modes = existing.modes || {};

  const currentNotRun = Object.fromEntries(
    notRun
      .map((t) => [testId(t), normalizeErrorSignature(testMsg(t) || 'not run')])
      .sort(([a], [b]) => a.localeCompare(b))
  );
  const currentFailures = Object.fromEntries(
    failed
      .map((t) => [testId(t), normalizeErrorSignature(testMsg(t) || 'failed')])
      .sort(([a], [b]) => a.localeCompare(b))
  );

  if (bcMajor === defaultBcMajor) {
    existing.modes[featureMode] = {
      expectedMinimumPassed: Math.max(1, passed.length - 25),
      acceptedNotRun: currentNotRun,
      acceptedFailures: currentFailures,
    };
  } else {
    const baseMode = existing.modes[featureMode] ?? { acceptedNotRun: {}, acceptedFailures: {} };
    const extraNotRun = Object.fromEntries(
      Object.entries(currentNotRun).filter(
        ([id, sig]) => !matchesBaselineEntry(sig, baseMode.acceptedNotRun?.[id])
      )
    );
    const extraFailures = Object.fromEntries(
      Object.entries(currentFailures).filter(
        ([id, sig]) => !matchesBaselineEntry(sig, baseMode.acceptedFailures?.[id])
      )
    );
    existing.bcOverrides = existing.bcOverrides || {};
    existing.bcOverrides[bcMajor] = existing.bcOverrides[bcMajor] || {};
    existing.bcOverrides[bcMajor][featureMode] = {
      ...(Object.keys(extraNotRun).length > 0 ? { acceptedNotRun: extraNotRun } : {}),
      ...(Object.keys(extraFailures).length > 0 ? { acceptedFailures: extraFailures } : {}),
    };
  }

  fs.writeFileSync(BASELINE_PATH, JSON.stringify(existing, null, 2) + '\n', 'utf8');
  console.log(
    `[backend-al-tests] Updated ${path.relative(REPO_ROOT, BASELINE_PATH)} for BC ${bcVersion} (major ${bcMajor}) mode=${featureMode}: ${passed.length} passed, ${failed.length} baselined failures, ${notRun.length} baselined not-run.`
  );
  process.exit(0);
}

const baselineDoc = fs.existsSync(BASELINE_PATH)
  ? JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8'))
  : null;
const baseline = baselineDoc?.modes?.[featureMode] ?? null;
const bcOverride = baselineDoc?.bcOverrides?.[bcMajor]?.[featureMode] ?? null;

const acceptedFailures = {
  ...(baseline?.acceptedFailures ?? {}),
  ...(bcOverride?.acceptedFailures ?? {}),
};
const acceptedNotRun = {
  ...(baseline?.acceptedNotRun ?? {}),
  ...(bcOverride?.acceptedNotRun ?? {}),
};

const newFailures = failed.filter((t) => !matchesBaselineEntry(testMsg(t), acceptedFailures[testId(t)]));
const newNotRun = notRun.filter((t) => !matchesBaselineEntry(testMsg(t), acceptedNotRun[testId(t)]));

const reportedSeed = report.seed ?? effectiveSeed;
console.log(
  `[backend-al-tests] Summary (BC ${bcVersion}, features=${featureMode}, seed=${reportedSeed}): ${passed.length} passed, ${failed.length} failed (${newFailures.length} new/changed), ${notRun.length} not run (${newNotRun.length} new/changed). Reports: ${path.relative(REPO_ROOT, jsonOut)}, ${path.relative(REPO_ROOT, junitOut)}`
);

if (!isFiltered && baseline) {
  const passedIds = new Set(passed.map(testId));
  const staleFailures = Object.keys(acceptedFailures).filter((id) => passedIds.has(id));
  const staleNotRun = Object.keys(acceptedNotRun).filter((id) => passedIds.has(id));
  if (staleFailures.length > 0 || staleNotRun.length > 0) {
    console.log(
      `[backend-al-tests] Note: ${staleFailures.length} baselined failures and ${staleNotRun.length} baselined not-run tests passed on this run (candidates to prune from al-runner-baseline.json).`
    );
  }
}

const formatRawMsg = (t) => String(testMsg(t) || '').replace(/\s+/g, ' ').trim();

if (newFailures.length > 0) {
  console.error('\nNew or changed AL test failures (not matching baseline signature):');
  for (const t of newFailures.slice(0, 40)) {
    const id = testId(t);
    const expected = acceptedFailures[id];
    console.error(`  ${id}: ${formatRawMsg(t)}`);
    if (expected) {
      console.error(`    expected baseline: ${JSON.stringify(expected)}`);
    }
  }
}

if (newNotRun.length > 0) {
  console.error('\nNew or changed al-runner refusals / not-run tests (not matching baseline signature):');
  for (const t of newNotRun.slice(0, 40)) {
    const id = testId(t);
    const expected = acceptedNotRun[id];
    console.error(`  ${id}: ${formatRawMsg(t)}`);
    if (expected) {
      console.error(`    expected baseline: ${JSON.stringify(expected)}`);
    }
  }
}

// When running unfiltered, verify every source-defined [Test] ran (catches silent OnRun skips
// or dropped codeunits that would otherwise hide inside expectedMinimumPassed slack).
let missingTests = [];
let missingCodeunits = [];
if (!isFiltered) {
  const ranIds = new Set(tests.map(testId));
  const expectedByCodeunit = discoverExpectedTests(path.join(REPO_ROOT, 'backend-tests', 'src'), bcMajor);
  for (const [cuId, ids] of expectedByCodeunit.entries()) {
    const missingInCu = ids.filter((id) => !ranIds.has(id));
    if (missingInCu.length === ids.length) {
      missingCodeunits.push({ cuId, count: ids.length });
    }
    for (const id of missingInCu) {
      missingTests.push(id);
    }
  }
}

if (missingTests.length > 0) {
  console.error(
    `\n[backend-al-tests] Missing ${missingTests.length} source-defined test(s) from al-runner output (${missingCodeunits.length} entire codeunit(s) absent — e.g. OnRun error):`
  );
  for (const cu of missingCodeunits.slice(0, 20)) {
    console.error(`  Codeunit ${cu.cuId}: 0/${cu.count} tests ran`);
  }
  for (const id of missingTests.slice(0, 40)) {
    console.error(`  missing: ${id}`);
  }
  process.exit(1);
}

// Secondary sanity guard on minimum passing count.
if (!isFiltered && baseline?.expectedMinimumPassed && passed.length < baseline.expectedMinimumPassed) {
  console.error(
    `Passed count (${passed.length}) dropped below expectedMinimumPassed (${baseline.expectedMinimumPassed}).`
  );
  process.exit(1);
}

if (newFailures.length > 0 || newNotRun.length > 0) {
  const firstProblem = newFailures[0] || newNotRun[0];
  if (firstProblem) {
    const cu = firstProblem.codeunitId ?? firstProblem.codeunit;
    const method = firstProblem.method ?? firstProblem.name;
    console.error(
      `\n[backend-al-tests] Debug first failure/refusal with:\n  al-runner test Application backend-tests --bc-version ${bcVersion} --test-data --test-runner ${testRunnerId} --seed ${reportedSeed} --explain Codeunit${cu}.${method}`
    );
  }
  process.exit(1);
}
