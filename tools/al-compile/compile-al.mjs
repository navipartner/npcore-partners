import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const WORKFLOWS_CONFIG_PATH = path.join(REPO_ROOT, '.github', 'Workflows.config.json');

const NUGET_ORG_FLAT = 'https://api.nuget.org/v3-flatcontainer';
const MS_SYMBOLS_FLAT =
  'https://dynamicssmb2.pkgs.visualstudio.com/DynamicsBCPublicFeeds/_packaging/MSSymbols/nuget/v3/flat2';

// Matches navipartner/devops settings/global.yml and modules/DependencyDrivers/NuGet.NaviPartner.NPRetail.
const APPSOURCE_DEFAULTS = {
  aadAppId: 'c6ac8fe8-00d7-48d2-a07f-906bab5f5d3e',
  aadTenantId: 'ec3af438-38fc-4d9b-b8be-058101411d3a',
  akvName: 'Np-DevOps',
  akvSecretName: 'AppSourceApiClientSecret',
  clientId: 'ea70928d-29a9-44e5-872b-8d25fffe6582',
};

const NAVIPARTNER_NUGET_FEEDS = [
  'https://pkgs.dev.azure.com/navipartner/_packaging/NaviPartner.NavApps/nuget/v3/index.json',
  'https://pkgs.dev.azure.com/navipartner/_packaging/NpCore/nuget/v3/index.json',
  'https://navipartner.pkgs.visualstudio.com/_packaging/NaviPartner.TestFeed/nuget/v3/index.json',
];

const ROOT_CORE_SYMBOL_PACKAGES = [
  'microsoft.platform.symbols',
  'microsoft.application.symbols',
];

const ROOT_TEST_SYMBOL_PACKAGES = [
  'microsoft.tests-testlibraries.symbols.5d86850b-0d76-4eca-bd7b-951ad998e997',
  'microsoft.testrunner.symbols.23de40a6-dfe8-4f80-80db-d70f83ce8caf',
];

const ANALYZER_DLLS = {
  CodeCop: 'Microsoft.Dynamics.Nav.CodeCop.dll',
  UICop: 'Microsoft.Dynamics.Nav.UICop.dll',
  AppSourceCop: 'Microsoft.Dynamics.Nav.AppSourceCop.dll',
  PerTenantExtensionCop: 'Microsoft.Dynamics.Nav.PerTenantExtensionCop.dll',
};

function parseArgs(argv) {
  let bcMajor = null;
  let skipTests = false;
  let compareApp = false;
  let printCompareVersion = false;
  let compareVersionOverride = process.env.AL_COMPILE_COMPARE_VERSION || '';
  let cacheDir = process.env.AL_COMPILE_CACHE_DIR || path.join(os.homedir(), '.cache', 'npcore-al-compile');

  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--bc' && argv[i + 1]) {
      bcMajor = Number(argv[++i]);
    } else if (a.startsWith('--bc=')) {
      bcMajor = Number(a.slice('--bc='.length));
    } else if (a === '--skip-tests') {
      skipTests = true;
    } else if (a === '--compare-app') {
      compareApp = true;
    } else if (a === '--print-compare-version') {
      printCompareVersion = true;
    } else if (a === '--compare-version' && argv[i + 1]) {
      compareVersionOverride = argv[++i];
      compareApp = true;
    } else if (a.startsWith('--compare-version=')) {
      compareVersionOverride = a.slice('--compare-version='.length);
      compareApp = true;
    } else if (a === '--cache-dir' && argv[i + 1]) {
      cacheDir = path.resolve(argv[++i]);
    } else if (a.startsWith('--cache-dir=')) {
      cacheDir = path.resolve(a.slice('--cache-dir='.length));
    }
  }

  if (printCompareVersion) {
    return { bcMajor, skipTests, compareApp, printCompareVersion, compareVersionOverride, cacheDir };
  }

  if (bcMajor === null) {
    const appJson = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'Application/app.json'), 'utf8'));
    bcMajor = Number(String(appJson.application || '27.0.0.0').split('.')[0]);
  }
  if (!Number.isInteger(bcMajor) || bcMajor < 24 || bcMajor > 40) {
    throw new Error(`Invalid --bc major version: ${bcMajor}`);
  }
  return { bcMajor, skipTests, compareApp, printCompareVersion, compareVersionOverride, cacheDir };
}

function compareVersions(a, b) {
  const split = (v) => {
    const [core, pre] = v.split('-', 2);
    return { parts: core.split('.').map(Number), pre: pre ?? null };
  };
  const pa = split(a);
  const pb = split(b);
  const len = Math.max(pa.parts.length, pb.parts.length);
  for (let i = 0; i < len; i += 1) {
    const diff = (pa.parts[i] || 0) - (pb.parts[i] || 0);
    if (diff !== 0) return diff;
  }
  if (pa.pre === null && pb.pre !== null) return 1;
  if (pa.pre !== null && pb.pre === null) return -1;
  return String(pa.pre || '').localeCompare(String(pb.pre || ''));
}

async function fetchJson(url, options = {}, timeoutMs = 30_000) {
  const fetchOptions = options.signal ? options : { ...options, signal: AbortSignal.timeout(timeoutMs) };
  const res = await fetch(url, fetchOptions);
  if (!res.ok) {
    const body = await res.text().catch(() => '');
    throw new Error(`HTTP ${res.status} ${res.statusText} fetching ${url}${body ? `: ${body.slice(0, 300)}` : ''}`);
  }
  return res.json();
}

async function fetchBuffer(url, options = {}, timeoutMs = 120_000) {
  const fetchOptions = options.signal ? options : { ...options, signal: AbortSignal.timeout(timeoutMs) };
  const res = await fetch(url, fetchOptions);
  if (!res.ok) {
    const body = await res.text().catch(() => '');
    throw new Error(`HTTP ${res.status} ${res.statusText} fetching ${url}${body ? `: ${body.slice(0, 300)}` : ''}`);
  }
  return Buffer.from(await res.arrayBuffer());
}

