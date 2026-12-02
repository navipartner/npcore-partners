import { describe, it, expect } from 'vitest';
import { executePosAction, getFeatureMode } from '@npcore/frontend-shared/workflow-runtime';

describe(`POS Action: BALANCE_V4 (POSActionEndOfDayv4.Codeunit.js) [features=${getFeatureMode()}]`, () => {
  it('validates requirements, closes discovered EFT integrations, opens drawer, and completes DoEndOfDay', async () => {
    const steps = [];
    const eftRuns = [];

    const result = await executePosAction({
      actionName: 'BALANCE_V4',
      parameters: {
        Type: 0,
        'Auto-Open Cash Drawer': true,
      },
      respondHandler: async (step) => {
        steps.push(step);
        if (step === 'DiscoverEftIntegrationsForEndOfDay') {
          return [
            { WorkflowName: 'EFT_OP_2', IntegrationCode: 'MOCK1' },
            { WorkflowName: 'EFT_OP_2', IntegrationCode: 'MOCK2' },
          ];
        }
        return {};
      },
      nestedWorkflows: {
        EFT_OP_2: (opts) => {
          eftRuns.push(opts.context.IntegrationCode);
          return {};
        },
      },
    });

    expect(steps).toEqual([
      'ValidateRequirements',
      'DiscoverEftIntegrationsForEndOfDay',
      'OpenCashDrawer',
      'DoEndOfDay',
    ]);
    expect(eftRuns).toEqual(['MOCK1', 'MOCK2']);
    expect(result.runCalls).toHaveLength(2);
  });

  it('skips OpenCashDrawer when Auto-Open Cash Drawer parameter is false', async () => {
    const steps = [];

    await executePosAction({
      actionName: 'BALANCE_V4',
      parameters: {
        Type: 0,
        'Auto-Open Cash Drawer': false,
      },
      respondHandler: async (step) => {
        steps.push(step);
        if (step === 'DiscoverEftIntegrationsForEndOfDay') return [];
        return {};
      },
    });

    expect(steps).toEqual([
      'ValidateRequirements',
      'DiscoverEftIntegrationsForEndOfDay',
      'DoEndOfDay',
    ]);
  });
});
