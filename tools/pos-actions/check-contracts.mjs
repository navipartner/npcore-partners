import fs from 'node:fs';
import { discoverActionMarkers, extractAlStringLiteral } from './markers.mjs';

/**
 * Verifies AL <-> JS POS action contract invariants:
 * 1. Every resolvable POS action JS script defines a `main` entry point (declaration, not just a comment).
 * 2. Every resolvable POS action JS script parses cleanly inside Dragonglass's
 *    AsyncFunction wrapper (`new AsyncFunction(...)`).
 * 3. Every embedded AL string literal on the line after NPR_INJECT_FROM_FILE
 *    also parses cleanly inside Dragonglass's AsyncFunction wrapper.
 */
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;

function stripComments(code) {
  return code
    .replace(/\/\*[\s\S]*?\*\//g, ' ')
    .replace(/(^|[^:\\])\/\/[^\n\r]*/g, '$1 ');
}

function hasMainDeclaration(code) {
  const noComments = stripComments(code);
  return /\b(?:const|let|var|async\s+function|function)\s+main\b/.test(noComments);
}

function checkSyntaxInDragonglassWrapper(code, label) {
  const wrapped = `
const state = {
  workflow,
  context: workflow.context,
  popup,
  runtime,
  hwc,
  data,
  parameters: workflow.scope.parameters,
  captions: workflow.scope.captions,
  scope: workflow.scope,
  lifecycle,
  workflowCache: cache,
  toast,
  customList
};
${code}
return await main(state);
`;
  try {
    new AsyncFunction(
      'workflow',
      'popup',
      'runtime',
      'hwc',
      'data',
      'lifecycle',
      'cache',
      'toast',
      'customList',
      wrapped
    );
    return null;
  } catch (err) {
    return `${label}: ${err instanceof Error ? err.message : String(err)}`;
  }
}

const markers = discoverActionMarkers();
const failures = [];
let checked = 0;

for (const m of markers) {
  if (m.malformed || !m.jsExists) continue;
  checked += 1;

  const jsSrc = fs.readFileSync(m.jsPath, 'utf8');
  if (jsSrc.trim().length > 0) {
    if (!hasMainDeclaration(jsSrc)) {
      failures.push(`${m.jsRel}: missing 'main' declaration`);
    }
    const syntaxErr = checkSyntaxInDragonglassWrapper(jsSrc, m.jsRel);
    if (syntaxErr) failures.push(syntaxErr);
  }

  const embedded = extractAlStringLiteral(m.embeddedRawLine);
  if (embedded === null) {
    failures.push(`${m.alRel}:${m.lineNo + 1}: missing or malformed embedded AL string literal`);
  } else if (embedded.trim().length > 0) {
    if (!hasMainDeclaration(embedded)) {
      failures.push(`${m.alRel}:${m.lineNo + 1}: embedded AL script missing 'main' declaration`);
    }
    const embeddedErr = checkSyntaxInDragonglassWrapper(embedded, `${m.alRel}:${m.lineNo + 1} (embedded)`);
    if (embeddedErr) failures.push(embeddedErr);
  }
}

console.log(`POS Action contract check: validated ${checked} action scripts (${failures.length} failures).`);
if (failures.length > 0) {
  for (const f of failures) console.error(`  ${f}`);
  process.exit(1);
}
