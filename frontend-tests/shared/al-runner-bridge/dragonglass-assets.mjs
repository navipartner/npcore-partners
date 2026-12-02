import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { getCacheDir } from './rapidstart.mjs';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const CONTROL_ADDIN_PATH = path.join(
  REPO_ROOT,
  'Application/src/_ControlAddIns/Dragonglass/Dragonglass.ControlAddin.al'
);

/**
 * Derives Dragonglass jQuery and bundle.js URLs directly from Dragonglass.ControlAddin.al
 * so frontend release bumps are picked up automatically without editing test scripts.
 */
export function getDragonglassScriptUrls() {
  const al = fs.readFileSync(CONTROL_ADDIN_PATH, 'utf8');
  const matches = [...al.matchAll(/'(https?:\/\/[^']+\.js)'/g)].map((m) => m[1]);
  const jqueryUrl = matches.find((u) => u.includes('jquery'));
  const bundleUrl = matches.find((u) => u.includes('bundle.js'));
  if (!jqueryUrl || !bundleUrl) {
    throw new Error(`Could not parse jQuery/bundle URLs from ${CONTROL_ADDIN_PATH}`);
  }
  return { jqueryUrl, bundleUrl };
}

function shortUrlHash(url) {
  return crypto.createHash('sha256').update(url).digest('hex').slice(0, 12);
}

async function fetchAndCache(url, cacheFilename) {
  const cached = path.join(getCacheDir(), cacheFilename);
  if (fs.existsSync(cached)) return cached;

  const res = await fetch(url);
  if (!res.ok) {
    throw new Error(`Failed to fetch ${url} (${res.status} ${res.statusText})`);
  }
  const buf = Buffer.from(await res.arrayBuffer());
  const tmp = `${cached}.tmp.${process.pid}`;
  fs.writeFileSync(tmp, buf);
  try {
    fs.renameSync(tmp, cached);
  } catch (err) {
    fs.rmSync(tmp, { force: true });
    if (!fs.existsSync(cached)) throw err;
  }
  return cached;
}

export async function ensureDragonglassAssets() {
  const { jqueryUrl, bundleUrl } = getDragonglassScriptUrls();
  const verMatch = bundleUrl.match(/\/release\/([^/]+)\//);
  const versionTag = verMatch ? verMatch[1].replace(/[^A-Za-z0-9._-]/g, '_') : 'latest';

  const jqueryPath = await fetchAndCache(jqueryUrl, `jquery-${shortUrlHash(jqueryUrl)}.min.js`);
  const bundlePath = await fetchAndCache(
    bundleUrl,
    `dragonglass-bundle-${versionTag}-${shortUrlHash(bundleUrl)}.js`
  );

  return { jqueryUrl, bundleUrl, versionTag, jqueryPath, bundlePath };
}

/**
 * Builds a deterministic ConfigCat v6 JSON payload for Dragonglass frontend flags.
 * - `POSoptimisticLineOperation` flips with `featureMode` (`off` -> false, `on` -> true).
 * - `useLanguageAgnosticDataKeys` is kept `true` because AL `POSRefreshSale` unconditionally
 *   emits `Rec.GetPosition(false)` ("Field1=0(...)").
 * - `disableLegacyWorkflows` is kept `false` because PLAYWRIGHT.rapidstart layouts still
 *   reference Transcendence handlers.
 */
export function buildConfigCatV6Payload(featureMode) {
  const enabled = featureMode === 'on';
  const boolSetting = (v, id) => ({
    t: 0,
    v: { b: v },
    i: id,
    r: [],
    p: [],
  });

  return {
    p: {
      u: 'https://cdn-global.configcat.com',
      r: 0,
      s: 'npcore-local-bridge',
    },
    s: [],
    f: {
      POSoptimisticLineOperation: boolSetting(enabled, enabled ? 'on_opt' : 'off_opt'),
      useLanguageAgnosticDataKeys: boolSetting(true, 'lang_agnostic_protocol'),
      disableLegacyWorkflows: boolSetting(false, 'legacy_compat'),
    },
  };
}
