import { always, eventually, now } from '@antithesishq/bombadil';
import {
  actions,
  extract,
  weighted,
  registerCustomAction,
} from '@antithesishq/bombadil/browser';
import {
  noUncaughtExceptions,
  noHttpErrorCodes,
} from '@antithesishq/bombadil/browser/defaults/properties';

/**
 * Bombadil property-based fuzzer specification for NP Retail POS lifecycle on al-runner:
 *   1. Login to POS (LOGIN)
 *   2. Open POS Unit if closed / unbalanced (START_POS bin confirmation)
 *   3. Enter and mutate sale lines (ITEM, QUANTITY, DELETE_POS_LINE, DISCOUNT)
 *   4. End sale (PAYMENT_2 -> Cash or Terminal Mock EFT -> END_SALE), Park sale, or Cancel sale (CANCEL_POS_SALE)
 *   5. Logout & login to POS again
 *   6. Close POS Unit / End of Day balancing (BALANCE_V4: POS Unit X-Report / End Of Day Balancing)
 */

interface BackendErrorEntry {
  kind?: string;
  method?: string;
  requestId?: number;
  message?: string;
}

type BridgeWindow = Window & {
  __NPR_INFLIGHT_RPCS?: number;
  __NPR_BACKEND_ERRORS?: BackendErrorEntry[];
  __NPR_WORKFLOW_ERRORS?: BackendErrorEntry[];
};

function isElementVisible(el: Element | null): boolean {
  if (!el) return false;
  const r = el.getBoundingClientRect();
  return r.width > 4 && r.height > 4;
}

function getVisibleDialogInputs(doc: Document): HTMLInputElement[] {
  const candidates = Array.from(
    doc.querySelectorAll(
      '[role="dialog"] input, .modal.show input, .dialog input, .dialog__content input, .modal-dialog input, .overlay input, input[data-testid="search-input"], .ui-text-input__input-element'
    )
  ) as HTMLInputElement[];
  return candidates.filter(
    (el) =>
      !el.disabled &&
      !el.readOnly &&
      !el.closest('#pos-editor-text-enter') &&
      el.type !== 'hidden' &&
      el.type !== 'checkbox' &&
      el.type !== 'radio' &&
      isElementVisible(el)
  );
}

