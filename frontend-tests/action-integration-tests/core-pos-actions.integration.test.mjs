import { describe, it, expect, beforeAll, afterAll, afterEach } from 'vitest';
import { startActionIntBridge } from '@npcore/frontend-shared/al-runner-bridge';
import {
  createPopupMock,
  createHwcMock,
  getFeatureMode,
} from '@npcore/frontend-shared/workflow-runtime';

/**
 * Targeted POS Action integration tests against a minimal, bare-data al-runner backend.
 * No CRONUS demo data, no full POS layout, no browser required:
 * each test seeds only the bare minimum records in-memory, varies frontend action
 * parameters, runs the real POS Action .js script against live AL codeunits, and
 * asserts BOTH frontend responses and backend BC table changes.
 */
describe(`POS Action integration tests (al-runner minimal backend) [features=${getFeatureMode()}]`, () => {
  let bridge;

  beforeAll(async () => {
    bridge = await startActionIntBridge({ featureMode: getFeatureMode() });
  });

  afterAll(async () => {
    if (bridge) await bridge.stop();
  });

  afterEach(async () => {
    await bridge.reset();
  });

  it('ITEM: inserts an item with default vs custom quantity and preset price and persists NPR POS Sale Line', async () => {
    const seeded = await bridge.seedMinimalPos({
      items: [{ description: 'Small Draft Beer', unitPrice: 35 }],
    });
    expect(seeded.Success, `seedMinimalPos failed: ${seeded.ErrorMessage}`).toBe(true);
    const itemNo = seeded.items[0].no;

    // 1) Default quantity insert
    const res1 = await bridge.runPosAction({
      actionName: 'ITEM',
      parameters: {
        itemNo,
        itemQuantity: 2,
        usePreSetUnitPrice: false,
      },
    });
    expect(res1.respondCalls[0].step).toBe('addSalesLine');
    expect(res1.frontendEvents.length).toBeGreaterThan(0);

    // 2) Preset unit price override + custom edited description
    const popup = createPopupMock({ input: ['Craft IPA'] });
    const res2 = await bridge.runPosAction({
      actionName: 'ITEM',
      parameters: {
        itemNo,
        itemQuantity: 1,
        usePreSetUnitPrice: true,
        preSetUnitPrice: 49.5,
        EditDescription: true,
      },
      captions: { editDesc_title: 'Edit Description', editDesc_lead: 'Enter description' },
      popup,
    });
    expect(res2.context.desc1).toBe('Craft IPA');

    const state = await bridge.queryState();
    expect(state.Success).toBe(true);
    expect(state.saleLines.length).toBeGreaterThanOrEqual(2);

    const firstLine = state.saleLines.find((l) => l.no === itemNo && l.quantity === 2);
    expect(firstLine).toBeDefined();
    expect(firstLine.unitPrice).toBe(35);

    const customLine = state.saleLines.find((l) => l.description === 'Craft IPA');
    expect(customLine).toBeDefined();
    expect(customLine.unitPrice).toBe(49.5);
  });

  it('PAYMENT_2 (Cash + embedded END_SALE): partial payment keeps sale open, full payment posts NPR POS Entry', async () => {
    const seeded = await bridge.seedMinimalPos({
      items: [{ description: 'Small Draft Beer', unitPrice: 35 }],
    });
    const itemNo = seeded.items[0].no;

    await bridge.runPosAction({
      actionName: 'ITEM',
      parameters: { itemNo, itemQuantity: 1 },
    });

    const beforeState = await bridge.queryState();
    const initialEntries = beforeState.entries.length;
    expect(beforeState.saleLines).toHaveLength(1);

    // Partial cash payment (15 out of 35)
    const partialRes = await bridge.runPosAction({
      actionName: 'PAYMENT_2',
      parameters: {
        paymentNo: seeded.cashMethodCode,
        HideAmountDialog: false,
        HideZeroAmountDialog: false,
        tryEndSale: true,
      },
      popup: createPopupMock({ numpad: [15] }),
    });
    expect(partialRes.returnValue).toEqual({ success: true });

    const midState = await bridge.queryState();
    expect(midState.paymentLines.some((p) => p.amount === 15)).toBe(true);
    expect(midState.entries.length).toBe(initialEntries);

    // Final cash payment (remaining 20) triggers embedded END_SALE
    const finalRes = await bridge.runPosAction({
      actionName: 'PAYMENT_2',
      parameters: {
        paymentNo: seeded.cashMethodCode,
        HideAmountDialog: true,
        HideZeroAmountDialog: false,
        tryEndSale: true,
      },
    });
    expect(finalRes.returnValue).toEqual({ success: true });
    expect(finalRes.runCalls.map((c) => c.name)).toContain('END_SALE');

    const afterState = await bridge.queryState();
    expect(afterState.entries.length).toBeGreaterThan(initialEntries);
  });

  it('PAYMENT_2 (Mock EFT + embedded END_SALE): handles declined vs approved EFT_MOCK_CLIENT through real AL EFT protocol', async () => {
    const seeded = await bridge.seedMinimalPos({
      items: [{ description: 'Espresso Coffee', unitPrice: 25 }],
      includeEftMock: true,
    });
    const itemNo = seeded.items[0].no;

    await bridge.runPosAction({
      actionName: 'ITEM',
      parameters: { itemNo, itemQuantity: 1 },
    });

    const beforeEntries = (await bridge.queryState()).entries.length;

    // 1) Declined Mock EFT transaction leaves sale open
    const hwcDecline = createHwcMock(async ({ payload, emit }) => {
      await emit({
        Type: 'Transaction',
        Success: false,
        ResultCode: 5,
        ResultString: 'Declined',
        AmountOut: 0,
        ExternalReferenceNo: `MOCK-DEC-${payload.EntryNo}`,
        ExternalResultReceived: true,
        ExecutingAssemblyVersion: '1.0.0.0',
      });
    });

    const declined = await bridge.runPosAction({
      actionName: 'PAYMENT_2',
      parameters: {
        paymentNo: seeded.eftMockMethodCode,
        HideAmountDialog: true,
        tryEndSale: true,
      },
      popup: createPopupMock(),
      hwc: hwcDecline,
    });
    expect(declined.returnValue).toEqual({ success: false });
    expect((await bridge.queryState()).entries.length).toBe(beforeEntries);

    // 2) Approved Mock EFT transaction completes payment and triggers END_SALE
    const hwcApprove = createHwcMock(async ({ payload, emit }) => {
      await emit({ Type: 'UpdateDisplay', DisplayLine: 'Present Card' });
      await emit({
        Type: 'Transaction',
        Success: true,
        ResultCode: 0,
        ResultString: 'Approved',
        AmountOut: payload.AmountIn,
        ExternalReferenceNo: `MOCK-OK-${payload.EntryNo}`,
        ExternalResultReceived: true,
        ExecutingAssemblyVersion: '1.0.0.0',
      });
    });

    const approved = await bridge.runPosAction({
      actionName: 'PAYMENT_2',
      parameters: {
        paymentNo: seeded.eftMockMethodCode,
        HideAmountDialog: true,
        tryEndSale: true,
      },
      popup: createPopupMock(),
      hwc: hwcApprove,
    });

    expect(approved.returnValue).toEqual({ success: true });
    expect(approved.hwcInvocations.some((i) => i.target === 'EFTMock')).toBe(true);
    expect(approved.runCalls.map((c) => c.name)).toContain('END_SALE');

    const afterState = await bridge.queryState();
    expect(afterState.eftRequests.some((r) => r.successful === true)).toBe(true);
    expect(afterState.entries.length).toBeGreaterThan(beforeEntries);
  });

  it('LOGIN (+ embedded START_POS): opens a closed POS unit and starts a sale for the logged-in salesperson', async () => {
    const seeded = await bridge.seedMinimalPos({
      unitClosed: true,
      startSale: false,
      salespersonPin: '1',
    });
    expect(seeded.unitStatus).toBe('CLOSED');

    const popup = createPopupMock({ confirm: [true] });
    const loginRes = await bridge.runPosAction({
      actionName: 'LOGIN',
      context: { type: 'SalespersonCode', password: '1' },
      popup,
    });

    expect(loginRes.respondCalls[0].step).toBe('prepareWorkflow');
    // Closed unit triggers START_POS (or opens directly depending on bin config)
    const afterState = await bridge.queryState();
    expect(afterState.unitStatus).toBe('OPEN');
    expect(afterState.sales.length).toBeGreaterThan(0);
    expect(afterState.sales[0].salespersonCode).toBe(seeded.salespersonCode);
  });

  it('BALANCE_V4: runs end-of-day workshift balancing and creates an NPR POS Workshift Checkpoint', async () => {
    const seeded = await bridge.seedMinimalPos({
      items: [{ description: 'Small Draft Beer', unitPrice: 35 }],
      includeEftMock: false,
    });
    const itemNo = seeded.items[0].no;

    // Complete one cash sale before running EOD
    await bridge.runPosAction({
      actionName: 'ITEM',
      parameters: { itemNo, itemQuantity: 1 },
    });
    await bridge.runPosAction({
      actionName: 'PAYMENT_2',
      parameters: {
        paymentNo: seeded.cashMethodCode,
        HideAmountDialog: true,
        tryEndSale: true,
      },
    });

    const beforeCheckpoints = (await bridge.queryState()).workshiftCheckpoints.length;

    const eodRes = await bridge.runPosAction({
      actionName: 'BALANCE_V4',
      parameters: {
        Type: 0, // X-Report / balancing checkpoint
        'Auto-Open Cash Drawer': false,
        'Cash Drawer No.': '',
      },
    });

    expect(eodRes.respondCalls.map((c) => c.step)).toEqual([
      'ValidateRequirements',
      'DiscoverEftIntegrationsForEndOfDay',
      'DoEndOfDay',
    ]);

    const afterState = await bridge.queryState();
    expect(afterState.workshiftCheckpoints.length).toBeGreaterThan(beforeCheckpoints);
  });
});
