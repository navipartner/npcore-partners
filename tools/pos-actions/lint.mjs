import fs from 'node:fs';
import path from 'node:path';
import { ESLint } from 'eslint';
import { discoverActionMarkers, REPO_ROOT, toPosixRel } from './markers.mjs';

const BASELINE_PATH = path.join(REPO_ROOT, 'tools', 'pos-actions', 'lint-baseline.json');
const updateBaseline = process.argv.includes('--update-baseline');
const strict = process.argv.includes('--strict');
const explicitFiles = process.argv.slice(2).filter((a) => !a.startsWith('--'));

if (updateBaseline && explicitFiles.length > 0) {
  console.error(
    'Refusing to run --update-baseline with explicit file arguments; run without file filters to update lint-baseline.json.'
  );
  process.exit(1);
}

function makeKey(relPath, msg) {
  return `${relPath}::${msg.ruleId ?? 'parse'}::${msg.message}`;
}

async function run() {
  let targetFiles;
  if (explicitFiles.length > 0) {
    targetFiles = explicitFiles.map((f) => path.resolve(REPO_ROOT, f));
  } else {
    const markers = discoverActionMarkers();
    const unique = new Set();
    for (const m of markers) {
      if (m.jsExists) unique.add(m.jsPath);
    }
    targetFiles = [...unique].sort();
  }

  const eslint = new ESLint({
    cwd: REPO_ROOT,
    overrideConfigFile: path.join(REPO_ROOT, 'eslint.config.mjs'),
  });

  const results = await eslint.lintFiles(targetFiles);
  const errors = [];
  const warnings = [];

  for (const res of results) {
    const rel = toPosixRel(res.filePath);
    for (const msg of res.messages) {
      const entry = {
        file: rel,
        line: msg.line ?? 0,
        column: msg.column ?? 0,
        ruleId: msg.ruleId ?? 'parse-error',
        message: msg.message,
        key: makeKey(rel, msg),
      };
      if (msg.severity === 2) errors.push(entry);
      else warnings.push(entry);
    }
  }

  if (updateBaseline) {
    // Parse errors are never allowed in the baseline.
    const parseErrors = errors.filter((e) => e.ruleId === 'parse-error');
    if (parseErrors.length > 0) {
      console.error('Refusing to baseline JS parse errors:');
      for (const e of parseErrors) {
        console.error(`  ${e.file}:${e.line}:${e.column} ${e.message}`);
      }
      process.exit(1);
    }
    const counts = {};
    for (const e of errors) {
      counts[e.key] = (counts[e.key] ?? 0) + 1;
    }
    const payload = {
      description:
        'Pre-existing legacy POS Action JS ESLint errors (e.g. debugger statements / legacy globals) baselined at adoption. New errors fail CI; parse errors are never baselined.',
      entries: Object.fromEntries(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b))),
    };
    fs.writeFileSync(BASELINE_PATH, JSON.stringify(payload, null, 2) + '\n', 'utf8');
    console.log(
      `Updated ${toPosixRel(BASELINE_PATH)} with ${Object.keys(counts).length} unique legacy entries across ${targetFiles.length} POS action JS files.`
    );
    return;
  }

  const baseline =
    !strict && fs.existsSync(BASELINE_PATH)
      ? JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8')).entries ?? {}
      : {};

  const remainingBudget = { ...baseline };
  const newErrors = [];
  let baselinedCount = 0;

  for (const e of errors) {
    // Parse errors are ALWAYS fatal even if someone edits the baseline.
    if (e.ruleId !== 'parse-error' && (remainingBudget[e.key] ?? 0) > 0) {
      remainingBudget[e.key] -= 1;
      baselinedCount += 1;
    } else {
      newErrors.push(e);
    }
  }

  console.log(
    `POS Action JS lint: checked ${targetFiles.length} files (${newErrors.length} new errors, ${baselinedCount} baselined legacy errors, ${warnings.length} warnings).`
  );

  if (newErrors.length > 0) {
    console.error('\nESLint errors (not in baseline):');
    for (const e of newErrors) {
      console.error(`  ${e.file}:${e.line}:${e.column} [${e.ruleId}] ${e.message}`);
    }
    process.exit(1);
  }
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
