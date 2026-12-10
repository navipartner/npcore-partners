import { describe, it, expect } from 'vitest';
import {
  executePosAction,
  bcResponse,
  createPopupMock,
  getFeatureMode,
} from '@npcore/frontend-shared/workflow-runtime';

describe(`POS Action: ITEM (POSActionInsertItem.js) [features=${getFeatureMode()}]`, () => {
  it('inserts an item directly via direct JSON workflowResponse', async () => {
    const result = await executePosAction({
      actionName: 'ITEM',
      parameters: { itemNo: '1000', itemQuantity: 1 },
      respondHandler: async (step) => {
        if (step === 'addSalesLine') {
          return bcResponse({
            context: { lastInsertedItem: '1000' },
            workflowResponse: {
              requiresAdditionalInformationCollection: false,
              addItemAddOn: false,
            },
          });
        }
        throw new Error(`Unexpected step: ${step}`);
      },
    });

    expect(result.respondCalls).toHaveLength(1);
    expect(result.respondCalls[0].step).toBe('addSalesLine');
    expect(result.context.additionalInformationCollected).toBe(false);
    expect(result.context.lastInsertedItem).toBe('1000');
    expect(result.popupCalls).toHaveLength(0);
  });

  it('prompts for custom description when EditDescription is true and aborts on cancel', async () => {
    const popupCancel = createPopupMock({ input: [null] });
    const cancelled = await executePosAction({
      actionName: 'ITEM',
      parameters: { EditDescription: true },
      captions: { editDesc_title: 'Edit Description', editDesc_lead: 'Enter description' },
      context: { defaultDescription: 'Beer' },
      popup: popupCancel,
      respondHandler: async () => {
        throw new Error('Should not call backend when cancelled');
      },
    });

    expect(cancelled.respondCalls).toHaveLength(0);
    expect(cancelled.popupCalls).toHaveLength(1);
    expect(cancelled.popupCalls[0].type).toBe('input');

    const popupConfirm = createPopupMock({ input: ['Custom Draft Beer'] });
    const confirmed = await executePosAction({
      actionName: 'ITEM',
      parameters: { EditDescription: true },
      captions: { editDesc_title: 'Edit Description', editDesc_lead: 'Enter description' },
      context: { defaultDescription: 'Beer' },
      popup: popupConfirm,
      respondHandler: async (step, _payload, ctx) => {
        if (step === 'checkAvailability') {
          return {};
        }
        expect(step).toBe('addSalesLine');
        expect(ctx.desc1).toBe('Custom Draft Beer');
        return {};
      },
    });

    expect(confirmed.respondCalls).toHaveLength(1);
    expect(confirmed.context.desc1).toBe('Custom Draft Beer');
  });

  it('collects open unit price, serial no, and lot no in a second addSalesLine round-trip', async () => {
    const popup = createPopupMock({
      numpad: [49.95],
      input: ['SN-001', 'LOT-42'],
    });
    let callCount = 0;

    const result = await executePosAction({
      actionName: 'ITEM',
      parameters: { itemNo: 'OPEN-PRICE-ITEM' },
      captions: {
        UnitPriceTitle: 'Unit Price',
        unitPriceCaption: 'Enter unit price',
        itemTracking_title: 'Serial No.',
        itemTracking_lead: 'Scan serial no.',
        itemTrackingLotNo_title: 'Lot No.',
        itemTrackingLot_lead: 'Scan lot no.',
      },
      popup,
      respondHandler: async (step, _payload, ctx) => {
        if (step === 'checkAvailability') {
          return {};
        }
        expect(step).toBe('addSalesLine');
        callCount += 1;
        if (callCount === 1) {
          return {
            requiresAdditionalInformationCollection: true,
            requiresUnitPriceInputPrompt: true,
            requiresSerialNoInputPrompt: true,
            requiresLotNoInputPrompt: true,
            itemNoId: 'OPEN-PRICE-ITEM',
            itemReferenceId: 'REF-1',
          };
        }
        expect(ctx.additionalInformationCollected).toBe(true);
        expect(ctx.unitPriceInput).toBe(49.95);
        expect(ctx.serialNoInput).toBe('SN-001');
        expect(ctx.lotNoInput).toBe('LOT-42');
        expect(ctx.itemNoId).toBe('OPEN-PRICE-ITEM');
        expect(ctx.itemReferenceId).toBe('REF-1');
        return {
          addItemAddOn: true,
          baseLineNo: 10000,
          postAddWorkflows: { POST_CUSTOM: { flag: true } },
        };
      },
      nestedWorkflows: {
        RUN_ITEM_ADDONS: () => ({}),
        POST_CUSTOM: () => ({}),
      },
    });

    // Note: checkAvailability runs after RUN_ITEM_ADDONS because SkipItemAvailabilityCheck is falsy.
    expect(callCount).toBe(2);
    expect(result.runCalls.map((c) => c.name)).toEqual(['RUN_ITEM_ADDONS', 'POST_CUSTOM']);
    expect(result.runCalls[0].options.context).toEqual({
      BaseLineNo: 10000,
      OpenedOnItemInsert: true,
    });
  });

  it('runs schedule selection for tickets inserted by the second addSalesLine round-trip and deletes that line on cancel', async () => {
    let callCount = 0;

    const result = await executePosAction({
      actionName: 'ITEM',
      parameters: { itemNo: 'GROUP-TICKET' },
      popup: createPopupMock({ numpad: [150] }),
      respondHandler: async (step) => {
        if (step === 'addSalesLine') {
          callCount += 1;
          if (callCount === 1) {
            return {
              requiresAdditionalInformationCollection: true,
              requiresUnitPriceInputPrompt: true,
              itemNoId: 'GROUP-TICKET',
              itemReferenceId: 'REF-1',
            };
          }
          return {
            addItemAddOn: true,
            baseLineNo: 10000,
            postAddWorkflows: { POST_CUSTOM: {} },
            tokensRequiringScheduleSelection: ['TOKEN-1'],
            tokensRequiringTicketHolder: ['TOKEN-2'],
          };
        }
        return {};
      },
      nestedWorkflows: {
        TM_SCHEDULE_SELECT: () => ({ cancel: true }),
        RUN_ITEM_ADDONS: () => ({}),
        POST_CUSTOM: () => ({}),
      },
    });

    expect(result.runCalls.map((c) => c.name)).toEqual(['TM_SCHEDULE_SELECT']);
    expect(result.runCalls[0].options.context).toEqual({
      tokensRequiringScheduleSelection: ['TOKEN-1'],
      tokensRequiringTicketHolder: ['TOKEN-2'],
    });
    expect(result.respondCalls.map((c) => c.step)).toEqual(['addSalesLine', 'addSalesLine', 'cancelTicketItemLine']);
    expect(result.respondCalls[2].payload).toEqual({ baseLineNo: 10000 });
  });

  it('runs checkAvailability after RUN_ITEM_ADDONS unless SkipItemAvailabilityCheck is enabled', async () => {
    const steps = [];
    await executePosAction({
      actionName: 'ITEM',
      parameters: { SkipItemAvailabilityCheck: false },
      respondHandler: async (step) => {
        steps.push(step);
        if (step === 'addSalesLine') {
          return { addItemAddOn: true, baseLineNo: 20000 };
        }
        return {};
      },
      nestedWorkflows: {
        RUN_ITEM_ADDONS: () => ({}),
      },
    });

    expect(steps).toEqual(['addSalesLine', 'checkAvailability']);

    const stepsSkipped = [];
    await executePosAction({
      actionName: 'ITEM',
      parameters: { SkipItemAvailabilityCheck: true },
      respondHandler: async (step) => {
        stepsSkipped.push(step);
        if (step === 'addSalesLine') {
          return { addItemAddOn: true, baseLineNo: 20000 };
        }
        return {};
      },
      nestedWorkflows: {
        RUN_ITEM_ADDONS: () => ({}),
      },
    });

    expect(stepsSkipped).toEqual(['addSalesLine']);
  });
});