async function withRetries(label, fn, attempts = 4, delayMs = 2000) {
  let lastErr;
  for (let i = 1; i <= attempts; i += 1) {
    try {
      return await fn();
    } catch (err) {
      lastErr = err;
      if (i < attempts) {
        console.warn(`[al-compile] ${label} attempt ${i}/${attempts} failed (${err.message}); retrying...`);
        await new Promise((r) => setTimeout(r, delayMs * i));
      }
    }
  }
  throw lastErr;
}

async function getOAuthToken({ tenantId, clientId, clientSecret, scope }) {
  const params = new URLSearchParams({
    grant_type: 'client_credentials',
    client_id: clientId,
    client_secret: clientSecret,
    scope,
  });
  const data = await fetchJson(`https://login.microsoftonline.com/${tenantId}/oauth2/v2.0/token`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: params.toString(),
  });
  if (!data.access_token) {
    throw new Error(`No access_token returned for scope ${scope}`);
  }
  return data.access_token;
}

async function resolveAppSourceAppVersion(productId) {
  const aadSecret = process.env.DEVOPS_APPSOURCE_AAD_APP_SECRET;
  if (!aadSecret) {
    throw new Error(
      'DEVOPS_APPSOURCE_AAD_APP_SECRET is required for AppSource previous-version comparison (--compare-app).'
    );
  }
  const { aadAppId, aadTenantId, akvName, akvSecretName, clientId } = APPSOURCE_DEFAULTS;

  return withRetries('Resolve AppSource live version', async () => {
    const kvToken = await getOAuthToken({
      tenantId: aadTenantId,
      clientId: aadAppId,
      clientSecret: aadSecret,
      scope: 'https://vault.azure.net/.default',
    });

    const kvSecret = await fetchJson(
      `https://${akvName}.vault.azure.net/secrets/${akvSecretName}?api-version=7.4`,
      { headers: { Authorization: `Bearer ${kvToken}` } }
    );
    if (!kvSecret.value) {
      throw new Error(`Key Vault secret ${akvName}/${akvSecretName} returned empty value`);
    }

    const pcToken = await getOAuthToken({
      tenantId: aadTenantId,
      clientId,
      clientSecret: kvSecret.value,
      scope: 'https://api.partner.microsoft.com/.default',
    });
    const pcHeaders = { Authorization: `Bearer ${pcToken}`, Accept: 'application/json' };

    const branches = await fetchJson(
      `https://api.partner.microsoft.com/v1.0/ingestion/products/${productId}/branches/getByModule(module=Property)`,
      { headers: pcHeaders }
    );
    const rootBranches = (branches.value || []).filter((b) => !b.variantID);
    if (rootBranches.length !== 1 || !rootBranches[0].currentDraftInstanceID) {
      throw new Error(`Unable to locate unique Property branch for AppSource product ${productId}`);
    }

    const props = await fetchJson(
      `https://api.partner.microsoft.com/v1.0/ingestion/products/${productId}/properties/getByInstanceID(instanceID=${rootBranches[0].currentDraftInstanceID})`,
      { headers: pcHeaders }
    );
    const appVersion = props.value?.[0]?.appVersion;
    if (!appVersion) {
      throw new Error(`Partner Center Property response had no appVersion for product ${productId}`);
    }
    return String(appVersion).trim();
  });
}

function toNuGetCompareVersion(appVersion) {
  const parts = String(appVersion).trim().split('.').map((p) => Number(p));
  if (parts.some((n) => Number.isNaN(n))) {
    throw new Error(`Invalid compare app version: "${appVersion}"`);
  }
  if (parts.length === 4) {
    // Matches NuGet.NaviPartner.NPRetail.psm1: 2900.159.0.10000 -> NuGet package version 159.0.10000
    return `${parts[1]}.${parts[2]}.${parts[3]}`;
  }
  if (parts.length === 3) {
    return `${parts[0]}.${parts[1]}.${parts[2]}`;
  }
  throw new Error(`Expected 3- or 4-part version for compare app, got "${appVersion}"`);
}

function readAppManifestVersion(appBuf) {
  // BC .app files have a 40-byte NAVX header followed by a standard ZIP archive containing NavxManifest.xml.
  if (appBuf.length <= 40 || appBuf.subarray(0, 4).toString('ascii') !== 'NAVX') {
    return null;
  }
  const zipBuf = appBuf.subarray(40);
  const manifestEntries = extractZipEntries(
    zipBuf,
    (name) => path.posix.basename(name).toLowerCase() === 'navxmanifest.xml'
  );
  if (manifestEntries.length === 0) return null;
  const xml = manifestEntries[0].data.toString('utf8');
  const m = /<App\b[^>]*\bVersion="([^"]+)"/i.exec(xml);
  return m ? m[1] : null;
}

function selectCompareAppEntry(nupkgBuf, appName, bcMajor) {
  const cleanAppName = appName.replace(/[ .]/g, '_');
  const expectedMetaName = `${cleanAppName}.MetaData.json`.toLowerCase();
  const expectedAppName = `${cleanAppName}.app`.toLowerCase();

  const entries = extractZipEntries(nupkgBuf, (name) => {
    const base = path.posix.basename(name).toLowerCase();
    return base === expectedMetaName || base === 'metadata.json' || base === expectedAppName;
  });

  const metaEntries = entries.filter((e) => path.posix.basename(e.name).toLowerCase() === expectedMetaName);
  const fallbackMetaEntries =
    metaEntries.length > 0
      ? metaEntries
      : entries.filter((e) => path.posix.basename(e.name).toLowerCase() === 'metadata.json');

  const candidates = [];
  for (const metaEntry of fallbackMetaEntries) {
    const dir = path.posix.dirname(metaEntry.name);
    const appEntry = entries.find(
      (e) => path.posix.dirname(e.name) === dir && path.posix.basename(e.name).toLowerCase() === expectedAppName
    );
    if (!appEntry) continue;
    const meta = JSON.parse(metaEntry.data.toString('utf8').replace(/^\uFEFF/, ''));
    const appVer = String(meta['Application Version'] || '');
    const alAppVer = String(meta['AL Application Version'] || '');
    const appVerMajor = Number(appVer.split('.')[0]);
    if (appVerMajor === bcMajor) {
      candidates.push({ appVer, alAppVer, appEntry });
    }
  }

  if (candidates.length === 0) {
    throw new Error(
      `No BC${bcMajor}-compatible ${cleanAppName}.app found inside NaviPartner compare NuGet package`
    );
  }
  // Matches NuGet.NaviPartner.NPRetail.psm1: pick lowest matching minor >= bcMajor.0 (or highest available in major).
  candidates.sort((a, b) => compareVersions(a.appVer, b.appVer));
  return candidates[0];
}

