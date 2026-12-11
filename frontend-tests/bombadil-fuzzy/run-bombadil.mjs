import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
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
const activeWorkers = new Set();

async function postBridgeControl(baseUrl, endpoint, payload) {
  const res = await fetch(`${baseUrl}${endpoint}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  const text = await res.text();
  let parsed = null;
  try {
    parsed = text ? JSON.parse(text) : null;
  } catch {
    // non-JSON reply handled below
  }
  if (!res.ok || (parsed && parsed.Success === false)) {
    throw new Error(
      `Bridge control ${endpoint} failed (HTTP ${res.status}): ${parsed?.ErrorMessage || text || 'empty response'}`
    );
  }
  return parsed;
}

function findChromeBinary() {
  if (process.env.BOMBADIL_CHROME_BIN && fs.existsSync(process.env.BOMBADIL_CHROME_BIN)) {
    return process.env.BOMBADIL_CHROME_BIN;
  }
  const pwCache = path.join(os.homedir(), '.cache', 'ms-playwright');
  if (fs.existsSync(pwCache)) {
    const dirs = fs.readdirSync(pwCache).filter((d) => d.startsWith('chromium')).sort().reverse();
    // Prefer full Chromium (`chrome --headless=new`) over `chrome-headless-shell` for CDP stability.
    const fullSubdirs =
      process.arch === 'arm64' ? ['chrome-linux-arm64', 'chrome-linux'] : ['chrome-linux64', 'chrome-linux'];
    const shellSubdirs =
      process.arch === 'arm64' ? ['chrome-headless-shell-linux-arm64'] : ['chrome-headless-shell-linux64'];
    for (const d of dirs) {
      for (const sub of fullSubdirs) {
        const c = path.join(pwCache, d, sub, 'chrome');
        if (fs.existsSync(c)) return c;
      }
    }
    for (const d of dirs) {
      for (const sub of shellSubdirs) {
        const shell = path.join(pwCache, d, sub, 'chrome-headless-shell');
        if (fs.existsSync(shell)) return shell;
      }
    }
  }
  for (const fallback of ['/usr/bin/chromium', '/usr/bin/chromium-browser', '/usr/bin/google-chrome']) {
    if (fs.existsSync(fallback)) return fallback;
  }
  throw new Error(
    'Could not locate a Chromium binary for Bombadil. Run `npx playwright install chromium` or set BOMBADIL_CHROME_BIN.'
  );
}

function findBombadilBin() {
  const candidates = [
    path.join(REPO_ROOT, 'node_modules', '.bin', 'bombadil'),
    path.join(THIS_DIR, 'node_modules', '.bin', 'bombadil'),
  ];
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  return 'bombadil';
}

function getFreePort() {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.unref();
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address();
      srv.close(() => resolve(addr.port));
    });
  });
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

async function waitForCdp(cdpPort, timeoutMs = 15000) {
  const t0 = Date.now();
  while (Date.now() - t0 < timeoutMs) {
    try {
      const res = await fetch(`http://127.0.0.1:${cdpPort}/json/version`);
      if (res.ok) return await res.json();
    } catch {
      // retry
    }
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error(`Timed out waiting for Chrome DevTools on port ${cdpPort}`);
}

function loadSeedFromTraceMetadata(reproduceTrace) {
  if (!reproduceTrace || process.env.AL_RUNNER_SEED || process.env.ALRUNNER_SEED) {
    return null;
  }
  const metaPath = path.join(path.dirname(reproduceTrace), 'run-metadata.json');
  if (!fs.existsSync(metaPath)) return null;
  try {
    const meta = JSON.parse(fs.readFileSync(metaPath, 'utf8'));
    if (Number.isInteger(meta?.alRunnerSeed)) {
      console.log(
        `[bombadil] Loaded alRunnerSeed=${meta.alRunnerSeed} from ${path.relative(REPO_ROOT, metaPath)}`
      );
      return meta.alRunnerSeed;
    }
  } catch {
    // ignore malformed metadata
  }
  return null;
}

