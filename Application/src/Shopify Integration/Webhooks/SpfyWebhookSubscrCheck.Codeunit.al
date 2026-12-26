#if not BC17
codeunit 6184565 "NPR Spfy Webhook Subscr. Check"
{
    Access = Internal;

    var
        _SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        _ServiceErrorText: Text;

    internal procedure SetGraphQLClient(GraphQLClient: Interface "NPR Spfy IGraphQL Client")
    begin
        _SpfyWebhookMgt.SetGraphQLClient(GraphQLClient);
    end;

    /// <summary>Replaces the client for the Shopify webhook service, so that the calls to it can be tested against a mock.</summary>
    internal procedure SetWebhookWorker(var WebhookWorker: Codeunit "NPR Spfy Webhook Worker")
    begin
        _SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
    end;

    /// <summary>Overrides the tenant, environment and company that count as "this company". Defaults to the current session.</summary>
    internal procedure SetCurrentDestination(TenantId: Text; EnvironmentName: Text; CompanyNameParam: Text)
    begin
        _SpfyWebhookMgt.SetCurrentDestination(TenantId, EnvironmentName, CompanyNameParam);
    end;

    /// <summary>
    /// Lists the store's webhook subscriptions held by Shopify next to the ones this company recorded, one buffer line per subscription.
    /// Returns false when Shopify could not be read: the company's records are then listed as Not Checked and ShopifyErrorText holds the reason.
    /// A subscription whose destination the Shopify webhook service could not be asked about is listed as Not Checked too; ServiceErrorText() then holds the reason.
    /// </summary>
    internal procedure CompareWithShopify(ShopifyStoreCode: Code[20]; var WebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer"; var ShopifyErrorText: Text): Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        exit(CompareWithShopify(ShopifyStoreCode, SpfyWebhookSubscription, WebhookSubscrBuffer, ShopifyErrorText));
    end;

    internal procedure CompareWithShopify(ShopifyStoreCode: Code[20]; var SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription"; var WebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer"; var ShopifyErrorText: Text) ShopifyRead: Boolean
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        JsonHelper: Codeunit "NPR Json Helper";
        ShopifyWebhook: JsonToken;
        WebhookSubscriptionNodes: JsonArray;
        ShopifyWebhookById: Dictionary of [Text, JsonToken];
        ShopifyWebhookIds: List of [Text];
        MatchedWebhookIds: List of [Text];
        Addresses: List of [Text];
        WebhookId: Text;
    begin
        if not WebhookSubscrBuffer.IsTemporary() then
            SpfyIntegrationMgt.FunctionCallOnNonTempVarErr(StrSubstNo('[Codeunit::NPR Spfy Webhook Subscr. Check(%1)].%2', Codeunit::"NPR Spfy Webhook Subscr. Check", 'CompareWithShopify'));
        WebhookSubscrBuffer.Reset();
        WebhookSubscrBuffer.DeleteAll();
        ShopifyErrorText := '';
        _ServiceErrorText := '';

        ShopifyRead := _SpfyWebhookMgt.GetAllWebhookSubscriptionNodes(ShopifyStoreCode, WebhookSubscriptionNodes);
        if ShopifyRead then begin
            foreach ShopifyWebhook in WebhookSubscriptionNodes do begin
                WebhookId := SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(ShopifyWebhook, 'id', false), '/');
                if (WebhookId <> '') and not ShopifyWebhookById.ContainsKey(WebhookId) then begin
                    ShopifyWebhookById.Add(WebhookId, ShopifyWebhook);
                    ShopifyWebhookIds.Add(WebhookId);
                    Addresses.Add(JsonHelper.GetJText(ShopifyWebhook, 'uri', false));
                end;
            end;
        end else
            ShopifyErrorText := GetLastErrorText();

        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        if SpfyWebhookSubscription.FindSet() then
            repeat
                Addresses.Add(SpfyWebhookSubscription.Address);
            until SpfyWebhookSubscription.Next() = 0;
        // All addresses are asked about at once, so that the list does not cost one call to the service per line.
        if not _SpfyWebhookMgt.LoadDestinations(Addresses) then
            _ServiceErrorText := _SpfyWebhookMgt.DestinationNotKnownErrorText();

        if SpfyWebhookSubscription.FindSet() then
            repeat
                InitLine(ShopifyStoreCode, WebhookSubscrBuffer);
                WebhookSubscrBuffer.Topic := CopyStr(_SpfyWebhookMgt.TopicName(SpfyWebhookSubscription.Topic), 1, MaxStrLen(WebhookSubscrBuffer.Topic));
                WebhookSubscrBuffer."Webhook ID" := SpfyWebhookSubscription."Webhook ID";
                WebhookSubscrBuffer."API Version in BC" := SpfyWebhookSubscription."Api Version";
                WebhookSubscrBuffer."Address in BC" := CopyStr(_SpfyWebhookMgt.MaskNotificationUrl(SpfyWebhookSubscription.Address), 1, MaxStrLen(WebhookSubscrBuffer."Address in BC"));
                SetDestination(WebhookSubscrBuffer, SpfyWebhookSubscription.Address);
                if not ShopifyRead then
                    SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::"Not Checked")
                else
                    if not ShopifyWebhookById.Get(SpfyWebhookSubscription."Webhook ID", ShopifyWebhook) then
                        SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::"Missing in Shopify")
                    else begin
                        if not MatchedWebhookIds.Contains(SpfyWebhookSubscription."Webhook ID") then
                            MatchedWebhookIds.Add(SpfyWebhookSubscription."Webhook ID");
                        SetShopifyFields(WebhookSubscrBuffer, ShopifyWebhook);
                        case true of
                            WebhookSubscrBuffer."Destination Not Known":
                                SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::"Not Checked");
                            JsonHelper.GetJText(ShopifyWebhook, 'uri', false) <> SpfyWebhookSubscription.Address:
                                SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::"Address Mismatch");
                            WebhookSubscrBuffer."Delivers to This Company":
                                SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::OK);
                            else
                                SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::"Delivers Elsewhere");
                        end;
                    end;
                WebhookSubscrBuffer.Insert();
            until SpfyWebhookSubscription.Next() = 0;

        foreach WebhookId in ShopifyWebhookIds do
            if not MatchedWebhookIds.Contains(WebhookId) then begin
                ShopifyWebhookById.Get(WebhookId, ShopifyWebhook);
                InitLine(ShopifyStoreCode, WebhookSubscrBuffer);
                WebhookSubscrBuffer."Webhook ID" := CopyStr(WebhookId, 1, MaxStrLen(WebhookSubscrBuffer."Webhook ID"));
                WebhookSubscrBuffer.Topic := CopyStr(ShopifyTopicName(JsonHelper.GetJText(ShopifyWebhook, 'topic', false)), 1, MaxStrLen(WebhookSubscrBuffer.Topic));
                SetShopifyFields(WebhookSubscrBuffer, ShopifyWebhook);
                if WebhookSubscrBuffer."Destination Not Known" then
                    SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::"Not Checked")
                else
                    SetStatus(WebhookSubscrBuffer, WebhookSubscrBuffer.Status::"Not Registered");
                WebhookSubscrBuffer.Insert();
            end;

        if WebhookSubscrBuffer.FindFirst() then;
    end;

    /// <summary>Why the Shopify webhook service could not be asked where subscriptions deliver to during the last comparison, or an empty text.</summary>
    internal procedure ServiceErrorText(): Text
    begin
        exit(_ServiceErrorText);
    end;

    local procedure InitLine(ShopifyStoreCode: Code[20]; var WebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer")
    var
        EntryNo: Integer;
    begin
        WebhookSubscrBuffer.Reset();
        if WebhookSubscrBuffer.FindLast() then
            EntryNo := WebhookSubscrBuffer."Entry No.";
        WebhookSubscrBuffer.Init();
        WebhookSubscrBuffer."Entry No." := EntryNo + 1;
        WebhookSubscrBuffer."Store Code" := ShopifyStoreCode;
    end;

    local procedure SetShopifyFields(var WebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer"; ShopifyWebhook: JsonToken)
    var
        JsonHelper: Codeunit "NPR Json Helper";
        ShopifyAddress: Text;
    begin
        ShopifyAddress := JsonHelper.GetJText(ShopifyWebhook, 'uri', false);
        WebhookSubscrBuffer."Address in Shopify" := CopyStr(_SpfyWebhookMgt.MaskNotificationUrl(ShopifyAddress), 1, MaxStrLen(WebhookSubscrBuffer."Address in Shopify"));
#pragma warning disable AA0139
        WebhookSubscrBuffer."API Version in Shopify" := JsonHelper.GetJText(ShopifyWebhook, 'apiVersion.displayName', MaxStrLen(WebhookSubscrBuffer."API Version in Shopify"), false);
#pragma warning restore AA0139
        WebhookSubscrBuffer."Created in Shopify" := JsonHelper.GetJDT(ShopifyWebhook, 'createdAt', false);
        WebhookSubscrBuffer."Exists in Shopify" := true;
        SetDestination(WebhookSubscrBuffer, ShopifyAddress);
    end;

    local procedure SetDestination(var WebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer"; NotificationUrl: Text)
    var
        TenantId: Text;
        EnvironmentName: Text;
        DestinationCompanyName: Text;
        CouldNotAsk: Boolean;
    begin
        _SpfyWebhookMgt.ResolveDestination(NotificationUrl, TenantId, EnvironmentName, DestinationCompanyName, CouldNotAsk);
        WebhookSubscrBuffer."Destination Tenant ID" := CopyStr(TenantId, 1, MaxStrLen(WebhookSubscrBuffer."Destination Tenant ID"));
        WebhookSubscrBuffer."Destination Environment" := CopyStr(EnvironmentName, 1, MaxStrLen(WebhookSubscrBuffer."Destination Environment"));
        WebhookSubscrBuffer."Destination Company" := CopyStr(DestinationCompanyName, 1, MaxStrLen(WebhookSubscrBuffer."Destination Company"));
        WebhookSubscrBuffer."Destination Not Known" := CouldNotAsk;
        WebhookSubscrBuffer."Delivers to This Company" := not CouldNotAsk and _SpfyWebhookMgt.IsCurrentDestination(TenantId, EnvironmentName, DestinationCompanyName);
        // An address of the service that this environment does not use cannot be asked about. The line then says what kind of environment it delivers to,
        // so that nobody takes the subscription of a production environment for a leftover.
        if (EnvironmentName = '') and not CouldNotAsk then
            WebhookSubscrBuffer."Destination Environment" := CopyStr(_SpfyWebhookMgt.OtherServiceDestinationText(NotificationUrl), 1, MaxStrLen(WebhookSubscrBuffer."Destination Environment"));
    end;

    /// <summary>
    /// Counts the lines this company has to act on: RepairableByToggle are its own delivery problems that turning the setting off and on again repairs,
    /// ForeignRecords are its records of subscriptions that Shopify delivers elsewhere. Another environment's or company's own subscriptions are not counted.
    /// </summary>
    internal procedure CountNeedingAttention(var WebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer"; var RepairableByToggle: Integer; var ForeignRecords: Integer)
    var
        TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary;
    begin
        RepairableByToggle := 0;
        ForeignRecords := 0;
        TempWebhookSubscrBuffer.Copy(WebhookSubscrBuffer, true);
        TempWebhookSubscrBuffer.Reset();
        if TempWebhookSubscrBuffer.FindSet() then
            repeat
                if TempWebhookSubscrBuffer.IsRepairableByToggle() then
                    RepairableByToggle += 1;
                if TempWebhookSubscrBuffer.IsForeignRecord() then
                    ForeignRecords += 1;
            until TempWebhookSubscrBuffer.Next() = 0;
    end;

    /// <summary>
    /// Fails, deleting nothing, if any selected line is not a Shopify subscription that delivers to another environment or company:
    /// this company's own subscriptions are managed by the webhook settings on the Shopify Store card.
    /// </summary>
    internal procedure CheckCanDeleteInShopify(var SelectedLines: Record "NPR Spfy WH Subscr. Buffer")
    var
        NotDeletableErr: Label 'Subscription %1 cannot be deleted here, because it is not a Shopify subscription that delivers to another environment or company. Use the related webhook setting on the Shopify Store card for this company''s own subscriptions.', Comment = '%1 - Shopify webhook subscription ID';
        DestinationNotKnownErr: Label 'Subscription %1 cannot be deleted now, because the Shopify webhook service could not be asked where it delivers to. Refresh the list and try again.', Comment = '%1 - Shopify webhook subscription ID';
    begin
        if SelectedLines.FindSet() then
            repeat
                if SelectedLines."Exists in Shopify" and SelectedLines."Destination Not Known" then
                    Error(DestinationNotKnownErr, SelectedLines."Webhook ID");
                if not SelectedLines.CanDeleteInShopify() then
                    Error(NotDeletableErr, SelectedLines."Webhook ID");
            until SelectedLines.Next() = 0;
    end;

    /// <summary>The distinct destinations of the selected lines, for the confirmation before deleting them: environment / company, or the masked address.</summary>
    internal procedure DescribeDestinations(var SelectedLines: Record "NPR Spfy WH Subscr. Buffer") Destinations: Text
    var
        Destination: Text;
        Seen: List of [Text];
        DestinationTok: Label '%1 / %2', Locked = true;
    begin
        if SelectedLines.FindSet() then
            repeat
                case true of
                    SelectedLines."Destination Company" <> '':
                        Destination := StrSubstNo(DestinationTok, SelectedLines."Destination Environment", SelectedLines."Destination Company");
                    SelectedLines."Destination Environment" <> '':
                        Destination := StrSubstNo(DestinationTok, SelectedLines."Destination Environment", SelectedLines."Address in Shopify");
                    else
                        Destination := SelectedLines."Address in Shopify";
                end;
                if not Seen.Contains(Destination) then begin
                    Seen.Add(Destination);
                    if Destinations <> '' then
                        Destinations += ', ';
                    Destinations += Destination;
                end;
            until SelectedLines.Next() = 0;
    end;

    /// <summary>
    /// Deletes the selected subscriptions in Shopify, together with this company's records of them, after CheckCanDeleteInShopify.
    /// Every line is attempted; returns false if any delete failed, with each failure in FailedDeletes.
    /// </summary>
    internal procedure DeleteInShopify(ShopifyStoreCode: Code[20]; var SelectedLines: Record "NPR Spfy WH Subscr. Buffer"; var FailedDeletes: List of [Text]): Boolean
    var
        ErrorText: Text;
        FailedDeleteTok: Label '%1: %2', Locked = true;
    begin
        CheckCanDeleteInShopify(SelectedLines);
        Clear(FailedDeletes);
        if SelectedLines.FindSet() then
            repeat
                if not _SpfyWebhookMgt.DeleteSubscriptionInShopify(ShopifyStoreCode, SelectedLines."Webhook ID", ErrorText) then
                    FailedDeletes.Add(StrSubstNo(FailedDeleteTok, SelectedLines."Webhook ID", ErrorText));
            until SelectedLines.Next() = 0;
        exit(FailedDeletes.Count() = 0);
    end;

    local procedure ShopifyTopicName(GraphQLTopicName: Text): Text
    var
        Topic: Enum "NPR Spfy Webhook Topic";
    begin
        if _SpfyWebhookMgt.FindTopicByGraphQLName(GraphQLTopicName, Topic) then
            exit(_SpfyWebhookMgt.TopicName(Topic));
        exit(GraphQLTopicName);
    end;

    /// <summary>
    /// Moves the store's subscriptions of this company to the address of the Shopify webhook service now, without waiting for the job that does it.
    /// Returns what to tell the user. When Shopify holds no subscription of the store that delivers to this company, there was nothing to move,
    /// and that is not the same as "everything is on the service": this company may have records of subscriptions that are gone from Shopify.
    /// </summary>
    internal procedure MoveToService(ShopifyStoreCode: Code[20]): Text
    var
        ErrorText: Text;
        DeliveringHereCount: Integer;
        MovedCount: Integer;
        NothingToMoveMsg: Label 'All subscriptions that Shopify holds for this company already deliver through the Shopify webhook service.';
        NoneInShopifyMsg: Label 'Shopify holds no subscription of this store that delivers to this company, so there was nothing to move. A subscription with the status Missing in Shopify is registered again by turning the related webhook setting on the Shopify Store card off and on again.';
        MovedMsg: Label '%1 subscription(s) were moved to the Shopify webhook service.', Comment = '%1 - Number of subscriptions';
        NotAllMovedMsg: Label '%1 subscription(s) were moved to the Shopify webhook service. The others keep their address and keep delivering to it. The following error occurred: %2', Comment = '%1 - Number of subscriptions, %2 - Error message';
    begin
        if not _SpfyWebhookMgt.MoveSubscriptionsToService(ShopifyStoreCode, MovedCount, DeliveringHereCount, ErrorText) then
            exit(StrSubstNo(NotAllMovedMsg, MovedCount, ErrorText));
        if MovedCount > 0 then
            exit(StrSubstNo(MovedMsg, MovedCount));
        if DeliveringHereCount = 0 then
            exit(NoneInShopifyMsg);
        exit(NothingToMoveMsg);
    end;

    local procedure SetStatus(var WebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer"; Status: Enum "NPR Spfy WH Subscr. Status")
    var
        NotCheckedTxt: Label 'Shopify could not be reached, so this subscription was not checked.', MaxLength = 250;
        DestinationNotKnownTxt: Label 'The Shopify webhook service could not be asked where this subscription delivers to, so it was not checked. Refresh the list to try again.', MaxLength = 250;
        OKTxt: Label 'Shopify and Business Central agree, and Shopify delivers the notifications to this company.', MaxLength = 250;
        MissingInShopifyTxt: Label 'Business Central registered this subscription, but Shopify no longer has it. Turning the related webhook setting off and on again registers a new one.', MaxLength = 250;
        AddressMismatchHereTxt: Label 'Shopify delivers to a different address than Business Central registered. Turning the related webhook setting off and on again repairs it.', MaxLength = 250;
        AddressMismatchElsewhereTxt: Label 'Shopify delivers to a different address, in another environment or company. Use Delete in Shopify only if that environment or company no longer exists.', MaxLength = 250;
        DeliversElsewhereTxt: Label 'Shopify delivers to another environment or company. Turning the setting off and on only drops this record; use Delete in Shopify if that one no longer exists.', MaxLength = 250;
        NotRegisteredHereTxt: Label 'Shopify delivers the notifications to this company, but this company has no record of the subscription. Turning the related webhook setting off and on again removes it.', MaxLength = 250;
        NotRegisteredTxt: Label 'Registered by another environment or company using the same Shopify app, or outside Business Central. Use Delete in Shopify only if it no longer exists.', MaxLength = 250;
    begin
        WebhookSubscrBuffer.Status := Status;
        case Status of
            Status::"Not Checked":
                if WebhookSubscrBuffer."Destination Not Known" and WebhookSubscrBuffer."Exists in Shopify" then
                    WebhookSubscrBuffer.Details := DestinationNotKnownTxt
                else
                    WebhookSubscrBuffer.Details := NotCheckedTxt;
            Status::OK:
                WebhookSubscrBuffer.Details := OKTxt;
            Status::"Missing in Shopify":
                WebhookSubscrBuffer.Details := MissingInShopifyTxt;
            Status::"Address Mismatch":
                if WebhookSubscrBuffer."Delivers to This Company" then
                    WebhookSubscrBuffer.Details := AddressMismatchHereTxt
                else
                    WebhookSubscrBuffer.Details := AddressMismatchElsewhereTxt;
            Status::"Delivers Elsewhere":
                WebhookSubscrBuffer.Details := DeliversElsewhereTxt;
            Status::"Not Registered":
                if WebhookSubscrBuffer."Delivers to This Company" then
                    WebhookSubscrBuffer.Details := NotRegisteredHereTxt
                else
                    WebhookSubscrBuffer.Details := NotRegisteredTxt;
        end;
    end;
}
#endif
