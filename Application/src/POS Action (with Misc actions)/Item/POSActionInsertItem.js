const DYNAMIC_CAPTION_CURR_PRICE = "#CURRPRICE#";

let main = async ({
  workflow,
  context,
  popup,
  parameters,
  captions,
  workflowCache,
}) => {
  debugger;
  context.additionalInformationCollected = false;

  if (parameters.EditDescription) {
    context.desc1 = await popup.input({
      title: captions.editDesc_title,
      caption: captions.editDesc_lead,
      value: context.defaultDescription,
    });
    if (context.desc1 === null) return;
  }

  if (parameters.EditDescription2) {
    context.desc2 = await popup.input({
      title: captions.editDesc2_title,
      caption: captions.editDesc2_lead,
      value: context.defaultDescription,
    });
    if (context.desc2 === null) return;
  }

  var {
    bomComponentLinesWithoutSerialLotNo,
    requiresUnitPriceInputPrompt,
    requiresSerialNoInputPrompt,
    requiresLotNoInputPrompt,
    requiresAdditionalInformationCollection,
    addItemAddOn,
    baseLineNo,
    postAddWorkflows,
    tokensRequiringScheduleSelection,
    tokensRequiringTicketHolder,
    itemNoId,
    itemReferenceId,
  } = await workflow.respond("addSalesLine");

  if (requiresAdditionalInformationCollection) {
    if (requiresUnitPriceInputPrompt) {
      context.unitPriceInput = await popup.numpad({
        title: captions.UnitPriceTitle,
        caption: captions.unitPriceCaption,
      });
      if (context.unitPriceInput === null) return;
    }

    if (requiresSerialNoInputPrompt) {
      context.serialNoInput = await popup.input({
        title: captions.itemTracking_title,
        caption: captions.itemTracking_lead,
      });
      if (context.serialNoInput === null) return;
    }
    if (requiresLotNoInputPrompt) {
      context.lotNoInput = await popup.input({
        title: captions.itemTrackingLotNo_title,
        caption: captions.itemTrackingLot_lead,
      });
      if (context.lotNoInput === null) return;
    }

    context.additionalInformationCollected = true;
    context.itemNoId = itemNoId;
    context.itemReferenceId = itemReferenceId;
    var {
      bomComponentLinesWithoutSerialLotNo,
      addItemAddOn,
      baseLineNo,
      postAddWorkflows,
      tokensRequiringScheduleSelection,
      tokensRequiringTicketHolder,
    } = await workflow.respond("addSalesLine");
  }

  if (!tokensRequiringScheduleSelection) tokensRequiringScheduleSelection = [];
  if (!tokensRequiringTicketHolder) tokensRequiringTicketHolder = [];
  if (tokensRequiringScheduleSelection.length > 0 || tokensRequiringTicketHolder.length > 0) {
    const scheduleSelection = await workflow.run("TM_SCHEDULE_SELECT", {
      context: {
        tokensRequiringScheduleSelection: tokensRequiringScheduleSelection,
        tokensRequiringTicketHolder: tokensRequiringTicketHolder,
      },
    });
    if (scheduleSelection.cancel) {
      await workflow.respond("cancelTicketItemLine", { baseLineNo });
      return;
    }
  }

  await processBomComponentLinesWithoutSerialNoLotNo(
    bomComponentLinesWithoutSerialLotNo,
    workflow,
    context,
    parameters,
    popup,
    captions
  );

  if (addItemAddOn) {
    await workflow.run("RUN_ITEM_ADDONS", {
      context: { BaseLineNo: baseLineNo, OpenedOnItemInsert: true },
      parameters: { SkipItemAvailabilityCheck: true },
    });
    if (!parameters.SkipItemAvailabilityCheck) {
      await workflow.respond("checkAvailability");
    }
  }

  if (postAddWorkflows) {
    for (const postWorkflow of Object.entries(postAddWorkflows)) {
      let [postWorkflowName, postWorkflowParameters] = postWorkflow;
      if (postWorkflowName) {
        await workflow.run(postWorkflowName, {
          parameters: postWorkflowParameters,
        });
      }
    }
  }
};

const getButtonCaption = async ({ workflow, context }) => {
  try {
    if (!getDynamicCaptionTypes(context.currentCaptions)) {
      return context.currentCaptions;
    }

    let cache = window.__itemButtonCaptionCache || {};
    const cacheKey = captionCacheKey(workflow);
    if (!cache[cacheKey]) {
      cache[cacheKey] = {};
    }

    let captions = { ...context.currentCaptions };

    if (cache[cacheKey].nextCaptionUpdateTime != null) {
      if (Date.now() < Date.parse(cache[cacheKey].nextCaptionUpdateTime)) {
        return replaceDynamicCaptions(
          cache[cacheKey].currentItemPrice,
          captions
        );
      }
    }

    const response = await workflow.respondInNewSession("getCaption");
    if (!response) {
      return fallbackCaptions(workflow, context.currentCaptions);
    }

    const { currentItemPrice, nextUpdateTime } = response;

    if (!nextUpdateTime) {
      return fallbackCaptions(workflow, context.currentCaptions);
    }
    cache[cacheKey].nextCaptionUpdateTime = nextUpdateTime;
    cache[cacheKey].currentItemPrice = currentItemPrice;

    let newCaptions = replaceDynamicCaptions(currentItemPrice, captions);

    window.__itemButtonCaptionCache = cache;

    return newCaptions;
  } catch (error) {
    console.error(error);
    return fallbackCaptions(workflow, context.currentCaptions);
  }
};