async function resolveCompareVersion(wfConfig, compareVersionOverride) {
  if (compareVersionOverride) {
    return compareVersionOverride;
  }
  const mode = String(wfConfig.useCompareAppVersion || '').trim();
  if (mode === 'appsource') {
    if (!wfConfig.appSourceProductId) {
      throw new Error('Workflows.config.json is missing appSourceProductId for useCompareAppVersion="appsource"');
    }
    return resolveAppSourceAppVersion(wfConfig.appSourceProductId);
  }
  if (mode && mode !== 'latest') {
    return mode;
  }
  throw new Error(`Unsupported useCompareAppVersion="${mode}" without --compare-version`);
}

async function ensureCompareApp({ bcMajor, appManifest, wfConfig, compareVersionOverride, cacheDir }) {
  const azurePat = process.env.DEVOPS_AZURE_DEVOPS_TOKEN;
  if (!azurePat) {
    throw new Error(
      'DEVOPS_AZURE_DEVOPS_TOKEN is required to download the previous-version compare app (--compare-app).'
    );
  }

  const resolvedCompareVersion = await resolveCompareVersion(wfConfig, compareVersionOverride);
  if (!compareVersionOverride && String(wfConfig.useCompareAppVersion || '').trim() === 'appsource') {
    console.log(`[al-compile] Resolved live AppSource compare version: ${resolvedCompareVersion}`);
  } else if (compareVersionOverride) {
    console.log(`[al-compile] Using provided compare version: ${resolvedCompareVersion}`);
  }

  const nugetPkgVersion = toNuGetCompareVersion(resolvedCompareVersion);
  const sanitize = (s) => String(s || '').replace(/[ _.]/g, '');
  const pkgId = `${sanitize(appManifest.publisher)}.${sanitize(appManifest.name)}`.toLowerCase();

  const compareDir = path.join(cacheDir, 'compare', `bc${bcMajor}`, nugetPkgVersion);
  const metaPath = path.join(compareDir, 'compare-meta.json');
  if (fs.existsSync(metaPath)) {
    const cached = JSON.parse(fs.readFileSync(metaPath, 'utf8'));
    if (cached.appFileName && cached.compareAppVersion && fs.existsSync(path.join(compareDir, cached.appFileName))) {
      console.log(
        `[al-compile] Using cached BC${bcMajor} compare app ${cached.compareAppVersion} (${path.join(compareDir, cached.appFileName)})`
      );
      return { dir: compareDir, version: cached.compareAppVersion, filePath: path.join(compareDir, cached.appFileName) };
    }
  }

  const feeds = [];
  if (wfConfig.NuGetFeed) feeds.push(wfConfig.NuGetFeed);
  for (const f of NAVIPARTNER_NUGET_FEEDS) {
    if (!feeds.includes(f)) feeds.push(f);
  }

  const authHeader = `Basic ${Buffer.from(`:${azurePat}`, 'utf8').toString('base64')}`;
  let nupkgBuf = null;
  let downloadedFrom = null;

  for (const feedUrl of feeds) {
    try {
      const serviceIndex = await fetchJson(feedUrl, { headers: { Authorization: authHeader } });
      const flatRes = (serviceIndex.resources || []).find(
        (r) => typeof r['@type'] === 'string' && r['@type'].startsWith('PackageBaseAddress')
      );
      if (!flatRes?.['@id']) continue;
      const flatBase = flatRes['@id'].replace(/\/+$/, '');
      const versionsRes = await fetch(`${flatBase}/${pkgId}/index.json`, {
        headers: { Authorization: authHeader },
      });
      if (!versionsRes.ok) continue;
      const versionsJson = await versionsRes.json();
      const versions = versionsJson.versions || [];
      const exactMatch =
        versions.find((v) => v.toLowerCase() === nugetPkgVersion.toLowerCase()) ||
        versions.find((v) => compareVersions(v, nugetPkgVersion) === 0);
      if (!exactMatch) continue;

      const nupkgUrl = `${flatBase}/${pkgId}/${exactMatch.toLowerCase()}/${pkgId}.${exactMatch.toLowerCase()}.nupkg`;
      console.log(`[al-compile] Downloading compare package ${pkgId}@${exactMatch} from ${feedUrl}...`);
      nupkgBuf = await fetchBuffer(nupkgUrl, { headers: { Authorization: authHeader } });
      downloadedFrom = feedUrl;
      break;
    } catch (err) {
      console.warn(`[al-compile] Compare feed ${feedUrl} lookup failed (${err.message}); trying next...`);
    }
  }

  if (!nupkgBuf) {
    throw new Error(
      `Could not find compare package ${pkgId}@${nugetPkgVersion} in NaviPartner Azure DevOps NuGet feeds`
    );
  }

  const selected = selectCompareAppEntry(nupkgBuf, appManifest.name, bcMajor);
  const manifestVersion = readAppManifestVersion(selected.appEntry.data);
  const compareAppVersion = manifestVersion || selected.alAppVer;
  if (!compareAppVersion) {
    throw new Error(`Could not determine AL version of extracted compare app from ${pkgId}@${nugetPkgVersion}`);
  }

  const cleanAppName = appManifest.name.replace(/[ .]/g, '_');
  const appFileName = `npr_${cleanAppName}_${compareAppVersion}.app`;
  const tmpDir = `${compareDir}.tmp.${process.pid}`;
  fs.rmSync(tmpDir, { recursive: true, force: true });
  fs.mkdirSync(tmpDir, { recursive: true });
  fs.writeFileSync(path.join(tmpDir, appFileName), selected.appEntry.data);
  fs.writeFileSync(
    path.join(tmpDir, 'compare-meta.json'),
    JSON.stringify({ pkgId, nugetPkgVersion, compareAppVersion, appFileName, downloadedFrom }, null, 2) + '\n',
    'utf8'
  );
  fs.rmSync(compareDir, { recursive: true, force: true });
  fs.mkdirSync(path.dirname(compareDir), { recursive: true });
  fs.renameSync(tmpDir, compareDir);

  const finalPath = path.join(compareDir, appFileName);
  console.log(`[al-compile] Ready BC${bcMajor} compare app ${compareAppVersion} (${finalPath})`);
  return { dir: compareDir, version: compareAppVersion, filePath: finalPath };
}

