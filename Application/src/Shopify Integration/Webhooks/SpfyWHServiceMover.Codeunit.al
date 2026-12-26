#if not BC17
codeunit 6185011 "NPR Spfy WH Service Mover"
{
    // Gives the webhook subscriptions of this company the address that the Shopify webhook service has for them, store by store: first of all the ones
    // that still deliver to the Azure Function. A store is tried when one of its subscriptions was never looked at, or when the last try failed and enough time has passed since.
    // So is a store with the signature check on, until it has noted from when it refuses what the service did not verify: see FindDueStores().
    Access = Internal;

    var
        // The only client of the Shopify webhook service that this codeunit uses is the one inside _SpfyWebhookMgt: what a request left behind
        // (the status of the answer, a key that could not be read) is known to the instance that made the request, and to no other.
        _SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        _ErrorOfEndedRun: Text;
        _ReportedKeyProblem: Text;
        _StoreBeingMoved: Code[20];
        _NoteErrorOfEndedRun: Boolean;

    trigger OnRun()
    begin
        if _NoteErrorOfEndedRun then
            NoteErrorOfEndedRun()
        else
            MoveDueSubscriptions();
    end;

    /// <summary>
    /// For the job, after a run of this instance that ended with an error: the next run of the instance moves nothing. It notes the error on the records of the store
    /// that was being moved, so that the page shows why the store waits. That is a run of its own because what ended the move can end the noting as well.
    /// </summary>
    internal procedure SetErrorOfEndedRun(ErrorText: Text)
    begin
        _ErrorOfEndedRun := ErrorText;
        _NoteErrorOfEndedRun := true;
    end;

    local procedure NoteErrorOfEndedRun()
    var
        ErrorText: Text;
        StoreCode: Code[20];
    begin
        ErrorText := _ErrorOfEndedRun;
        StoreCode := _StoreBeingMoved;
        _NoteErrorOfEndedRun := false;
        _ErrorOfEndedRun := '';
        _StoreBeingMoved := '';
        if StoreCode <> '' then
            _SpfyWebhookMgt.NoteMoveEndedWithError(StoreCode, ErrorText);
    end;

    /// <summary>What this instance told the developers about the API key of the production service, or an empty text.</summary>
    internal procedure ReportedKeyProblem(): Text
    begin
        exit(_ReportedKeyProblem);
    end;

    /// <summary>
    /// Tells the developers, once for this instance, when the store could not be moved because of the API key of the production service.
    /// The reason on the page only reaches a user who looks, and a user cannot do anything about the key.
    /// </summary>
    local procedure ReportKeyProblemOfProductionService()
    var
        Sentry: Codeunit "NPR Sentry";
        ProblemText: Text;
        OwnsTransaction: Boolean;
    begin
        if _ReportedKeyProblem <> '' then
            exit;
        ProblemText := _SpfyWebhookMgt.KeyProblemOfProductionService();
        if ProblemText = '' then
            exit;
        _ReportedKeyProblem := ProblemText;
        OwnsTransaction := StartSentryTransactionIfNone(Sentry);
        Sentry.AddError(ProblemText);
        if OwnsTransaction then
            Sentry.FinalizeScope();
    end;

    /// <summary>
    /// For the job, right after a run of this instance that ended with an error: tells the developers about the error when it is a programming bug.
    /// An error that repeats a webhook address is not sent, because the address lets its holder deliver to the company.
    /// </summary>
    internal procedure ReportErrorOfEndedRunIfProgrammingBug()
    var
        Sentry: Codeunit "NPR Sentry";
        OwnsTransaction: Boolean;
    begin
        if _SpfyWebhookMgt.RepeatsWebhookAddress(GetLastErrorText()) then
            exit;
        OwnsTransaction := StartSentryTransactionIfNone(Sentry);
        Sentry.AddLastErrorIfProgrammingBug();
        if OwnsTransaction then
            Sentry.FinalizeScope();
    end;

    /// <summary>
    /// Starts a Sentry transaction for what the move tells the developers, unless the caller runs inside one. Returns whether it was started here: who started it finishes it.
    /// Neither the job queue nor the page actions that move subscriptions start a transaction, and an error that is added without one is never sent.
    /// The transaction is not sampled, so it is only sent when it carries an error.
    /// </summary>
    local procedure StartSentryTransactionIfNone(var Sentry: Codeunit "NPR Sentry"): Boolean
    var
        TransactionNameTok: Label 'Shopify webhook subscription move', Locked = true;
        OperationTok: Label 'bc.spfy.webhook.subscription_move', Locked = true;
    begin
        if Sentry.HasActiveTransaction() then
            exit(false);
        Sentry.InitScopeAndTransaction(TransactionNameTok, OperationTok, 0);
        exit(true);
    end;

    internal procedure SetWebhookMgt(var SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.")
    begin
        _SpfyWebhookMgt := SpfyWebhookMgt;
    end;

    internal procedure MoveDueSubscriptions()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        StoreCodes: List of [Code[20]];
        StoreCode: Code[20];
    begin
        if SpfyWebhookSubscription.IsEmpty() then
            exit;
        if not _SpfyWebhookMgt.ServiceIsAvailable() then
            exit;

        FindDueStores(SpfyWebhookSubscription, StoreCodes);

        foreach StoreCode in StoreCodes do
            if StoreIsInUse(StoreCode) then begin
                // The try is noted and committed before it starts. An error that ends the run then leaves the store waiting like after any other failure,
                // so that the store does not come first again in every run and keep the others from their turn.
                _SpfyWebhookMgt.NoteMoveStarted(StoreCode);
                Commit();
                _StoreBeingMoved := StoreCode;
                if not MoveStore(StoreCode) then
                    ReportKeyProblemOfProductionService();
                _StoreBeingMoved := '';
                Commit();
            end;
    end;

    /// <summary>
    /// Moves the subscriptions of every store that this company has a record of, whether a try is due or not: for use right after the address of the company changed.
    /// Returns false when not everything could be moved; ErrorText then holds the first reason.
    /// </summary>
    internal procedure MoveAllStores(var ErrorText: Text): Boolean
    var
        StoresLeftAlone: Integer;
    begin
        exit(MoveAllStores(ErrorText, StoresLeftAlone));
    end;

    /// <summary>
    /// As above. A store that is not in use is left alone, as the job leaves it, and that is no failure. StoresLeftAlone counts the ones of them that have
    /// a record of a subscription which is not on the service: the job moves those after the store is in use.
    /// </summary>
    internal procedure MoveAllStores(var ErrorText: Text; var StoresLeftAlone: Integer) AllMoved: Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        StoreCodes: List of [Code[20]];
        StoreCode: Code[20];
    begin
        ErrorText := '';
        StoresLeftAlone := 0;
        AllMoved := true;
        SpfyWebhookSubscription.SetLoadFields("Store Code");
        if SpfyWebhookSubscription.FindSet() then
            repeat
                if not StoreCodes.Contains(SpfyWebhookSubscription."Store Code") then
                    StoreCodes.Add(SpfyWebhookSubscription."Store Code");
            until SpfyWebhookSubscription.Next() = 0;

        foreach StoreCode in StoreCodes do
            if StoreIsInUse(StoreCode) then begin
                if not MoveStore(StoreCode) then begin
                    if AllMoved then
                        ErrorText := LastErrorText(StoreCode);
                    AllMoved := false;
                end;
                Commit();
            end else
                if HasSubscriptionOffTheService(StoreCode) then
                    StoresLeftAlone += 1;
    end;

    local procedure HasSubscriptionOffTheService(ShopifyStoreCode: Code[20]): Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        SpfyWebhookSubscription.SetLoadFields(Address);
        if SpfyWebhookSubscription.FindSet() then
            repeat
                if not _SpfyWebhookMgt.IsAddressOfThisService(SpfyWebhookSubscription.Address) then
                    exit(true);
            until SpfyWebhookSubscription.Next() = 0;
        exit(false);
    end;

    /// <summary>
    /// Moves the store's subscriptions of this company. Each of its records that does not hold the address of the service afterwards gets the time and the reason.
    /// </summary>
    internal procedure MoveStore(ShopifyStoreCode: Code[20]): Boolean
    var
        ErrorText: Text;
        MovedCount: Integer;
    begin
        if not StoreIsInUse(ShopifyStoreCode) then
            exit(false);
        exit(_SpfyWebhookMgt.MoveSubscriptionsToService(ShopifyStoreCode, MovedCount, ErrorText));
    end;

    local procedure StoreIsInUse(ShopifyStoreCode: Code[20]): Boolean
    begin
        exit(_SpfyWebhookMgt.StoreIsInUse(ShopifyStoreCode));
    end;

    /// <summary>Why the store's subscriptions of this company could not be moved the last time it was tried, or an empty text.</summary>
    internal procedure LastErrorText(ShopifyStoreCode: Code[20]): Text
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        SpfyWebhookSubscription.SetFilter("Service Address Error", '<>%1', '');
        SpfyWebhookSubscription.SetLoadFields("Service Address Error");
        if SpfyWebhookSubscription.FindFirst() then
            exit(SpfyWebhookSubscription."Service Address Error");
        exit('');
    end;

    /// <summary>
    /// What the page of the store's subscriptions tells when the last try to move them failed, or an empty text.
    /// The job tries again every hour, but only for a store that is in use.
    /// </summary>
    internal procedure NotMovedText(ShopifyStoreCode: Code[20]): Text
    var
        ErrorText: Text;
        NotMovedMsg: Label 'Not all of this company''s subscriptions could be given their address at the Shopify webhook service yet. They keep delivering to their current address, and the change is tried again every hour. The following error occurred: %1', Comment = '%1 - Error message';
        NotInUseMsg: Label 'Not all of this company''s subscriptions could be given their address at the Shopify webhook service yet. They keep delivering to their current address. The change is tried again after the Shopify integration is enabled for the store. The following error occurred: %1', Comment = '%1 - Error message';
    begin
        ErrorText := LastErrorText(ShopifyStoreCode);
        if ErrorText = '' then
            exit('');
        if StoreIsInUse(ShopifyStoreCode) then
            exit(StrSubstNo(NotMovedMsg, ErrorText));
        exit(StrSubstNo(NotInUseMsg, ErrorText));
    end;

    /// <summary>Whether the job would try to move the store's subscriptions now.</summary>
    internal procedure IsDueStore(ShopifyStoreCode: Code[20]): Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        DueStoreCodes: List of [Code[20]];
    begin
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        FindDueStores(SpfyWebhookSubscription, DueStoreCodes);
        exit(DueStoreCodes.Contains(ShopifyStoreCode));
    end;

    /// <summary>
    /// Lists the stores of the given records that the job tries to move now. A store is due when one of its records is: see IsDue().
    /// So is a store with the signature check on that has not noted from when it refuses what the service did not verify. Only a move notes that time,
    /// and the records do not always ask for one: a subscription whose move failed gets the address with the check without a move,
    /// when its webhook is turned off and on again. Without a move the check would stay on with nothing refused.
    /// Such a store is tried like one whose last try failed: not while one of its records was looked at a short time ago.
    /// </summary>
    local procedure FindDueStores(var SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription"; var DueStoreCodes: List of [Code[20]])
    var
        LastLookOfStore: Dictionary of [Code[20], DateTime];
        LastLook: DateTime;
        StoreCode: Code[20];
    begin
        SpfyWebhookSubscription.SetLoadFields("Store Code", Address, "Service Address Checked At", "Service Address Error");
        if not SpfyWebhookSubscription.FindSet() then
            exit;
        repeat
            StoreCode := SpfyWebhookSubscription."Store Code";
            if not DueStoreCodes.Contains(StoreCode) then
                if IsDue(SpfyWebhookSubscription) then
                    DueStoreCodes.Add(StoreCode);
            if not LastLookOfStore.Get(StoreCode, LastLook) then
                LastLook := 0DT;
            if SpfyWebhookSubscription."Service Address Checked At" <> 0DT then
                if (LastLook = 0DT) or (SpfyWebhookSubscription."Service Address Checked At" > LastLook) then
                    LastLook := SpfyWebhookSubscription."Service Address Checked At";
            LastLookOfStore.Set(StoreCode, LastLook);
        until SpfyWebhookSubscription.Next() = 0;

        foreach StoreCode in LastLookOfStore.Keys() do
            if not DueStoreCodes.Contains(StoreCode) then
                if not WasLookedAtLately(LastLookOfStore.Get(StoreCode)) then
                    if _SpfyWebhookMgt.SignaturesWaitToBeEnforced(StoreCode) then
                        DueStoreCodes.Add(StoreCode);
    end;

    local procedure WasLookedAtLately(LastLook: DateTime): Boolean
    begin
        if LastLook = 0DT then
            exit(false);
        exit(CurrentDateTime() - LastLook < RetryAfterMs());
    end;

    local procedure IsDue(SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription"): Boolean
    begin
        // A failed try is repeated wherever the record points: a subscription that is on the service can still wait for another of its addresses.
        if SpfyWebhookSubscription."Service Address Error" <> '' then
            exit(CurrentDateTime() - SpfyWebhookSubscription."Service Address Checked At" >= RetryAfterMs());
        if _SpfyWebhookMgt.IsAddressOfThisService(SpfyWebhookSubscription.Address) then
            exit(false);
        exit(SpfyWebhookSubscription."Service Address Checked At" = 0DT);
    end;

    local procedure RetryAfterMs(): Duration
    begin
        exit(60 * 60 * 1000);
    end;
}
#endif
