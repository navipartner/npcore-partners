import fs from 'node:fs';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import {
  startFullPosBridge,
  ensureDragonglassAssets,
  prepareRapidStartManifest,
  discoverConfigCatFlags,
  isAlRunnerCacheWarm,
  resolveAlRunnerSeed,
} from '@npcore/frontend-shared/al-runner-bridge';
import { getFeatureMode } from '@npcore/frontend-shared/workflow-runtime';

const THIS_DIR = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(THIS_DIR, '../..');

function findPlaywrightBin() {
  for (const c of [
    path.join(REPO_ROOT, 'node_modules', '.bin', 'playwright'),
    path.join(THIS_DIR, 'node_modules', '.bin', 'playwright'),
  ]) {
    if (fs.existsSync(c)) return c;
  }
  return 'playwright';
}

function readRssMb(pid) {
  try {
    const status = fs.readFileSync(`/proc/${pid}/status`, 'utf8');
    const m = status.match(/^VmRSS:\s+(\d+)\s+kB/m);
    return m ? Math.round(Number(m[1]) / 1024) : 0;
  } catch {
    return 0;
  }
}

function collectSpecs(suites, fileMap, testUnits) {
  for (const s of suites ?? []) {
    for (const spec of s.specs ?? []) {
      const file = spec.file || s.file;
      if (!file) continue;
      const cur = fileMap.get(file) ?? { active: 0, skipped: 0 };
      let specActive = 0;
      for (const t of spec.tests ?? []) {
        if (t.expectedStatus === 'skipped') cur.skipped += 1;
        else {
          cur.active += 1;
          specActive += 1;
        }
      }
      fileMap.set(file, cur);
      if (specActive > 0 && spec.line) {
        testUnits.push({
          files: [`${path.join('e2e', file)}:${spec.line}`],
          active: specActive,
          skipped: 0,
        });
      }
    }
    if (s.suites) collectSpecs(s.suites, fileMap, testUnits);
  }
}

function stripPositionalSpecArgs(extraArgs) {
  const flagsOnly = [];
  const flagsWithValue = new Set([
    '-g',
    '--grep',
    '--grep-invert',
    '--project',
    '--retries',
    '--timeout',
    '--max-failures',
    '--repeat-each',
    '--workers',
    '-j',
    '--config',
    '-c',
    '--reporter',
    '--output',
  ]);
  for (let i = 0; i < extraArgs.length; i += 1) {
    const a = extraArgs[i];
    if (a.startsWith('-')) {
      flagsOnly.push(a);
      if (flagsWithValue.has(a) && i + 1 < extraArgs.length) {
        flagsOnly.push(extraArgs[++i]);
      }
    }
  }
  return flagsOnly;
}

function discoverSpecWorkQueue(pwBin, extraArgs, requestedWorkers) {
  const res = spawnSync(
    pwBin,
    ['test', '--list', '--reporter=json', ...extraArgs],
    {
      cwd: THIS_DIR,
      env: { ...process.env, E2E_URL: 'http://127.0.0.1:8787' },
      encoding: 'utf8',
      maxBuffer: 16 * 1024 * 1024,
    }
  );
  if (res.status !== 0 || !res.stdout) return null;
  try {
    const parsed = JSON.parse(res.stdout);
    const fileMap = new Map();
    const testUnits = [];
    collectSpecs(parsed.suites, fileMap, testUnits);
    const activeFiles = [];
    for (const [file, counts] of fileMap.entries()) {
      if (counts.active > 0) {
        activeFiles.push({
          files: [path.join('e2e', file)],
          active: counts.active,
          skipped: counts.skipped,
        });
      }
    }
    // Whenever running with multiple workers, shard per individual test (`file.spec.ts:<line>`)
    // so multi-test spec files (e.g. desktop-editable-button-2 with 3 x 13s tests) spread across workers.
    if (requestedWorkers > 1 && testUnits.length > 1) {
      // Schedule slower UI-heavy specs first (Editor/hardwareConnector/sale ~12-14s) and fast API-backed
      // specs last (pos-core-lifecycle ~4-5s) to minimize tail latency across workers.
      const weight = (u) => (u.files[0].includes('pos-core-lifecycle') ? 1 : 2);
      testUnits.sort((a, b) => weight(b) - weight(a) || a.files[0].localeCompare(b.files[0]));
      return testUnits;
    }
    // Longest-processing-time-first ordering keeps parallel bridges balanced.
    activeFiles.sort((a, b) => b.active - a.active || a.files[0].localeCompare(b.files[0]));
    return activeFiles;
  } catch {
    return null;
  }
}