/**
 * Pure-Node ZIP reader supporting stored (0) and deflate (8) entries so NuGet `.nupkg`
 * packages extract identically across Linux, macOS, and Windows without external tools.
 */
function extractZipEntries(zipBuf, filterFn) {
  let eocdOffset = -1;
  const minOffset = Math.max(0, zipBuf.length - 65557);
  for (let i = zipBuf.length - 22; i >= minOffset; i -= 1) {
    if (zipBuf.readUInt32LE(i) === 0x06054b50) {
      eocdOffset = i;
      break;
    }
  }
  if (eocdOffset === -1) {
    throw new Error('Invalid ZIP archive: end of central directory not found');
  }

  const totalEntries = zipBuf.readUInt16LE(eocdOffset + 10);
  const cdOffset = zipBuf.readUInt32LE(eocdOffset + 16);
  const extracted = [];
  let pos = cdOffset;

  for (let i = 0; i < totalEntries; i += 1) {
    if (zipBuf.readUInt32LE(pos) !== 0x02014b50) {
      throw new Error(`Invalid ZIP central directory header at offset ${pos}`);
    }
    const method = zipBuf.readUInt16LE(pos + 10);
    const compSize = zipBuf.readUInt32LE(pos + 20);
    const nameLen = zipBuf.readUInt16LE(pos + 28);
    const extraLen = zipBuf.readUInt16LE(pos + 30);
    const commentLen = zipBuf.readUInt16LE(pos + 32);
    const localOffset = zipBuf.readUInt32LE(pos + 42);
    const rawName = zipBuf.subarray(pos + 46, pos + 46 + nameLen).toString('utf8');
    const name = decodeURIComponent(rawName.replace(/\\/g, '/'));
    pos += 46 + nameLen + extraLen + commentLen;

    if (name.endsWith('/') || !filterFn(name)) continue;

    if (zipBuf.readUInt32LE(localOffset) !== 0x04034b50) {
      throw new Error(`Invalid ZIP local header for ${name}`);
    }
    const localNameLen = zipBuf.readUInt16LE(localOffset + 26);
    const localExtraLen = zipBuf.readUInt16LE(localOffset + 28);
    const dataStart = localOffset + 30 + localNameLen + localExtraLen;
    const compData = zipBuf.subarray(dataStart, dataStart + compSize);

    let data;
    if (method === 0) {
      data = Buffer.from(compData);
    } else if (method === 8) {
      data = zlib.inflateRawSync(compData);
    } else {
      throw new Error(`Unsupported ZIP compression method ${method} for ${name}`);
    }
    extracted.push({ name, data });
  }
  return extracted;
}

async function resolveLatestVersion(feedBase, pkgId, majorPrefix) {
  const index = await fetchJson(`${feedBase}/${pkgId}/index.json`);
  const all = (index.versions || []).filter((v) => v.startsWith(`${majorPrefix}.`));
  if (all.length === 0) {
    throw new Error(`No version starting with "${majorPrefix}." found for NuGet package ${pkgId}`);
  }
  const stable = all.filter((v) => !v.includes('-'));
  const candidates = stable.length > 0 ? stable : all;
  candidates.sort(compareVersions);
  return candidates[candidates.length - 1];
}

function getInstalledDotnetMajors() {
  const res = spawnSync('dotnet', ['--list-runtimes'], { encoding: 'utf8' });
  if (res.status !== 0 || !res.stdout) return [];
  const majors = new Set();
  for (const line of res.stdout.split(/\r?\n/)) {
    const m = /^Microsoft\.NETCore\.App\s+(\d+)\./.exec(line.trim());
    if (m) majors.add(Number(m[1]));
  }
  return [...majors].sort((a, b) => b - a);
}

function pickBestDotnetTarget(entries, installedMajors) {
  for (const major of installedMajors) {
    const match = entries.find((e) => e.name.includes(`/net${major}.0/`));
    if (match) return match;
  }
  return [...entries].sort((a, b) => {
    const ma = Number(/\/net(\d+)\./.exec(a.name)?.[1] || 0);
    const mb = Number(/\/net(\d+)\./.exec(b.name)?.[1] || 0);
    return mb - ma;
  })[0];
}

function getCachedRuntimeMajor(alcPath) {
  const cfgPath = path.join(path.dirname(alcPath), 'alc.runtimeconfig.json');
  if (!fs.existsSync(cfgPath)) return null;
  try {
    const cfg = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
    const frameworks = cfg.runtimeOptions?.frameworks || (cfg.runtimeOptions?.framework ? [cfg.runtimeOptions.framework] : []);
    const netCore = frameworks.find((f) => f?.name === 'Microsoft.NETCore.App') || frameworks[0];
    const ver = String(netCore?.version || '');
    const m = /^(\d+)\./.exec(ver);
    return m ? Number(m[1]) : null;
  } catch {
    return null;
  }
}

function canUseNativeCompiler() {
  return (process.platform === 'win32' || process.platform === 'linux') && process.arch === 'x64';
}

function isCachedCompilerCompatible(meta) {
  if (!meta?.alcPath || !fs.existsSync(meta.alcPath)) return false;
  if (!meta.useDotnet && !canUseNativeCompiler()) return false;
  // Framework-dependent builds (portable alc.dll and Windows tools/net*.0/any/alc.exe) declare
  // `framework`/`frameworks` in alc.runtimeconfig.json; self-contained lib/ builds use `includedFrameworks`.
  const requiredMajor = getCachedRuntimeMajor(meta.alcPath);
  if (requiredMajor !== null) {
    const installedMajors = getInstalledDotnetMajors();
    if (!installedMajors.includes(requiredMajor)) return false;
  }
  return true;
}

