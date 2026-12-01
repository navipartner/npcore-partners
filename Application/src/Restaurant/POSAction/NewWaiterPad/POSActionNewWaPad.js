let main = async ({ workflow, popup, parameters, context, captions }) => {
    await workflow.respond("addPresetValuesToContext");
    //Select seating
    if ((!context.seatingCode) || (!parameters.UseSeatingFromContext)) {
        context.seatingCode = "";
        if (parameters.FixedSeatingCode) {
            context.seatingCode = parameters.FixedSeatingCode;
        } else {
            switch (parameters.InputType + "") {
                case "0":
                    context.seatingCode = await popup.input({ caption: captions.InputTypeLabel });
                    if (context.seatingCode && parameters.SeatingLookupBy + "" === "1") await workflow.respond("seatingInput");
                    break;
                case "1":
                    context.seatingCode = await popup.numpad({ caption: captions.InputTypeLabel });
                    if (context.seatingCode && parameters.SeatingLookupBy + "" === "1") await workflow.respond("seatingInput");
                    break;
                case "2":
                    await workflow.respond("seatingInput");
                    break;
            }
        }
    };
    if (!context.seatingCode) { return };

    //New waiter pad
    if (context.confirmString) {
        result = await popup.confirm({ title: captions.ConfirmLabel, caption: context.confirmString });
        if (!result) { return };
    };

    //Ask for customer info
    if (context.waiterPadInfoRequested) {
        await workflow.respond("prepareWaiterPadInfo");
    }
    if (context.requestCustomerInfo) {
        context.waiterpadInfo = await requestWaiterPadInfo(popup, context.waiterpadInfoConfig, parameters.NumberOfGuestsRequired, captions.NumberOfGuestsRequired);
        if (context.waiterpadInfo === null) { return };
    }

    //New waiter pad
    if (context.seatingCode) {
        await workflow.respond("newWaiterPad");
    }

    //Action Message
    if (context.actionMessage) {
        popup.message({ title: captions.ActionMessageLabel, caption: context.actionMessage });
    };
}

async function requestWaiterPadInfo(popup, config, guestsRequired, guestsRequiredMessage) {
    for (;;) {
        const info = await popup.configuration(config);
        if (!info || !guestsRequired || Number(info.guests) > 0) {
            return info;
        }
        await popup.error(guestsRequiredMessage);
        config.settings.forEach((setting) => {
            if (info[setting.id] !== undefined) {
                setting.value = info[setting.id];
            }
        });
    }
}