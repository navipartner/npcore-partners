import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');

// Match Dragonglass String.prototype.substitute('%1', '%2', ...)
if (typeof String.prototype.substitute !== 'function') {
  Object.defineProperty(String.prototype, 'substitute', {
    value: function substitute(...args) {
      return this.replace(/%(\d+)/g, (match, index) => {
        const i = Number(index) - 1;
        return i >= 0 && i < args.length ? String(args[i]) : match;
      });
    },
    writable: true,
    configurable: true,
  });
}

const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;

/**
 * Known core POS action script paths relative to repo root.
 */
export const POS_ACTION_SCRIPTS = {
  ITEM: 'Application/src/POS Action (with Misc actions)/Item/POSActionInsertItem.js',
  PAYMENT_2: 'Application/src/POS Payment/POSActionPaymentWF2.Codeunit.js',
  PAYMENT_CASH: 'Application/src/POS Payment/Cash/POSActionCashPayment.Codeunit.js',
  EFT_PAYMENT: 'Application/src/POS Payment/EFT/Core/GenericActions/Transaction/POSActionEFTTrx.js',
  EFT_TRX: 'Application/src/POS Payment/EFT/Core/GenericActions/Transaction/POSActionEFTTrx.js',
  EFT_MOCK_CLIENT: 'Application/src/POS Payment/EFT/Integrations/Mock Clientside/POSActionEFTMock.Codeunit.js',
  END_SALE: 'Application/src/POS Action (with Misc actions)/End Sale/POSActionEndSale.js',
  LOGIN: 'Application/src/POS Action (with Misc actions)/_public/POSActionLogin.js',
  START_POS: 'Application/src/POS Action (with Misc actions)/StartPOS/POSActionStartPOS.js',
  BALANCE_V4: 'Application/src/POS Payment/EndOfDay/POSActionEndOfDayv4.Codeunit.js',
  SEND_SMS_RCPT: 'Application/src/POS Action (with Misc actions)/SendSMSReceipt/POSActionSendSMSRcpt.js',
};

export function loadPosActionScript(actionNameOrRelPath) {
  const relPath = POS_ACTION_SCRIPTS[actionNameOrRelPath] ?? actionNameOrRelPath;
  const fullPath = path.isAbsolute(relPath) ? relPath : path.join(REPO_ROOT, relPath);
  const raw = fs.readFileSync(fullPath, 'utf8');
  // Replace `debugger;` statements with `void 0;` so single-statement branches stay valid JS
  // and Node/Vitest never pauses if an inspector attaches.
  return raw.replace(/\bdebugger\s*;?/g, 'void 0;');
}

export function getFeatureMode() {
  const raw = (process.env.NPR_FEATURE_MODE ?? 'off').toLowerCase();
  if (raw !== 'off' && raw !== 'on') {
    throw new Error(`Invalid NPR_FEATURE_MODE="${process.env.NPR_FEATURE_MODE}". Expected "off" or "on".`);
  }
  return raw;
}

/**
 * Mirrors Dragonglass `bundle.js` option hydration: converts `_option_<Name>`
 * metadata dictionaries into `Number` wrapper objects exposing `.toInt()`,
 * `.equals()`, `.toString()`, and option-member keys (`param["MemberName"]`).
 */
export function hydrateOptionParameters(rawParameters = {}) {
  const params = { ...rawParameters };
  for (const key of Object.keys(params)) {
    if (!key.startsWith('_option_')) continue;
    const optionName = key.slice(8);
    const optionMap = params[key];
    if (!optionMap || typeof optionMap !== 'object') {
      delete params[key];
      continue;
    }

    const rawVal = params[optionName];
    const numericVal =
      typeof rawVal === 'string' && Object.prototype.hasOwnProperty.call(optionMap, rawVal)
        ? Number(optionMap[rawVal])
        : Number(rawVal ?? 0);

    const optObj = new Number(numericVal);
    let labelName = '';
    for (const member of Object.keys(optionMap)) {
      if (!member) continue;
      optObj[member] = optionMap[member];
      if (optionMap[member] === numericVal) {
        labelName = member;
      }
    }
    optObj.equals = (other) => {
      if (typeof other === 'number') return numericVal === other;
      if (typeof other === 'string') return labelName === other;
      return false;
    };
    optObj.toString = () => labelName;
    optObj.toInt = () => numericVal;

    params[optionName] = optObj;
    delete params[key];
  }
  return params;
}

/**
 * Unwraps hydrated Option `Number` objects back to plain primitive values for AL wire serialization.
 */
export function unwrapOptionParameters(parameters = {}) {
  const plain = {};
  for (const [k, v] of Object.entries(parameters)) {
    if (k.startsWith('_option_')) continue;
    plain[k] = v instanceof Number ? v.valueOf() : v;
  }
  return plain;
}

