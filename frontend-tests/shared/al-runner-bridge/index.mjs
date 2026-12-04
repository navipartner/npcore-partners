import crypto from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import {
  executePosAction,
  bcResponse,
  createPopupMock,
  getFeatureMode,
  unwrapOptionParameters,
  POS_ACTION_SCRIPTS,
} from '../workflow-runtime/index.mjs';
import { prepareRapidStartManifest } from './rapidstart.mjs';
import { ensureDragonglassAssets, buildConfigCatV6Payload } from './dragonglass-assets.mjs';
import { startMockHardwareConnector } from './hwc-mock-ws.mjs';
import { createWf3ScriptRegistry } from './wf3-instrument.mjs';
import { discoverConfigCatFlags } from '../../../tools/al-tests/configcat-discovery.mjs';
import { readLatestBcVersion } from '../../../tools/al-tests/read-bc-versions.mjs';

export {
  ensureDragonglassAssets,
  prepareRapidStartManifest,
  discoverConfigCatFlags,
};

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const BRIDGE_DRIVER_DIR = path.join(REPO_ROOT, 'frontend-tests/shared/al-bridge-driver');

function getTargetBcVersion() {
  if (process.env.AL_RUNNER_BC_VERSION) return process.env.AL_RUNNER_BC_VERSION;
  try {
    return readLatestBcVersion();
  } catch {
    const appJson = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'Application/app.json'), 'utf8'));
    const parts = String(appJson.application ?? '27.0.0.0').split('.');
    return parts[0];
  }
}

const MAX_AL_RUNNER_SEED = 2147483647;

/**
 * Resolves an al-runner `--seed` value (0..2147483647, ADR-061).
 * Uses an explicit seed if passed, else `AL_RUNNER_SEED` / `ALRUNNER_SEED`, else generates a fresh random seed.
 */
export function resolveAlRunnerSeed(explicitSeed) {
  const validate = (raw, source) => {
    const s = String(raw).trim();
    if (!/^\d+$/.test(s)) {
      throw new Error(`Invalid al-runner seed (${source}): "${raw}". Expected an integer from 0 to ${MAX_AL_RUNNER_SEED}.`);
    }
    const n = Number(s);
    if (!Number.isSafeInteger(n) || n < 0 || n > MAX_AL_RUNNER_SEED) {
      throw new Error(`Out-of-range al-runner seed (${source}): "${raw}". Expected 0 to ${MAX_AL_RUNNER_SEED}.`);
    }
    return { seed: n, source };
  };

  if (explicitSeed !== undefined && explicitSeed !== null && explicitSeed !== '') {
    return validate(explicitSeed, 'explicit');
  }
  const envSeed = process.env.AL_RUNNER_SEED || process.env.ALRUNNER_SEED;
  if (envSeed !== undefined && envSeed !== '') {
    return validate(envSeed, 'env');
  }
  return { seed: crypto.randomInt(0, MAX_AL_RUNNER_SEED + 1), source: 'generated' };
}

function getAlRunnerCacheDir() {
  if (process.env.ALRUNNER_CACHE) return process.env.ALRUNNER_CACHE;
  const xdg = process.env.XDG_CACHE_HOME;
  return xdg ? path.join(xdg, 'al-runtime') : path.join(os.homedir(), '.cache', 'al-runtime');
}

function matchesTargetBcBuild(dirName, targetBc) {
  const normalized = String(targetBc || '').trim();
  if (!normalized) return false;
  return dirName === normalized || dirName.startsWith(`${normalized}.`);
}

function isDirEntry(dir, entry) {
  if (entry.isDirectory()) return true;
  if (!entry.isSymbolicLink()) return false;
  try {
    return fs.statSync(path.join(dir, entry.name)).isDirectory();
  } catch {
    return false;
  }
}

function isFileEntry(dir, entry) {
  if (entry.isFile()) return true;
  if (!entry.isSymbolicLink()) return false;
  try {
    return fs.statSync(path.join(dir, entry.name)).isFile();
  } catch {
    return false;
  }
}

function hasMatchingFile(dir, predicate, maxDepth = 2) {
  if (maxDepth < 0 || !fs.existsSync(dir)) return false;
  let entries;
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return false;
  }
  for (const entry of entries) {
    if (isFileEntry(dir, entry) && predicate(entry.name)) return true;
    if (maxDepth > 0 && isDirEntry(dir, entry)) {
      if (hasMatchingFile(path.join(dir, entry.name), predicate, maxDepth - 1)) return true;
    }
  }
  return false;
}

function getAlRunnerVersion() {
  const res = spawnSync('al-runner', ['--version'], { encoding: 'utf8' });
  if (res.error || res.status !== 0) return '';
  return (res.stdout || '').trim().split(/\r?\n/)[0].trim();
}

function getWarmCacheMarkerPath(cacheDir, targetBc, runnerVersion) {
  const normalizedBc = String(targetBc || '').trim();
  const normalizedVersion = String(runnerVersion || '').trim();
  if (!normalizedBc || !normalizedVersion) return null;
  const key = `${normalizedVersion}|bc=${normalizedBc}`;
  const hash = crypto.createHash('sha256').update(key, 'utf8').digest('hex').slice(0, 16);
  return path.join(cacheDir, `.npcore-bridge-warm-${hash}`);
}

/**
 * Returns true when the al-runner cache already contains downloaded BC artifacts
 * (demo .bak + Microsoft .Source.zip apps) for the target BC version and compiled
 * dependency layers, so parallel Playwright/Bombadil bridges can launch immediately
 * without racing on cold downloads or cold compilation.
 *
 * In GitHub Actions, ephemeral runners restore `compile/` from a `bin_id`-keyed
 * derived cache, so existing `.alcc`/`.alcw` files already match the installed
 * binary. Locally, `al-runner` retains old builds' cache files for 7 days, so we
 * also require a persistent `al-runner --version` + BC marker written by
 * `markAlRunnerCacheWarm()` to avoid parallel cold recompiles after an upgrade.
 */