const uiState = extract((state) => {
  const doc = state.document;
  const win = state.window as BridgeWindow;
  const bodyText = (doc.body?.innerText || '').trim();
  const isLoading = bodyText.includes('Loading POS, please wait');
  const hasErrorBoundary =
    bodyText.includes('Something went wrong') ||
    bodyText.includes('Unhandled Runtime Error') ||
    bodyText.includes('Critical error');

  const isStartPosConfirm =
    bodyText.includes('Confirm Bin Contents') || bodyText.includes('Do you agree?');

  const dialogVisible = Array.from(
    doc.querySelectorAll(
      '#button-dialog-ok, #button-dialog-yes, #button-dialog-no, #button-dialog-cancel, .dialog__buttons, [role="dialog"], .modal.show'
    )
  ).some(isElementVisible);

  const hasDialogInput = dialogVisible && getVisibleDialogInputs(doc).length > 0;

  // A modal dialog can sit on top of the login spinner (e.g. START_POS during LOGIN)
  // or skeleton rows, so only treat UI spinners as busy when no dialog is awaiting input.
  const isBusy =
    (win.__NPR_INFLIGHT_RPCS || 0) > 0 ||
    (!dialogVisible &&
      !isStartPosConfirm &&
      Boolean(doc.querySelector('.login-page__login-button--is-logging, .item-panel__skeleton-row')));

  const loginBtn = doc.querySelector('button.login-page__login-button') as HTMLButtonElement | null;
  const isLoginView =
    !isLoading &&
    (Boolean(loginBtn && isElementVisible(loginBtn)) ||
      (bodyText.includes('Salesperson Code') && bodyText.includes('Setup')));

  const isBalanceView =
    !isLoginView &&
    (Boolean(doc.querySelector('#view-balance')) ||
      bodyText.includes('Complete Balancing') ||
      bodyText.includes('Finalize'));

  const isPaymentView =
    !isLoginView &&
    !isBalanceView &&
    (bodyText.includes('Cash Payment') ||
      bodyText.includes('Back to Sale') ||
      bodyText.includes('Back to Sales'));

  const visibleButtons = Array.from(doc.querySelectorAll('button, [role="button"]'))
    .filter((el) => {
      const btn = el as HTMLButtonElement;
      if (btn.disabled) return false;
      const r = btn.getBoundingClientRect();
      return r.width > 4 && r.height > 4;
    })
    .map((el) => ((el as HTMLElement).innerText || el.textContent || '').trim())
    .filter(Boolean);

  const uniqueButtons = [...new Set(visibleButtons)];

  // Detect whether at least one active sale line is rendered in the POS sale grid.
  // Dragonglass interpolates selected-line captions (e.g. "Delete Line\nSmall Draft Beer")
  // and renders item cells in the sale table.
  const hasSelectedLineCaption = uniqueButtons.some((label) =>
    /^(?:Delete Line|Change Quantity|Increase Quantity By 1|Decrease Quantity By 1)\n(?!\{)/.test(label)
  );
  const hasSaleGridRows = Array.from(doc.querySelectorAll('td, [role="cell"]')).some((cell) => {
    if (!isElementVisible(cell)) return false;
    const txt = (cell.textContent || '').trim();
    return txt.includes('Draft Beer') || txt.includes('40003') || txt.includes('40004');
  });
  const hasSaleLines = hasSelectedLineCaption || hasSaleGridRows;

  const hasTextEnter = Boolean(doc.querySelector('#pos-editor-text-enter'));
  const isSaleView =
    !isLoading &&
    !isLoginView &&
    !isStartPosConfirm &&
    !isPaymentView &&
    !isBalanceView &&
    (hasTextEnter ||
      uniqueButtons.includes('Go to Payment') ||
      uniqueButtons.includes('Test Items') ||
      uniqueButtons.includes('Other functions'));

  const backendErrors = (win.__NPR_BACKEND_ERRORS || [])
    .slice(0, 10)
    .map((e) => `${e.kind || 'error'}(${e.method || '?'}): ${e.message || ''}`);

  const workflowErrors = win.__NPR_WORKFLOW_ERRORS || [];
  const lastWorkflowError =
    workflowErrors.length > 0 ? workflowErrors[workflowErrors.length - 1].message || '' : '';

  return {
    loaded: bodyText.length > 0 && !isLoading,
    isBusy,
    hasErrorBoundary,
    isLoginView,
    isStartPosConfirm,
    isSaleView,
    isPaymentView,
    isBalanceView,
    dialogVisible,
    hasDialogInput,
    hasSaleLines,
    hasTextEnter,
    visibleButtons: uniqueButtons.slice(0, 80),
    backendErrors,
    workflowErrorCount: workflowErrors.length,
    lastWorkflowError: lastWorkflowError.slice(0, 180),
    hasFatalBridgeError:
      bodyText.includes('al-runner-bridge') && bodyText.includes('InvokeMethod error'),
  };
});

function findVisibleButton(document: Document, label: string): HTMLElement | null {
  const buttons = Array.from(
    document.querySelectorAll('button, [role="button"]')
  ) as HTMLButtonElement[];
  const exactBtn = buttons.find((el) => {
    if (el.disabled) return false;
    const txt = (el.innerText || el.textContent || '').trim();
    if (txt !== label) return false;
    const rect = el.getBoundingClientRect();
    return rect.width > 4 && rect.height > 4;
  });
  if (exactBtn) return exactBtn;

  // Fallback for Dragonglass dialog/numpad controls that render leaf labels inside custom containers.
  const leaves = Array.from(document.querySelectorAll('span, div')) as HTMLElement[];
  return (
    leaves.find((el) => {
      if (el.children.length > 0) return false;
      const txt = (el.innerText || el.textContent || '').trim();
      if (txt !== label) return false;
      const rect = el.getBoundingClientRect();
      return rect.width > 4 && rect.height > 4;
    }) || null
  );
}

function setReactInputValue(window: Window, input: HTMLInputElement, value: string): void {
  const nativeSetter = Object.getOwnPropertyDescriptor(
    window.HTMLInputElement.prototype,
    'value'
  )?.set;
  if (nativeSetter) nativeSetter.call(input, value);
  else input.value = value;
  input.dispatchEvent(new Event('input', { bubbles: true }));
  input.dispatchEvent(new Event('change', { bubbles: true }));
}

const clickButtonByText = registerCustomAction(
  'clickButtonByText',
  async (document: Document, _window: Window, label: string) => {
    const target = findVisibleButton(document, label);
    if (target) {
      target.click();
    }
  }
);

const loginWithPin = registerCustomAction(
  'loginWithPin',
  async (document: Document, _window: Window, pin: string) => {
    const loginBtn = document.querySelector(
      'button.login-page__login-button'
    ) as HTMLButtonElement | null;
    if (
      !loginBtn ||
      loginBtn.disabled ||
      loginBtn.classList.contains('login-page__login-button--is-logging')
    ) {
      return;
    }

    // Clear any leftover PIN digits before entering the salesperson code.
    const pwdInput = document.querySelector(
      '.login-page__code-input-wrapper input'
    ) as HTMLInputElement | null;
    if (pwdInput && pwdInput.value && pwdInput.value !== pin) {
      const clearBtn = document.querySelector(
        '.number-input__button--secondary'
      ) as HTMLElement | null;
      if (clearBtn) {
        clearBtn.click();
        await new Promise((r) => setTimeout(r, 40));
      }
    }

    if (!pwdInput || pwdInput.value !== pin) {
      for (const ch of String(pin)) {
        const digitBtn = findVisibleButton(document, ch);
        if (digitBtn) {
          digitBtn.click();
          await new Promise((r) => setTimeout(r, 40));
        }
      }
    }

    // Wait a tick for React controlled input state to commit before clicking the real <button>.
    await new Promise((r) => setTimeout(r, 50));
    loginBtn.click();
  }
);

function clickDialogControl(document: Document, selectors: string[], fallbackLabels: string[]): boolean {
  for (const s of selectors) {
    const el = document.querySelector(s) as HTMLButtonElement | null;
    if (
      el &&
      !el.disabled &&
      !el.classList.contains('button--disabled') &&
      !el.classList.contains('login-page__login-button') &&
      isElementVisible(el)
    ) {
      el.click();
      return true;
    }
  }
  const dialogRoots = Array.from(
    document.querySelectorAll('[role="dialog"], .modal.show, .dialog, .dialog__buttons, .overlay')
  );
  for (const label of fallbackLabels) {
    for (const root of dialogRoots) {
      const candidates = Array.from(root.querySelectorAll('button, [role="button"], span, div')) as HTMLElement[];
      const match = candidates.find((el) => {
        if ((el as HTMLButtonElement).disabled) return false;
        if (el.classList.contains('login-page__login-button')) return false;
        if (el.tagName !== 'BUTTON' && el.getAttribute('role') !== 'button' && el.children.length > 0) return false;
        const txt = (el.innerText || el.textContent || '').trim();
        return txt === label && isElementVisible(el);
      });
      if (match) {
        match.click();
        return true;
      }
    }
  }
  return false;
}

const confirmDialog = registerCustomAction(
  'confirmDialog',
  async (document: Document, _window: Window) => {
    clickDialogControl(
      document,
      [
        '#button-dialog-yes button',
        '#button-dialog-yes div:not(.button--disabled)',
        '#button-dialog-yes',
        '#button-dialog-ok button',
        '#button-dialog-ok div:not(.button--disabled)',
        '#button-dialog-ok',
        '.dialog__buttons button',
        '#button-dialog-no button',
        '#button-dialog-no div:not(.button--disabled)',
        '#button-dialog-no',
        '#button-dialog-cancel button',
        '#button-dialog-cancel div:not(.button--disabled)',
        '#button-dialog-cancel',
      ],
      ['Yes', 'OK', 'Close', 'Back', 'No', 'Cancel']
    );
  }
);

const fillAndConfirmDialog = registerCustomAction(
  'fillAndConfirmDialog',
  async (document: Document, window: Window, value: string) => {
    const inputs = getVisibleDialogInputs(document);
    if (inputs.length > 0) {
      const input = inputs[0];
      input.focus();
      setReactInputValue(window, input, value);
      await new Promise((r) => setTimeout(r, 40));
    }
    const clicked = clickDialogControl(
      document,
      [
        '#button-dialog-ok button',
        '#button-dialog-ok div:not(.button--disabled)',
        '#button-dialog-ok',
        '#button-dialog-yes button',
        '#button-dialog-yes div:not(.button--disabled)',
        '#button-dialog-yes',
        '.dialog__buttons button',
      ],
      ['OK', 'Yes', 'Confirm']
    );
    if (!clicked && inputs.length > 0) {
      inputs[0].dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', bubbles: true })
      );
    }
  }
);