function selectCompilerEntry(allEntries) {
  const installedMajors = getInstalledDotnetMajors();
  const isWin = process.platform === 'win32';
  if (canUseNativeCompiler()) {
    const nativeBin = isWin ? 'alc.exe' : 'alc';
    const libNative = allEntries.filter(
      (e) => e.name.startsWith('lib/') && path.posix.basename(e.name) === nativeBin
    );
    if (libNative.length > 0) {
      return { entry: pickBestDotnetTarget(libNative, installedMajors), binName: nativeBin, useDotnet: false };
    }
    const anyNative = allEntries.filter((e) => path.posix.basename(e.name) === nativeBin);
    if (anyNative.length > 0) {
      return { entry: pickBestDotnetTarget(anyNative, installedMajors), binName: nativeBin, useDotnet: false };
    }
  }

  // Portable cross-platform .NET tool (`tools/net8.0/any/alc.dll`, `tools/net10.0/any/alc.dll`).
  // Prefer `tools/` over `lib/` because BC27 also ships `lib/net8.0/win-x64/alc.dll`.
  const toolsDllEntries = allEntries.filter(
    (e) => e.name.startsWith('tools/') && path.posix.basename(e.name) === 'alc.dll'
  );
  const dllEntries =
    toolsDllEntries.length > 0
      ? toolsDllEntries
      : allEntries.filter((e) => path.posix.basename(e.name) === 'alc.dll');
  if (dllEntries.length === 0) return null;

  return { entry: pickBestDotnetTarget(dllEntries, installedMajors), binName: 'alc.dll', useDotnet: true };
}

async function ensureCompiler(bcMajor, cacheDir) {
  const runtimeMajor = bcMajor - 11;
  const isWin = process.platform === 'win32';
  const isLinux = process.platform === 'linux';
  // `.Development.Tools.Linux` ships x86-64 Linux ELF binaries (BC27/BC28). Everywhere else
  // (Windows, macOS, ARM64, and BC29+ runtime >= 18), use the portable `Development.Tools` package.
  const candidatePkgIds =
    isLinux && process.arch === 'x64' && runtimeMajor < 18
      ? [
          'microsoft.dynamics.businesscentral.development.tools.linux',
          'microsoft.dynamics.businesscentral.development.tools',
        ]
      : ['microsoft.dynamics.businesscentral.development.tools'];

  const compilerBaseDir = path.join(cacheDir, 'compiler', `bc${bcMajor}`);
  const metaPath = path.join(compilerBaseDir, 'compiler-meta.json');
  if (fs.existsSync(metaPath)) {
    const meta = JSON.parse(fs.readFileSync(metaPath, 'utf8'));
    if (isCachedCompilerCompatible(meta)) {
      console.log(
        `[al-compile] Using cached official AL compiler ${meta.version} (${meta.useDotnet ? 'dotnet ' : ''}${meta.alcPath})`
      );
      return meta;
    }
    console.log(
      `[al-compile] Cached BC${bcMajor} compiler is incompatible with current host (${process.platform}/${process.arch}) or .NET runtimes; re-extracting...`
    );
  }

  let chosen = null;
  for (const pkgId of candidatePkgIds) {
    const version = await resolveLatestVersion(NUGET_ORG_FLAT, pkgId, String(runtimeMajor));
    console.log(`[al-compile] Downloading official AL compiler ${pkgId}@${version}...`);
    const url = `${NUGET_ORG_FLAT}/${pkgId}/${version}/${pkgId}.${version}.nupkg`;
    const buf = await fetchBuffer(url);
    const allEntries = extractZipEntries(buf, (name) => name.startsWith('lib/') || name.startsWith('tools/'));
    const selected = selectCompilerEntry(allEntries);
    if (selected) {
      chosen = { pkgId, version, allEntries, ...selected };
      break;
    }
    console.log(`[al-compile] No alc binary in ${pkgId}@${version}; trying next package...`);
  }

  if (!chosen) {
    throw new Error(`Could not find alc in any Development.Tools package for BC${bcMajor} (runtime ${runtimeMajor}.x)`);
  }

  const { pkgId, version, allEntries, entry: alcEntry, binName, useDotnet } = chosen;
  const tmpDir = `${compilerBaseDir}.tmp.${process.pid}`;
  fs.rmSync(tmpDir, { recursive: true, force: true });
  fs.mkdirSync(tmpDir, { recursive: true });

  const sourceDir = path.posix.dirname(alcEntry.name) + '/';
  let resolvedAlc = null;
  for (const entry of allEntries) {
    if (!entry.name.startsWith(sourceDir)) continue;
    const rel = entry.name.slice(sourceDir.length);
    if (!rel) continue;
    const outPath = path.join(tmpDir, rel);
    fs.mkdirSync(path.dirname(outPath), { recursive: true });
    fs.writeFileSync(outPath, entry.data);
    if (rel === binName) {
      resolvedAlc = outPath;
    }
  }
  if (!resolvedAlc || !fs.existsSync(resolvedAlc)) {
    throw new Error(`Could not extract ${binName} from ${sourceDir} in ${pkgId}@${version}`);
  }
  if (!isWin && !useDotnet) {
    fs.chmodSync(resolvedAlc, 0o755);
  }

  const binDir = path.dirname(resolvedAlc);
  const meta = {
    pkgId,
    version,
    useDotnet,
    alcPath: path.join(compilerBaseDir, path.relative(tmpDir, resolvedAlc)),
    analyzerDir: path.join(compilerBaseDir, path.relative(tmpDir, binDir)),
  };
  fs.writeFileSync(path.join(tmpDir, 'compiler-meta.json'), JSON.stringify(meta, null, 2) + '\n', 'utf8');
  fs.rmSync(compilerBaseDir, { recursive: true, force: true });
  fs.mkdirSync(path.dirname(compilerBaseDir), { recursive: true });
  fs.renameSync(tmpDir, compilerBaseDir);
  console.log(`[al-compile] Cached official AL compiler ${version} (${sourceDir}${binName})`);
  return meta;
}

function parseNuspecDependencies(nuspecXml) {
  const deps = [];
  const re = /<dependency\b[^>]*\bid="([^"]+)"/gi;
  let m;
  while ((m = re.exec(nuspecXml)) !== null) {
    deps.push(m[1].toLowerCase());
  }
  return deps;
}