export function isAlRunnerCacheWarm({
  cacheDir = getAlRunnerCacheDir(),
  targetBc = getTargetBcVersion(),
  ci = process.env.GITHUB_ACTIONS === 'true',
  runnerVersion,
} = {}) {
  try {
    const override = (process.env.ALRUNNER_CACHE_WARM || '').trim().toLowerCase();
    if (override === '0' || override === 'false') return false;

    const compileDir = path.join(cacheDir, 'compile');
    const hasCompileLayers = hasMatchingFile(
      compileDir,
      (name) => name.endsWith('.alcc') || name.endsWith('.alcw'),
      0
    );
    if (!hasCompileLayers) return false;

    const artifactsDir = path.join(cacheDir, 'artifacts');
    if (!fs.existsSync(artifactsDir)) return false;
    const buildDirs = fs
      .readdirSync(artifactsDir, { withFileTypes: true })
      .filter((entry) => isDirEntry(artifactsDir, entry) && matchesTargetBcBuild(entry.name, targetBc));

    const hasArtifacts = buildDirs.some((entry) => {
      const buildDir = path.join(artifactsDir, entry.name);
      const hasBak = hasMatchingFile(
        path.join(buildDir, 'demo'),
        (name) => name.toLowerCase().endsWith('.bak'),
        2
      );
      const hasApps = hasMatchingFile(
        path.join(buildDir, 'apps'),
        (name) => name.toLowerCase().endsWith('.source.zip'),
        1
      );
      return hasBak && hasApps;
    });
    if (!hasArtifacts) return false;

    if (ci) return true;

    const resolvedVersion = runnerVersion === undefined ? getAlRunnerVersion() : runnerVersion;
    const marker = getWarmCacheMarkerPath(cacheDir, targetBc, resolvedVersion);
    return Boolean(marker && fs.existsSync(marker));
  } catch {
    return false;
  }
}

export function markAlRunnerCacheWarm({
  cacheDir = getAlRunnerCacheDir(),
  targetBc = getTargetBcVersion(),
  runnerVersion,
} = {}) {
  try {
    const resolvedVersion = runnerVersion === undefined ? getAlRunnerVersion() : runnerVersion;
    const marker = getWarmCacheMarkerPath(cacheDir, targetBc, resolvedVersion);
    if (!marker) return;
    fs.mkdirSync(cacheDir, { recursive: true });
    fs.writeFileSync(marker, `${new Date().toISOString()}\n`, 'utf8');
  } catch {
    // non-fatal cache hint
  }
}

function createMailboxClient(filesDir) {
  let seq = 1;
  let queue = Promise.resolve();

  function clearStaleMailboxFiles() {
    try {
      for (const name of fs.readdirSync(filesDir)) {
        if (/^(?:req|res)_\d+\.(?:json|done)$/.test(name)) {
          fs.rmSync(path.join(filesDir, name), { force: true });
        }
      }
    } catch {
      // ignore cleanup races
    }
  }

  function waitForReady(timeoutMs = 180000, isExited = () => false, getLogs = () => '') {
    const t0 = Date.now();
    const readyPath = path.join(filesDir, 'ready.json');
    const readyDonePath = path.join(filesDir, 'ready.done');
    return new Promise((resolve, reject) => {
      const check = () => {
        if (fs.existsSync(readyDonePath) && fs.existsSync(readyPath)) {
          try {
            const data = JSON.parse(fs.readFileSync(readyPath, 'utf8'));
            fs.unlinkSync(readyDonePath);
            fs.unlinkSync(readyPath);
            seq = 1;
            resolve({ elapsedMs: Date.now() - t0, info: data });
            return;
          } catch (err) {
            reject(err);
            return;
          }
        }
        if (isExited()) {
          reject(new Error(`al-runner bridge exited before ready.json was written.\n${getLogs()}`));
          return;
        }
        if (Date.now() - t0 > timeoutMs) {
          reject(new Error(`Timed out waiting ${timeoutMs}ms for al-runner bridge ready.json in ${filesDir}\n${getLogs()}`));
          return;
        }
        setTimeout(check, 10);
      };
      check();
    });
  }

  async function sendUnlocked(payloadStr, timeoutMs = 60000, isExited = () => false, getLogs = () => '') {
    const id = seq++;
    const reqPath = path.join(filesDir, `req_${id}.json`);
    const reqDonePath = path.join(filesDir, `req_${id}.done`);
    const resPath = path.join(filesDir, `res_${id}.json`);
    const resDonePath = path.join(filesDir, `res_${id}.done`);
    const t0 = Date.now();

    fs.writeFileSync(reqPath, payloadStr, 'utf8');
    fs.writeFileSync(reqDonePath, '1', 'utf8');

    while (!fs.existsSync(resDonePath)) {
      if (fs.existsSync(path.join(filesDir, 'ready.done'))) {
        // Session crashed/refused and al-runner moved on to the next isolated session.
        try {
          fs.unlinkSync(path.join(filesDir, 'ready.done'));
          if (fs.existsSync(path.join(filesDir, 'ready.json'))) {
            fs.unlinkSync(path.join(filesDir, 'ready.json'));
          }
          clearStaleMailboxFiles();
        } catch {
          // ignore cleanup races
        }
        seq = 1;
        throw new Error(
          `al-runner session was aborted/refused while handling req_${id} (moved to next session).\n${getLogs()}`
        );
      }
      if (isExited()) {
        throw new Error(`al-runner bridge exited while handling req_${id}.\n${getLogs()}`);
      }
      if (Date.now() - t0 > timeoutMs) {
        try {
          fs.rmSync(reqDonePath, { force: true });
          fs.rmSync(reqPath, { force: true });
        } catch {
          // ignore
        }
        throw new Error(`Timed out after ${timeoutMs}ms waiting for res_${id}.done`);
      }
      await new Promise((r) => setTimeout(r, 2));
    }

    const raw = fs.readFileSync(resPath, 'utf8');
    fs.unlinkSync(resDonePath);
    fs.unlinkSync(resPath);
    return { raw, ms: Date.now() - t0 };
  }

  function enqueue(fn) {
    const next = queue.then(fn, fn);
    queue = next.catch(() => {});
    return next;
  }

  function send(payloadStr, timeoutMs = 60000, isExited = () => false, getLogs = () => '') {
    return enqueue(() => sendUnlocked(payloadStr, timeoutMs, isExited, getLogs));
  }

  // Serializes __QUIT__, stale mailbox cleanup, and waitForReady inside the same queue
  // so late RPCs (e.g. Dragonglass KeepAlive) cannot interleave across session boundaries.
  function reset(timeoutMs = 30000, isExited = () => false, getLogs = () => '') {
    return enqueue(async () => {
      await sendUnlocked('__QUIT__', timeoutMs, isExited, getLogs);
      clearStaleMailboxFiles();
      return waitForReady(timeoutMs, isExited, getLogs);
    });
  }

  return { waitForReady, send, reset };
}