const cancelDialog = registerCustomAction(
  'cancelDialog',
  async (document: Document, _window: Window) => {
    clickDialogControl(
      document,
      [
        '#button-dialog-cancel button',
        '#button-dialog-cancel div:not(.button--disabled)',
        '#button-dialog-cancel',
        '#button-dialog-no button',
        '#button-dialog-no div:not(.button--disabled)',
        '#button-dialog-no',
      ],
      ['Cancel', 'No', 'Close', 'Back']
    );
  }
);

const enterSaleText = registerCustomAction(
  'enterSaleText',
  async (document: Document, window: Window, value: string) => {
    const input = (document.querySelector('#pos-editor-text-enter input') ||
      document.querySelector('#pos-editor-text-enter')) as HTMLInputElement | null;
    if (!input || input.tagName !== 'INPUT') return;
    input.focus();
    setReactInputValue(window, input, value);
    await new Promise((r) => setTimeout(r, 30));
    input.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true })
    );
    input.dispatchEvent(
      new KeyboardEvent('keyup', { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true })
    );
  }
);

// Built-in Bombadil safety invariants (no uncaught JS exceptions or HTTP 4xx/5xx errors from al-runner bridge).
export { noUncaughtExceptions, noHttpErrorCodes };

// Safety invariant 1: Dragonglass never crashes with an unhandled error boundary or bridge crash.
export const noUiOrBridgeCrash = always(
  now(() => {
    const s = uiState.current;
    return !s.hasErrorBoundary && !s.hasFatalBridgeError;
  })
);