/**
 * Creates a Dragonglass-compatible Hardware Connector (`hwc`) mock/controller.
 * Supports registerResponseHandler, invoke, waitForContextCloseAsync, unregisterResponseHandler.
 */
export function createHwcMock(onInvoke) {
  let nextId = 1;
  const handlers = new Map();
  const waiters = new Map();
  const invocations = [];

  const hwc = {
    invocations,
    registerResponseHandler(fn) {
      const id = `ctx-${nextId++}`;
      handlers.set(id, fn);
      let resolveWait;
      let rejectWait;
      const promise = new Promise((resolve, reject) => {
        resolveWait = resolve;
        rejectWait = reject;
      });
      waiters.set(id, { promise, resolve: resolveWait, reject: rejectWait, settled: false });
      return id;
    },
    unregisterResponseHandler(id, err) {
      handlers.delete(id);
      const w = waiters.get(id);
      if (w && !w.settled) {
        w.settled = true;
        if (err) w.reject(err);
        else w.resolve();
      }
    },
    async invoke(target, payload, contextId) {
      invocations.push({ target, payload, contextId });
      if (onInvoke) {
        const emit = async (response) => {
          const handler = handlers.get(contextId);
          if (handler) {
            await handler(response);
          }
        };
        await onInvoke({ target, payload, contextId, emit, hwc });
      }
    },
    async waitForContextCloseAsync(contextId) {
      const w = waiters.get(contextId);
      if (!w) return;
      return w.promise;
    },
  };

  return hwc;
}

/**
 * Creates a Dragonglass-compatible `popup` spy/responder.
 * Queue scripted responses via `{ input: [...], numpad: [...], confirm: [...], simplePayment: ... }`.
 */
export function createPopupMock(responses = {}) {
  const queues = {
    input: [...(responses.input ?? [])],
    numpad: [...(responses.numpad ?? [])],
    confirm: [...(responses.confirm ?? [])],
    select: [...(responses.select ?? [])],
  };

  const calls = [];
  const nextOf = (type, args, fallback) => {
    calls.push({ type, args });
    if (queues[type] && queues[type].length > 0) {
      const item = queues[type].shift();
      return typeof item === 'function' ? item(args) : item;
    }
    return fallback;
  };

  const popup = {
    calls,
    async input(opts) {
      return nextOf('input', opts, null);
    },
    async numpad(opts) {
      return nextOf('numpad', opts, null);
    },
    async confirm(opts) {
      return nextOf('confirm', opts, true);
    },
    async select(opts) {
      return nextOf('select', opts, null);
    },
    message(opts) {
      calls.push({ type: 'message', args: opts });
      return Promise.resolve();
    },
    error(opts) {
      calls.push({ type: 'error', args: opts });
      return Promise.resolve();
    },
    async simplePayment(opts) {
      const statuses = [];
      let closed = false;
      let abortEnabled = false;
      const ref = {
        statuses,
        get closed() {
          return closed;
        },
        get abortEnabled() {
          return abortEnabled;
        },
        updateStatus(msg) {
          statuses.push(msg);
        },
        enableAbort(v) {
          abortEnabled = Boolean(v);
        },
        close() {
          closed = true;
        },
        triggerAbort: opts?.onAbort,
      };
      calls.push({ type: 'simplePayment', args: opts, ref });
      if (typeof responses.onSimplePayment === 'function') {
        responses.onSimplePayment(ref, opts);
      }
      return ref;
    },
  };

  return popup;
}

/**
 * Executes a Dragonglass v3 POS action script using the same AsyncFunction wrapper
 * and `state` object shape as Dragonglass `bundle.js`.
 *
 * `respondHandler(step, payload, currentContext, meta)` supports BOTH BC backend
 * response channels:
 *   1. Mutating/returning context fields: return `{ context: { ... }, workflowResponse?: ... }`
 *      -> `context` properties are merged in-place onto `workflow.context` (which is `state.context`),
 *      and `workflowResponse` (if provided) is returned directly from `await workflow.respond(...)`.
 *   2. Returning JSON directly (matching `FrontEnd.WorkflowResponse(JsonObject)`):
 *      return any plain object/array/primitive without the `{ __bcResponse: true }` wrapper,
 *      or `{ __bcResponse: true, context, workflowResponse, error }`.
 */