function runPlaywrightUnit(pwBin, { bridge, workerId, batchIndex, blobDir, files, extraArgs }) {
  return new Promise((resolve) => {
    const t0 = Date.now();
    // Distinct output directory per batch prevents subsequent batches from deleting earlier traces/videos.
    const outDir = path.join(THIS_DIR, 'test-results', `worker-${workerId}-batch-${batchIndex}`);
    const args = [
      'test',
      ...files,
      '--reporter=list,blob',
      `--output=${outDir}`,
      ...extraArgs,
    ];
    const child = spawn(pwBin, args, {
      cwd: THIS_DIR,
      env: {
        ...process.env,
        E2E_URL: bridge.baseUrl,
        PLAYWRIGHT_HTML_OPEN: 'never',
        PLAYWRIGHT_BLOB_OUTPUT_DIR: blobDir,
        PLAYWRIGHT_BLOB_OUTPUT_NAME: `report-w${workerId}-b${batchIndex}.zip`,
      },
      stdio: ['ignore', 'pipe', 'pipe'],
    });

    const prefix = `[pw-worker-${workerId}]`;
    const forward = (stream, target) => {
      let buf = '';
      stream.on('data', (chunk) => {
        buf += chunk.toString('utf8');
        const lines = buf.split(/\r?\n/);
        buf = lines.pop() ?? '';
        for (const line of lines) {
          if (line.trim()) target.write(`${prefix} ${line}\n`);
        }
      });
      stream.on('end', () => {
        if (buf.trim()) target.write(`${prefix} ${buf}\n`);
      });
    };
    forward(child.stdout, process.stdout);
    forward(child.stderr, process.stderr);

    child.on('exit', (code) => {
      resolve({
        code: code ?? 1,
        ms: Date.now() - t0,
        files,
        outDir,
        alRunnerSeed: bridge.alRunnerSeed,
      });
    });
  });
}

function runDirectPlaywright(pwBin, extraArgs, featureMode) {
  const childEnv = { ...process.env };
  if (!process.env.E2E_URL) {
    const { seed, source } = resolveAlRunnerSeed();
    childEnv.AL_RUNNER_SEED = String(seed);
    console.log(
      `[playwright] Running against local al-runner bridge (features=${featureMode}, alRunnerSeed=${seed} [${source}])`
    );
  }
  const res = spawnSync(pwBin, ['test', ...extraArgs], {
    cwd: THIS_DIR,
    env: childEnv,
    stdio: 'inherit',
  });
  process.exit(res.status ?? 1);
}