// Safety invariant 2: No AL ControlAddIn RPC failure (Success=false), ReportBug, or AL programming bug.
export const noBackendErrors = always(
  now(() => uiState.current.backendErrors.length === 0)
);

// Liveness invariant 1: No RPC or loading spinner ever hangs indefinitely.
export const noStuckBusy = always(
  now(() => uiState.current.isBusy).implies(
    eventually(now(() => !uiState.current.isBusy)).within(15, 'seconds')
  )
);

// Safety invariant 3: Once loaded, the POS stays interactive (never renders blank white screen).
export const posStaysInteractive = always(
  now(() => {
    const s = uiState.current;
    if (!s.loaded) return true;
    return (
      s.visibleButtons.length > 0 ||
      s.dialogVisible ||
      s.isLoginView ||
      s.isSaleView ||
      s.isPaymentView ||
      s.isBalanceView
    );
  })
);

// Liveness invariant 2: Bombadil actually completes LOGIN (+ START_POS when closed) and reaches the Sale view.
export const eventuallyReachesSaleView = eventually(
  now(() => uiState.current.loaded && uiState.current.isSaleView)
).within(25, 'seconds');

// Pause briefly while Dragonglass initializes or an AL backend RPC is in flight.
export const waitWhileLoadingOrBusy = weighted([[1, 'Wait']]).when(
  () => !uiState.current.loaded || uiState.current.isBusy
);

