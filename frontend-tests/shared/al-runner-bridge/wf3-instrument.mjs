import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  discoverActionMarkers,
  extractAlStringLiteral,
} from '../../../tools/pos-actions/markers.mjs';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const BASELINE_PATH = path.join(REPO_ROOT, 'tools', 'pos-actions', 'minify-baseline.json');

const MAIN_DECL_RE = /\b(?:(?:const|let|var)\s+main\b|(?:async\s+)?function\s+main\b)/;
const GET_BUTTON_CAPTION_DECL_RE =
  /\b(?:(?:const|let|var)\s+getButtonCaption\b|(?:async\s+)?function\s+getButtonCaption\b)/;
const IS_WORKFLOW_DISABLED_DECL_RE =
  /\b(?:(?:const|let|var)\s+isWorkflowDisabled\b|(?:async\s+)?function\s+isWorkflowDisabled\b)/;

export function stripDebuggerStatements(code) {
  return code.replace(/(?<!['".$\w])debugger\b\s*;?/g, 'void 0;');
}

function sha12(text) {
  return crypto.createHash('sha256').update(text, 'utf8').digest('hex').slice(0, 12);
}

function buildMarkerIndex() {
  const index = new Map();
  let driftedKeys = new Set();
  if (fs.existsSync(BASELINE_PATH)) {
    try {
      const baseline = JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8'));
      driftedKeys = new Set(Object.keys(baseline.driftedAlInjections ?? {}));
    } catch {
      // fall back to treating embedded strings directly
    }
  }

  for (const m of discoverActionMarkers()) {
    if (m.malformed || !m.jsExists) continue;
    const embedded = extractAlStringLiteral(m.embeddedRawLine);
    if (!embedded) continue;

    const strippedEmbedded = stripDebuggerStatements(embedded).trim();
    const isDrifted = driftedKeys.has(`${m.alRel}::${m.jsRel}`);
    const entry = {
      jsRel: m.jsRel,
      isDrifted,
      unminifiedSource: isDrifted ? null : stripDebuggerStatements(fs.readFileSync(m.jsPath, 'utf8')),
    };

    if (!index.has(strippedEmbedded)) {
      index.set(strippedEmbedded, entry);
    }
    if (!index.has(embedded.trim())) {
      index.set(embedded.trim(), entry);
    }
  }
  return index;
}

/**
 * Serves POS Action `wf3:` scripts as real HTTP `.js` files so Bombadil's CDP
 * Fetch interceptor (`--instrument-javascript files,inline`) instruments every
 * branch inside our repo's POS Action JavaScript.
 */
export function createWf3ScriptRegistry() {
  let markerIndex = null;
  const keyToRecord = new Map();
  const pathToJs = new Map();

  function getMarkerIndex() {
    if (!markerIndex) {
      markerIndex = buildMarkerIndex();
    }
    return markerIndex;
  }

  function registerWf3(rawWf3String) {
    const rawBody = rawWf3String.slice(4);
    const strippedBody = stripDebuggerStatements(rawBody);
    if (!MAIN_DECL_RE.test(strippedBody)) {
      return null;
    }

    const key = sha12(strippedBody.trim());
    const existing = keyToRecord.get(key);
    if (existing) {
      return existing;
    }

    const match =
      getMarkerIndex().get(strippedBody.trim()) || getMarkerIndex().get(rawBody.trim()) || null;

    // Prefer the unminified repo `.js` source when it matches the AL literal so
    // coverage.jsonl reports exact source line numbers; fall back to the exact
    // AL-embedded body for drifted or RapidStart-only scripts.
    const bodyToServe = match?.unminifiedSource ?? strippedBody;
    const cleanRel = match
      ? match.jsRel
          .split('/')
          .map((seg) => encodeURIComponent(seg))
          .join('/')
      : `wf3-${key}.js`;
    const urlPath = `/pos-actions/${cleanRel}`;
    const decodedPath = decodeURIComponent(urlPath);

    const hasGetButtonCaption = GET_BUTTON_CAPTION_DECL_RE.test(bodyToServe);
    const hasIsWorkflowDisabled = IS_WORKFLOW_DISABLED_DECL_RE.test(bodyToServe);

    const dispatchBranches = [];
    if (hasGetButtonCaption) {
      dispatchBranches.push(`if(methodName==="getButtonCaption")return await getButtonCaption(state);`);
    }
    if (hasIsWorkflowDisabled) {
      dispatchBranches.push(`if(methodName==="isWorkflowDisabled")return await isWorkflowDisabled(state);`);
    }
    dispatchBranches.push(`return await main(state);`);

    const wrappedJs =
      `window.__NPR_WF3=window.__NPR_WF3||Object.create(null);` +
      `window.__NPR_WF3[${JSON.stringify(key)}]=async function(methodName,state,workflow,popup,runtime,hwc,data,lifecycle,cache,toast,customList){\n` +
      `${bodyToServe}\n` +
      `;${dispatchBranches.join('')}};\n`;

    const makeHookCall = (methodName) =>
      `async(s)=>await window.__NPR_WF3[${JSON.stringify(key)}]` +
      `(${JSON.stringify(methodName)},s,workflow,popup,runtime,hwc,data,` +
      `typeof lifecycle!=="undefined"?lifecycle:void 0,` +
      `typeof cache!=="undefined"?cache:void 0,` +
      `typeof toast!=="undefined"?toast:void 0,` +
      `typeof customList!=="undefined"?customList:void 0)`;

    // Emit each declared Dragonglass hook on the stub so Dragonglass's `.includes("getButtonCaption")`
    // and `.includes("isWorkflowDisabled")` checks preserve production workflow behavior.
    const stubDecls = [`let main=${makeHookCall('main')};`];
    if (hasGetButtonCaption) {
      stubDecls.push(`let getButtonCaption=${makeHookCall('getButtonCaption')};`);
    }
    if (hasIsWorkflowDisabled) {
      stubDecls.push(`let isWorkflowDisabled=${makeHookCall('isWorkflowDisabled')};`);
    }
    const stub = `wf3:${stubDecls.join('')}`;

    const record = { key, urlPath, decodedPath, stub, wrappedJs };
    keyToRecord.set(key, record);
    pathToJs.set(decodedPath, wrappedJs);
    return record;
  }

  function walkAndRewrite(val, urls) {
    if (typeof val === 'string') {
      if (val.startsWith('wf3:')) {
        const rec = registerWf3(val);
        if (rec) {
          urls.add(rec.urlPath);
          return rec.stub;
        }
      }
      return val;
    }
    if (Array.isArray(val)) {
      for (let i = 0; i < val.length; i++) {
        val[i] = walkAndRewrite(val[i], urls);
      }
      return val;
    }
    if (val && typeof val === 'object') {
      for (const k of Object.keys(val)) {
        val[k] = walkAndRewrite(val[k], urls);
      }
    }
    return val;
  }

  return {
    rewriteResponsePayload(data) {
      const urls = new Set();
      walkAndRewrite(data, urls);
      return { data, scriptUrls: [...urls] };
    },
    getScript(pathname) {
      return pathToJs.get(pathname) ?? null;
    },
    count() {
      return keyToRecord.size;
    },
  };
}