async function runSingleWorker({
  workerId,
  workerCount,
  featureMode,
  durationSecs,
  baseOutDir,
  chromeBin,
  bombadilBin,
  specPath,
  reproduceTrace,
  quietChild,
  prestartedBridge = null,
}) {
  const tag = workerCount > 1 ? `[bombadil-${workerId}/${workerCount}]` : '[bombadil]';
  const bridgePort =
    workerCount === 1 && process.env.BOMBADIL_BRIDGE_PORT
      ? Number(process.env.BOMBADIL_BRIDGE_PORT)
      : 0;
  const hwcPort =
    workerCount === 1 && process.env.BOMBADIL_HWC_PORT
      ? Number(process.env.BOMBADIL_HWC_PORT)
      : 0;
  const cdpPort =
    workerCount === 1 && process.env.BOMBADIL_CDP_PORT
      ? Number(process.env.BOMBADIL_CDP_PORT)
      : await getFreePort();

  const outDir = workerCount > 1 ? path.join(baseOutDir, `worker-${workerId}`) : baseOutDir;
  fs.mkdirSync(outDir, { recursive: true });
  const traceFile = path.join(outDir, reproduceTrace ? 'reproduce-trace.bin' : 'trace.bin');
  const covFile = path.join(outDir, reproduceTrace ? 'reproduce-coverage.jsonl' : 'coverage.jsonl');
  if (fs.existsSync(covFile)) fs.unlinkSync(covFile);

  let bridge = prestartedBridge;
  if (!bridge) {
    const metaSeed = loadSeedFromTraceMetadata(reproduceTrace);
    const { seed: workerSeed, source: workerSeedSource } = resolveAlRunnerSeed(metaSeed);
    console.log(
      `${tag} Starting al-runner Full POS bridge (features=${featureMode}, alRunnerSeed=${workerSeed} [${metaSeed !== null ? 'metadata' : workerSeedSource}], timeLimit=${durationSecs}s)...`
    );
    bridge = await startFullPosBridge({
      port: bridgePort,
      hwcPort,
      featureMode,
      alRunnerSeed: workerSeed,
    });
  }

  const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), `npcore-bombadil-w${workerId}-chrome-`));
  const isHeadlessShell = path.basename(chromeBin).includes('headless-shell');
  let chromeProc = null;
  let bombadilProc = null;
  let exitCode = 0;
  let backendSummary = null;
  let peakAlRssMb = readRssMb(bridge.pid);

  const workerHandle = {
    async cleanup() {
      try {
        if (bombadilProc) bombadilProc.kill('SIGKILL');
      } catch {
        // ignore
      }
      try {
        if (chromeProc) chromeProc.kill('SIGKILL');
      } catch {
        // ignore
      }
      fs.rmSync(userDataDir, { recursive: true, force: true });
      await bridge.stop();
    },
  };
  activeWorkers.add(workerHandle);

  try {
    // Bind default user + payment type 'T' (Terminal) on POS Unit '01' to Mock EFT so Bombadil exercises EFT_MOCK_CLIENT.
    await postBridgeControl(bridge.baseUrl, '/api/set-user', { username: 'E2EWORKER1' });
    await postBridgeControl(bridge.baseUrl, '/api/configure-eft-mock', {
      unitNo: '01',
      paymentType: 'T',
    });

    chromeProc = spawn(
      chromeBin,
      [
        ...(isHeadlessShell ? [] : ['--headless=new']),
        `--remote-debugging-port=${cdpPort}`,
        `--user-data-dir=${userDataDir}`,
        '--no-sandbox',
        '--disable-gpu',
        '--disable-dev-shm-usage',
        '--window-size=1280,800',
        'about:blank',
      ],
      { stdio: ['ignore', 'ignore', 'pipe'] }
    );

    const cdpInfo = await waitForCdp(cdpPort);
    const targetUrl = `${bridge.baseUrl}/dragonglass.html?stripDebugger=1&instrumentWf3=1`;

    console.log(
      `${tag} Target: ${targetUrl} | Spec: ${path.relative(REPO_ROOT, specPath)} | Browser: ${cdpInfo.Browser} | alRunnerSeed=${bridge.alRunnerSeed} | Trace: ${reproduceTrace || traceFile} | al-runner RSS=${peakAlRssMb}MB`
    );

    const instrumentJs = process.env.BOMBADIL_INSTRUMENT_JS ?? 'files,inline';
    const modeArgs = reproduceTrace
      ? ['--reproduce', reproduceTrace]
      : ['--time-limit', `${durationSecs}s`, '--exit-on-violation'];
    const args = [
      'browser',
      'test-external',
      '--remote-debugger',
      `http://127.0.0.1:${cdpPort}`,
      '--create-target',
      '--width',
      '1280',
      '--height',
      '800',
      '--instrument-javascript',
      instrumentJs,
      ...modeArgs,
      '--output-path',
      traceFile,
      '--output-path-overwrite',
      '--coverage-symbols',
      covFile,
      targetUrl,
      specPath,
    ];

    // Close POS Unit 01 before launch so Bombadil genuinely exercises LOGIN -> START_POS (CLOSED -> OPEN).
    await postBridgeControl(bridge.baseUrl, '/api/close-pos-unit', { unitNo: '01' });

    const child = spawn(bombadilBin, args, {
      cwd: REPO_ROOT,
      stdio: quietChild ? ['ignore', 'pipe', 'pipe'] : 'inherit',
    });
    bombadilProc = child;

    let capturedOut = '';
    if (quietChild) {
      child.stdout.on('data', (c) => {
        capturedOut += c.toString('utf8');
      });
      child.stderr.on('data', (c) => {
        capturedOut += c.toString('utf8');
      });
    }

    const rssTimer = setInterval(() => {
      const r = readRssMb(bridge.pid);
      if (r > peakAlRssMb) peakAlRssMb = r;
    }, 2000);

    exitCode = await new Promise((resolve) => {
      child.on('exit', (code) => resolve(code ?? 1));
    });
    clearInterval(rssTimer);

    if (quietChild && exitCode !== 0) {
      console.error(`${tag} Bombadil failed (exit=${exitCode}). Tail output:\n${capturedOut.slice(-4000)}`);
    }

    try {
      const backendState = await bridge.queryState({ unitNo: '01' });
      backendSummary = {
        unitStatus: backendState.unitStatus,
        saleLines: (backendState.saleLines ?? []).length,
        entries: (backendState.entries ?? []).length,
        eftRequests: (backendState.eftRequests ?? []).length,
        workshiftCheckpoints: (backendState.workshiftCheckpoints ?? []).length,
      };
      console.log(
        `${tag} Final AL backend state (unit 01): status=${backendSummary.unitStatus}, saleLines=${backendSummary.saleLines}, entries=${backendSummary.entries}, eftRequests=${backendSummary.eftRequests}, checkpoints=${backendSummary.workshiftCheckpoints} (peak al-runner RSS=${peakAlRssMb}MB)`
      );
      if (exitCode === 0 && !reproduceTrace) {
        const progressed =
          backendSummary.entries > 0 ||
          backendSummary.saleLines > 0 ||
          backendSummary.workshiftCheckpoints > 0;
        const neverOpened =
          backendSummary.unitStatus === 'CLOSED' && backendSummary.workshiftCheckpoints === 0;
        if (neverOpened || !progressed) {
          console.error(
            `${tag} Lifecycle progress assertion failed: expected POS unit to open and execute AL actions, got ${JSON.stringify(backendSummary)}`
          );
          exitCode = 1;
        }
      }
    } catch (err) {
      console.error(`${tag} Failed to query final AL backend state: ${err.message}`);
      exitCode = 1;
    }

    if (exitCode !== 0) {
      const relTrace = path.relative(REPO_ROOT, reproduceTrace || traceFile);
      console.error(
        `${tag} Reproduce failure with:\n  NPR_FEATURE_MODE=${featureMode} AL_RUNNER_SEED=${bridge.alRunnerSeed} AL_BRIDGE_VERBOSE=1 npm run test:bombadil -- --reproduce ${relTrace}`
      );
    }

    const metaFile = path.join(outDir, 'run-metadata.json');
    fs.writeFileSync(
      metaFile,
      JSON.stringify(
        {
          workerId,
          featureMode,
          alRunnerSeed: bridge.alRunnerSeed,
          durationSecs,
          browser: cdpInfo.Browser,
          dragonglassVersion: bridge.bundleVersion,
          traceFile,
          coverageFile: covFile,
          exitCode,
          peakAlRssMb,
          backendSummary,
        },
        null,
        2
      ) + '\n',
      'utf8'
    );
  } finally {
    activeWorkers.delete(workerHandle);
    await workerHandle.cleanup();
  }

  return { workerId, exitCode, peakAlRssMb, backendSummary };
}