// Stage 1/2 & interactive modals: always confirm START_POS bin dialogs; fill numeric/text inputs (QUANTITY, DISCOUNT) or confirm/cancel other modals.
export const dialogAndStartPosActions = actions(() => {
  const s = uiState.current;
  if (s.isStartPosConfirm) {
    return [confirmDialog(), confirmDialog(), confirmDialog(), confirmDialog(), 'Wait'];
  }
  if (s.hasDialogInput) {
    return [
      fillAndConfirmDialog('2'),
      fillAndConfirmDialog('2'),
      fillAndConfirmDialog('5'),
      fillAndConfirmDialog('10'),
      cancelDialog(),
      confirmDialog(),
    ];
  }
  return [
    confirmDialog(),
    confirmDialog(),
    confirmDialog(),
    confirmDialog(),
    confirmDialog(),
    confirmDialog(),
    cancelDialog(),
    'Wait',
  ];
}).when(
  () =>
    uiState.current.loaded &&
    !uiState.current.isBusy &&
    (uiState.current.isStartPosConfirm || uiState.current.dialogVisible)
);

// Stage 1 & 5: Salesperson login (triggers START_POS automatically if POS Unit was closed).
export const loginActions = weighted([
  [8, loginWithPin('1')],
  [1, 'Wait'],
]).when(
  () =>
    uiState.current.loaded &&
    !uiState.current.isBusy &&
    !uiState.current.dialogVisible &&
    uiState.current.isLoginView
);

// Stage 4: Payment screen (Cash Payment, Mock EFT Terminal, return to Sale).
const PAYMENT_CANDIDATES: [number, string][] = [
  [6, 'Cash Payment'],
  [6, 'Terminal'],
  [3, 'Back Sale'],
  [2, 'Back to Sale'],
  [2, 'Back to Sales'],
  [1, 'Logout'],
];

export const paymentActions = actions(() => {
  const vis = new Set(uiState.current.visibleButtons);
  const picks: ReturnType<typeof clickButtonByText>[] = [];
  for (const [weight, label] of PAYMENT_CANDIDATES) {
    if (vis.has(label)) {
      for (let i = 0; i < weight; i++) picks.push(clickButtonByText(label));
    }
  }
  return picks.length > 0 ? picks : ['Wait'];
}).when(
  () =>
    uiState.current.loaded &&
    !uiState.current.isBusy &&
    !uiState.current.dialogVisible &&
    uiState.current.isPaymentView
);

// Stage 6: End of Day / Workshift Balancing screen.
const BALANCE_CANDIDATES: [number, string][] = [
  [4, 'Finalize'],
  [4, 'Complete Balancing'],
  [2, 'Cancel'],
];

export const balanceActions = actions(() => {
  const vis = new Set(uiState.current.visibleButtons);
  const picks: ReturnType<typeof clickButtonByText>[] = [];
  for (const [weight, label] of BALANCE_CANDIDATES) {
    if (vis.has(label)) {
      for (let i = 0; i < weight; i++) picks.push(clickButtonByText(label));
    }
  }
  return picks.length > 0 ? picks : [confirmDialog(), 'Wait'];
}).when(
  () =>
    uiState.current.loaded &&
    !uiState.current.isBusy &&
    !uiState.current.dialogVisible &&
    uiState.current.isBalanceView
);

interface ButtonCandidate {
  weight: number;
  match: string | RegExp;
  requiresLines?: boolean;
}