// Last known price, or no price at all: the cashier must never see the raw placeholder.
function fallbackCaptions(workflow, captions) {
  const lastKnownPrice =
    window.__itemButtonCaptionCache?.[captionCacheKey(workflow)]
      ?.currentItemPrice;
  return replaceDynamicCaptions(lastKnownPrice ?? "", { ...captions });
}

// The same identifier can be an item no. on one button and a barcode on another.
function captionCacheKey(workflow) {
  const { itemNo, itemIdentifierType } = workflow.scope.parameters;
  return `${itemIdentifierType ?? 0}:${itemNo}`;
}

function getDynamicCaptionTypes(captions) {
  return (
    captions.caption?.includes(DYNAMIC_CAPTION_CURR_PRICE) ||
    captions.secondCaption?.includes(DYNAMIC_CAPTION_CURR_PRICE) ||
    captions.thirdCaption?.includes(DYNAMIC_CAPTION_CURR_PRICE)
  );
}

function replaceDynamicCaptions(currentItemPrice, captions) {
  if (currentItemPrice != null) {
    captions.caption = captions.caption?.replace(
      DYNAMIC_CAPTION_CURR_PRICE,
      currentItemPrice
    );
    captions.secondCaption = captions.secondCaption?.replace(
      DYNAMIC_CAPTION_CURR_PRICE,
      currentItemPrice
    );
    captions.thirdCaption = captions.thirdCaption?.replace(
      DYNAMIC_CAPTION_CURR_PRICE,
      currentItemPrice
    );
  }
  return captions;
}

async function processBomComponentLinesWithoutSerialNoLotNo(
  bomComponentLinesWithoutSerialLotNo,
  workflow,
  context,
  parameters,
  popup,
  captions
) {
  if (!bomComponentLinesWithoutSerialLotNo) return;
  debugger;

  for (var i = 0; i < bomComponentLinesWithoutSerialLotNo.length; i++) {
    let continueExecution = true;
    let response;

    while (continueExecution) {
      continueExecution = false;

      context.serialNoInput = "";
      context.lotNoInput = "";
      context.bomComponentLineWithoutSerialLotNo =
        bomComponentLinesWithoutSerialLotNo[i];

      if (context.bomComponentLineWithoutSerialLotNo.requiresSerialNoInput) {
        if (
          parameters.SelectSerialNo &&
          !parameters.SelectSerialNoListEmptyInput &&
          context.bomComponentLineWithoutSerialLotNo.useSpecTrackingSerialNo
        ) {
          response = await workflow.respond("assignSerialNo");

          if (
            !response.assignSerialNoSuccess &&
            response.assignSerialNoSuccessErrorText
          ) {
            if (
              await popup.confirm({
                title: captions.serialNoError_title,
                caption: response.assignSerialNoSuccessErrorText,
              })
            )
              continueExecution = true;
          }
        } else {
          context.serialNoInput = await popup.input({
            title: captions.itemTracking_title,
            caption: format(
              captions.bomItemTracking_Lead,
              context.bomComponentLineWithoutSerialLotNo.description,
              context.bomComponentLineWithoutSerialLotNo.parentBOMDescription
            ),
          });

          if (
            context.serialNoInput ||
            parameters.SelectSerialNoListEmptyInput
          ) {
            response = await workflow.respond("assignSerialNo");

            if (
              !response.assignSerialNoSuccess &&
              response.assignSerialNoSuccessErrorText
            ) {
              if (
                await popup.confirm({
                  title: captions.serialNoError_title,
                  caption: response.assignSerialNoSuccessErrorText,
                })
              )
                continueExecution = true;
            }
          }
        }
      }
      if (context.bomComponentLineWithoutSerialLotNo.requiresLotNoInput) {
        if (
          parameters.SelectLotNo == 1 &&
          context.bomComponentLineWithoutSerialLotNo.useSpecTrackingLotNo
        ) {
          response = await workflow.respond("assignLotNo");

          if (
            !response.assignLotNoSuccess &&
            response.assignLotNoSuccessErrorText
          ) {
            if (
              await popup.confirm({
                title: captions.lotNoError_title,
                caption: response.assignLotNoSuccessErrorText,
              })
            )
              continueExecution = true;
          }
        } else {
          context.lotNoInput = await popup.input({
            title: captions.ItemTrackingLot_TitleLbl,
            caption: format(
              captions.bomItemTrackingLot_Lead,
              context.bomComponentLineWithoutSerialLotNo.description,
              context.bomComponentLineWithoutSerialLotNo.parentBOMDescription
            ),
          });

          if (context.lotNoInput || parameters.SelectLotNo == 2) {
            response = await workflow.respond("assignLotNo");

            if (
              !response.assignLotNoSuccess &&
              response.assignLotNoSuccessErrorText
            ) {
              if (
                await popup.confirm({
                  title: captions.lotNoError_title,
                  caption: response.assignLotNoSuccessErrorText,
                })
              )
                continueExecution = true;
            }
          }
        }
      }
    }
  }
}

function format(fmt, ...args) {
  if (!fmt.match(/^(?:(?:(?:[^{}]|(?:\{\{)|(?:\}\}))+)|(?:\{[0-9]+\}))+$/)) {
    throw new Error("invalid format string.");
  }
  return fmt.replace(
    /((?:[^{}]|(?:\{\{)|(?:\}\}))+)|(?:\{([0-9]+)\})/g,
    (m, str, index) => {
      if (str) {
        return str.replace(/(?:{{)|(?:}})/g, (m) => m[0]);
      } else {
        if (index >= args.length) {
          throw new Error("argument index is out of range in format");
        }
        return args[index];
      }
    }
  );
}