async function ensureSymbols(bcMajor, includeTests, cacheDir) {
  const roots = includeTests
    ? [...ROOT_CORE_SYMBOL_PACKAGES, ...ROOT_TEST_SYMBOL_PACKAGES]
    : [...ROOT_CORE_SYMBOL_PACKAGES];

  // Folder name carries the version policy so caches resolved under an older policy are never reused.
  const symbolsDir = path.join(cacheDir, 'symbols', `bc${bcMajor}.0`);
  fs.mkdirSync(symbolsDir, { recursive: true });
  const closureMarker = path.join(symbolsDir, includeTests ? '.closure-with-tests.json' : '.closure-core.json');

  if (fs.existsSync(closureMarker)) {
    const meta = JSON.parse(fs.readFileSync(closureMarker, 'utf8'));
    if (Array.isArray(meta.packages) && meta.packages.every((p) => fs.existsSync(path.join(symbolsDir, `.${p}.done`)))) {
      console.log(`[al-compile] Using cached BC${bcMajor} Microsoft symbols (${meta.packages.length} packages)`);
      return symbolsDir;
    }
  }

  console.log(`[al-compile] Resolving & downloading BC${bcMajor} Microsoft symbol closure from MSSymbols...`);
  const seen = new Set();
  const queue = [...roots];
  let downloaded = 0;

  while (queue.length > 0) {
    const batch = [];
    while (queue.length > 0) {
      const id = queue.shift();
      if (!seen.has(id)) {
        seen.add(id);
        batch.push(id);
      }
    }
    if (batch.length === 0) break;

    const discoveredDeps = await Promise.all(
      batch.map(async (pkgId) => {
        const markerPath = path.join(symbolsDir, `.${pkgId}.done`);
        if (fs.existsSync(markerPath)) {
          try {
            const cached = JSON.parse(fs.readFileSync(markerPath, 'utf8'));
            if (Array.isArray(cached.deps)) return cached.deps;
          } catch {
            // legacy marker without deps; refetch metadata below
          }
        }
        const version = await resolveLatestVersion(MS_SYMBOLS_FLAT, pkgId, `${bcMajor}.0`);
        const url = `${MS_SYMBOLS_FLAT}/${pkgId}/${version}/${pkgId}.${version}.nupkg`;
        const buf = await fetchBuffer(url);
        const entries = extractZipEntries(
          buf,
          (name) => name.toLowerCase().endsWith('.app') || name.toLowerCase().endsWith('.nuspec')
        );
        const appEntries = entries.filter((e) => e.name.toLowerCase().endsWith('.app'));
        const nuspecEntry = entries.find((e) => e.name.toLowerCase().endsWith('.nuspec'));
        if (appEntries.length === 0) {
          throw new Error(`No .app symbol file found inside ${pkgId}@${version}`);
        }
        for (const entry of appEntries) {
          const baseName = path.basename(entry.name);
          const dest = path.join(symbolsDir, baseName);
          const tmp = `${dest}.tmp.${process.pid}`;
          fs.writeFileSync(tmp, entry.data);
          fs.renameSync(tmp, dest);
        }
        const deps = nuspecEntry ? parseNuspecDependencies(nuspecEntry.data.toString('utf8')) : [];
        fs.writeFileSync(markerPath, JSON.stringify({ version, deps }) + '\n', 'utf8');
        downloaded += 1;
        return deps;
      })
    );

    for (const depList of discoveredDeps) {
      for (const dep of depList) {
        if (!seen.has(dep)) queue.push(dep);
      }
    }
  }

  fs.writeFileSync(closureMarker, JSON.stringify({ bcMajor, packages: [...seen].sort() }, null, 2) + '\n', 'utf8');
  console.log(
    `[al-compile] Ready BC${bcMajor} Microsoft symbols (${seen.size} packages total, ${downloaded} downloaded) in ${symbolsDir}`
  );
  return symbolsDir;
}

function buildEffectiveRuleset(sourceRulesetPath, tempDir, label) {
  const ruleset = JSON.parse(fs.readFileSync(sourceRulesetPath, 'utf8'));
  const rules = Array.isArray(ruleset.rules) ? [...ruleset.rules] : [];
  if (!rules.some((r) => r.id === 'AL0848')) {
    rules.push({
      id: 'AL0848',
      action: 'Error',
      justification: "'{0}' is a keyword from version '{1}'.",
    });
  }
  ruleset.rules = rules;
  const outPath = path.join(tempDir, `${label}.ruleset.json`);
  fs.writeFileSync(outPath, JSON.stringify(ruleset, null, 2) + '\n', 'utf8');
  return outPath;
}

function summarizeErrorLog(errorLogPath) {
  if (!fs.existsSync(errorLogPath)) return { errors: [], warningCount: 0 };
  const parsed = JSON.parse(fs.readFileSync(errorLogPath, 'utf8'));
  const issues = parsed.issues || [];
  const errors = [];
  let warningCount = 0;

  for (const issue of issues) {
    const severity = issue.properties?.severity || 'Info';
    if (severity === 'Error') {
      const target = issue.locations?.[0]?.analysisTarget?.[0];
      const file = target?.uri ? path.relative(REPO_ROOT, target.uri) : '';
      const line = target?.region?.startLine || 1;
      const col = target?.region?.startColumn || 1;
      errors.push({
        ruleId: issue.ruleId,
        message: issue.shortMessage || issue.fullMessage || '',
        file,
        line,
        col,
      });
    } else if (severity === 'Warning') {
      warningCount += 1;
    }
  }
  return { errors, warningCount };
}

function emitAlcSummary({ label, status, errors, warningCount, sec }) {
  if (process.env.GITHUB_ACTIONS === 'true') {
    for (const err of errors.slice(0, 50)) {
      const loc = err.file ? `file=${err.file},line=${err.line},col=${err.col}` : '';
      console.log(`::error ${loc}::${err.ruleId}: ${err.message}`);
    }
  }

  console.log(
    `[al-compile] ${label} finished in ${sec}s (exit=${status}, errors=${errors.length}, warnings=${warningCount})`
  );
}

