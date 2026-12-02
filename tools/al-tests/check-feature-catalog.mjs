import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const APP_SRC_DIR = path.join(REPO_ROOT, 'Application/src');
const AL_RUNNER_LIB_PATHS = [
  path.join(REPO_ROOT, 'backend-tests/src/Libraries/LibraryAlRunnerFeatures.Codeunit.al'),
  path.join(REPO_ROOT, 'property-tests/src/Libraries/PropFeatureInitializer.Codeunit.al'),
];

function walkAlFiles(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walkAlFiles(full, out);
    else if (entry.name.endsWith('.al')) out.push(full);
  }
  return out;
}

function parseApplicationConfigCatFlags(alFiles) {
  const flags = new Set();
  const unresolved = [];

  for (const file of alFiles) {
    const text = fs.readFileSync(file, 'utf8');
    if (!/Codeunit\s+"NPR Feature Flags (?:Management|Public Acc\.)"/i.test(text)) continue;

    const varNames = [
      ...text.matchAll(/(\w+)\s*:\s*Codeunit\s+"NPR Feature Flags (?:Management|Public Acc\.)"/gi),
    ].map((m) => m[1]);

    for (const varName of varNames) {
      const callRe = new RegExp(`\\b${varName}\\.IsEnabled\\(`, 'gi');
      for (const m of text.matchAll(callRe)) {
        const start = m.index + m[0].length;
        let depth = 1;
        let end = start;
        while (end < text.length && depth > 0) {
          if (text[end] === '(') depth += 1;
          else if (text[end] === ')') depth -= 1;
          if (depth > 0) end += 1;
        }
        const arg = text.slice(start, end).trim();
        if (path.basename(file) === 'FeatureFlagsPublicAcc.Codeunit.al' && arg === 'FeatureFlagName') {
          continue;
        }

        const litMatch = arg.match(/^'((?:[^']|'')+)'$/);
        if (litMatch) {
          flags.add(litMatch[1].replace(/''/g, "'"));
          continue;
        }

        const identName = arg.replace(/\(\s*\)$/, '').trim();
        if (/^[A-Za-z_]\w*$/.test(identName)) {
          const labelRe = new RegExp(
            `\\b${identName}\\s*:\\s*Label\\s*'((?:[^']|'')+)'`,
            'i'
          );
          const labelMatch = text.match(labelRe);
          if (labelMatch) {
            flags.add(labelMatch[1].replace(/''/g, "'"));
            continue;
          }

          const procRe = new RegExp(
            `procedure\\s+${identName}\\s*\\(\\s*\\)[\\s\\S]{0,200}?exit\\s*\\(\\s*'((?:[^']|'')+)'\\s*\\)`,
            'i'
          );
          const procMatch = text.match(procRe);
          if (procMatch) {
            flags.add(procMatch[1].replace(/''/g, "'"));
            continue;
          }
        }

        unresolved.push(`${path.relative(REPO_ROOT, file)}: ${varName}.IsEnabled(${arg})`);
      }
    }
  }

  return { flags, unresolved };
}

function parseDiscoveredSnapshot(libText) {
  const discovered = new Set();
  for (const m of libText.matchAll(/EnsureDiscoveredFlag\(\s*'((?:[^']|'')+)'\s*\)/g)) {
    discovered.add(m[1].replace(/''/g, "'"));
  }
  return discovered;
}

const alFiles = walkAlFiles(APP_SRC_DIR);
const { flags: appConfigCatFlags, unresolved } = parseApplicationConfigCatFlags(alFiles);

const errors = [];
const warnings = [];
let primaryDiscoveredFlags = new Set();

for (const libPath of AL_RUNNER_LIB_PATHS) {
  const relPath = path.relative(REPO_ROOT, libPath);
  if (!fs.existsSync(libPath)) {
    errors.push(`Missing AL feature initializer: ${relPath}`);
    continue;
  }
  const libText = fs.readFileSync(libPath, 'utf8');
  const discoveredFlags = parseDiscoveredSnapshot(libText);
  if (primaryDiscoveredFlags.size === 0) {
    primaryDiscoveredFlags = discoveredFlags;
  } else {
    for (const flag of primaryDiscoveredFlags) {
      if (!discoveredFlags.has(flag)) {
        errors.push(`${relPath} is missing ConfigCat flag "${flag}" present in LibraryAlRunnerFeatures. Run \`npm run flags:sync\`.`);
      }
    }
    for (const flag of discoveredFlags) {
      if (!primaryDiscoveredFlags.has(flag)) {
        errors.push(`${relPath} has extra ConfigCat flag "${flag}" missing from LibraryAlRunnerFeatures. Run \`npm run flags:sync\`.`);
      }
    }
  }

  if (discoveredFlags.size === 0) {
    errors.push(
      `${relPath} has no discovered ConfigCat flags. Run \`npm run flags:sync\`.`
    );
  }
  if (!/NPRFeature\.ModifyAll\(Enabled,\s*Enabled\)/.test(libText)) {
    errors.push(`${relPath} must flip all NPR Feature rows uniformly via ModifyAll.`);
  }
  if (!/NPRFeatureFlag\.ModifyAll\(Value,\s*Format\(Enabled\)\)/.test(libText)) {
    errors.push(`${relPath} must flip all NPR Feature Flag rows uniformly via ModifyAll.`);
  }
  if (!/Codeunit::"NPR Get Feature Flags JQ"/.test(libText)) {
    errors.push(`${relPath} must remove scheduled NPR Get Feature Flags JQ entries.`);
  }
}

for (const flag of appConfigCatFlags) {
  if (!primaryDiscoveredFlags.has(flag)) {
    warnings.push(
      `ConfigCat flag "${flag}" is checked in Application/src/ but not returned by ConfigCat staging discovery (will evaluate false, matching real BC).`
    );
  }
}

for (const u of unresolved) {
  errors.push(`Could not statically resolve ConfigCat flag name in ${u}.`);
}

console.log(
  `Feature catalog check: ${primaryDiscoveredFlags.size} discovered ConfigCat flags across ${AL_RUNNER_LIB_PATHS.length} AL initializers, ${appConfigCatFlags.size} active Application/src flags checked, uniform NPR Feature + NPR Feature Flag table flip verified (${errors.length} errors, ${warnings.length} warnings).`
);
for (const w of warnings) console.log(`  warning: ${w}`);

if (errors.length > 0) {
  for (const err of errors) console.error(`  ${err}`);
  process.exit(1);
}