export async function executePosAction({
  actionName,
  scriptSource,
  parameters = {},
  captions = {},
  context: initialContext = {},
  respondHandler,
  respondInNewSessionHandler,
  nestedWorkflows = {},
  popup: popupOpt,
  hwc: hwcOpt,
  featureMode = getFeatureMode(),
  methodName = 'main',
}) {
  const src = scriptSource ?? loadPosActionScript(actionName);
  const context = { ...initialContext };
  const respondCalls = [];
  const runCalls = [];
  const toastCalls = [];
  const dataStore = new Map();
  const cacheStore = new Map();

  const popup = popupOpt ?? createPopupMock();
  const hwc = hwcOpt ?? createHwcMock();

  const scope = {
    parameters: hydrateOptionParameters(parameters),
    captions: { ...captions },
  };

  const applyBackendResult = (rawResult) => {
    if (rawResult && typeof rawResult === 'object' && rawResult.__bcResponse === true) {
      if (rawResult.context && typeof rawResult.context === 'object') {
        Object.assign(context, rawResult.context);
      }
      if (rawResult.error) {
        const err = new Error(rawResult.error.message ?? String(rawResult.error));
        err.silent = Boolean(rawResult.error.silent);
        err.actionName = actionName;
        if (!err.silent) throw err;
        return err;
      }
      return rawResult.workflowResponse;
    }
    return rawResult;
  };

  const workflow = {
    name: actionName,
    context,
    scope,
    async respond(step, payload) {
      // Match Dragonglass: build a fresh request context for this call instead of persisting
      // request-only payload fields onto `workflow.context`; persistent updates come from the response.
      const requestContext =
        payload && typeof payload === 'object' ? { ...context, ...payload } : { ...context };
      const snapshot = structuredClone({ step, payload, context: requestContext });
      respondCalls.push(snapshot);
      if (!respondHandler) {
        throw new Error(`No respondHandler configured for ${actionName}.${step}`);
      }
      const raw = await respondHandler(step, payload, requestContext, {
        actionName,
        parameters: scope.parameters,
        featureMode,
        newSession: false,
      });
      return applyBackendResult(raw);
    },
    async respondInNewSession(step, payload) {
      const requestContext =
        payload && typeof payload === 'object' ? { ...context, ...payload } : { ...context };
      const snapshot = structuredClone({ step, payload, context: requestContext, newSession: true });
      respondCalls.push(snapshot);
      const handler = respondInNewSessionHandler ?? respondHandler;
      if (!handler) {
        throw new Error(`No respondInNewSessionHandler configured for ${actionName}.${step}`);
      }
      const raw = await handler(step, payload, requestContext, {
        actionName,
        parameters: scope.parameters,
        featureMode,
        newSession: true,
      });
      return applyBackendResult(raw);
    },
    async run(nestedName, opts = {}) {
      runCalls.push({ name: nestedName, options: structuredClone(opts) });
      const nested = nestedWorkflows[nestedName];
      if (typeof nested === 'function') {
        return nested(opts, { parentContext: context, featureMode });
      }
      if (nested && typeof nested === 'object' && nested.executeReal) {
        const res = await executePosAction({
          actionName: nestedName,
          scriptSource: nested.scriptSource,
          parameters: { ...(nested.parameters ?? {}), ...(opts.parameters ?? {}) },
          captions: nested.captions ?? {},
          context: { ...(nested.context ?? {}), ...(opts.context ?? {}) },
          respondHandler: nested.respondHandler ?? respondHandler,
          nestedWorkflows: nested.nestedWorkflows ?? nestedWorkflows,
          popup: nested.popup ?? popup,
          hwc: nested.hwc ?? hwc,
          featureMode,
        });
        return res.returnValue;
      }
      if (nested !== undefined) {
        return nested;
      }
      return {};
    },
  };

  const toast = {
    calls: toastCalls,
    show(msg) {
      toastCalls.push({ level: 'info', msg });
    },
    success(msg) {
      toastCalls.push({ level: 'success', msg });
    },
    error(msg) {
      toastCalls.push({ level: 'error', msg });
    },
    warning(msg) {
      toastCalls.push({ level: 'warning', msg });
    },
  };

  const data = {
    get(key) {
      return dataStore.get(key);
    },
    set(key, val) {
      dataStore.set(key, val);
    },
  };

  const cache = {
    get(key) {
      return cacheStore.get(key);
    },
    set(key, val) {
      cacheStore.set(key, val);
    },
  };

  const runtime = {
    getData(key) {
      return dataStore.get(key);
    },
  };

  const lifecycle = {};
  const customList = {};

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
${src}
return await ${methodName}(state);
`;

  const fn = new AsyncFunction(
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

  const returnValue = await fn(workflow, popup, runtime, hwc, data, lifecycle, cache, toast, customList);

  return {
    returnValue,
    context,
    respondCalls,
    runCalls,
    popupCalls: popup.calls,
    hwcInvocations: hwc.invocations,
    toastCalls,
  };
}

/**
 * Helper to construct a BC backend mock response that exercises BOTH response channels:
 *   - `context`: fields merged back onto `workflow.context` / `state.context` (BC `Context.SetContext`)
 *   - `workflowResponse`: JSON returned directly from `await workflow.respond(...)` (BC `FrontEnd.WorkflowResponse`)
 */
export function bcResponse({ context = undefined, workflowResponse = undefined, error = undefined } = {}) {
  return {
    __bcResponse: true,
    context,
    workflowResponse,
    error,
  };
}