function spawnAlBridge({ codeunitId, filesDir, useTestData = true, seed }) {
  const args = [
    'test',
    path.join(REPO_ROOT, 'Application'),
    path.join(REPO_ROOT, 'backend-tests'),
    BRIDGE_DRIVER_DIR,
    '--bc-version',
    getTargetBcVersion(),
    '--seed',
    String(seed),
    '--codeunit',
    String(codeunitId),
    '--run-selected-only',
    '--isolation',
    'test',
    '--test-timeout-secs',
    '0',
    '--files-dir',
    filesDir,
    useTestData ? '--test-data' : '--no-test-data',
    ...(process.env.AL_BRIDGE_VERBOSE === '1' ? ['--verbose'] : []),
  ];

  const proc = spawn('al-runner', args, {
    cwd: REPO_ROOT,
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  const logs = [];
  const capture = (prefix) => (chunk) => {
    const text = chunk.toString('utf8');
    logs.push(text);
    if (process.env.AL_BRIDGE_VERBOSE === '1') {
      process.stdout.write(`[al-bridge:${prefix}] ${text}`);
    }
  };
  proc.stdout.on('data', capture('out'));
  proc.stderr.on('data', capture('err'));

  return { proc, logs };
}

/**
 * Starts the minimal al-runner bridge (Codeunit 90101) for targeted POS Action
 * integration tests (`frontend-tests/action-integration-tests`).
 * Runs without `PLAYWRIGHT.rapidstart`, Dragonglass browser UI, or POS layouts.
 * Still passes `--test-data` because BC Base Application's `System Initialization Impl.`
 * runs `GLEntry.IsEmpty()` during `OnCompanyOpenCompleted` before any test executes,
 * which `al-runner` refuses under ADR-N when `--no-test-data` is set.
 */
export async function startActionIntBridge({
  featureMode = getFeatureMode(),
  alRunnerSeed: explicitSeed,
} = {}) {
  const { seed: alRunnerSeed, source: alRunnerSeedSource } = resolveAlRunnerSeed(explicitSeed);
  const filesDir = fs.mkdtempSync(path.join(os.tmpdir(), 'npcore-action-int-'));
  const discoveredFlags = await discoverConfigCatFlags();
  fs.writeFileSync(path.join(filesDir, 'configcat-flags.json'), discoveredFlags.jsonText, 'utf8');
  const mailbox = createMailboxClient(filesDir);
  const { proc, logs } = spawnAlBridge({
    codeunitId: 90101,
    filesDir,
    useTestData: true,
    seed: alRunnerSeed,
  });

  let exited = false;
  const exitPromise = new Promise((resolve) => {
    proc.on('exit', (code, signal) => {
      exited = true;
      if (code !== 0 && signal !== 'SIGTERM' && signal !== 'SIGKILL') {
        console.error(
          `[al-runner-bridge] al-runner process exited (code=${code}, signal=${signal}). Tail logs:\n${logs.slice(-30).join('')}`
        );
      }
      resolve();
    });
  });

  const isExited = () => exited;
  const getTailLogs = () => logs.slice(-30).join('');
  const sendMailbox = (payloadStr, timeoutMs = 60000) =>
    mailbox.send(payloadStr, timeoutMs, isExited, getTailLogs);

  async function stop() {
    try {
      if (!exited) {
        proc.kill('SIGTERM');
        await Promise.race([exitPromise, new Promise((r) => setTimeout(r, 2000))]);
        if (!exited) {
          proc.kill('SIGKILL');
          await Promise.race([exitPromise, new Promise((r) => setTimeout(r, 1000))]);
        }
      }
    } catch {
      // ignore
    }
    fs.rmSync(filesDir, { recursive: true, force: true });
  }

  let ready;
  try {
    ready = await mailbox.waitForReady(420000, isExited, () => logs.slice(-40).join(''));
  } catch (err) {
    await stop();
    throw err;
  }

  console.log(
    `[al-runner-bridge] Action integration bridge ready (features=${featureMode}, alRunnerSeed=${alRunnerSeed} [${alRunnerSeedSource}], seeded in ${ready.elapsedMs}ms)`
  );

  async function command(cmd, params = {}) {
    if (exited) {
      throw new Error(`al-runner bridge exited unexpectedly.\n${logs.slice(-20).join('')}`);
    }
    const { raw, ms } = await sendMailbox(JSON.stringify({ command: cmd, params }));
    const parsed = JSON.parse(raw);
    return { ...parsed, _ms: ms };
  }

  async function reset() {
    if (exited) return;
    await mailbox.reset(30000, isExited, getTailLogs);
  }

  let workflowCounter = 100;

  /**
   * Executes a real POS Action .js script against live AL codeunits in al-runner,
   * automatically dispatching `workflow.respond(step, payload)` to `OnAction20` and
   * handling nested `workflow.run(name, opts)` against real AL + JS too!
   */
  async function runPosAction({
    actionName,
    parameters = {},
    captions = {},
    context = {},
    popup,
    hwc,
    nestedOverrides = {},
  }) {
    const frontendEvents = [];
    const runOne = async (name, opts = {}) => {
      const wfId = workflowCounter++;
      let actId = 0;

      const defaults = await command('getActionDefaults', { actionName: name });
      const mergedParams = {
        ...(defaults?.Success ? defaults.parameters : {}),
        ...(opts.parameters ?? {}),
      };
      const mergedCaptions = {
        ...(defaults?.Success ? defaults.captions : {}),
        ...(opts.captions ?? {}),
      };

      const makeProxyNested = () =>
        new Proxy(
          {},
          {
            get(_target, prop) {
              if (typeof prop !== 'string') return undefined;
              if (prop in nestedOverrides) return nestedOverrides[prop];
              return async (nestedOpts = {}) => {
                const nestedRes = await runOne(prop, nestedOpts);
                return nestedRes.returnValue;
              };
            },
          }
        );

      return executePosAction({
        actionName: name,
        scriptSource:
          opts.scriptSource ??
          (name in POS_ACTION_SCRIPTS ? undefined : defaults?.javascript || undefined),
        parameters: mergedParams,
        captions: mergedCaptions,
        context: opts.context ?? {},
        popup,
        hwc,
        featureMode,
        nestedWorkflows: makeProxyNested(),
        respondHandler: async (step, _payload, currentCtx) => {
          actId += 1;
          const res = await command('invokeActionStep', {
            actionName: name,
            step,
            workflowId: wfId,
            actionId: actId,
            parameters: unwrapOptionParameters(mergedParams),
            context: currentCtx,
          });

          if (!res.Success) {
            return bcResponse({
              error: { message: res.ErrorMessage || `AL error in ${name}.${step}`, silent: false },
            });
          }

          const responses = res.Responses ?? [];
          for (const r of responses) {
            frontendEvents.push(r);
          }

          const completed = responses.find((r) => r.Method === 'WorkflowCallCompleted');
          if (!completed) {
            return bcResponse({});
          }

          if (completed.Success === false) {
            return bcResponse({
              context: completed.Content?.context,
              error: {
                message: completed.ErrorMessage || `Workflow error in ${name}.${step}`,
                silent: !completed.ThrowError,
              },
            });
          }

          return bcResponse({
            context: completed.Content?.context,
            workflowResponse: completed.Content?.workflowResponse,
          });
        },
      });
    };

    const result = await runOne(actionName, { parameters, captions, context });
    return { ...result, frontendEvents };
  }

  async function seedMinimalPos(params = {}) {
    const seeded = await command('seedMinimalPos', { featureMode, ...params });
    if (seeded.Success && !params.unitClosed && params.startSale !== false) {
      await runPosAction({
        actionName: 'LOGIN',
        context: { type: 'SalespersonCode', password: seeded.salespersonPin },
        popup: createPopupMock({ confirm: [true] }),
      });
    }
    return seeded;
  }

  return {
    ready,
    featureMode,
    alRunnerSeed,
    logs,
    setFeatureMode: (mode) => command('setFeatureMode', { mode }),
    seedMinimalPos,
    invokeActionStep: (params) => command('invokeActionStep', params),
    queryState: (params = {}) => command('queryState', params),
    runPosAction,
    reset,
    stop,
  };
}

function buildDragonglassHtml({ featureMode, hwcPort }) {
  const configCatPayload = JSON.stringify(buildConfigCatV6Payload(featureMode));
  return `<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <title>NP Retail POS (al-runner)</title>
  <style>
    html, body, #controlAddIn { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; }
  </style>
  <script>
    // Force deterministic ConfigCat evaluation (off/on) before Dragonglass bundle loads.
    (function () {
      const __params = new URLSearchParams(window.location.search);
      window.__NPR_STRIP_DEBUGGER = __params.get('stripDebugger') === '1';
      window.__NPR_INSTRUMENT_WF3 = __params.get('instrumentWf3') === '1';
      window.__NPR_WF3 = window.__NPR_WF3 || Object.create(null);
      window.__NPR_WF3_LOADED = Object.create(null);
      function loadWf3Scripts(urls) {
        if (!Array.isArray(urls) || urls.length === 0) return Promise.resolve();
        const pending = [];
        for (const src of urls) {
          if (window.__NPR_WF3_LOADED[src]) continue;
          window.__NPR_WF3_LOADED[src] = new Promise((resolve, reject) => {
            const el = document.createElement('script');
            el.src = src;
            el.async = false;
            el.onload = () => resolve();
            el.onerror = () => reject(new Error('Failed to load wf3 action script: ' + src));
            document.head.appendChild(el);
          });
          pending.push(window.__NPR_WF3_LOADED[src]);
        }
        return Promise.all(pending);
      }
      const CONFIGCAT_PAYLOAD = ${configCatPayload};
      const origFetch = window.fetch.bind(window);
      window.fetch = async function (input, init) {
        const url = typeof input === 'string' ? input : input?.url || '';
        if (url.includes('configcat.com')) {
          return new Response(JSON.stringify(CONFIGCAT_PAYLOAD), {
            status: 200,
            headers: { 'Content-Type': 'application/json', 'ETag': '"npcore-local"' },
          });
        }
        return origFetch(input, init);
      };

      const OrigXHR = window.XMLHttpRequest;
      window.XMLHttpRequest = function () {
        const xhr = new OrigXHR();
        const origOpen = xhr.open.bind(xhr);
        let isConfigCat = false;
        xhr.open = function (method, url) {
          isConfigCat = typeof url === 'string' && url.includes('configcat.com');
          return origOpen.apply(this, arguments);
        };
        const origSend = xhr.send.bind(xhr);
        xhr.send = function () {
          if (isConfigCat) {
            Object.defineProperty(xhr, 'readyState', { value: 4 });
            Object.defineProperty(xhr, 'status', { value: 200 });
            Object.defineProperty(xhr, 'responseText', { value: JSON.stringify(CONFIGCAT_PAYLOAD) });
            Object.defineProperty(xhr, 'response', { value: JSON.stringify(CONFIGCAT_PAYLOAD) });
            xhr.getResponseHeader = (h) => (String(h).toLowerCase() === 'etag' ? '"npcore-local"' : null);
            setTimeout(() => {
              if (typeof xhr.onreadystatechange === 'function') xhr.onreadystatechange();
              if (typeof xhr.onload === 'function') xhr.onload();
            }, 0);
            return;
          }
          return origSend.apply(this, arguments);
        };
        return xhr;
      };

      // Rewrite HardwareConnector WebSocket port if custom port is used.
      const HWC_PORT = ${Number(hwcPort)};
      if (HWC_PORT !== 60992) {
        const OrigWS = window.WebSocket;
        window.WebSocket = function (url, protocols) {
          const rewritten = typeof url === 'string' ? url.replace(':60992', ':' + HWC_PORT) : url;
          return protocols ? new OrigWS(rewritten, protocols) : new OrigWS(rewritten);
        };
        window.WebSocket.prototype = OrigWS.prototype;
        window.WebSocket.CONNECTING = OrigWS.CONNECTING;
        window.WebSocket.OPEN = OrigWS.OPEN;
        window.WebSocket.CLOSING = OrigWS.CLOSING;
        window.WebSocket.CLOSED = OrigWS.CLOSED;
      }

      function stripScriptDebuggers(val, key) {
        if (typeof val === 'string') {
          const isScriptKey = key === 'javascript' || key === 'script' || key === 'customJs' || key === 'customJavascript';
          if (val.startsWith('wf3:')) {
            return 'wf3:' + val.slice(4).replace(/(?<!['".$\\w])debugger\\b\\s*;?/g, 'void 0;');
          }
          if (isScriptKey) {
            return val.replace(/(?<!['".$\\w])debugger\\b\\s*;?/g, 'void 0;');
          }
          return val;
        }
        if (Array.isArray(val)) {
          for (let i = 0; i < val.length; i++) val[i] = stripScriptDebuggers(val[i], '');
          return val;
        }
        if (val && typeof val === 'object') {
          for (const k of Object.keys(val)) val[k] = stripScriptDebuggers(val[k], k);
        }
        return val;
      }

      // ControlAddIn bridge shim (window.Microsoft.Dynamics.NAV).
      window.__NPR_INFLIGHT_RPCS = 0;
      window.__NPR_BACKEND_ERRORS = [];
      window.__NPR_WORKFLOW_ERRORS = [];
      const PROGRAMMING_BUG_PATTERNS = [
        /divided by zero/i,
        /DivideByZero/i,
        /This is a programming bug/i,
        /Arithmetic operation resulted in an overflow/i,
        /does not contain a property with the given key/i,
        /A property with the name .* was not found/i,
        /has an invalid token/i,
        /has an invalid qualified name character/i,
        /Namespace prefix .* is not defined/i,
        /You cannot perform a write transaction from a read-only session/i,
        /is not allowed in read-only sessions/i,
        /is not allowed in write transactions/i,
        /Codeunit\.Run is allowed in write transactions only/i,
        /already exists/i,
        /Index was out of range/i,
        /Object reference not set/i,
        /NotRun:|out-of-scope:/i,
        /Invalid request JSON/i,
      ];
      function isProgrammingBugError(msg) {
        const text = String(msg || '');
        return PROGRAMMING_BUG_PATTERNS.some((re) => re.test(text));
      }
      function recordBackendError(entry) {
        if (window.__NPR_BACKEND_ERRORS.length < 50) {
          window.__NPR_BACKEND_ERRORS.push(entry);
        }
      }
      function inspectControlAddinResponse(requestId, method, data) {
        if (!data || typeof data !== 'object') {
          recordBackendError({ kind: 'invalid_response', requestId, method, message: 'Non-object ControlAddinResponse' });
          return;
        }
        if (data.Success === false) {
          recordBackendError({
            kind: 'rpc_failure',
            requestId,
            method,
            message: String(data.ErrorMessage || 'ControlAddinResponse Success=false'),
          });
        }
        const responses = Array.isArray(data.Responses) ? data.Responses : [];
        for (const r of responses) {
          if (!r || typeof r !== 'object') continue;
          if (r.Method === 'ReportBug' && !r.Content?.warning) {
            recordBackendError({
              kind: 'report_bug',
              requestId,
              method,
              message: String(r.ErrorText || 'POS Front-End ReportBug'),
            });
          } else if (r.Method === 'WorkflowCallCompleted' && r.Success === false) {
            const msg = String(r.ErrorMessage || '');
            if (window.__NPR_WORKFLOW_ERRORS.length < 100) {
              window.__NPR_WORKFLOW_ERRORS.push({
                requestId,
                method,
                workflowId: r.WorkflowId,
                actionId: r.ActionId,
                throwError: Boolean(r.ThrowError),
                message: msg,
              });
            }
            if (isProgrammingBugError(msg)) {
              recordBackendError({
                kind: 'workflow_bug',
                requestId,
                method,
                message: msg,
              });
            }
          }
        }
      }
      let rpcChain = Promise.resolve();
      window.Microsoft = {
        Dynamics: {
          NAV: {
            GetEnvironment: function () {
              return { Busy: false, DeviceCategory: 0, Platform: 'Web', OnBusyChanged: null };
            },
            GetImageResource: function (p) {
              return p || '';
            },
            InvokeExtensibilityMethod: function (name, args) {
              if (name !== 'InvokeMethod') return;
              const [requestId, method, parameters] = args || [];
              if (method === 'getSentryMetadata') {
                const invId = parameters?._dragonglassResponseContext?.invocationId;
                setTimeout(() => {
                  window.ControlAddinResponse &&
                    window.ControlAddinResponse({
                      RequestID: requestId,
                      Success: true,
                      Responses: invId
                        ? [
                            {
                              Method: 'BackEndMethodInvocationResult',
                              Content: { id: invId, method: 'getSentryMetadata', response: {} },
                            },
                          ]
                        : [],
                    });
                }, 0);
                return;
              }
              window.__NPR_INFLIGHT_RPCS = (window.__NPR_INFLIGHT_RPCS || 0) + 1;
              rpcChain = rpcChain.then(async () => {
                try {
                  const invokeHeaders = { 'Content-Type': 'application/json' };
                  if (window.__NPR_INSTRUMENT_WF3) {
                    invokeHeaders['X-NPR-Instrument-Wf3'] = '1';
                  }
                  const res = await origFetch('/api/invoke', {
                    method: 'POST',
                    headers: invokeHeaders,
                    body: JSON.stringify({ requestId, method, parameters: parameters || {} }),
                  });
                  const wf3Header = res.headers.get('X-NPR-WF3-Scripts');
                  const rawText = await res.text();
                  const data = JSON.parse(rawText);
                  if (wf3Header) {
                    await loadWf3Scripts(JSON.parse(wf3Header));
                  }
                  if (window.__NPR_STRIP_DEBUGGER) {
                    stripScriptDebuggers(data, '');
                  }
                  inspectControlAddinResponse(requestId, method, data);
                  window.ControlAddinResponse && window.ControlAddinResponse(data);
                } catch (err) {
                  console.error('[al-runner-bridge] InvokeMethod error:', err);
                  recordBackendError({
                    kind: 'bridge_exception',
                    requestId,
                    method,
                    message: String(err),
                  });
                  window.ControlAddinResponse &&
                    window.ControlAddinResponse({
                      RequestID: requestId,
                      Success: false,
                      ErrorMessage: String(err),
                    });
                } finally {
                  window.__NPR_INFLIGHT_RPCS = Math.max(0, (window.__NPR_INFLIGHT_RPCS || 1) - 1);
                }
              });
            },
          },
        },
      };
    })();
  </script>
  <script src="/jquery.min.js"></script>
</head>
<body>
  <div id="controlAddIn"></div>
  <script src="/bundle.js"></script>
</body>
</html>`;
}

function buildTabletShellHtml() {
  return `<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <title>Business Central POS Shell (al-runner)</title>
  <style>
    html, body { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; font-family: sans-serif; }
    #signin-view { display: flex; flex-direction: column; max-width: 320px; margin: 80px auto; gap: 12px; }
    #pos-frame { border: 0; width: 100vw; height: 100vh; display: none; }
    .spinner { position: fixed; inset: 0; display: none; align-items: center; justify-content: center; background: #fff; z-index: 9999; }
  </style>
</head>
<body>
  <div class="spinner" id="bc-spinner">Loading POS...</div>
  <form id="signin-view">
    <label for="bc-user">User name:</label>
    <input id="bc-user" name="username" type="text" autocomplete="username" />
    <label for="bc-pass">Password:</label>
    <input id="bc-pass" name="password" type="password" autocomplete="current-password" />
    <button type="submit">Sign In</button>
  </form>
  <iframe id="pos-frame" title="NPR Dragonglass"></iframe>
  <script>
    (function () {
      const form = document.getElementById('signin-view');
      const frame = document.getElementById('pos-frame');
      const spinner = document.getElementById('bc-spinner');

      async function launchPos(username) {
        form.style.display = 'none';
        spinner.style.display = 'flex';
        if (username) {
          await fetch('/api/set-user', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ username }),
          });
        }
        frame.src = '/dragonglass.html?t=' + Date.now();
        frame.style.display = 'block';
        frame.addEventListener('load', () => {
          spinner.style.display = 'none';
        }, { once: true });
      }

      form.addEventListener('submit', async (ev) => {
        ev.preventDefault();
        const user = document.getElementById('bc-user').value.trim();
        await launchPos(user || 'E2EWORKER1');
      });

      // Allow direct autologin when ?autologin=1 is passed (e.g. non-BC-login tests)
      const q = new URLSearchParams(window.location.search);
      if (q.get('autologin') === '1') {
        launchPos(q.get('user') || 'E2EWORKER1');
      }
    })();
  </script>
</body>
</html>`;
}

/**
 * Starts the full CRONUS + PLAYWRIGHT.rapidstart Dragonglass bridge (Codeunit 90100)
 * + local mock Hardware Connector WebSocket for Playwright & Bombadil.
 */
export async function startFullPosBridge({
  port = Number(process.env.AL_BRIDGE_PORT || 8787),
  hwcPort = Number(process.env.AL_BRIDGE_HWC_PORT || 60992),
  featureMode = getFeatureMode(),
  defaultPosUnitNo = '01',
  alRunnerSeed: explicitSeed,
} = {}) {
  const { seed: alRunnerSeed, source: alRunnerSeedSource } = resolveAlRunnerSeed(explicitSeed);
  const filesDir = fs.mkdtempSync(path.join(os.tmpdir(), 'npcore-full-bridge-'));
  let hwcServer = null;
  let proc = null;
  let server = null;
  let exited = false;
  let logs = [];

  const cleanupOnError = async () => {
    try {
      if (server) {
        server.close();
        if (typeof server.closeAllConnections === 'function') server.closeAllConnections();
      }
    } catch {
      // ignore
    }
    try {
      if (hwcServer) await Promise.race([hwcServer.close(), new Promise((r) => setTimeout(r, 1000))]);
    } catch {
      // ignore
    }
    try {
      if (proc && !exited) proc.kill('SIGKILL');
    } catch {
      // ignore
    }
    fs.rmSync(filesDir, { recursive: true, force: true });
  };

  let rapidstart;
  let assets;
  let mailbox;
  let sendMailbox;
  let ready;
  const isExited = () => exited;
  const getTailLogs = () => logs.slice(-30).join('');

  try {
    let discoveredFlags;
    [rapidstart, assets, hwcServer, discoveredFlags] = await Promise.all([
      prepareRapidStartManifest(filesDir),
      ensureDragonglassAssets(),
      startMockHardwareConnector({ host: '127.0.0.1', port: hwcPort }),
      discoverConfigCatFlags(),
    ]);
    fs.writeFileSync(path.join(filesDir, 'configcat-flags.json'), discoveredFlags.jsonText, 'utf8');

    fs.writeFileSync(
      path.join(filesDir, 'bridge-config.json'),
      JSON.stringify({
        featureMode,
        rapidstartManifest: rapidstart.manifestName,
        defaultPosUnitNo,
      }),
      'utf8'
    );

    mailbox = createMailboxClient(filesDir);
    const spawned = spawnAlBridge({
      codeunitId: 90100,
      filesDir,
      useTestData: true,
      seed: alRunnerSeed,
    });
    proc = spawned.proc;
    logs = spawned.logs;

    const exitPromise = new Promise((resolve) => {
      proc.on('exit', (code, signal) => {
        exited = true;
        if (code !== 0 && signal !== 'SIGTERM' && signal !== 'SIGKILL') {
          console.error(
            `[al-runner-bridge] al-runner process exited (code=${code}, signal=${signal}). Tail logs:\n${logs.slice(-30).join('')}`
          );
        }
        resolve();
      });
    });
    proc._exitPromise = exitPromise;

    sendMailbox = (payloadStr, timeoutMs = 60000) =>
      mailbox.send(payloadStr, timeoutMs, isExited, getTailLogs);

    ready = await mailbox.waitForReady(300000, isExited, () => logs.slice(-40).join(''));
    const rapidstartErrors = ready.info?.rapidstartErrors;
    if (Array.isArray(rapidstartErrors) && rapidstartErrors.length > 0) {
      throw new Error(
        `PLAYWRIGHT.rapidstart failed to apply cleanly (${rapidstartErrors.length} error sample(s), rowsSkipped=${ready.info?.rowsSkipped ?? 0}):\n` +
          rapidstartErrors.map((e) => `  - ${e}`).join('\n')
      );
    }
    markAlRunnerCacheWarm();
  } catch (err) {
    await cleanupOnError();
    throw err;
  }

  const jqueryBuf = fs.readFileSync(assets.jqueryPath);
  const bundleBuf = fs.readFileSync(assets.bundlePath);
  // Dragonglass bundle.js is a webpack eval-source-map build whose `debugger;` statements live
  // inside eval("...") string literals (so an AST pass like esbuild drop:['debugger'] misses them
  // and Bombadil's CDP session pauses forever on keyPressed). Replace standalone `debugger;` tokens
  // lazily on first ?stripDebugger=1 request while preserving surrounding whitespace and prose.
  let strippedBundleBuf = null;
  function getStrippedBundleBuf() {
    if (!strippedBundleBuf) {
      strippedBundleBuf = Buffer.from(
        bundleBuf.toString('utf8').replace(/(?<![.$\w])debugger\s*;/g, 'void 0;'),
        'utf8'
      );
    }
    return strippedBundleBuf;
  }
  const dragonglassHtml = buildDragonglassHtml({ featureMode, hwcPort: hwcServer.port });
  const tabletHtml = buildTabletShellHtml();
  const wf3Registry = createWf3ScriptRegistry();
  let sessionCount = 1;

  server = http.createServer(async (req, res) => {
    let invokeRequestId;
    try {
      const url = new URL(req.url, `http://127.0.0.1:${port}`);

      if (req.method === 'GET' && url.pathname === '/health') {
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(
          JSON.stringify({
            ok: !exited,
            sessionCount,
            featureMode,
            alRunnerSeed,
            alRunnerSeedSource,
            bundleVersion: assets.versionTag,
            hwcPort: hwcServer.port,
            seedInfo: ready.info,
          })
        );
        return;
      }

      if (req.method === 'GET' && (url.pathname === '/' || url.pathname === '/dragonglass.html')) {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        const html =
          url.searchParams.get('stripDebugger') === '1'
            ? dragonglassHtml.replace('src="/bundle.js"', 'src="/bundle.js?stripDebugger=1"')
            : dragonglassHtml;
        res.end(html);
        return;
      }

      if (req.method === 'GET' && url.pathname.startsWith('/BC/Tablet.aspx')) {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(tabletHtml);
        return;
      }

      if (req.method === 'GET' && url.pathname === '/jquery.min.js') {
        res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8' });
        res.end(jqueryBuf);
        return;
      }

      if (req.method === 'GET' && url.pathname === '/bundle.js') {
        res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8' });
        if (url.searchParams.get('stripDebugger') === '1') {
          res.end(getStrippedBundleBuf());
        } else {
          res.end(bundleBuf);
        }
        return;
      }

      if (req.method === 'GET' && url.pathname.startsWith('/pos-actions/')) {
        const decodedPath = decodeURIComponent(url.pathname);
        const js = wf3Registry.getScript(decodedPath);
        if (js === null) {
          res.writeHead(404, { 'Content-Type': 'text/plain' });
          res.end('POS action script not found');
          return;
        }
        res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8' });
        res.end(js);
        return;
      }

      if (req.method === 'POST' && url.pathname === '/api/invoke') {
        let body = '';
        for await (const chunk of req) body += chunk;
        try {
          invokeRequestId = JSON.parse(body)?.requestId;
        } catch {
          // ignore malformed request body; AL bridge will report it
        }
        const { raw } = await sendMailbox(body);
        let parsed = null;
        try {
          parsed = JSON.parse(raw);
        } catch (parseErr) {
          console.error(
            `[al-runner-bridge] Invalid JSON from AL for ${body.slice(0, 180)} -> len=${raw.length}, err=${parseErr.message}, head=${JSON.stringify(raw.slice(0, 120))}, tail=${JSON.stringify(raw.slice(-200))}`
          );
        }
        if (parsed && req.headers['x-npr-instrument-wf3'] === '1') {
          const { scriptUrls } = wf3Registry.rewriteResponsePayload(parsed);
          const headers = { 'Content-Type': 'application/json' };
          if (scriptUrls.length > 0) {
            headers['X-NPR-WF3-Scripts'] = JSON.stringify(scriptUrls);
          }
          res.writeHead(200, headers);
          res.end(JSON.stringify(parsed));
          return;
        }
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(raw);
        return;
      }

      if (req.method === 'POST' && url.pathname === '/api/set-user') {
        let body = '';
        for await (const chunk of req) body += chunk;
        const parsed = body ? JSON.parse(body) : {};
        const { raw } = await sendMailbox(
          JSON.stringify({ requestId: 0, method: '__SET_USER__', parameters: parsed })
        );
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(raw);
        return;
      }

      if (req.method === 'POST' && url.pathname === '/api/query-state') {
        let body = '';
        for await (const chunk of req) body += chunk;
        const parsed = body ? JSON.parse(body) : {};
        const { raw } = await sendMailbox(
          JSON.stringify({ requestId: 0, method: '__QUERY_STATE__', parameters: parsed })
        );
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(raw);
        return;
      }

      if (req.method === 'POST' && url.pathname === '/api/reset') {
        const nextReady = await mailbox.reset(30000, isExited, getTailLogs);
        hwcServer.clearLogs();
        sessionCount += 1;
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ sessionCount, ...nextReady }));
        return;
      }

      if (req.method === 'POST' && url.pathname === '/api/configure-eft-mock') {
        let body = '';
        for await (const chunk of req) body += chunk;
        const parsed = body ? JSON.parse(body) : {};
        const { raw } = await sendMailbox(
          JSON.stringify({ requestId: 0, method: '__CONFIGURE_EFT_MOCK__', parameters: parsed })
        );
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(raw);
        return;
      }

      if (req.method === 'POST' && url.pathname === '/api/close-pos-unit') {
        let body = '';
        for await (const chunk of req) body += chunk;
        const parsed = body ? JSON.parse(body) : {};
        const { raw } = await sendMailbox(
          JSON.stringify({ requestId: 0, method: '__CLOSE_POS_UNIT__', parameters: parsed })
        );
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(raw);
        return;
      }

      if (req.method === 'POST' && url.pathname === '/api/hwc-mode') {
        let body = '';
        for await (const chunk of req) body += chunk;
        const parsed = body ? JSON.parse(body) : {};
        if (parsed.eftMode) hwcServer.setEftMode(parsed.eftMode);
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ ok: true, eftMode: parsed.eftMode }));
        return;
      }

      res.writeHead(404, { 'Content-Type': 'text/plain' });
      res.end('Not found');
    } catch (err) {
      res.writeHead(500, { 'Content-Type': 'application/json' });
      res.end(
        JSON.stringify({
          ...(invokeRequestId !== undefined ? { RequestID: invokeRequestId } : {}),
          Success: false,
          ErrorMessage: String(err),
        })
      );
    }
  });

  try {
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(port, '127.0.0.1', resolve);
    });
  } catch (err) {
    await cleanupOnError();
    throw err;
  }

  const addr = server.address();
  const actualPort = typeof addr === 'object' && addr ? addr.port : port;
  const baseUrl = `http://127.0.0.1:${actualPort}`;

  return {
    baseUrl,
    port: actualPort,
    hwcPort: hwcServer.port,
    hwcServer,
    pid: proc.pid,
    ready,
    featureMode,
    alRunnerSeed,
    alRunnerSeedSource,
    bundleVersion: assets.versionTag,
    logs,
    async reset() {
      const nextReady = await mailbox.reset(30000, isExited, getTailLogs);
      hwcServer.clearLogs();
      sessionCount += 1;
      return nextReady;
    },
    async queryState(params = {}) {
      const { raw } = await sendMailbox(
        JSON.stringify({ requestId: 0, method: '__QUERY_STATE__', parameters: params })
      );
      return JSON.parse(raw);
    },
    async stop() {
      await Promise.race([
        new Promise((resolve) => {
          server.close(() => resolve());
          if (typeof server.closeAllConnections === 'function') {
            server.closeAllConnections();
          }
        }),
        new Promise((resolve) => setTimeout(resolve, 2000)),
      ]);
      await Promise.race([
        hwcServer.close(),
        new Promise((resolve) => setTimeout(resolve, 2000)),
      ]);
      try {
        if (!exited) {
          proc.kill('SIGTERM');
          await Promise.race([proc._exitPromise, new Promise((r) => setTimeout(r, 1500))]);
          if (!exited) {
            proc.kill('SIGKILL');
            await Promise.race([proc._exitPromise, new Promise((r) => setTimeout(r, 1000))]);
          }
        }
      } catch {
        // ignore
      }
      fs.rmSync(filesDir, { recursive: true, force: true });
    },
  };
}