function flushBufferedAlcResult(res) {
  console.log(`[al-compile] Compiled ${res.label} (analyzers: ${res.analyzers.join(', ')})`);
  if (res.stdout) process.stdout.write(res.stdout);
  if (res.stderr) process.stderr.write(res.stderr);
  emitAlcSummary(res);
}

function runAlc({
  label,
  compiler,
  projectDir,
  packageCachePaths,
  outAppPath,
  rulesetPath,
  analyzers,
  errorLogPath,
  buffered = false,
  activeChildren = null,
}) {
  const analyzerFlags = analyzers.map((name) => {
    const dll = ANALYZER_DLLS[name];
    if (!dll) throw new Error(`Unknown analyzer: ${name}`);
    const fullPath = path.join(compiler.analyzerDir, dll);
    if (!fs.existsSync(fullPath)) {
      throw new Error(`Analyzer DLL not found: ${fullPath}`);
    }
    return `/analyzer:${fullPath}`;
  });

  const args = [
    `/project:${projectDir}`,
    ...packageCachePaths.map((p) => `/packagecachepath:${p}`),
    `/out:${outAppPath}`,
    `/ruleset:${rulesetPath}`,
    ...analyzerFlags,
    '/generatereportlayout-',
    '/parallel+',
    '/errorsonlyinconsole',
    `/errorlog:${errorLogPath}`,
  ];

  if (!buffered) {
    console.log(
      `[al-compile] Compiling ${label} (analyzers: ${analyzers.join(', ')})...`
    );
  }
  const t0 = Date.now();
  const cmd = compiler.useDotnet ? 'dotnet' : compiler.alcPath;
  const cmdArgs = compiler.useDotnet ? [compiler.alcPath, ...args] : args;

  return new Promise((resolve, reject) => {
    const child = spawn(cmd, cmdArgs, {
      cwd: REPO_ROOT,
      stdio: buffered ? ['ignore', 'pipe', 'pipe'] : 'inherit',
    });
    if (activeChildren) activeChildren.add(child);

    let stdout = '';
    let stderr = '';
    if (buffered) {
      child.stdout.on('data', (chunk) => {
        stdout += chunk.toString('utf8');
      });
      child.stderr.on('data', (chunk) => {
        stderr += chunk.toString('utf8');
      });
    }

    child.on('error', (err) => {
      if (activeChildren) activeChildren.delete(child);
      reject(err);
    });

    child.on('close', (status, signal) => {
      if (activeChildren) activeChildren.delete(child);
      try {
        const sec = ((Date.now() - t0) / 1000).toFixed(1);
        const { errors, warningCount } = summarizeErrorLog(errorLogPath);
        const result = {
          label,
          analyzers,
          status,
          ok: status === 0 && errors.length === 0,
          errors,
          warningCount,
          sec,
          stdout,
          stderr,
        };
        if (!buffered) {
          emitAlcSummary(result);
        }
        resolve(result);
      } catch (err) {
        reject(
          new Error(
            `Failed to process alc result for ${label} (exit=${status}, signal=${signal}): ${err.message}`
          )
        );
      }
    });
  });
}

function prepareTestManifest(origBuf, bcMajor, runtimeVer, preprocessorSymbols, appId) {
  const manifest = JSON.parse(origBuf.toString('utf8'));
  manifest.platform = '1.0.0.0';
  manifest.application = `${bcMajor}.0.0.0`;
  manifest.runtime = runtimeVer;
  manifest.preprocessorSymbols = preprocessorSymbols;
  for (const dep of manifest.dependencies || []) {
    if (dep.publisher === 'Microsoft' || dep.id === appId) {
      dep.version = `${bcMajor}.0.0.0`;
    }
  }
  return JSON.stringify(manifest, null, 2);
}