async function main() {
  const pwBin = findPlaywrightBin();
  const extraArgs = process.argv.slice(2);
  const requestedWorkers = Math.max(1, Number(process.env.PLAYWRIGHT_WORKERS || 1));
  const hasExplicitShard = extraArgs.some((a) => a === '--shard' || a.startsWith('--shard='));
  const featureMode = getFeatureMode();

  // Single-worker mode or external E2E_URL delegates directly to standard Playwright config.
  if (requestedWorkers <= 1 || process.env.E2E_URL || hasExplicitShard) {
    runDirectPlaywright(pwBin, extraArgs, featureMode);
  }

  const workQueue = discoverSpecWorkQueue(pwBin, extraArgs, requestedWorkers);
  const unitExtraArgs = stripPositionalSpecArgs(extraArgs);
  if (!workQueue || workQueue.length <= 1) {
    runDirectPlaywright(pwBin, extraArgs, featureMode);
  }

  const activeWorkCount = workQueue.filter((w) => w.active > 0).length;
  const workerCount = Math.min(requestedWorkers, Math.max(1, activeWorkCount));
  const totalStart = Date.now();

  console.log(
    `[playwright-pool] Starting ${workerCount} parallel al-runner bridges (features=${featureMode}, workUnits=${activeWorkCount})...`
  );

  // Pre-warm shared caches once so parallel bridge startups do not race on downloads or XML parsing.
  await Promise.all([
    ensureDragonglassAssets(),
    prepareRapidStartManifest(),
    discoverConfigCatFlags(),
  ]);

  const blobDir = path.join(THIS_DIR, 'blob-report');
  const testResultsDir = path.join(THIS_DIR, 'test-results');
  const htmlReportDir = path.join(THIS_DIR, 'playwright-report');
  fs.rmSync(blobDir, { recursive: true, force: true });
  fs.rmSync(testResultsDir, { recursive: true, force: true });
  fs.rmSync(htmlReportDir, { recursive: true, force: true });
  fs.mkdirSync(blobDir, { recursive: true });

  const bridges = [];
  const stopAll = async () => {
    await Promise.allSettled(bridges.map((b) => b.stop()));
  };

  let shuttingDown = false;
  const onSignal = async () => {
    if (shuttingDown) return;
    shuttingDown = true;
    await stopAll();
    process.exit(130);
  };
  process.on('SIGINT', onSignal);
  process.on('SIGTERM', onSignal);

  let exitCode = 0;
  try {
    const startBridge = async (idx) => {
      const b = await startFullPosBridge({ port: 0, hwcPort: 0, featureMode });
      bridges.push(b);
      console.log(
        `[playwright-pool] Bridge ${idx + 1}/${workerCount} ready at ${b.baseUrl} (hwc=${b.hwcPort}, pid=${b.pid}, alRunnerSeed=${b.alRunnerSeed} [${b.alRunnerSeedSource}], rss=${readRssMb(b.pid)}MB, seeded in ${b.ready.elapsedMs}ms)`
      );
      return b;
    };

    let nextIdx = 0;
    const results = [];
    let peakRssMb = 0;

    const updatePeakRss = () => {
      const currentRss = bridges.reduce((sum, b) => sum + readRssMb(b.pid), 0);
      if (currentRss > peakRssMb) peakRssMb = currentRss;
    };

    const runWorkerLoop = async (bridge, workerId) => {
      let ranOnWorker = 0;
      while (true) {
        const current = nextIdx;
        if (current >= workQueue.length) break;
        nextIdx += 1;
        const item = workQueue[current];
        // Reset AL bridge DB state between spec units so legacy specs never inherit mutations.
        if (ranOnWorker > 0) {
          await bridge.reset();
        }
        ranOnWorker += 1;
        const r = await runPlaywrightUnit(pwBin, {
          bridge,
          workerId,
          batchIndex: current + 1,
          blobDir,
          files: item.files,
          extraArgs: unitExtraArgs,
        });
        updatePeakRss();
        results.push({ workerId, ...r });
        if (r.code !== 0) {
          exitCode = 1;
        }
      }
    };

    const startAndRunWorker = async (idx) => {
      const b = await startBridge(idx);
      updatePeakRss();
      await runWorkerLoop(b, idx + 1);
    };

    // Start each worker and pull from workQueue immediately when its bridge is ready (no global barrier).
    if (workerCount > 1 && !isAlRunnerCacheWarm()) {
      console.log(
        '[playwright-pool] Cold al-runner cache detected; starting Bridge 1 serially to populate downloads/compile cache before launching remaining bridges...'
      );
      const first = await startBridge(0);
      updatePeakRss();
      await Promise.all([
        runWorkerLoop(first, 1),
        ...Array.from({ length: workerCount - 1 }, (_, i) => startAndRunWorker(i + 1)),
      ]);
    } else {
      await Promise.all(Array.from({ length: workerCount }, (_, idx) => startAndRunWorker(idx)));
    }

    // Merge blob reports into playwright-report/ so CI uploads a combined HTML report on failure.
    if (fs.existsSync(blobDir) && fs.readdirSync(blobDir).length > 0) {
      const mergeRes = spawnSync(pwBin, ['merge-reports', '--reporter=html', blobDir], {
        cwd: THIS_DIR,
        env: { ...process.env, PLAYWRIGHT_HTML_OPEN: 'never' },
        stdio: 'inherit',
      });
      if (mergeRes.status !== 0) {
        console.warn(`[playwright-pool] Warning: playwright merge-reports exited with ${mergeRes.status}`);
      }
    }

    const totalSec = ((Date.now() - totalStart) / 1000).toFixed(1);
    const failedUnits = results.filter((r) => r.code !== 0);
    console.log(
      `[playwright-pool] Finished ${results.length} spec batches across ${workerCount} parallel al-runner bridges in ${totalSec}s (peak combined al-runner RSS: ${peakRssMb} MB, failed batches: ${failedUnits.length}).`
    );
    if (failedUnits.length > 0) {
      const quoteArg = (arg) => (/[\s"'$`\\]/.test(arg) ? JSON.stringify(arg) : arg);
      console.error('\n[playwright-pool] Failed batches (reproduce with the exact AL seed):');
      for (const f of failedUnits) {
        const relOut = path.relative(REPO_ROOT, f.outDir);
        const quotedFiles = f.files.map(quoteArg).join(' ');
        console.error(
          `  worker-${f.workerId}: ${f.files.join(' ')} (alRunnerSeed=${f.alRunnerSeed}, artifacts=${relOut})`
        );
        console.error(
          `    Debug: NPR_FEATURE_MODE=${featureMode} AL_RUNNER_SEED=${f.alRunnerSeed} AL_BRIDGE_VERBOSE=1 npm run test:playwright -- ${quotedFiles} --debug`
        );
      }
    }
  } finally {
    await stopAll();
  }

  process.exit(exitCode);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
