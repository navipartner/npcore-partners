import { describe, it, expect } from 'vitest';
import {
  executePosAction,
  bcResponse,
  createPopupMock,
  getFeatureMode,
} from '@npcore/frontend-shared/workflow-runtime';

describe(`BC backend response channels (context mutation + direct JSON) [features=${getFeatureMode()}]`, () => {
  it('supports BC context-object mutations (POSActionSendSMSRcpt.js reading context.defaultPhoneNo and context.status)', async () => {
    const popupSuccess = createPopupMock({ input: ['+4512345678'] });
    const okResult = await executePosAction({
      actionName: 'SEND_SMS_RCPT',
      parameters: {
        SMSTemplate: 'SMS_RCPT',
        SelectionDialogType: 0,
        _option_SelectionDialogType: { None: 0, TextField: 1 },
        Setting: 0,
        _option_Setting: { Default: 0, 'Choose Receipt': 1, 'Choose Receipt Large': 2 },
      },
      captions: {
        SMSTemplateErr: 'Missing template',
        SMSCpt: 'Phone No.',
        SMSTitle: 'Send SMS Receipt',
        SMSSent: 'Receipt sent!',
      },
      popup: popupSuccess,
      respondHandler: async (step, _payload, ctx) => {
        if (step === 'setReceipt') {
          // Channel 1: BC backend mutates context object passed back to frontend
          return bcResponse({ context: { defaultPhoneNo: '+4599887766' } });
        }
        if (step === 'sendSMS') {
          expect(ctx.receiptPhoneNo).toBe('+4512345678');
          return bcResponse({ context: { status: '' } });
        }
        return bcResponse({});
      },
    });

    expect(okResult.context.defaultPhoneNo).toBe('+4599887766');
    expect(okResult.popupCalls.find((c) => c.type === 'message')?.args).toBe('Receipt sent!');

    const popupError = createPopupMock({ input: ['+4500000000'] });
    const errResult = await executePosAction({
      actionName: 'SEND_SMS_RCPT',
      parameters: {
        SMSTemplate: 'SMS_RCPT',
        SelectionDialogType: 0,
        _option_SelectionDialogType: { None: 0, TextField: 1 },
        Setting: 0,
        _option_Setting: { Default: 0, 'Choose Receipt': 1, 'Choose Receipt Large': 2 },
      },
      captions: { SMSCpt: 'Phone No.', SMSTitle: 'Send SMS Receipt', SMSSent: 'Receipt sent!' },
      popup: popupError,
      respondHandler: async (step) => {
        if (step === 'setReceipt') {
          return bcResponse({ context: { defaultPhoneNo: '' } });
        }
        return bcResponse({ context: { status: 'SMS gateway rejected number' } });
      },
    });

    expect(errResult.popupCalls.find((c) => c.type === 'error')?.args).toBe(
      'SMS gateway rejected number'
    );
  });

  it('supports combined context mutation AND direct JSON workflowResponse in a single respond() call', async () => {
    const res = await executePosAction({
      actionName: 'ITEM',
      parameters: { itemNo: '1000' },
      respondHandler: async (step) => {
        expect(step).toBe('addSalesLine');
        return bcResponse({
          context: { serverEchoedTag: 'from-bc-context' },
          workflowResponse: {
            requiresAdditionalInformationCollection: false,
            addItemAddOn: false,
          },
        });
      },
    });

    expect(res.context.serverEchoedTag).toBe('from-bc-context');
    expect(res.respondCalls).toHaveLength(1);
  });

  it('hydrates Dragonglass _option_* parameters with toInt(), equals(), toString(), and member keys without mutating persistent context', async () => {
    const mode = getFeatureMode();
    const scriptSource = `
async function main(state) {
  const { parameters, workflow } = state;
  const actionInt = parameters.Action.toInt();
  const isReturnInfo = parameters.Action.equals('ReturnInformation') && parameters.Action == parameters.Action['ReturnInformation'];
  const asString = parameters.Action.toString();
  const res = await workflow.respond('checkOption', { actionInt });
  return {
    actionInt,
    isReturnInfo,
    asString,
    hasRawOptionMeta: '_option_Action' in parameters,
    echoed: res,
  };
}
`;

    const observedMeta = [];
    const res = await executePosAction({
      actionName: 'OPTION_HYDRATION_PROBE',
      scriptSource,
      parameters: {
        Action: 'ReturnInformation',
        _option_Action: { Collect: 0, ReturnInformation: 1 },
      },
      respondHandler: async (step, payload, requestContext, meta) => {
        observedMeta.push({ step, payload, requestContext, meta });
        return bcResponse({ workflowResponse: { modeEcho: meta.featureMode } });
      },
    });

    expect(res.returnValue).toEqual({
      actionInt: 1,
      isReturnInfo: true,
      asString: 'ReturnInformation',
      hasRawOptionMeta: false,
      echoed: { modeEcho: mode },
    });
    expect(observedMeta[0].meta.featureMode).toBe(mode);
    // Request-only payload fields are passed in requestContext without mutating persistent workflow.context
    expect(observedMeta[0].requestContext.actionInt).toBe(1);
    expect(res.context.actionInt).toBeUndefined();
  });
});
