import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import * as esbuild from 'esbuild-wasm';
import {
  discoverActionMarkers,
  extractAlStringLiteral,
  formatAlStringLiteral,
  REPO_ROOT,
  toPosixRel,
} from './markers.mjs';

const BASELINE_PATH = path.join(REPO_ROOT, 'tools', 'pos-actions', 'minify-baseline.json');

const args = process.argv.slice(2);
const modeWrite = args.includes('--write');
const modeAll = args.includes('--all');
const modeCheck = args.includes('--check') || !modeWrite;
const updateBaseline = args.includes('--update-baseline');
const strict = args.includes('--strict');

function canonicalizePath(p) {
  if (!p) return null;
  try {
    return fs.realpathSync.native(p);
  } catch {
    return path.resolve(p);
  }
}

function parsePathFlag(flagName) {
  const idx = args.indexOf(flagName);
  if (idx === -1) return null;
  const val = args[idx + 1];
  if (!val || val.startsWith('--')) {
    console.error(`Missing file path argument after ${flagName}`);
    process.exit(1);
  }
  const fromCwd = path.resolve(process.cwd(), val);
  if (fs.existsSync(fromCwd)) return canonicalizePath(fromCwd);
  return canonicalizePath(path.resolve(REPO_ROOT, val));
}

const filterFile = parsePathFlag('--file');
const filterJs = parsePathFlag('--js');

if (updateBaseline && (filterFile || filterJs)) {
  console.error(
    'Refusing to run --update-baseline with --file or --js; run without file filters to update minify-baseline.json.'
  );
  process.exit(1);
}

const STANDALONE_AL_LITERAL_RE = /^\s*'(?:[^']|'')*'\s*[;+]?\s*$/;

function sha256(text) {
  return crypto.createHash('sha256').update(text, 'utf8').digest('hex');
}

function normalizeEol(text) {
  return text.replace(/\r\n/g, '\n');
}

function driftKey(alRel, jsRel) {
  return `${alRel}::${jsRel}`;
}

function loadBaseline() {
  if (strict || !fs.existsSync(BASELINE_PATH)) {
    return { malformedMarkers: [], missingJsFiles: [], driftedAlInjections: {} };
  }
  return JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8'));
}

function isBaselinedDrift(entry, baselineDrifted) {
  const rec = baselineDrifted?.[driftKey(entry.alRel, entry.jsRel)];
  if (!rec) return false;
  return rec.sourceSha256 === entry.sourceSha256 && rec.embeddedSha256 === entry.embeddedSha256;
}

// Mirrors NaviPartner.np-retail-workflow-language-support (esbuild-wasm 0.21.4)
// so Ctrl+S in VS Code matches CI byte-for-byte.
async function minifyPosActionJs(source, jsPath) {
  if (source.trim().length === 0) return '';
  const result = await esbuild.build({
    entryPoints: [jsPath],
    write: false,
    minify: true,
    logLevel: 'silent',
  });
  let out = result?.outputFiles?.[0]?.text ?? '';
  if (out.endsWith('\n')) out = out.slice(0, -1);
  if (/\/\/!/.test(out) && out.includes('\n')) {
    throw new Error(
      'Single-line legal comment (`//!`) cannot be flattened into a single-line AL string literal; use `//` or `/* ... */` instead.'
    );
  }
  out = out.replace(/\n/g, '\\n').replace(/\r/g, '\\r').replace(/\t/g, '\\t');
  return out.trim();
}

