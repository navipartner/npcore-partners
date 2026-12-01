let main = async ({ workflow, context, popup, parameters, captions }) => {
    await workflow.respond("checkSeating");
    if (context.requestCustomerInfo) {
        context.waiterpadInfo = await requestWaiterPadInfo(popup, context.waiterpadInfoConfig, parameters.NumberOfGuestsRequired, captions.NumberOfGuestsRequired);
        if (context.waiterpadInfo) {
            await workflow.respond();
        }
    }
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
