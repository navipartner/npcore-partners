#if not BC17
codeunit 6184930 "NPR Spfy Webhook Notif. Parser"
{
    Access = Internal;

    var
        _WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        _AFPayloadTxt: Text;
        _MarkedAsVerified: Boolean;

    trigger OnRun()
    begin
        RegisterSpfyWebhookNotification();
    end;

    local procedure RegisterSpfyWebhookNotification()
    var
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
    begin
        // A test notification only has to arrive. It has none of the details of a notification of Shopify, so nothing is read from it and nothing is stored for it.
        if IsTestNotification() then
            exit;
        ClearLastError();
        SpfyWebhookNotification.Init();
        SpfyWebhookNotification."Entry No." := 0;
        SpfyWebhookNotification.SetAFRawPayload(_AFPayloadTxt);
        _MarkedAsVerified := false;
        if not TryReadNotificationDetails(SpfyWebhookNotification) then begin
            SpfyWebhookNotification.Status := SpfyWebhookNotification.Status::Error;
            SpfyWebhookNotification.SetErrorMessage(GetLastErrorText());
        end;
        RefuseWhenNotVerified(SpfyWebhookNotification);
        if IsAlreadyRegistered(SpfyWebhookNotification."Webhook ID") then
            exit;
        SpfyWebhookNotification.Insert();
    end;

    /// <summary>Replaces the client for the Shopify webhook service, so that the kind of environment can be set by a test.</summary>
    internal procedure SetWebhookWorker(var WebhookWorker: Codeunit "NPR Spfy Webhook Worker")
    begin
        _WebhookWorker := WebhookWorker;
    end;

    /// <summary>
    /// Refuses a notification that the Shopify webhook service did not mark as verified, when it is for a store that takes verified notifications only.
    /// Nothing is stored for it. The error is the answer to whoever passed the notification on, who answers Shopify with a failure.
    /// The service marks what it verified in a field of its own, "SignatureVerified". Nothing that a sender puts into a notification gets there,
    /// and the Azure Function does not send the field, so what arrives through the function is refused as well.
    /// A notification that names no store of this company is stored as before: it is processed for no store.
    /// </summary>
    local procedure RefuseWhenNotVerified(var SpfyWebhookNotification: Record "NPR Spfy Webhook Notification")
    var
        EnforcedFrom: DateTime;
        StoreCode: Code[20];
        NotVerifiedErr: Label 'The notification was refused: the Shopify store %1 only takes notifications whose signature the Shopify webhook service verified, and this one was not verified.', Comment = '%1 - Code of the Shopify store';
    begin
        if _MarkedAsVerified then
            exit;
        // Sandboxes and Business Central on-prem get every notification unchecked, whatever a store says that was copied from a production environment.
        if not _WebhookWorker.OffersSignatureCheck() then
            exit;
        if not TryGetSignatureEnforcement(SpfyWebhookNotification, StoreCode, EnforcedFrom) then
            exit;
        if (EnforcedFrom = 0DT) or (CurrentDateTime() < EnforcedFrom) then
            exit;
        Error(NotVerifiedErr, StoreCode);
    end;

    /// <summary>
    /// Reads from when the store of the notification takes verified notifications only (0DT: it takes all of them). The store is found the way it is found
    /// when the notification is processed. Fails when the notification names no store.
    /// The notifications arrive as a user who has no permission on the stores and is given none, because the table holds the access tokens of the shops.
    /// So the store is read here, with a permission that lasts for this procedure and reaches no further than the fields it returns.
    /// </summary>
    [TryFunction]
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Spfy Store", 'R')]
    local procedure TryGetSignatureEnforcement(var SpfyWebhookNotification: Record "NPR Spfy Webhook Notification"; var StoreCode: Code[20]; var EnforcedFrom: DateTime)
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        StoreCode := '';
        EnforcedFrom := 0DT;
        SpfyWebhookNotification.FilterStore(SpfyStore);
        SpfyStore.SetLoadFields("Check Webhook Signatures", "Signatures Enforced From");
        SpfyStore.FindFirst();
        StoreCode := SpfyStore.Code;
        if SpfyStore."Check Webhook Signatures" then
            EnforcedFrom := SpfyStore."Signatures Enforced From";
    end;

    /// <summary>
    /// Topic of the test notification that Business Central sends to itself through the Shopify webhook service, to see that the service can deliver to this company.
    /// Shopify has no such topic.
    /// </summary>
    internal procedure TestNotificationTopic(): Text
    var
        TestTopicTok: Label 'npretail/connection_test', Locked = true;
    begin
        exit(TestTopicTok);
    end;

    local procedure IsTestNotification(): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        AFPayload: JsonToken;
        Headers: JsonToken;
    begin
        // Only a notification that holds the topic somewhere is read here, so a notification of Shopify is not read twice.
        if not _AFPayloadTxt.Contains(TestNotificationTopic()) then
            exit(false);
        if not AFPayload.ReadFrom(_AFPayloadTxt) then
            exit(false);
        if not JsonHelper.GetJsonToken(AFPayload, 'HeadersDictionary', Headers) then
            exit(false);
        exit(JsonHelper.GetJText(Headers, 'X-Shopify-Topic', false) = TestNotificationTopic());
    end;

    /// <summary>
    /// Shopify sends a delivery again when it did not get an answer in time, with the same webhook ID. Such a delivery is already stored and is answered as registered.
    /// </summary>
    local procedure IsAlreadyRegistered(WebhookId: Guid): Boolean
    var
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
    begin
        if IsNullGuid(WebhookId) then
            exit(false);
        SpfyWebhookNotification.SetCurrentKey("Webhook ID");
        SpfyWebhookNotification.SetRange("Webhook ID", WebhookId);
        exit(not SpfyWebhookNotification.IsEmpty());
    end;

    [TryFunction]
    internal procedure TryReadNotificationDetails(var SpfyWebhookNotification: Record "NPR Spfy Webhook Notification")
    var
        JsonHelper: Codeunit "NPR Json Helper";
        AFPayload: JsonToken;
        ShopifyWebhookDetails: JsonToken;
    begin
        AFPayload.ReadFrom(_AFPayloadTxt);
        // Noted on the way, so that the notification is read once.
        _MarkedAsVerified := JsonHelper.GetJBoolean(AFPayload, 'SignatureVerified', false);
        ShopifyWebhookDetails := JsonHelper.GetJsonToken(AFPayload, 'HeadersDictionary');
#pragma warning disable AA0139
        SpfyWebhookNotification."Api Version" := JsonHelper.GetJText(ShopifyWebhookDetails, 'X-Shopify-Api-Version', MaxStrLen(SpfyWebhookNotification."Api Version"), false);
        SpfyWebhookNotification."Event ID" := JsonHelper.GetJText(ShopifyWebhookDetails, 'X-Shopify-Event-Id', MaxStrLen(SpfyWebhookNotification."Event ID"), false);
        //SpfyWebhookNotification."HMAC" := JsonHelper.GetJText(WebhookDetails, 'X-Shopify-Hmac-Sha256', MaxStrLen(SpfyWebhookNotification."HMAC"), false);
        SpfyWebhookNotification."Triggered for Source ID" := JsonHelper.GetJText(ShopifyWebhookDetails, 'X-Shopify-Product-Id', MaxStrLen(SpfyWebhookNotification."Triggered for Source ID"), false);
        SpfyWebhookNotification."Shop Domain" := JsonHelper.GetJText(ShopifyWebhookDetails, 'X-Shopify-Shop-Domain', MaxStrLen(SpfyWebhookNotification."Shop Domain"), false);
        SpfyWebhookNotification."Topic (Received)" := JsonHelper.GetJText(ShopifyWebhookDetails, 'X-Shopify-Topic', MaxStrLen(SpfyWebhookNotification."Topic (Received)"), false);
        SpfyWebhookNotification."Triggered At" := JsonHelper.GetJDT(ShopifyWebhookDetails, 'X-Shopify-Triggered-At', false);
        SpfyWebhookNotification."Webhook ID" := JsonHelper.GetJText(ShopifyWebhookDetails, 'X-Shopify-Webhook-Id', MaxStrLen(SpfyWebhookNotification."Webhook ID"), false);
#pragma warning restore AA0139

        //read the original Shopify content payload through a text to remove the escape characters added by double searialization
        ShopifyWebhookDetails.ReadFrom(JsonHelper.GetJText(AFPayload, 'Content', true));
        if SpfyWebhookNotification."Triggered for Source ID" = '' then
#pragma warning disable AA0139
            SpfyWebhookNotification."Triggered for Source ID" := JsonHelper.GetJText(ShopifyWebhookDetails, 'id', MaxStrLen(SpfyWebhookNotification."Triggered for Source ID"), false);
#pragma warning restore AA0139
        SpfyWebhookNotification.SetPayload(ShopifyWebhookDetails);

        IdentifyTopic(SpfyWebhookNotification);
    end;

    internal procedure IdentifyTopic(var SpfyWebhookNotification: Record "NPR Spfy Webhook Notification")
    var
        UnsupportedTopicErr: Label 'The webhook topic "%1" is not supported.', Comment = '%1 - Shopify webhook topic';
    begin
        if not TryParseTopic(SpfyWebhookNotification."Topic (Received)", SpfyWebhookNotification.Topic) then
            Error(UnsupportedTopicErr, SpfyWebhookNotification."Topic (Received)");
    end;

    [TryFunction]
    internal procedure TryParseTopic(TopicAsText: Text; var Topic: Enum "NPR Spfy Webhook Topic")
    begin
        Topic := Enum::"NPR Spfy Webhook Topic".FromInteger(Enum::"NPR Spfy Webhook Topic".Ordinals().Get(Enum::"NPR Spfy Webhook Topic".Names().IndexOf(TopicAsText)));
    end;

    internal procedure UpdateSourceIDFromPayload(var SpfyWebhookNotification: Record "NPR Spfy Webhook Notification")
    var
        JsonHelper: Codeunit "NPR Json Helper";
        ShopifyPayload: JsonToken;
    begin
        ShopifyPayload.ReadFrom(SpfyWebhookNotification.GetPayloadStream());
#pragma warning disable AA0139
        SpfyWebhookNotification."Triggered for Source ID" := JsonHelper.GetJText(ShopifyPayload, 'id', MaxStrLen(SpfyWebhookNotification."Triggered for Source ID"), true);
#pragma warning restore AA0139
    end;

    internal procedure SetWebhook(json: Text)
    begin
        _AFPayloadTxt := json;
    end;

    internal procedure GetResponse(): Text
    var
        SuccessLbl: Label 'Successfully registered.';
    begin
        exit(SuccessLbl);
    end;
}
#endif