import { describe, it, expect } from 'vitest';
import fc from 'fast-check';
import {
  executePosAction,
  bcResponse,
  createPopupMock,
  createHwcMock,
  getFeatureMode,
} from '@npcore/frontend-shared/workflow-runtime';

describe(`POS Action: PAYMENT_2 (Cash & Mock EFT + embedded END_SALE) [features=${getFeatureMode()}]`, () => {
  it('completes a full cash payment through PAYMENT_CASH and triggers embedded END_SALE', async () => {
    const popup = createPopupMock({ numpad: [50] });
    const capturedSteps = [];

    const result = await executePosAction({
      actionName: 'PAYMENT_2',
      parameters: {
        HideAmountDialog: false,
        HideZeroAmountDialog: false,
        tryEndSale: true,
        paymentNo: 'CASH',
      },
      popup,
      respondHandler: async (step, payload) => {
        capturedSteps.push({ step, payload });
        if (step === 'preparePaymentWorkflow') {
          return bcResponse({
            workflowResponse: {
              dispatchToWorkflow: 'PAYMENT_CASH',
              paymentType: 'CASH',
              remainingAmount: 35,
              paymentDescription: 'Cash',
              amountPrompt: 'Enter Amount',
              forceAmount: false,
            },
          });
        }
        throw new Error(`Unexpected step on PAYMENT_2: ${step}`);
      },
      nestedWorkflows: {
        PAYMENT_CASH: {
          executeReal: true,
          respondHandler: async (step, payload) => {
            capturedSteps.push({ step, payload });
            expect(step).toBe('CapturePayment');
            expect(payload.amountToCapture).toBe(50);
            expect(payload.defaultAmountToCapture).toBe(35);
            return { success: true, tryEndSale: true };
          },
        },
        END_SALE: {
          executeReal: true,
          respondHandler: async (step) => {
            capturedSteps.push({ step });
            expect(step).toBe('endSaleWithPreWorkflows');
            return { preWorkflows: null, postWorkflows: null };
          },
        },
      },
    });

    expect(result.returnValue).toEqual({ success: true });
    expect(result.runCalls.map((c) => c.name)).toEqual(['PAYMENT_CASH', 'END_SALE']);
    expect(capturedSteps.map((s) => s.step)).toEqual([
      'preparePaymentWorkflow',
      'CapturePayment',
      'endSaleWithPreWorkflows',
    ]);
  });

  it('handles partial cash payment without invoking END_SALE', async () => {
    const popup = createPopupMock({ numpad: [15] });

    const result = await executePosAction({
      actionName: 'PAYMENT_2',
      parameters: { HideAmountDialog: false, tryEndSale: true, paymentNo: 'CASH' },
      popup,
      respondHandler: async () => ({
        dispatchToWorkflow: 'PAYMENT_CASH',
        paymentType: 'CASH',
        remainingAmount: 35,
        paymentDescription: 'Cash',
        amountPrompt: 'Enter Amount',
      }),
      nestedWorkflows: {
        PAYMENT_CASH: {
          executeReal: true,
          respondHandler: async (_step, payload) => {
            expect(payload.amountToCapture).toBe(15);
            return { success: true, tryEndSale: false };
          },
        },
        END_SALE: () => {
          throw new Error('END_SALE must not run on partial payment');
        },
      },
    });

    expect(result.returnValue).toEqual({ success: true });
    expect(result.runCalls.map((c) => c.name)).toEqual(['PAYMENT_CASH']);
  });

  it('aborts cleanly when user cancels or enters 0 on positive balance', async () => {
    const cancelRes = await executePosAction({
      actionName: 'PAYMENT_2',
      parameters: { HideAmountDialog: false, tryEndSale: true, paymentNo: 'CASH' },
      popup: createPopupMock({ numpad: [null] }),
      respondHandler: async () => ({
        dispatchToWorkflow: 'PAYMENT_CASH',
        paymentType: 'CASH',
        remainingAmount: 35,
      }),
    });
    expect(cancelRes.returnValue).toEqual({});
    expect(cancelRes.runCalls).toHaveLength(0);

    const zeroRes = await executePosAction({
      actionName: 'PAYMENT_2',
      parameters: { HideAmountDialog: false, tryEndSale: true, paymentNo: 'CASH' },
      popup: createPopupMock({ numpad: [0] }),
      respondHandler: async () => ({
        dispatchToWorkflow: 'PAYMENT_CASH',
        paymentType: 'CASH',
        remainingAmount: 35,
      }),
    });
    expect(zeroRes.returnValue).toEqual({});
    expect(zeroRes.runCalls).toHaveLength(0);
  });

  it('completes a Mock EFT payment end-to-end (PAYMENT_2 -> EFT_TRX -> EFT_MOCK_CLIENT -> END_SALE)', async () => {
    const statuses = [];
    const popup = createPopupMock({
      onSimplePayment: (ref) => {
        statuses.push(ref);
      },
    });

    const hwc = createHwcMock(async ({ target, payload, emit }) => {
      expect(target).toBe('EFTMock');
      expect(payload.EntryNo).toBe(101);
      await emit({ Type: 'UpdateDisplay', DisplayLine: 'Present card' });
      await emit({ Type: 'Transaction', Success: true, AuthCode: 'MOCK-OK-101' });
    });

    const endSaleCalls = [];
    const result = await executePosAction({
      actionName: 'PAYMENT_2',
      parameters: { HideAmountDialog: true, tryEndSale: true, paymentNo: 'EFT_MOCK' },
      popup,
      hwc,
      respondHandler: async (step) => {
        expect(step).toBe('preparePaymentWorkflow');
        return {
          dispatchToWorkflow: 'EFT_TRX',
          paymentType: 'EFT_MOCK',
          remainingAmount: 120,
          paymentDescription: 'Mock EFT',
          amountPrompt: 'Enter Amount',
        };
      },
      nestedWorkflows: {
        EFT_TRX: {
          executeReal: true,
          respondHandler: async (step) => {
            expect(step).toBe('PrepareEftRequest');
            return {
              workflowName: 'EFT_MOCK_CLIENT',
              tryEndSale: true,
              integrationRequest: {
                EntryNo: 101,
                CurrencyCode: 'DKK',
                SuggestedAmountUserLocal: '120.00',
                AmountIn: 12000,
                Unattended: false,
              },
            };
          },
          nestedWorkflows: {
            EFT_MOCK_CLIENT: {
              executeReal: true,
              captions: {
                workflowTitle: 'Mock EFT Terminal',
                confirmAbort: 'Abort transaction?',
                statusAborting: 'Aborting...',
                statusFinalizing: 'Finalizing...',
                statusAuthorizing: 'Authorizing...',
              },
              respondHandler: async (step, payload) => {
                expect(step).toBe('FinalizePaymentRequest');
                expect(payload.hwcResponse.Success).toBe(true);
                return { Success: true };
              },
            },
          },
        },
        END_SALE: {
          executeReal: true,
          respondHandler: async (step) => {
            endSaleCalls.push(step);
            return {};
          },
        },
      },
    });

    expect(result.returnValue).toEqual({ success: true });
    expect(hwc.invocations).toHaveLength(1);
    expect(statuses[0].statuses).toEqual(['Authorizing...', 'Present card', 'Finalizing...']);
    expect(statuses[0].closed).toBe(true);
    expect(endSaleCalls).toEqual(['endSaleWithPreWorkflows']);
  });

  it('does not end sale when Mock EFT terminal declines transaction', async () => {
    const popup = createPopupMock();
    const hwc = createHwcMock(async ({ emit }) => {
      await emit({ Type: 'Transaction', Success: false, ErrorMessage: 'Declined' });
    });

    const result = await executePosAction({
      actionName: 'PAYMENT_2',
      parameters: { HideAmountDialog: true, tryEndSale: true, paymentNo: 'EFT_MOCK' },
      popup,
      hwc,
      respondHandler: async () => ({
        dispatchToWorkflow: 'EFT_TRX',
        paymentType: 'EFT_MOCK',
        remainingAmount: 99,
      }),
      nestedWorkflows: {
        EFT_TRX: {
          executeReal: true,
          respondHandler: async () => ({
            workflowName: 'EFT_MOCK_CLIENT',
            tryEndSale: true,
            integrationRequest: {
              EntryNo: 102,
              CurrencyCode: 'DKK',
              SuggestedAmountUserLocal: '99.00',
              AmountIn: 9900,
              Unattended: false,
            },
          }),
          nestedWorkflows: {
            EFT_MOCK_CLIENT: {
              executeReal: true,
              captions: {
                workflowTitle: 'Mock EFT Terminal',
                statusFinalizing: 'Finalizing...',
                statusAuthorizing: 'Authorizing...',
              },
              respondHandler: async () => ({ Success: false }),
            },
          },
        },
        END_SALE: () => {
          throw new Error('END_SALE must not run when EFT fails');
        },
      },
    });

    expect(result.returnValue).toEqual({ success: false });
  });

  it('property: for any positive remaining amount with HideAmountDialog=true, PAYMENT_CASH receives exact amount', async () => {
    await fc.assert(
      fc.asyncProperty(fc.integer({ min: 1, max: 100000 }), async (cents) => {
        const amount = cents / 100;
        let captured = null;
        const res = await executePosAction({
          actionName: 'PAYMENT_2',
          parameters: { HideAmountDialog: true, tryEndSale: true, paymentNo: 'CASH' },
          respondHandler: async () => ({
            dispatchToWorkflow: 'PAYMENT_CASH',
            paymentType: 'CASH',
            remainingAmount: amount,
          }),
          nestedWorkflows: {
            PAYMENT_CASH: {
              executeReal: true,
              respondHandler: async (_step, payload) => {
                captured = payload.amountToCapture;
                return { success: true, tryEndSale: true };
              },
            },
            END_SALE: () => ({}),
          },
        });
        expect(res.returnValue).toEqual({ success: true });
        expect(captured).toBe(amount);
      }),
      { numRuns: 30 }
    );
  });
});
