import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

export const CONFIGCAT_STAGING_URL =
  'https://npconfigcatproxy.azurewebsites.net/api/npcore_staging_npcoreconfig/eval-all';
export const AL_LIB_PATH = path.join(
  REPO_ROOT,
  'backend-tests',
  'src',
  'Libraries',
  'LibraryAlRunnerFeatures.Codeunit.al'
);
export const AL_LIB_PATHS = [
  AL_LIB_PATH,
  path.join(
    REPO_ROOT,
    'property-tests',
    'src',
    'Libraries',
    'PropFeatureInitializer.Codeunit.al'
  ),
];

const BEGIN_MARKER = '// BEGIN DISCOVERED CONFIGCAT FLAGS';
const END_MARKER = '// END DISCOVERED CONFIGCAT FLAGS';

function getCachePath() {
  const base =
    process.env.NPCORE_TEST_CACHE_DIR || path.join(os.homedir(), '.cache', 'npcore-test-data');
  fs.mkdirSync(base, { recursive: true });
  return path.join(base, 'configcat-staging-flags.json');
}

function normalizeFlagMap(rawObj) {
  const sorted = {};
  for (const key of Object.keys(rawObj).sort((a, b) => a.localeCompare(b))) {
    const entry = rawObj[key];
    if (entry && typeof entry === 'object' && 'value' in entry) {
      sorted[key] = {
        value: entry.value,
        variationId: entry.variationId ?? '',
      };
    }
  }
  return sorted;
}

function readSnapshotFromAl() {
  if (!fs.existsSync(AL_LIB_PATH)) return null;
  const text = fs.readFileSync(AL_LIB_PATH, 'utf8');
  const start = text.indexOf(BEGIN_MARKER);
  const end = text.indexOf(END_MARKER);
  if (start === -1 || end === -1 || end <= start) return null;
  const block = text.slice(start, end);
  const map = {};
  for (const m of block.matchAll(/EnsureDiscoveredFlag\('((?:[^']|'')+)'\);/g)) {
    const name = m[1].replace(/''/g, "'");
    map[name] = { value: false, variationId: '' };
  }
  return Object.keys(map).length > 0 ? map : null;
}

/**
 * Discovers the full set of ConfigCat feature flags from the staging proxy
 * (same endpoint as `NPR ConfigCat API`), falling back to the local cache or
 * synced AL discovery snapshot when offline.
 */
export async function discoverConfigCatFlags({
  timeoutMs = 5000,
  skipNetwork = process.env.NPR_OFFLINE_FLAGS === '1',
} = {}) {
  const cachePath = getCachePath();

  if (!skipNetwork) {
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), timeoutMs);
      try {
        const res = await fetch(CONFIGCAT_STAGING_URL, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            user: { Identifier: '00000000-0000-0000-0000-000000000001' },
          }),
          signal: controller.signal,
        });
        if (res.ok) {
          const parsed = await res.json();
          const normalized = normalizeFlagMap(parsed);
          if (Object.keys(normalized).length > 0) {
            const jsonText = JSON.stringify(normalized, null, 2) + '\n';
            const tmpPath = `${cachePath}.tmp.${process.pid}.${Date.now()}`;
            fs.writeFileSync(tmpPath, jsonText, 'utf8');
            try {
              fs.renameSync(tmpPath, cachePath);
            } catch {
              fs.rmSync(tmpPath, { force: true });
            }
            return { flags: normalized, jsonText, source: 'live' };
          }
        }
      } finally {
        clearTimeout(timer);
      }
    } catch {
      // fall back to cache / AL snapshot when offline
    }
  }

  if (fs.existsSync(cachePath)) {
    const raw = fs.readFileSync(cachePath, 'utf8');
    const normalized = normalizeFlagMap(JSON.parse(raw));
    if (Object.keys(normalized).length > 0) {
      return { flags: normalized, jsonText: JSON.stringify(normalized, null, 2) + '\n', source: 'cache' };
    }
  }

  const fromAl = readSnapshotFromAl();
  if (fromAl) {
    return {
      flags: fromAl,
      jsonText: JSON.stringify(fromAl, null, 2) + '\n',
      source: 'al-snapshot',
    };
  }

  throw new Error(
    `Could not discover ConfigCat feature flags from ${CONFIGCAT_STAGING_URL}, ${cachePath}, or ${AL_LIB_PATH}.`
  );
}

export function syncSnapshotIntoAl(flags) {
  const names = Object.keys(flags).sort((a, b) => a.localeCompare(b));
  const lines = names.map((n) => `        EnsureDiscoveredFlag('${n.replace(/'/g, "''")}');`);
  const replacement = `${BEGIN_MARKER}\n${lines.join('\n')}\n        ${END_MARKER}`;
  let anyChanged = false;
  for (const libPath of AL_LIB_PATHS) {
    if (!fs.existsSync(libPath)) continue;
    const text = fs.readFileSync(libPath, 'utf8');
    const start = text.indexOf(BEGIN_MARKER);
    const end = text.indexOf(END_MARKER);
    if (start === -1 || end === -1 || end <= start) {
      throw new Error(`Missing ${BEGIN_MARKER} / ${END_MARKER} markers in ${libPath}`);
    }
    const next = text.slice(0, start) + replacement + text.slice(end + END_MARKER.length);
    if (next !== text) {
      fs.writeFileSync(libPath, next, 'utf8');
      anyChanged = true;
    }
  }
  return anyChanged;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const writeSnapshot = process.argv.includes('--write-snapshot');
  discoverConfigCatFlags({ skipNetwork: false })
    .then(({ flags, source }) => {
      const changed = writeSnapshot ? syncSnapshotIntoAl(flags) : false;
      console.log(
        `Discovered ${Object.keys(flags).length} ConfigCat flags (source=${source}${writeSnapshot ? `, alSnapshotUpdated=${changed}` : ''}).`
      );
    })
    .catch((err) => {
      console.error(err.message);
      process.exit(1);
    });
}
