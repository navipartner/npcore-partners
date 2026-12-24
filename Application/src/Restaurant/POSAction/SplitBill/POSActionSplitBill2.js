let main = async ({ workflow, context, popup, captions }) => {
    const { cards, changeAmount, postWorkflows } = await workflow.respond(context.request ?? context.customParameters?.request);
    if (changeAmount) {
        await popup.message({ title: captions.changeTitle, caption: `<span style="font-size:4em">${changeAmount}</span>` });
    }
    for (const [workflowName, { mainParameters, customParameters }] of Object.entries(postWorkflows)) {
        await workflow.run(workflowName, { context: { customParameters }, parameters: mainParameters });
    }
    return cards;
};