// Stage 3, 4, 5, 6: Active Sale view (ITEM, QUANTITY, DELETE_POS_LINE, DISCOUNT, CANCEL_POS_SALE,
// Park Sale, Payment, Logout, and X-Report / End of Day Balancing).
// Dynamic line-scoped captions in Dragonglass append "\n<Item Description>" (e.g. "Delete Line\nSmall Draft Beer"),
// so regex prefix matching ensures those actions fire when a sale line is actually selected.
const SALE_CANDIDATES: ButtonCandidate[] = [
  // Item entry (ITEM)
  { weight: 5, match: 'Test Items' },
  { weight: 9, match: 'Small Draft Beer' },
  { weight: 5, match: 'Large Draft Beer' },

  // Line quantity mutations (QUANTITY)
  { weight: 5, match: /^Increase Quantity By 1(?:\n(?!\{).+)?$/, requiresLines: true },
  { weight: 4, match: /^Decrease Quantity By 1(?:\n(?!\{).+)?$/, requiresLines: true },
  { weight: 4, match: /^Change Quantity(?:\n(?!\{).+)?$/, requiresLines: true },
  { weight: 2, match: /^Return(?:\n(?!\{).+)?$/, requiresLines: true },

  // Line deletion (DELETE_POS_LINE)
  { weight: 5, match: /^Delete Line(?:\n(?!\{).+)?$/, requiresLines: true },

  // Discount menu & actions (DISCOUNT)
  { weight: 6, match: 'Discounts', requiresLines: true },
  { weight: 6, match: 'Line Discount %', requiresLines: true },
  { weight: 5, match: 'Line Discount Amount', requiresLines: true },
  { weight: 5, match: 'Total Discount %', requiresLines: true },
  { weight: 5, match: 'Total Discount Amount', requiresLines: true },
  { weight: 6, match: 'Fixed 50 kr Line Discount Amount', requiresLines: true },
  { weight: 6, match: 'Fixed 25 % Total Amount Discount', requiresLines: true },
  { weight: 5, match: 'Fixed 5.25 % Total Amount Discount', requiresLines: true },
  { weight: 5, match: /^Extra Line Discount 10 %/, requiresLines: true },
  { weight: 5, match: /^Extra Total Discount 20 %/, requiresLines: true },
  { weight: 4, match: 'Line Amount', requiresLines: true },
  { weight: 4, match: 'Modify Line Unit Price', requiresLines: true },
  { weight: 4, match: 'Remove Line Discount', requiresLines: true },
  { weight: 4, match: 'Remove Total Discount', requiresLines: true },

  // Sale cancellation (CANCEL_POS_SALE)
  { weight: 4, match: 'Cancel Sale', requiresLines: true },

  // Checkout, parking, shift lifecycle
  { weight: 6, match: 'Go to Payment', requiresLines: true },
  { weight: 2, match: 'Park Sale', requiresLines: true },
  { weight: 1, match: 'Logout' },
  { weight: 2, match: 'Other functions' },
  { weight: 2, match: 'POS Unit X-Report' },
  { weight: 2, match: 'End Of Day Balancing' },
  { weight: 2, match: 'Balance End of Shift' },
  { weight: 1, match: 'Close' },
];

export const saleActions = actions(() => {
  const s = uiState.current;
  const vis = s.visibleButtons;
  const picks: (ReturnType<typeof clickButtonByText> | ReturnType<typeof enterSaleText> | 'Wait')[] = [];

  for (const candidate of SALE_CANDIDATES) {
    if (candidate.requiresLines && !s.hasSaleLines) continue;
    const matchedLabel =
      typeof candidate.match === 'string'
        ? vis.includes(candidate.match)
          ? candidate.match
          : undefined
        : vis.find((label) => candidate.match.test(label));
    if (matchedLabel) {
      // Avoid redundantly clicking "Test Items" when items are already visible on screen.
      if (matchedLabel === 'Test Items' && vis.includes('Small Draft Beer')) continue;
      for (let i = 0; i < candidate.weight; i++) {
        picks.push(clickButtonByText(matchedLabel));
      }
    }
  }

  if (s.hasTextEnter) {
    const barcodeWeight = s.hasSaleLines ? 1 : 3;
    for (let i = 0; i < barcodeWeight; i++) {
      picks.push(enterSaleText('40003'));
    }
  }

  picks.push('Wait');
  return picks;
}).when(
  () =>
    uiState.current.loaded &&
    !uiState.current.isBusy &&
    !uiState.current.dialogVisible &&
    !uiState.current.isLoginView &&
    !uiState.current.isPaymentView &&
    !uiState.current.isBalanceView &&
    !uiState.current.isStartPosConfirm
);