async function run() {
  let markers = discoverActionMarkers();
  if (filterFile) {
    markers = markers.filter((m) => canonicalizePath(m.alPath) === filterFile);
  }
  if (filterJs) {
    markers = markers.filter((m) => m.jsPath && canonicalizePath(m.jsPath) === filterJs);
  }
  if ((filterFile || filterJs) && markers.length === 0) {
    console.error(
      `No NPR_INJECT_FROM_FILE marker matched ${filterFile ? `--file ${filterFile}` : ''}${filterFile && filterJs ? ' ' : ''}${filterJs ? `--js ${filterJs}` : ''}.`
    );
    process.exit(1);
  }

  const baseline = loadBaseline();
  const baseMalformed = new Set(baseline.malformedMarkers ?? []);
  const baseMissing = new Set(baseline.missingJsFiles ?? []);
  const baseDrifted = baseline.driftedAlInjections ?? {};

  const malformed = [];
  const missing = [];
  const minifyFailures = [];
  const drifted = [];
  let written = 0;

  // Group by AL file for --write mode so multi-marker AL files are rewritten cleanly once.
  const updatesByAlFile = new Map();

  for (const m of markers) {
    if (m.malformed) {
      malformed.push({ alRel: m.alRel, lineNo: m.lineNo, rawMarker: m.rawMarker });
      continue;
    }
    if (!m.jsExists) {
      missing.push({ alRel: m.alRel, lineNo: m.lineNo, jsFilename: m.jsFilename });
      continue;
    }

    const jsSrc = fs.readFileSync(m.jsPath, 'utf8');
    let minified;
    try {
      minified = await minifyPosActionJs(jsSrc, m.jsPath);
    } catch (err) {
      minifyFailures.push({
        alRel: m.alRel,
        jsRel: m.jsRel,
        error: err instanceof Error ? err.message : String(err),
      });
      continue;
    }

    const embedded = extractAlStringLiteral(m.embeddedRawLine);
    if (embedded !== minified) {
      const entry = {
        alRel: m.alRel,
        jsRel: m.jsRel,
        lineNo: m.lineNo,
        sourceSha256: sha256(normalizeEol(jsSrc)),
        embeddedSha256: sha256(embedded ?? ''),
      };
      if (modeWrite) {
        const shouldRewrite =
          modeAll || Boolean(filterFile) || Boolean(filterJs) || !isBaselinedDrift(entry, baseDrifted);
        if (shouldRewrite) {
          if (!STANDALONE_AL_LITERAL_RE.test(m.embeddedRawLine)) {
            throw new Error(
              `Refusing to overwrite non-literal line after marker at ${m.alRel}:${m.lineNo + 1}: ${m.embeddedRawLine.trim()}`
            );
          }
          if (!updatesByAlFile.has(m.alPath)) updatesByAlFile.set(m.alPath, []);
          updatesByAlFile.get(m.alPath).push({
            lineIndex: m.embeddedLineIndex,
            newLiteral: formatAlStringLiteral(minified),
          });
        }
      } else {
        drifted.push(entry);
      }
    }
  }

  if (modeWrite) {
    if (minifyFailures.length > 0) {
      console.error('Minification failed; aborting write:');
      for (const f of minifyFailures) console.error(`  ${f.jsRel}: ${f.error}`);
      process.exit(1);
    }
    for (const [alPath, edits] of updatesByAlFile.entries()) {
      const content = fs.readFileSync(alPath, 'utf8');
      const eol = content.includes('\r\n') ? '\r\n' : '\n';
      const lines = content.split(/\r?\n/);
      for (const edit of edits) {
        const prev = lines[edit.lineIndex] ?? '';
        const indentMatch = prev.match(/^(\s*)/);
        const indent = indentMatch ? indentMatch[1] : '';
        const suffixMatch = prev.match(/'(\s*[;+]?\s*)$/);
        const suffix = suffixMatch ? suffixMatch[1] : '';
        lines[edit.lineIndex] = `${indent}${edit.newLiteral}${suffix}`;
        written += 1;
      }
      fs.writeFileSync(alPath, lines.join(eol), 'utf8');
      console.log(`Updated ${toPosixRel(alPath)}`);
    }
    console.log(
      `POS Action JS minify/inject: updated ${written} embedded script(s)${
        modeAll || filterFile || filterJs ? '' : ' (skipped untouched baselined legacy files; pass --all to rewrite all)'
      }.`
    );
    return;
  }

  if (updateBaseline) {
    if (minifyFailures.length > 0) {
      console.error('Refusing to baseline JS minification failures:');
      for (const f of minifyFailures) console.error(`  ${f.jsRel}: ${f.error}`);
      process.exit(1);
    }
    const driftedMap = Object.fromEntries(
      drifted
        .map((x) => [
          driftKey(x.alRel, x.jsRel),
          { sourceSha256: x.sourceSha256, embeddedSha256: x.embeddedSha256 },
        ])
        .sort(([a], [b]) => a.localeCompare(b))
    );
    const payload = {
      description:
        'Pre-existing POS Action marker/drift baseline scoped by exact source+embedded SHA-256 hashes (no line numbers). Any edit to a baselined .js file changes its hash and fails CI until re-injected.',
      malformedMarkers: [...new Set(malformed.map((x) => x.alRel))].sort(),
      missingJsFiles: [...new Set(missing.map((x) => `${x.alRel}::${x.jsFilename}`))].sort(),
      driftedAlInjections: driftedMap,
    };
    fs.writeFileSync(BASELINE_PATH, JSON.stringify(payload, null, 2) + '\n', 'utf8');
    console.log(
      `Updated ${toPosixRel(BASELINE_PATH)} (${payload.malformedMarkers.length} malformed, ${payload.missingJsFiles.length} missing, ${Object.keys(driftedMap).length} drifted).`
    );
    return;
  }

  const newMalformed = malformed.filter((x) => !baseMalformed.has(x.alRel));
  const newMissing = missing.filter((x) => !baseMissing.has(`${x.alRel}::${x.jsFilename}`));
  const newDrifted = drifted.filter((x) => !isBaselinedDrift(x, baseDrifted));

  console.log(
    `POS Action JS minify check: scanned ${markers.length} markers (${minifyFailures.length} minify errors, ${newMalformed.length} new malformed, ${newMissing.length} new missing, ${newDrifted.length} new drifted; baselined: ${malformed.length - newMalformed.length} malformed, ${missing.length - newMissing.length} missing, ${drifted.length - newDrifted.length} drifted).`
  );

  let failed = false;
  if (minifyFailures.length > 0) {
    failed = true;
    console.error('\nJS minification errors (via esbuild-wasm):');
    for (const f of minifyFailures) console.error(`  ${f.jsRel}: ${f.error}`);
  }
  if (newMalformed.length > 0) {
    failed = true;
    console.error('\nMalformed NPR_INJECT_FROM_FILE markers:');
    for (const x of newMalformed) console.error(`  ${x.alRel}:${x.lineNo} -> ${x.rawMarker}`);
  }
  if (newMissing.length > 0) {
    failed = true;
    console.error('\nMissing JS files referenced by NPR_INJECT_FROM_FILE:');
    for (const x of newMissing) console.error(`  ${x.alRel}:${x.lineNo} -> ${x.jsFilename}`);
  }
  if (newDrifted.length > 0) {
    failed = true;
    console.error('\nDrifted AL embedded JS (run `npm run pos:minify:write` to sync):');
    for (const x of newDrifted) console.error(`  ${x.alRel}:${x.lineNo} <-> ${x.jsRel}`);
  }

  if (failed && modeCheck) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
