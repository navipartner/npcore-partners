import { describe, it, expect } from 'vitest';
import {
  executePosAction,
  createPopupMock,
  getFeatureMode,
} from '@npcore/frontend-shared/workflow-runtime';

describe(`POS Action: LOGIN & embedded START_POS [features=${getFeatureMode()}]`, () => {
  it('opens a closed POS unit via START_POS, confirms bin contents, and executes preWorkflows', async () => {
    const popup = createPopupMock({ confirm: [true] });
    const startPosSteps = [];

    const result = await executePosAction({
      actionName: 'LOGIN',
      context: { type: 'pin', password: '1' },
      popup,
      respondHandler: async (step) => {
        expect(step).toBe('prepareWorkflow');
        return {
          workflowName: 'START_POS',
          preWorkflows: {
            CUSTOMER_SELECT: {
              mainParameters: { DialogPrompt: 'No Dialog' },
              customParameters: { SelectionRequired: true },
            },
          },
        };
      },
      nestedWorkflows: {
        START_POS: {
          executeReal: true,
          captions: {
            bincontenttitle: 'Confirm Bin Contents',
            BalancingIsNotAllowedError: 'Balancing is not allowed',
          },
          respondHandler: async (step, _payload, ctx) => {
            startPosSteps.push({ step, confirm: ctx.confirm });
            if (step === 'OnBeforeStartPOS') {
              return {
                ConfirmBin: true,
                BinContents: 'Opening float: 500.00 DKK',
                BalancingIsNotAllowed: false,
                EoDActionCode: 'BALANCE_V4',
              };
            }
            return {};
          },
        },
        CUSTOMER_SELECT: () => ({}),
      },
    });

    expect(result.runCalls.map((c) => c.name)).toEqual(['START_POS', 'CUSTOMER_SELECT']);
    expect(startPosSteps.map((s) => s.step)).toEqual([
      'OnBeforeStartPOS',
      'OpenCashDrawer',
      'ConfirmBin',
    ]);
    expect(startPosSteps[2].confirm).toBe(true);
    expect(result.popupCalls).toHaveLength(1);
    expect(result.popupCalls[0].type).toBe('confirm');
  });

  it('redirects to EoDActionCode when cashier rejects bin contents and balancing is allowed', async () => {
    const popup = createPopupMock({ confirm: [false] });
    const eodCalls = [];

    const result = await executePosAction({
      actionName: 'LOGIN',
      popup,
      respondHandler: async () => ({
        workflowName: 'START_POS',
        preWorkflows: { SHOULD_NOT_RUN: { mainParameters: {}, customParameters: {} } },
      }),
      nestedWorkflows: {
        START_POS: {
          executeReal: true,
          captions: {
            bincontenttitle: 'Confirm Bin Contents',
            BalancingIsNotAllowedError: 'Balancing is not allowed',
          },
          respondHandler: async (step) => {
            if (step === 'OnBeforeStartPOS') {
              return {
                ConfirmBin: true,
                BinContents: 'Opening float: 500.00 DKK',
                BalancingIsNotAllowed: false,
                EoDActionCode: 'BALANCE_V4',
              };
            }
            return {};
          },
          nestedWorkflows: {
            BALANCE_V4: (opts) => {
              eodCalls.push(opts);
              return {};
            },
          },
        },
        SHOULD_NOT_RUN: () => {
          throw new Error('preWorkflows must not run when posStarted is falsy');
        },
      },
    });

    expect(eodCalls).toEqual([{ parameters: { Type: 1 } }]);
    expect(result.runCalls.map((c) => c.name)).toEqual(['START_POS']);
  });

  it('shows popup.error when cashier rejects bin contents and BalancingIsNotAllowed is true', async () => {
    const popup = createPopupMock({ confirm: [false] });

    await executePosAction({
      actionName: 'LOGIN',
      popup,
      respondHandler: async () => ({ workflowName: 'START_POS', preWorkflows: null }),
      nestedWorkflows: {
        START_POS: {
          executeReal: true,
          captions: {
            bincontenttitle: 'Confirm Bin Contents',
            BalancingIsNotAllowedError: 'You are not allowed to balance this unit',
          },
          respondHandler: async (step) => {
            if (step === 'OnBeforeStartPOS') {
              return {
                ConfirmBin: true,
                BinContents: 'Float: 0.00',
                BalancingIsNotAllowed: true,
                EoDActionCode: 'BALANCE_V4',
              };
            }
            return {};
          },
        },
      },
    });

    const errCall = popup.calls.find((c) => c.type === 'error');
    expect(errCall).toBeDefined();
    expect(errCall.args).toBe('You are not allowed to balance this unit');
  });

  it('skips START_POS when POS unit is already open (empty workflowName)', async () => {
    const result = await executePosAction({
      actionName: 'LOGIN',
      respondHandler: async () => ({
        workflowName: '',
        preWorkflows: {
          MEMBER_SELECT: {
            mainParameters: { Function: 'Select Membership' },
            customParameters: { SelectionRequired: false },
          },
        },
      }),
      nestedWorkflows: {
        MEMBER_SELECT: () => ({}),
      },
    });

    expect(result.runCalls).toHaveLength(1);
    expect(result.runCalls[0].name).toBe('MEMBER_SELECT');
    expect(result.runCalls[0].options).toEqual({
      context: { customParameters: { SelectionRequired: false } },
      parameters: { Function: 'Select Membership' },
    });
  });
});