function parseCliArgs(argv) {
  let specArg = process.env.BOMBADIL_SPEC || null;
  let reproduceArg = process.env.BOMBADIL_REPRODUCE || null;
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--reproduce' && argv[i + 1]) {
      reproduceArg = argv[++i];
    } else if (a.startsWith('--reproduce=')) {
      reproduceArg = a.slice('--reproduce='.length);
    } else if (!a.startsWith('-')) {
      specArg = a;
    }
  }

  let specPath = path.join(THIS_DIR, 'pos-lifecycle.bombadil.ts');
  if (specArg) {
    const fromRoot = path.resolve(REPO_ROOT, specArg);
    const fromThis = path.resolve(THIS_DIR, specArg);
    specPath = fs.existsSync(fromRoot) ? fromRoot : fromThis;
    if (!fs.existsSync(specPath)) {
      throw new Error(`Bombadil spec not found: ${specArg}`);
    }
  }

  let reproduceTrace = null;
  if (reproduceArg) {
    reproduceTrace = path.resolve(REPO_ROOT, reproduceArg);
    if (!fs.existsSync(reproduceTrace)) {
      throw new Error(`Bombadil trace not found: ${reproduceArg}`);
    }
  }

  return { specPath, reproduceTrace };
}

async function main() {
  const { specPath, reproduceTrace } = parseCliArgs(process.argv.slice(2));
  const featureMode = getFeatureMode();
  const durationSecs = Number(process.env.BOMBADIL_DURATION_SECS || 20);
  const workerCount = reproduceTrace ? 1 : Math.max(1, Number(process.env.BOMBADIL_WORKERS || 1));
  const baseOutDir = path.resolve(
    REPO_ROOT,
    process.env.BOMBADIL_OUTPUT_DIR || `bombadil-traces/${featureMode}`
  );

  const chromeBin = findChromeBinary();
  const bombadilBin = findBombadilBin();
  const t0 = Date.now();

  let shuttingDown = false;
  const onSignal = async () => {
    if (shuttingDown) return;
    shuttingDown = true;
    await Promise.allSettled([...activeWorkers].map((w) => w.cleanup()));
    process.exit(130);
  };
  process.on('SIGINT', onSignal);
  process.on('SIGTERM', onSignal);

  let prestartedBridge1 = null;
  if (workerCount > 1) {
    await Promise.all([
      ensureDragonglassAssets(),
      prepareRapidStartManifest(),
      discoverConfigCatFlags(),
    ]);
    if (!isAlRunnerCacheWarm()) {
      console.log(
        '[bombadil-pool] Cold al-runner cache detected; starting worker 1 bridge serially to populate downloads/compile cache before launching remaining fuzzers...'
      );
      prestartedBridge1 = await startFullPosBridge({ port: 0, hwcPort: 0, featureMode });
    }
    console.log(
      `[bombadil-pool] Launching ${workerCount} parallel Bombadil fuzzers (${durationSecs}s each, features=${featureMode})...`
    );
  }

  const results = await Promise.all(
    Array.from({ length: workerCount }, (_, idx) =>
      runSingleWorker({
        workerId: idx + 1,
        workerCount,
        featureMode,
        durationSecs,
        baseOutDir,
        chromeBin,
        bombadilBin,
        specPath,
        reproduceTrace,
        quietChild: workerCount > 1,
        prestartedBridge: idx === 0 ? prestartedBridge1 : null,
      })
    )
  );

  if (workerCount > 1) {
    const totalEntries = results.reduce((s, r) => s + (r.backendSummary?.entries ?? 0), 0);
    const totalEft = results.reduce((s, r) => s + (r.backendSummary?.eftRequests ?? 0), 0);
    const totalCheckpoints = results.reduce(
      (s, r) => s + (r.backendSummary?.workshiftCheckpoints ?? 0),
      0
    );
    const combinedPeakRss = results.reduce((s, r) => s + r.peakAlRssMb, 0);
    const failed = results.filter((r) => r.exitCode !== 0).length;
    console.log(
      `[bombadil-pool] Finished ${workerCount} parallel fuzzers in ${((Date.now() - t0) / 1000).toFixed(1)}s: totalEntries=${totalEntries}, totalEft=${totalEft}, totalCheckpoints=${totalCheckpoints}, sumPeakAlRss=${combinedPeakRss}MB, failed=${failed}`
    );
  }

  process.exit(results.some((r) => r.exitCode !== 0) ? 1 : 0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