async function main() {
  const {
    bcMajor,
    skipTests,
    compareApp,
    printCompareVersion,
    compareVersionOverride,
    cacheDir,
  } = parseArgs(process.argv.slice(2));
  const wfConfig = JSON.parse(fs.readFileSync(WORKFLOWS_CONFIG_PATH, 'utf8'));

  if (printCompareVersion) {
    const version = await resolveCompareVersion(wfConfig, compareVersionOverride);
    process.stdout.write(`${version}\n`);
    return;
  }

  const runtimeVer = `${bcMajor - 11}.0`;
  const preprocessorSymbols = [`BC${bcMajor}`, `BC${bcMajor}00`];
  const configuredAnalyzers = Array.isArray(wfConfig.analyzers)
    ? wfConfig.analyzers
    : ['CodeCop', 'UICop', 'AppSourceCop'];

  const appJsonPath = path.join(REPO_ROOT, 'Application', 'app.json');
  const appSourceCopPath = path.join(REPO_ROOT, 'Application', 'AppSourceCop.json');
  const testAppJsonPath = path.join(REPO_ROOT, 'backend-tests', 'app.json');
  const propTestAppJsonPath = path.join(REPO_ROOT, 'property-tests', 'app.json');
  const origAppJson = fs.readFileSync(appJsonPath);
  const origAppSourceCopJson = fs.existsSync(appSourceCopPath) ? fs.readFileSync(appSourceCopPath) : null;
  const origTestAppJson = fs.readFileSync(testAppJsonPath);
  const origPropTestAppJson = fs.existsSync(propTestAppJsonPath)
    ? fs.readFileSync(propTestAppJsonPath)
    : null;
  const baseAppManifest = JSON.parse(origAppJson.toString('utf8'));

  console.log(
    `[al-compile] Target BC${bcMajor} (application=${bcMajor}.0.0.0, runtime=${runtimeVer}, preprocessorSymbols=${JSON.stringify(preprocessorSymbols)}, compareApp=${compareApp})`
  );

  const [compiler, symbolsDir, compareInfo] = await Promise.all([
    ensureCompiler(bcMajor, cacheDir),
    ensureSymbols(bcMajor, !skipTests, cacheDir),
    compareApp && configuredAnalyzers.includes('AppSourceCop')
      ? ensureCompareApp({
          bcMajor,
          appManifest: baseAppManifest,
          wfConfig,
          compareVersionOverride,
          cacheDir,
        })
      : Promise.resolve(null),
  ]);

  const workDir = fs.mkdtempSync(path.join(os.tmpdir(), `npcore-alc-bc${bcMajor}-`));
  const activeChildren = new Set();

  const restoreProjectFiles = () => {
    try {
      fs.writeFileSync(appJsonPath, origAppJson);
      if (origAppSourceCopJson !== null) {
        fs.writeFileSync(appSourceCopPath, origAppSourceCopJson);
      }
      fs.writeFileSync(testAppJsonPath, origTestAppJson);
      if (origPropTestAppJson !== null) {
        fs.writeFileSync(propTestAppJsonPath, origPropTestAppJson);
      }
    } catch {
      // best effort restore
    }
  };

  const onSignal = (sig) => {
    for (const child of activeChildren) {
      try {
        child.kill('SIGTERM');
      } catch {
        // ignore
      }
    }
    restoreProjectFiles();
    fs.rmSync(workDir, { recursive: true, force: true });
    process.exit(sig === 'SIGINT' ? 130 : 143);
  };
  process.on('SIGINT', onSignal);
  process.on('SIGTERM', onSignal);

  try {
    // Transform Application/app.json in place temporarily (always restored in finally).
    const appManifest = JSON.parse(origAppJson.toString('utf8'));
    appManifest.platform = '1.0.0.0';
    appManifest.application = `${bcMajor}.0.0.0`;
    appManifest.runtime = runtimeVer;
    appManifest.target = 'Cloud';
    appManifest.preprocessorSymbols = preprocessorSymbols;
    fs.writeFileSync(appJsonPath, JSON.stringify(appManifest, null, 2), 'utf8');

    // Configure AppSourceCop previous-version breaking-change comparison when enabled.
    const appPackageCaches = [symbolsDir];
    if (compareInfo && origAppSourceCopJson !== null) {
      const ascConfig = JSON.parse(origAppSourceCopJson.toString('utf8').replace(/^\uFEFF/, ''));
      ascConfig.version = compareInfo.version;
      fs.writeFileSync(appSourceCopPath, JSON.stringify(ascConfig, null, 2) + '\n', 'utf8');
      appPackageCaches.push(compareInfo.dir);
      console.log(
        `[al-compile] Enabled AppSourceCop previous-version comparison against ${compareInfo.version}`
      );
    }

    const appRuleset = buildEffectiveRuleset(
      path.join(REPO_ROOT, 'Application', wfConfig.rulesetFile || 'main.ruleset.json'),
      workDir,
      'application'
    );
    // Keep Application output in a read-only input directory separate from test app outputs so
    // parallel test compilations never observe each other's partially written .app files.
    const compiledAppDir = path.join(workDir, 'compiled-app');
    const compiledTestsDir = path.join(workDir, 'compiled-tests');
    fs.mkdirSync(compiledAppDir, { recursive: true });
    fs.mkdirSync(compiledTestsDir, { recursive: true });
    const appOutPath = path.join(compiledAppDir, `NaviPartner_NP Retail_${bcMajor}.app`);

    const appRes = await runAlc({
      label: `Application (BC${bcMajor})`,
      compiler,
      projectDir: path.join(REPO_ROOT, 'Application'),
      packageCachePaths: appPackageCaches,
      outAppPath: appOutPath,
      rulesetPath: appRuleset,
      analyzers: configuredAnalyzers,
      errorLogPath: path.join(workDir, 'application-errorlog.json'),
      activeChildren,
    });

    if (!appRes.ok) {
      process.exitCode = 1;
      return;
    }

    if (!skipTests) {
      // Skip AppSourceCop on test apps (matches navipartner/devops CompileApp.ps1).
      const testAnalyzers = configuredAnalyzers.filter((a) => a !== 'AppSourceCop');
      const testSpecs = [];

      fs.writeFileSync(
        testAppJsonPath,
        prepareTestManifest(origTestAppJson, bcMajor, runtimeVer, preprocessorSymbols, appManifest.id),
        'utf8'
      );
      testSpecs.push({
        label: `backend-tests (BC${bcMajor})`,
        projectDir: path.join(REPO_ROOT, 'backend-tests'),
        outAppPath: path.join(compiledTestsDir, `NaviPartner_NP Retail Tests_${bcMajor}.app`),
        rulesetPath: buildEffectiveRuleset(
          path.join(REPO_ROOT, 'backend-tests', wfConfig.rulesetFile || 'main.ruleset.json'),
          workDir,
          'backend-tests'
        ),
        errorLogPath: path.join(workDir, 'backend-tests-errorlog.json'),
      });

      if (origPropTestAppJson !== null) {
        fs.writeFileSync(
          propTestAppJsonPath,
          prepareTestManifest(origPropTestAppJson, bcMajor, runtimeVer, preprocessorSymbols, appManifest.id),
          'utf8'
        );
        testSpecs.push({
          label: `property-tests (BC${bcMajor})`,
          projectDir: path.join(REPO_ROOT, 'property-tests'),
          outAppPath: path.join(compiledTestsDir, `NaviPartner_NP Retail Property Tests_${bcMajor}.app`),
          rulesetPath: buildEffectiveRuleset(
            path.join(REPO_ROOT, 'property-tests', wfConfig.rulesetFile || 'main.ruleset.json'),
            workDir,
            'property-tests'
          ),
          errorLogPath: path.join(workDir, 'property-tests-errorlog.json'),
        });
      }

      const parallel = testSpecs.length > 1;
      if (parallel) {
        console.log(
          `[al-compile] Compiling ${testSpecs.map((s) => s.label).join(' and ')} in parallel...`
        );
      }
      const results = await Promise.all(
        testSpecs.map((spec) =>
          runAlc({
            ...spec,
            compiler,
            packageCachePaths: [symbolsDir, compiledAppDir],
            analyzers: testAnalyzers,
            buffered: parallel,
            activeChildren,
          })
        )
      );
      for (const res of results) {
        if (parallel) flushBufferedAlcResult(res);
        if (!res.ok) process.exitCode = 1;
      }
    }
  } finally {
    restoreProjectFiles();
    fs.rmSync(workDir, { recursive: true, force: true });
  }
}

main().catch((err) => {
  console.error(`[al-compile] Fatal error: ${err.stack || err.message}`);
  process.exit(1);
});
