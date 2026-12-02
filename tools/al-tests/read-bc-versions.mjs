import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const DEFAULT_CONFIG_PATH = path.join(REPO_ROOT, '.github', 'bc-versions.yml');

/**
 * Parses `.github/bc-versions.yml` (`latest` + `versions` list) using only Node stdlib
 * so CI `bc-versions` jobs need no `npm ci`.
 */
export function readBcVersionConfig(configPath = DEFAULT_CONFIG_PATH) {
  const raw = fs.readFileSync(configPath, 'utf8');
  const entries = [];
  let latest = null;
  let inVersions = false;
  let current = null;

  for (const [idx, rawLine] of raw.split(/\r?\n/).entries()) {
    const lineNo = idx + 1;
    const withoutComment = rawLine.replace(/#.*$/, '');
    if (!withoutComment.trim()) continue;

    const latestMatch = withoutComment.match(/^latest\s*:\s*(.+?)\s*$/);
    if (latestMatch) {
      inVersions = false;
      latest = latestMatch[1].trim().replace(/^(['"])(.*)\1$/, '$2');
      continue;
    }

    if (/^versions\s*:\s*$/.test(withoutComment)) {
      inVersions = true;
      continue;
    }
    if (!inVersions) continue;

    if (/^\S/.test(withoutComment)) {
      inVersions = false;
      continue;
    }

    const itemMatch = withoutComment.match(/^\s*-\s+([A-Za-z0-9_-]+)\s*:\s*(.+?)\s*$/);
    if (itemMatch) {
      if (current) entries.push(current);
      current = {};
      assignField(current, itemMatch[1], itemMatch[2], lineNo, configPath);
      continue;
    }

    const propMatch = withoutComment.match(/^\s+([A-Za-z0-9_-]+)\s*:\s*(.+?)\s*$/);
    if (propMatch && current) {
      assignField(current, propMatch[1], propMatch[2], lineNo, configPath);
      continue;
    }

    throw new Error(`Unsupported YAML syntax at ${configPath}:${lineNo}: ${rawLine}`);
  }
  if (current) entries.push(current);

  if (entries.length === 0) {
    throw new Error(`No entries found under "versions:" in ${configPath}`);
  }

  const seen = new Set();
  for (const entry of entries) {
    validateBcMajor(entry.bc, configPath);
    if (seen.has(entry.bc)) {
      throw new Error(`Duplicate BC version "${entry.bc}" in ${configPath}`);
    }
    seen.add(entry.bc);
    if (!entry.al_runner) {
      entry.al_runner = entry.bc;
    } else {
      validateBcTarget(entry.al_runner, configPath);
    }
    if (typeof entry.compare !== 'boolean') {
      entry.compare = false;
    }
  }

  if (latest === null) {
    latest = [...entries].sort((a, b) => Number(a.bc) - Number(b.bc)).at(-1).al_runner;
  } else {
    validateBcTarget(latest, configPath);
  }

  return { latest, versions: entries };
}

export function readBcVersions(configPath = DEFAULT_CONFIG_PATH) {
  return readBcVersionConfig(configPath).versions;
}

export function readLatestBcVersion(configPath = DEFAULT_CONFIG_PATH) {
  return readBcVersionConfig(configPath).latest;
}

function validateBcMajor(bc, configPath) {
  if (!bc || !/^\d+$/.test(bc)) {
    throw new Error(`Invalid or missing BC major "${bc}" in ${configPath}`);
  }
  const major = Number(bc);
  if (major < 24 || major > 40) {
    throw new Error(`Out-of-range BC major "${bc}" in ${configPath}`);
  }
}

function validateBcTarget(v, configPath) {
  if (!v || !/^\d+(?:\.\d+){0,3}$/.test(v)) {
    throw new Error(`Invalid BC target version "${v}" in ${configPath}`);
  }
  const major = Number(v.split('.')[0]);
  if (major < 24 || major > 40) {
    throw new Error(`Out-of-range BC target "${v}" in ${configPath}`);
  }
}

function assignField(target, key, rawVal, lineNo, configPath) {
  const val = rawVal.trim().replace(/^(['"])(.*)\1$/, '$2');
  if (key === 'bc' || key === 'al_runner') {
    target[key] = String(val);
  } else if (key === 'compare') {
    if (val === 'true') target.compare = true;
    else if (val === 'false') target.compare = false;
    else throw new Error(`Expected boolean for "compare" at ${configPath}:${lineNo}, got "${rawVal}"`);
  } else {
    target[key] = val;
  }
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const mode = process.argv[2] || '--matrix';
  const { latest, versions } = readBcVersionConfig();

  if (mode === '--matrix') {
    console.log(JSON.stringify({ include: versions.map(({ bc, compare }) => ({ bc, compare })) }));
  } else if (mode === '--versions') {
    console.log(JSON.stringify(versions.map((e) => e.bc)));
  } else if (mode === '--al-runner-versions') {
    console.log(JSON.stringify(versions.map((e) => e.al_runner)));
  } else if (mode === '--latest') {
    console.log(latest);
  } else {
    console.error(`Unknown mode "${mode}". Expected --matrix, --versions, --al-runner-versions, or --latest.`);
    process.exit(1);
  }
}
