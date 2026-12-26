#if not BC17
codeunit 6184942 "NPR Spfy Webhook Mgt."
{
    Access = Internal;

    var
        _WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        _GraphQLClient: Interface "NPR Spfy IGraphQL Client";
        _AddressesNotDeliveredThrough: Dictionary of [Text, Text];
        _AddressesDeliveredThrough: List of [Text];
        _GraphQLClientSet: Boolean;
        _CurrentTenantId: Text;
        _CurrentEnvironmentName: Text;
        _CurrentCompanyName: Text;
        _CurrentDestinationSet: Boolean;
        ServiceNameTok: Label 'ShopifyWebhook', Locked = true, MaxLength = 240;

    internal procedure SetGraphQLClient(GraphQLClient: Interface "NPR Spfy IGraphQL Client")
    begin
        _GraphQLClient := GraphQLClient;
        _GraphQLClientSet := true;
    end;

    /// <summary>Replaces the client for the Shopify webhook service, so that the calls to it can be tested against a mock.</summary>
    internal procedure SetWebhookWorker(var WebhookWorker: Codeunit "NPR Spfy Webhook Worker")
    begin
        _WebhookWorker := WebhookWorker;
    end;

    /// <summary>Whether this environment gets its webhook addresses from the Shopify webhook service.</summary>
    internal procedure ServiceIsAvailable(): Boolean
    begin
        exit(_WebhookWorker.IsAvailable());
    end;

    /// <summary>Whether the address is a webhook address of the Shopify webhook service that this environment uses.</summary>
    internal procedure IsAddressOfThisService(NotificationUrl: Text): Boolean
    begin
        exit(_WebhookWorker.IsAddressOfThisService(NotificationUrl));
    end;

    /// <summary>What is known about the destination of an address of the service that this environment does not use, or an empty text for any other address.</summary>
    internal procedure OtherServiceDestinationText(NotificationUrl: Text): Text
    begin
        exit(_WebhookWorker.OtherServiceDestinationText(NotificationUrl));
    end;

    /// <summary>
    /// What is wrong with the API key of the production service after the last request that this instance made to the API of the service, or an empty text.
    /// Only the instance that made the request can tell, so the job asks the one it moved the subscriptions with.
    /// </summary>
    internal procedure KeyProblemOfProductionService(): Text
    begin
        exit(_WebhookWorker.KeyProblemOfProductionService());
    end;

    local procedure GetGraphQLClient(): Interface "NPR Spfy IGraphQL Client"
    var
        DefaultGraphQLClient: Codeunit "NPR Spfy GraphQL Client";
    begin
        if not _GraphQLClientSet then begin
            _GraphQLClient := DefaultGraphQLClient;
            _GraphQLClientSet := true;
        end;
        exit(_GraphQLClient);
    end;

    internal procedure ToggleWebhook(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; Enable: Boolean) WebhookSubscrEntryNo: Integer
    var
        IncludeFields: List of [Text];
    begin
        WebhookSubscrEntryNo := ToggleWebhook(ShopifyStoreCode, Topic, IncludeFields, Enable);
    end;

    internal procedure ToggleWebhook(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; IncludeFields: List of [Text]; Enable: Boolean) WebhookSubscrEntryNo: Integer
    var
        SpfyWebhookProcessorJQ: Codeunit "NPR Spfy Webhook Processor JQ";
    begin
        if Enable then begin
            // A test notification that failed for an earlier webhook does not stand for this one: its cause may be gone by now.
            Clear(_AddressesNotDeliveredThrough);
            PrepareToTurnWebhooksOn();
            WebhookSubscrEntryNo := EnableWebhook(ShopifyStoreCode, Topic, IncludeFields);
            RegisterShopifWebhookListenerWebservice();
        end else begin
            DisableWebhook(ShopifyStoreCode, Topic);
            RemoveShopifWebhookListenerWebservice();
        end;
        SpfyWebhookProcessorJQ.RegisterShopifyWebhookNotificationProcessingJQ(Enable);
        Commit();
    end;

    /// <summary>
    /// Publishes the web service that takes the notifications, and commits it, where the next webhook needs it for its test notification and it is not there yet.
    /// ToggleWebhook() does this by itself. Because of the commit, a caller that writes something of its own before it turns a webhook on calls this first:
    /// otherwise what it wrote is committed with the web service, also when the webhook cannot be turned on afterwards.
    /// </summary>
    internal procedure PrepareToTurnWebhooksOn()
    begin
        if _WebhookWorker.IsOnPrem() or _WebhookWorker.IsAvailable() then
            PublishListenerWebserviceForTestNotification();
    end;

    local procedure EnableWebhook(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; IncludeFields: List of [Text]) WebhookSubscrEntryNo: Integer
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        CleanupErrorText: Text;
        NotificationUrl: Text;
        KeptElsewhere: List of [Text];
        WebhookRegistrationFailedErr: Label 'Failed to register webhook with Shopify. The following error occurred: %1', Comment = '%1 - Error message returned by Shopify';
        WebhookCleanupFailedErr: Label 'Could not remove this company''s existing webhook subscriptions from Shopify before registering a new one. The following error occurred: %1', Comment = '%1 - Error message returned by Shopify';
    begin
        // The address comes first: without one nothing can be registered, and then nothing must be removed either.
        NotificationUrl := GetNotificationUrl(ShopifyStoreCode);
        // A leftover subscription with the same address would make Shopify refuse the new one, so a failed cleanup stops here with its own reason.
        if not RemoveSubscriptionsDeliveringHere(ShopifyStoreCode, Topic, CleanupErrorText, KeptElsewhere) then
            Error(WebhookCleanupFailedErr, CleanupErrorText);
        FilterWebhookSubscription(ShopifyStoreCode, Topic, SpfyWebhookSubscription);
        if not SpfyWebhookSubscription.IsEmpty() then
            SpfyWebhookSubscription.DeleteAll();
        ReportSubscriptionsKeptElsewhere(Topic, KeptElsewhere);

        ClearLastError();
        WebhookSubscrEntryNo := RegisterWebhookAtShopify(ShopifyStoreCode, Topic, IncludeFields, NotificationUrl);
        if WebhookSubscrEntryNo = 0 then
            Error(WebhookRegistrationFailedErr, GetLastErrorText());
    end;

    internal procedure DisableWebhook(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic")
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        CleanupErrorText: Text;
        KeptElsewhere: List of [Text];
        DestinationNotKnown: Boolean;
        WebhookRemovalFailedMsg: Label 'The system was unable to remove the webhook subscriptions for this company from Shopify. The following error occurred: "%1".\You can check what Shopify still holds with the Webhook Subscriptions action on the Shopify Store card.', Comment = '%1 - Error message';
    begin
        if not RemoveSubscriptionsDeliveringHere(ShopifyStoreCode, Topic, CleanupErrorText, KeptElsewhere, DestinationNotKnown) then begin
            // Nothing was removed, so every subscription still delivers. Turning the webhook off fails then: the setting of the caller stays on like the webhook itself,
            // and the records stay, and with them the web service that takes the notifications.
            // A caller that turns several webhooks off calls CheckWebhooksCanBeTurnedOff() first, because each webhook that is off is committed.
            if DestinationNotKnown then
                Error(WebhookNotTurnedOffErrorText(CleanupErrorText));
            Message(WebhookRemovalFailedMsg, CleanupErrorText);
        end;
        FilterWebhookSubscription(ShopifyStoreCode, Topic, SpfyWebhookSubscription);
        if not SpfyWebhookSubscription.IsEmpty() then
            SpfyWebhookSubscription.DeleteAll();
        ReportSubscriptionsKeptElsewhere(Topic, KeptElsewhere);
    end;

    local procedure WebhookNotTurnedOffErrorText(ReasonText: Text): Text
    var
        WebhookNotTurnedOffErr: Label 'The webhook was not turned off, because its subscriptions for this company could not be removed from Shopify: Shopify would keep sending their notifications. The following error occurred: "%1"', Comment = '%1 - Error message';
    begin
        exit(StrSubstNo(WebhookNotTurnedOffErr, ReasonText));
    end;

    /// <summary>
    /// For a caller that turns the webhooks of several topics off one after another, before it writes anything: fails when the Shopify webhook service cannot be asked
    /// where a subscription of one of the topics delivers to. ToggleWebhook() commits each webhook that is off, so without this a failure at a later topic
    /// would leave the earlier ones off and the setting of the caller saved as off, while Shopify keeps sending for the rest.
    /// The answers of the service are kept, so the webhooks that are turned off afterwards do not depend on a second answer.
    /// </summary>
    internal procedure CheckWebhooksCanBeTurnedOff(ShopifyStoreCode: Code[20]; Topics: List of [Enum "NPR Spfy Webhook Topic"])
    var
        JsonHelper: Codeunit "NPR Json Helper";
        ShopifyWebhook: JsonToken;
        WebhookSubscriptionNodes: JsonArray;
        ShopifyAddresses: List of [Text];
        ShopifyAddress: Text;
        CouldNotAsk: Boolean;
    begin
        // When Shopify cannot be read, turning a webhook off does not fail: it tells the user what Shopify may still hold. So that is no reason to stop here.
        if not TryGetWebhookSubscriptionNodes(ShopifyStoreCode, Topics, true, WebhookSubscriptionNodes) then
            exit;
        foreach ShopifyWebhook in WebhookSubscriptionNodes do
            ShopifyAddresses.Add(JsonHelper.GetJText(ShopifyWebhook, 'uri', false));
        LoadDestinations(ShopifyAddresses);
        foreach ShopifyAddress in ShopifyAddresses do begin
            DeliversToCurrentCompany(ShopifyAddress, CouldNotAsk);
            if CouldNotAsk then
                Error(WebhookNotTurnedOffErrorText(DestinationNotKnownErrorText()));
        end;
    end;

    /// <summary>
    /// Deletes the topic's Shopify subscriptions that deliver to this tenant, environment and company, whether or not this company has a record of them.
    /// Nothing that delivers elsewhere is ever deleted, not even a subscription this company has a record of: an environment restored or copied
    /// with "Skip environment cleanup" keeps the source environment's records, and from here that cannot be told apart from a company or environment rename.
    /// Recorded subscriptions that deliver elsewhere are returned in KeptElsewhere (as their destination) so the caller can tell the user.
    /// A subscription whose destination the Shopify webhook service could not be asked about may be this company's or another's, so it is never deleted.
    /// The cleanup is then not complete whatever else it removes, so it removes nothing at all: what delivered before still delivers.
    /// Returns false if Shopify could not be read, a destination is not known or a delete failed, with the first reason in ErrorText.
    /// </summary>
    internal procedure RemoveSubscriptionsDeliveringHere(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; var ErrorText: Text; var KeptElsewhere: List of [Text]): Boolean
    var
        DestinationNotKnown: Boolean;
    begin
        exit(RemoveSubscriptionsDeliveringHere(ShopifyStoreCode, Topic, ErrorText, KeptElsewhere, DestinationNotKnown));
    end;

    /// <summary>As above. DestinationNotKnown is true when nothing was removed because a destination is not known.</summary>
    local procedure RemoveSubscriptionsDeliveringHere(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; var ErrorText: Text; var KeptElsewhere: List of [Text]; var DestinationNotKnown: Boolean) AllRemoved: Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        ShopifyWebhook: JsonToken;
        WebhookSubscriptionNodes: JsonArray;
        Topics: List of [Enum "NPR Spfy Webhook Topic"];
        RecordedWebhookIds: List of [Text];
        ShopifyAddresses: List of [Text];
        ShopifyAddress: Text;
        WebhookId: Text;
        CouldNotAsk: Boolean;
    begin
        ErrorText := '';
        DestinationNotKnown := false;
        Clear(KeptElsewhere);
        Topics.Add(Topic);
        if not TryGetWebhookSubscriptionNodes(ShopifyStoreCode, Topics, true, WebhookSubscriptionNodes) then begin
            ErrorText := GetLastErrorText();
            exit(false);
        end;

        FilterWebhookSubscription(ShopifyStoreCode, Topic, SpfyWebhookSubscription);
        SpfyWebhookSubscription.SetLoadFields("Webhook ID");
        if SpfyWebhookSubscription.FindSet() then
            repeat
                RecordedWebhookIds.Add(SpfyWebhookSubscription."Webhook ID");
            until SpfyWebhookSubscription.Next() = 0;

        foreach ShopifyWebhook in WebhookSubscriptionNodes do
            if JsonHelper.GetJText(ShopifyWebhook, 'topic', false) = SpfyWebhookTopicName(Topic, true) then
                ShopifyAddresses.Add(JsonHelper.GetJText(ShopifyWebhook, 'uri', false));
        LoadDestinations(ShopifyAddresses);
        foreach ShopifyAddress in ShopifyAddresses do begin
            DeliversToCurrentCompany(ShopifyAddress, CouldNotAsk);
            if CouldNotAsk then begin
                ErrorText := DestinationNotKnownErrorText();
                DestinationNotKnown := true;
                exit(false);
            end;
        end;

        AllRemoved := true;
        foreach ShopifyWebhook in WebhookSubscriptionNodes do
            if JsonHelper.GetJText(ShopifyWebhook, 'topic', false) = SpfyWebhookTopicName(Topic, true) then begin
                WebhookId := SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(ShopifyWebhook, 'id', false), '/');
                ShopifyAddress := JsonHelper.GetJText(ShopifyWebhook, 'uri', false);
                if WebhookId <> '' then
                    if DeliversToCurrentCompany(ShopifyAddress, CouldNotAsk) then begin
                        if not RemoveWebhookSubscriptionFromShopify(ShopifyStoreCode, CopyStr(WebhookId, 1, 50)) then begin
                            if AllRemoved then
                                ErrorText := GetLastErrorText();
                            AllRemoved := false;
                        end;
                    end else
                        if RecordedWebhookIds.Contains(WebhookId) then
                            KeptElsewhere.Add(DescribeDestination(ShopifyAddress));
            end;
    end;

    /// <summary>
    /// Deletes one subscription in Shopify on an explicit user request, wherever it delivers, and drops this company's record of it.
    /// Returns false with Shopify's reason in ErrorText if the delete failed; the record is then kept.
    /// </summary>
    internal procedure DeleteSubscriptionInShopify(ShopifyStoreCode: Code[20]; WebhookId: Text[50]; var ErrorText: Text): Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        ErrorText := '';
        if not RemoveWebhookSubscriptionFromShopify(ShopifyStoreCode, WebhookId) then begin
            ErrorText := GetLastErrorText();
            exit(false);
        end;
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        SpfyWebhookSubscription.SetRange("Webhook ID", WebhookId);
        if not SpfyWebhookSubscription.IsEmpty() then
            SpfyWebhookSubscription.DeleteAll();
        exit(true);
    end;

    /// <summary>Destination of a notification address for messages to the user: environment and company, or the masked address if the destination is not known.</summary>
    internal procedure DescribeDestination(NotificationUrl: Text): Text
    var
        TenantId: Text;
        EnvironmentName: Text;
        DestinationCompanyName: Text;
        CouldNotAsk: Boolean;
        DestinationTok: Label '%1 / %2', Locked = true;
    begin
        if ResolveDestination(NotificationUrl, TenantId, EnvironmentName, DestinationCompanyName, CouldNotAsk) then
            exit(StrSubstNo(DestinationTok, EnvironmentName, DestinationCompanyName));
        exit(MaskNotificationUrl(NotificationUrl));
    end;

    local procedure ReportSubscriptionsKeptElsewhere(Topic: Enum "NPR Spfy Webhook Topic"; KeptElsewhere: List of [Text])
    var
        Destination: Text;
        Destinations: Text;
        KeptElsewhereMsg: Label 'This company had a record of a %1 webhook subscription that Shopify delivers to another environment or company (%2). The record was dropped, but the subscription was left in Shopify because it belongs there. If that environment or company no longer exists, delete it with the Webhook Subscriptions action on the Shopify Store card.', Comment = '%1 - Webhook topic, %2 - Environment / company the subscription delivers to';
    begin
        if KeptElsewhere.Count() = 0 then
            exit;
        foreach Destination in KeptElsewhere do
            if Destinations = '' then
                Destinations := Destination
            else
                Destinations += ', ' + Destination;
        Message(KeptElsewhereMsg, TopicName(Topic), Destinations);
    end;

    /// <summary>Overrides the tenant, environment and company that count as "this company". Defaults to the current session.</summary>
    internal procedure SetCurrentDestination(TenantId: Text; EnvironmentName: Text; CompanyNameParam: Text)
    begin
        _CurrentTenantId := TenantId;
        _CurrentEnvironmentName := EnvironmentName;
        _CurrentCompanyName := CompanyNameParam;
        _CurrentDestinationSet := true;
    end;

    /// <summary>
    /// Asks the Shopify webhook service where its addresses among the given ones deliver to, in as few calls as possible, and keeps the answers for ResolveDestination().
    /// Returns false when the service could not be asked about at least one of them.
    /// </summary>
    internal procedure LoadDestinations(NotificationUrls: List of [Text]): Boolean
    begin
        exit(_WebhookWorker.LoadDestinations(NotificationUrls));
    end;

    /// <summary>
    /// Reads the tenant, environment and company a notification address delivers to: from the address itself for one of the Azure Function,
    /// from the Shopify webhook service for one of its addresses.
    /// Returns false for any other address, and when the service could not be asked; CouldNotAsk tells the two apart.
    /// An address of the service that this environment does not use (the production one seen from a sandbox, or the other way round) is not asked about:
    /// an environment only ever gets addresses from its own service, so such an address delivers elsewhere.
    /// </summary>
    internal procedure ResolveDestination(NotificationUrl: Text; var TenantId: Text; var EnvironmentName: Text; var DestinationCompanyName: Text; var CouldNotAsk: Boolean): Boolean
    var
        BcBaseUrl: Text;
        Known: Boolean;
    begin
        CouldNotAsk := false;
        if ParseNotificationUrl(NotificationUrl, TenantId, EnvironmentName, DestinationCompanyName) then
            exit(true);
        if not _WebhookWorker.IsAddressOfThisService(NotificationUrl) then
            exit(false);
        if not _WebhookWorker.GetDestination(NotificationUrl, Known, TenantId, EnvironmentName, BcBaseUrl, DestinationCompanyName) then begin
            CouldNotAsk := true;
            exit(false);
        end;
        if not Known then
            exit(false);
        // A company on a Business Central server has no tenant and no environment: the address of the server stands for both.
        if EnvironmentName = '' then
            EnvironmentName := BcBaseUrl;
        exit((EnvironmentName <> '') and (DestinationCompanyName <> ''));
    end;

    /// <summary>Why a subscription was left alone when the Shopify webhook service could not be asked where it delivers to.</summary>
    internal procedure DestinationNotKnownErrorText(): Text
    var
        DestinationNotKnownErr: Label 'The Shopify webhook service could not be asked where a subscription delivers to, so the subscription was left as it is. %1', Comment = '%1 - Why the service could not be asked';
    begin
        exit(StrSubstNo(DestinationNotKnownErr, _WebhookWorker.DestinationsErrorText()));
    end;

    /// <summary>Whether the address delivers to this tenant, environment and company. CouldNotAsk is true when that is not known, because the Shopify webhook service could not be asked.</summary>
    internal procedure DeliversToCurrentCompany(NotificationUrl: Text; var CouldNotAsk: Boolean): Boolean
    var
        TenantId: Text;
        EnvironmentName: Text;
        DestinationCompanyName: Text;
    begin
        if not ResolveDestination(NotificationUrl, TenantId, EnvironmentName, DestinationCompanyName, CouldNotAsk) then
            exit(false);
        exit(IsCurrentDestination(TenantId, EnvironmentName, DestinationCompanyName));
    end;

    internal procedure IsCurrentDestination(TenantId: Text; EnvironmentName: Text; DestinationCompanyName: Text): Boolean
    begin
        EnsureCurrentDestination();
        if DestinationCompanyName = '' then
            exit(false);
        exit(
            (LowerCase(TenantId) = LowerCase(_CurrentTenantId)) and
            (LowerCase(EnvironmentName) = LowerCase(_CurrentEnvironmentName)) and
            (LowerCase(DestinationCompanyName) = LowerCase(_CurrentCompanyName)));
    end;

    local procedure EnsureCurrentDestination()
    var
        AzureADTenant: Codeunit "Azure AD Tenant";
        EnvironmentInformation: Codeunit "Environment Information";
        BcBaseUrl: Text;
        WebhookUrl: Text;
    begin
        if _CurrentDestinationSet then
            exit;
        if _WebhookWorker.IsOnPrem() then begin
            // A Business Central server has no tenant and no environment. The address of the server that the service delivers to stands for both (see ResolveDestination),
            // and without a sign-in for the service there is none yet, so nothing delivers here.
            // It is read again every time: the sign-in can be set or changed elsewhere while this instance lives on, as the one of an open Shopify Store card does.
            if _WebhookWorker.GetOnPremWebhookUrl(CompanyName(), WebhookUrl, BcBaseUrl) then;
            _CurrentTenantId := '';
            _CurrentEnvironmentName := BcBaseUrl;
            _CurrentCompanyName := CompanyName();
        end else
            SetCurrentDestination(AzureADTenant.GetAadTenantId(), EnvironmentInformation.GetEnvironmentName(), CompanyName());
    end;

    /// <summary>
    /// Makes Shopify deliver this company's subscriptions of the store to the address that the Shopify webhook service gives for them:
    /// the address of the company, or the one with the signature check when the check is on for the store.
    /// The address of each subscription is changed in place: nothing is deleted and registered again, so no notification is lost on the way.
    /// Before the first change, a test notification must get through the service to this company. When it does not, nothing is changed in Shopify.
    /// Subscriptions that deliver to another environment or company are not touched. A subscription that could not be changed keeps its address, and keeps delivering to it.
    /// Each record of the store that does not hold the address afterwards gets the time and the reason, so that the job knows when to try again.
    /// Returns false when not every subscription of this company has the address afterwards; ErrorText then holds the first reason.
    /// </summary>
    internal procedure MoveSubscriptionsToService(ShopifyStoreCode: Code[20]; var MovedCount: Integer; var ErrorText: Text): Boolean
    var
        DeliveringHereCount: Integer;
    begin
        exit(MoveSubscriptionsToService(ShopifyStoreCode, MovedCount, DeliveringHereCount, ErrorText));
    end;

    /// <summary>
    /// As above. DeliveringHereCount is the number of the store's subscriptions in Shopify that deliver to this company, moved or not:
    /// with none of them there was nothing to move, whatever this company has a record of.
    /// </summary>
    internal procedure MoveSubscriptionsToService(ShopifyStoreCode: Code[20]; var MovedCount: Integer; var DeliveringHereCount: Integer; var ErrorText: Text) AllMoved: Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        ShopifyWebhook: JsonToken;
        WebhookSubscriptionNodes: JsonArray;
        AllTopics: List of [Enum "NPR Spfy Webhook Topic"];
        ShopifyAddresses: List of [Text];
        ServiceUrl: Text;
        ShopifyAddress: Text;
        StepErrorText: Text;
        WebhookId: Text;
        Changed: Boolean;
        CouldNotAsk: Boolean;
        DeliversHere: Boolean;
        SignatureCheck: Boolean;
    begin
        MovedCount := 0;
        DeliveringHereCount := 0;
        ErrorText := '';
        // A test notification that failed in an earlier move does not stand for this one: its cause may be gone by now.
        Clear(_AddressesNotDeliveredThrough);
        SignatureCheck := SignatureCheckIsOn(ShopifyStoreCode);
        if not TryGetServiceUrl(ShopifyStoreCode, SignatureCheck, ServiceUrl, ErrorText) then begin
            NoteMoveResult(ShopifyStoreCode, '', ErrorText);
            exit(false);
        end;
        if not TryGetWebhookSubscriptionNodes(ShopifyStoreCode, AllTopics, true, WebhookSubscriptionNodes) then begin
            ErrorText := GetLastErrorText();
            NoteMoveResult(ShopifyStoreCode, ServiceUrl, ErrorText);
            exit(false);
        end;
        foreach ShopifyWebhook in WebhookSubscriptionNodes do
            ShopifyAddresses.Add(JsonHelper.GetJText(ShopifyWebhook, 'uri', false));
        LoadDestinations(ShopifyAddresses);

        AllMoved := true;
        foreach ShopifyWebhook in WebhookSubscriptionNodes do begin
            WebhookId := SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(ShopifyWebhook, 'id', false), '/');
            ShopifyAddress := JsonHelper.GetJText(ShopifyWebhook, 'uri', false);
            if WebhookId <> '' then
                if ShopifyAddress = ServiceUrl then begin
                    DeliveringHereCount += 1;
                    SetRecordedAddress(ShopifyStoreCode, WebhookId, ServiceUrl);
                end else begin
                    DeliversHere := DeliversToCurrentCompany(ShopifyAddress, CouldNotAsk);
                    case true of
                        CouldNotAsk:
                            begin
                                if AllMoved then
                                    ErrorText := DestinationNotKnownErrorText();
                                AllMoved := false;
                            end;
                        DeliversHere:
                            begin
                                DeliveringHereCount += 1;
                                Changed := false;
                                if TryConfirmDelivery(ServiceUrl, SignatureCheck, StepErrorText) then begin
                                    Changed := ChangeAddressInShopify(ShopifyStoreCode, CopyStr(WebhookId, 1, 50), ServiceUrl);
                                    if not Changed then
                                        StepErrorText := GetLastErrorText();
                                end;
                                if Changed then begin
                                    SetRecordedAddress(ShopifyStoreCode, WebhookId, ServiceUrl);
                                    MovedCount += 1;
                                end else begin
                                    if AllMoved then
                                        ErrorText := StepErrorText;
                                    AllMoved := false;
                                end;
                            end;
                    end;
                end;
        end;
        NoteMoveResult(ShopifyStoreCode, ServiceUrl, ErrorText);
        if AllMoved and SignatureCheck then
            NoteSignaturesEnforced(ShopifyStoreCode);
    end;

    /// <summary>
    /// Notes on a store with the signature check on from when Business Central refuses the notifications that the service did not mark as verified.
    /// It is called when every subscription that Shopify holds of the store for this company has the address with the check. Until then nothing is refused:
    /// a subscription that still waits for its address delivers unchecked, and its notifications must arrive.
    /// The service cannot take back an address without the check, and the Azure Function checks nothing, so only this refusal makes the check hold for the store.
    /// Shopify sends a notification that failed again later, and may send it to the address that the subscription had before. So the refusal starts after a time of grace.
    /// A time that is noted stays as it is: a later move of the store does not start the time of grace again.
    /// </summary>
    local procedure NoteSignaturesEnforced(ShopifyStoreCode: Code[20])
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        if not SpfyStore.Get(ShopifyStoreCode) then
            exit;
        if not SpfyStore."Check Webhook Signatures" or (SpfyStore."Signatures Enforced From" <> 0DT) then
            exit;
        SpfyStore."Signatures Enforced From" := CurrentDateTime() + SignatureGraceTime();
        SpfyStore.Modify();
    end;

    local procedure SignatureGraceTime(): Duration
    begin
        exit(24 * 60 * 60 * 1000);
    end;

    /// <summary>
    /// Whether the store has the signature check on and has not noted from when Business Central refuses what the service did not verify.
    /// Nothing is refused for the store until a move notes the time, so the job that moves the subscriptions keeps trying such a store.
    /// </summary>
    internal procedure SignaturesWaitToBeEnforced(ShopifyStoreCode: Code[20]): Boolean
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        if not _WebhookWorker.OffersSignatureCheck() then
            exit(false);
        SpfyStore.SetLoadFields("Check Webhook Signatures", "Signatures Enforced From");
        if not SpfyStore.Get(ShopifyStoreCode) then
            exit(false);
        exit(SpfyStore."Check Webhook Signatures" and (SpfyStore."Signatures Enforced From" = 0DT));
    end;

    /// <summary>Whether the Shopify integration is enabled for the store. The job that moves the subscriptions leaves every other store alone.</summary>
    internal procedure StoreIsInUse(ShopifyStoreCode: Code[20]): Boolean
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        if not SpfyStore.Get(ShopifyStoreCode) then
            exit(false);
        exit(SpfyIntegrationMgt.IsEnabled(Enum::"NPR Spfy Integration Area"::" ", SpfyStore));
    end;

    /// <summary>
    /// Notes on the records of the store that do not hold the wanted address when the move was tried, and why it did not get them there.
    /// A record without a reason is one that has nothing to move: its subscription is gone from Shopify, or delivers to another environment or company.
    /// Without a wanted address (the service could not be asked for it) the records that are not on the service are noted, and those that wait for another try already.
    /// A reason that belongs to none of the records (a subscription that this company has no record of could not be moved) is noted on all of them,
    /// so that the page shows it and the job tries the store again.
    /// A record that holds the wanted address loses the reason of an earlier try.
    /// </summary>
    local procedure NoteMoveResult(ShopifyStoreCode: Code[20]; ServiceUrl: Text; ErrorText: Text)
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        AnyWaits: Boolean;
    begin
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        if SpfyWebhookSubscription.FindSet() then
            repeat
                AnyWaits := WaitsForServiceAddress(SpfyWebhookSubscription, ServiceUrl);
            until AnyWaits or (SpfyWebhookSubscription.Next() = 0);

        if SpfyWebhookSubscription.FindSet(true) then
            repeat
                if WaitsForServiceAddress(SpfyWebhookSubscription, ServiceUrl) or ((ErrorText <> '') and not AnyWaits) then begin
                    SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime();
                    SpfyWebhookSubscription."Service Address Error" := CopyStr(ErrorText, 1, MaxStrLen(SpfyWebhookSubscription."Service Address Error"));
                    SpfyWebhookSubscription.Modify();
                end else
                    if SpfyWebhookSubscription."Service Address Error" <> '' then begin
                        SpfyWebhookSubscription."Service Address Error" := '';
                        SpfyWebhookSubscription.Modify();
                    end;
            until SpfyWebhookSubscription.Next() = 0;
    end;

    local procedure WaitsForServiceAddress(SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription"; ServiceUrl: Text): Boolean
    begin
        if ServiceUrl = '' then
            exit(not _WebhookWorker.IsAddressOfThisService(SpfyWebhookSubscription.Address) or (SpfyWebhookSubscription."Service Address Error" <> ''));
        exit(SpfyWebhookSubscription.Address <> ServiceUrl);
    end;

    /// <summary>
    /// Notes on the records of the store that a move is being tried, before it starts. The job commits this note, so that an error that ends its run
    /// leaves the store waiting for the next try like any other failure, and the store does not come first again in every run.
    /// The result of the move replaces the note.
    /// </summary>
    internal procedure NoteMoveStarted(ShopifyStoreCode: Code[20])
    var
        NotFinishedErr: Label 'Moving the webhook subscriptions of the store to the Shopify webhook service was started, but it did not finish. It is tried again later.';
    begin
        NoteOnAllRecords(ShopifyStoreCode, NotFinishedErr);
    end;

    /// <summary>
    /// Notes on the records of the store the error that ended the move which NoteMoveStarted() noted, so that the page shows why the store waits.
    /// An error that repeats a webhook address is not noted, because the address lets its holder deliver to the company. The note of the start stays then.
    /// </summary>
    internal procedure NoteMoveEndedWithError(ShopifyStoreCode: Code[20]; ErrorText: Text)
    var
        EndedWithErrorErr: Label 'Moving the webhook subscriptions of the store to the Shopify webhook service ended with an error. It is tried again later. The following error occurred: %1', Comment = '%1 - Error message';
    begin
        if (ErrorText = '') or RepeatsWebhookAddress(ErrorText) then
            exit;
        NoteOnAllRecords(ShopifyStoreCode, StrSubstNo(EndedWithErrorErr, ErrorText));
    end;

    /// <summary>
    /// Whether a text repeats a webhook address, or the part of one that must stay secret. Such a text is shown to nobody and sent nowhere,
    /// because the address lets its holder deliver to the company.
    /// </summary>
    internal procedure RepeatsWebhookAddress(SomeText: Text): Boolean
    begin
        exit(SomeText.Contains('token=') or SomeText.Contains('code='));
    end;

    local procedure NoteOnAllRecords(ShopifyStoreCode: Code[20]; Note: Text)
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        if SpfyWebhookSubscription.FindSet(true) then
            repeat
                SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime();
                SpfyWebhookSubscription."Service Address Error" := CopyStr(Note, 1, MaxStrLen(SpfyWebhookSubscription."Service Address Error"));
                SpfyWebhookSubscription.Modify();
            until SpfyWebhookSubscription.Next() = 0;
    end;

    /// <summary>
    /// Gets the address that the Shopify webhook service gives for the store's subscriptions of this company.
    /// On a Business Central server that is the address the service made for the sign-in that a user gave (SetOnPremSignIn); the service is not asked again.
    /// With SignatureCheck the address holds the client ID of the Shopify app that the store is connected with, read from Shopify with the access token of the store.
    /// Returns false with the reason in ErrorText when there is no such address, also when the service holds no client secret of the app:
    /// it refuses every notification to such an address, so Shopify must never get it.
    /// Neither does Shopify get an address with the check from a service that does not mark the notifications it verified:
    /// Business Central refuses what is not marked for a store with the check on, so every notification of the store would be lost.
    /// </summary>
    local procedure TryGetServiceUrl(ShopifyStoreCode: Code[20]; SignatureCheck: Boolean; var ServiceUrl: Text; var ErrorText: Text): Boolean
    var
        BcBaseUrl: Text;
        ShopifyClientId: Text;
        Checked: Boolean;
        ReportsVerification: Boolean;
        NoVerificationMarkErr: Label 'The signature check of Shopify webhooks cannot be used yet, because the Shopify webhook service does not tell Business Central which notifications it verified the signature of. Nothing was changed.';
        OnPremSignInMissingErr: Label 'Shopify webhooks on a Business Central server need a sign-in for the Shopify webhook service. Run the action "Set Webhook Handler Sign-in" on the Shopify Integration Setup page first.';
        NoClientSecretErr: Label 'The Shopify webhook service cannot check the signatures of this store''s notifications, because it holds no client secret of the Shopify app that the store is connected with (client ID %1). Nothing was changed.', Comment = '%1 - Client ID of the Shopify app';
    begin
        ServiceUrl := '';
        ErrorText := '';
        EnsureCurrentDestination();
        if _WebhookWorker.IsOnPrem() then begin
            if _WebhookWorker.GetOnPremWebhookUrl(_CurrentCompanyName, ServiceUrl, BcBaseUrl) then
                exit(true);
            ErrorText := OnPremSignInMissingErr;
            exit(false);
        end;
        if not SignatureCheck then begin
            if _WebhookWorker.TryGetWebhookUrl(_CurrentTenantId, _CurrentEnvironmentName, _CurrentCompanyName, ServiceUrl) then
                exit(true);
            ErrorText := _WebhookWorker.LastErrorText();
            exit(false);
        end;

        if not TryGetShopifyAppClientId(ShopifyStoreCode, ShopifyClientId, ErrorText) then
            exit(false);
        if not _WebhookWorker.TryGetWebhookUrl(_CurrentTenantId, _CurrentEnvironmentName, _CurrentCompanyName, ShopifyClientId, ServiceUrl, Checked, ReportsVerification) then begin
            ErrorText := _WebhookWorker.LastErrorText();
            exit(false);
        end;
        if not ReportsVerification then begin
            ServiceUrl := '';
            ErrorText := NoVerificationMarkErr;
            exit(false);
        end;
        if not Checked then begin
            ServiceUrl := '';
            ErrorText := StrSubstNo(NoClientSecretErr, ShopifyClientId);
            exit(false);
        end;
        exit(true);
    end;

    /// <summary>
    /// Whether a test notification that is sent through the Shopify webhook service arrives in this company. Shopify only gets an address of the service after one did:
    /// through an address that the service cannot deliver through, the notifications would be lost, and Shopify removes a subscription whose notifications keep failing.
    /// For a store with the signature check on, the test goes to the address of the company without the check: the service takes a notification to an address
    /// with the check only when Shopify signed it, and both addresses deliver to the company the same way.
    /// The answer is kept for the address, so that several subscriptions take one test. A test that failed is only kept until the next webhook is turned on
    /// or the next store is moved: by then its cause may be gone.
    /// Returns false with the reason in ErrorText when the test notification did not get through.
    /// </summary>
    local procedure TryConfirmDelivery(ServiceUrl: Text; SignatureCheck: Boolean; var ErrorText: Text): Boolean
    var
        TestUrl: Text;
    begin
        ErrorText := '';
        if _AddressesDeliveredThrough.Contains(ServiceUrl) then
            exit(true);
        if _AddressesNotDeliveredThrough.Get(ServiceUrl, ErrorText) then
            exit(false);

        TestUrl := ServiceUrl;
        if SignatureCheck then
            if not _WebhookWorker.TryGetWebhookUrl(_CurrentTenantId, _CurrentEnvironmentName, _CurrentCompanyName, TestUrl) then
                ErrorText := _WebhookWorker.LastErrorText();
        if ErrorText = '' then
            if not _WebhookWorker.TryConfirmDelivery(TestUrl) then
                ErrorText := _WebhookWorker.LastErrorText();

        if ErrorText = '' then begin
            _AddressesDeliveredThrough.Add(ServiceUrl);
            exit(true);
        end;
        _AddressesNotDeliveredThrough.Set(ServiceUrl, ErrorText);
        exit(false);
    end;

    /// <summary>Whether the service checks the signatures of the store's notifications. Where the check is not offered, the setting of the store does not count.</summary>
    local procedure SignatureCheckIsOn(ShopifyStoreCode: Code[20]): Boolean
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        if not _WebhookWorker.OffersSignatureCheck() then
            exit(false);
        SpfyStore.SetLoadFields("Check Webhook Signatures");
        if not SpfyStore.Get(ShopifyStoreCode) then
            exit(false);
        exit(SpfyStore."Check Webhook Signatures");
    end;

    /// <summary>
    /// Reads from Shopify the client ID of the app that the access token of the store belongs to. Shopify signs the store's notifications with the client secret of that app.
    /// </summary>
    local procedure TryGetShopifyAppClientId(ShopifyStoreCode: Code[20]; var ShopifyClientId: Text; var ErrorText: Text): Boolean
    var
        NcTask: Record "NPR Nc Task";
        JsonHelper: Codeunit "NPR Json Helper";
        RequestJson: JsonObject;
        ShopifyResponse: JsonToken;
        QueryStream: OutStream;
        QueryTok: Label 'query {currentAppInstallation {app {apiKey}}}', Locked = true;
        NoClientIdErr: Label 'Shopify did not tell which app the store is connected with, so the signature check cannot be set up. %1', Comment = '%1 - Error message returned by Shopify';
    begin
        ShopifyClientId := '';
        ErrorText := '';
        NcTask."Store Code" := ShopifyStoreCode;
        NcTask."Data Output".CreateOutStream(QueryStream, TextEncoding::UTF8);
        RequestJson.Add('query', QueryTok);
        RequestJson.WriteTo(QueryStream);
        ClearLastError();
        if not GetGraphQLClient().ExecuteRequest(NcTask, true, ShopifyResponse) then begin
            ErrorText := StrSubstNo(NoClientIdErr, GetLastErrorText());
            exit(false);
        end;
        ShopifyClientId := JsonHelper.GetJText(ShopifyResponse, 'data.currentAppInstallation.app.apiKey', false);
        if ShopifyClientId = '' then begin
            ErrorText := StrSubstNo(NoClientIdErr, JsonHelper.GetJText(ShopifyResponse, 'errors[0].message', false));
            exit(false);
        end;
        exit(true);
    end;

    /// <summary>
    /// Applies the store's setting for the signature check: saves it, and gives the store's subscriptions of this company the address that goes with it, in place.
    /// The address is asked for before anything is changed. When the service cannot give it (it cannot be reached, or it holds no client secret of the store's Shopify app),
    /// this fails with the reason and the setting stays as it was.
    /// A subscription that could not be changed afterwards keeps its address and keeps delivering; the user is told, and the job tries again.
    /// Business Central refuses nothing for the store from the moment the setting changes. With the check on, it starts to refuse what the service did not verify
    /// after every subscription of the store has the address with the check: see NoteSignaturesEnforced().
    /// </summary>
    internal procedure ApplySignatureCheck(var SpfyStore: Record "NPR Spfy Store")
    var
        ErrorText: Text;
        ServiceUrl: Text;
        MovedCount: Integer;
        AllChanged: Boolean;
        NotOfferedErr: Label 'The signature check of Shopify webhooks is only available in production environments of Business Central online.';
    begin
        if SpfyStore."Check Webhook Signatures" and not _WebhookWorker.OffersSignatureCheck() then
            Error(NotOfferedErr);
        SpfyStore."Signatures Enforced From" := 0DT;
        // Where the service is not in use, the subscriptions deliver to the Azure Function, and the setting changes nothing about them.
        if not _WebhookWorker.OffersSignatureCheck() or not _WebhookWorker.IsAvailable() then begin
            SpfyStore.Modify();
            exit;
        end;
        if not TryGetServiceUrl(SpfyStore.Code, SpfyStore."Check Webhook Signatures", ServiceUrl, ErrorText) then
            Error(ErrorText);
        SpfyStore.Modify();
        AllChanged := MoveSubscriptionsToService(SpfyStore.Code, MovedCount, ErrorText);
        // The move notes on the store when the refusal starts, through a record of its own.
        SpfyStore.Find();
        if not AllChanged then
            if GuiAllowed() then
                Message(SignatureCheckNotAppliedText(SpfyStore.Code, ErrorText));
    end;

    /// <summary>
    /// What a user is told when the setting of the signature check was saved and not every subscription of the store has its new address.
    /// The job tries again every hour, but only for a store that is in use.
    /// </summary>
    internal procedure SignatureCheckNotAppliedText(ShopifyStoreCode: Code[20]; ErrorText: Text): Text
    var
        NotAllChangedMsg: Label 'The setting was saved, but not every webhook subscription of the store has its new address yet. Those keep their current address and keep delivering to it, and the change is tried again every hour. The following error occurred: %1', Comment = '%1 - Error message';
        NotInUseMsg: Label 'The setting was saved, but not every webhook subscription of the store has its new address yet. Those keep their current address and keep delivering to it. The change is tried again after the Shopify integration is enabled for the store. The following error occurred: %1', Comment = '%1 - Error message';
    begin
        if StoreIsInUse(ShopifyStoreCode) then
            exit(StrSubstNo(NotAllChangedMsg, ErrorText));
        exit(StrSubstNo(NotInUseMsg, ErrorText));
    end;

    /// <summary>
    /// Gives the Shopify webhook service the sign-in to use on this Business Central server, and keeps the webhook address that the service makes for this company with it.
    /// The service signs in with this user and password every time it passes a notification on. Neither of them is kept here: both are sealed into the address.
    /// Fails with the reason when the service gives no address, or cannot pass a test notification on to this company with the sign-in; which value it refuses is part of the reason.
    /// Returns the address of the server that the company had a webhook address for until now, when the new one is for another address.
    /// The subscriptions that deliver to the earlier address are then not this company's any more, and nothing moves them: from here, a copy of this company
    /// on another server cannot be told from this server with a new address, and the subscriptions of that other server must not be taken over.
    /// </summary>
    [NonDebuggable]
    internal procedure SetOnPremSignIn(BcBaseUrl: Text; UserName: Text; Password: Text) EarlierBcBaseUrl: Text
    var
        DestinationCompanyName: Text;
        EarlierWebhookUrl: Text;
        StoredBcBaseUrl: Text;
    begin
        DestinationCompanyName := CompanyName();
        if _CurrentDestinationSet then
            DestinationCompanyName := _CurrentCompanyName;
        if _WebhookWorker.GetOnPremWebhookUrl(DestinationCompanyName, EarlierWebhookUrl, EarlierBcBaseUrl) then;
        PublishListenerWebserviceForTestNotification();
        if not _WebhookWorker.SetUpOnPremWebhookUrl(BcBaseUrl, UserName, Password, DestinationCompanyName, StoredBcBaseUrl) then
            Error(_WebhookWorker.LastErrorText());
        SetCurrentDestination('', StoredBcBaseUrl, DestinationCompanyName);
        if LowerCase(EarlierBcBaseUrl) = LowerCase(StoredBcBaseUrl) then
            EarlierBcBaseUrl := '';
    end;

    /// <summary>Whether this company has a record of a subscription that does not hold the webhook address of the company on this Business Central server.</summary>
    internal procedure HasOnPremSubscriptionsAtAnotherAddress(): Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        BcBaseUrl: Text;
        WebhookUrl: Text;
    begin
        EnsureCurrentDestination();
        if not _WebhookWorker.GetOnPremWebhookUrl(_CurrentCompanyName, WebhookUrl, BcBaseUrl) then
            exit(false);
        SpfyWebhookSubscription.SetLoadFields(Address);
        if SpfyWebhookSubscription.FindSet() then
            repeat
                if SpfyWebhookSubscription.Address <> WebhookUrl then
                    exit(true);
            until SpfyWebhookSubscription.Next() = 0;
        exit(false);
    end;

    local procedure SetRecordedAddress(ShopifyStoreCode: Code[20]; WebhookId: Text; NotificationUrl: Text)
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        SpfyWebhookSubscription.SetRange("Webhook ID", WebhookId);
        if SpfyWebhookSubscription.FindSet(true) then
            repeat
                if (SpfyWebhookSubscription.Address <> NotificationUrl) or (SpfyWebhookSubscription."Service Address Error" <> '') then begin
                    SpfyWebhookSubscription.Address := CopyStr(NotificationUrl, 1, MaxStrLen(SpfyWebhookSubscription.Address));
                    SpfyWebhookSubscription."Service Address Error" := '';
                    SpfyWebhookSubscription.Modify();
                end;
            until SpfyWebhookSubscription.Next() = 0;
    end;

    /// <summary>
    /// Reads every webhook subscription the store's access token can see, across all topics and pages, without requiring the integration to be enabled.
    /// Returns false when Shopify could not be read; the reason is then available via GetLastErrorText().
    /// </summary>
    internal procedure GetAllWebhookSubscriptionNodes(ShopifyStoreCode: Code[20]; var WebhookSubscriptionNodes: JsonArray): Boolean
    var
        AllTopics: List of [Enum "NPR Spfy Webhook Topic"];
    begin
        exit(TryGetWebhookSubscriptionNodes(ShopifyStoreCode, AllTopics, false, WebhookSubscriptionNodes));
    end;

    [TryFunction]
    local procedure TryGetWebhookSubscriptionNodes(ShopifyStoreCode: Code[20]; Topics: List of [Enum "NPR Spfy Webhook Topic"]; CheckIntegrationIsEnabled: Boolean; var WebhookSubscriptionNodes: JsonArray)
    var
        JsonHelper: Codeunit "NPR Json Helper";
        ShopifyResponse: JsonToken;
        ShopifyWebhook: JsonToken;
        SubscriptionConnection: JsonToken;
        WebhookSubscriptions: JsonToken;
        Cursor: Text;
        ConnectionFound: Boolean;
        NoSubscriptionListErr: Label 'Shopify did not return the list of webhook subscriptions. %1', Comment = '%1 - Error message returned by Shopify';
    begin
        WebhookSubscriptionNodes.ReadFrom('[]');
        repeat
            Clear(ShopifyResponse);
            if not GetWebhookSubscriptionNextPageFromShopify(ShopifyStoreCode, Topics, CheckIntegrationIsEnabled, Cursor, ShopifyResponse) then
                Error(GetLastErrorText());
            // A response without the connection (e.g. GraphQL errors only) must not read as "Shopify has no subscriptions".
            ConnectionFound := ShopifyResponse.SelectToken('data.webhookSubscriptions', SubscriptionConnection);
            if ConnectionFound then
                ConnectionFound := SubscriptionConnection.IsObject();
            if not ConnectionFound then
                Error(NoSubscriptionListErr, JsonHelper.GetJText(ShopifyResponse, 'errors[0].message', false));
            if ShopifyResponse.SelectToken('data.webhookSubscriptions.edges', WebhookSubscriptions) then
                if WebhookSubscriptions.IsArray() then
                    foreach ShopifyWebhook in WebhookSubscriptions.AsArray() do
                        WebhookSubscriptionNodes.Add(JsonHelper.GetJsonToken(ShopifyWebhook, 'node'));
            Cursor := JsonHelper.GetJText(ShopifyResponse, 'data.webhookSubscriptions.pageInfo.endCursor', false);
        until not JsonHelper.GetJBoolean(ShopifyResponse, 'data.webhookSubscriptions.pageInfo.hasNextPage', false) or (Cursor = '');
    end;

    local procedure GetWebhookSubscriptionNextPageFromShopify(ShopifyStoreCode: Code[20]; Topics: List of [Enum "NPR Spfy Webhook Topic"]; CheckIntegrationIsEnabled: Boolean; Cursor: Text; var ShopifyResponse: JsonToken): Boolean
    var
        NcTask: Record "NPR Nc Task";
        QueryStream: OutStream;
    begin
        NcTask."Store Code" := ShopifyStoreCode;
        NcTask."Data Output".CreateOutStream(QueryStream, TextEncoding::UTF8);
        ShopifyWebhookSubscriptionsRequestQuery(Topics, Cursor, QueryStream);
        exit(GetGraphQLClient().ExecuteRequest(NcTask, CheckIntegrationIsEnabled, ShopifyResponse));
    end;

    local procedure ShopifyWebhookSubscriptionsRequestQuery(Topics: List of [Enum "NPR Spfy Webhook Topic"]; Cursor: Text; var QueryStream: OutStream)
    var
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
        RequestJson: JsonObject;
        VariablesJson: JsonObject;
        QueryTok: Label 'query($topics: [WebhookSubscriptionTopic!], $afterCursor: String) {webhookSubscriptions(first: 50, after: $afterCursor, topics : $topics, format : JSON){edges{node{id apiVersion{displayName supported} topic uri createdAt}} pageInfo{endCursor hasNextPage}}}', Locked = true;
    begin
        // Without topics the variable is left out, so Shopify applies no topic filter and returns every topic.
        if Topics.Count() > 0 then
            VariablesJson.Add('topics', TopicsToJsonArray(Topics));
        SpfyCommunicationHandler.AddGraphQLCursor(VariablesJson, Cursor);

        RequestJson.Add('query', QueryTok);
        RequestJson.Add('variables', VariablesJson);
        RequestJson.WriteTo(QueryStream);
    end;

    local procedure RemoveWebhookSubscriptionFromShopify(ShopifyStoreCode: Code[20]; WebhookID: Text[50]): Boolean
    var
        NcTask: Record "NPR Nc Task";
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
        QueryStream: OutStream;
        ResponseDataItemUserErrors: JsonToken;
        ShopifyResponse: JsonToken;
    begin
        NcTask."Store Code" := ShopifyStoreCode;
        NcTask."Data Output".CreateOutStream(QueryStream, TextEncoding::UTF8);
        ShopifyWebhookSubscriptionDeleteQuery(WebhookID, QueryStream);
        if not GetGraphQLClient().ExecuteRequest(NcTask, true, ShopifyResponse) then
            exit(false);
        if SpfyCommunicationHandler.UserErrorsExistInGraphQLResponse(ShopifyResponse, ResponseDataItemUserErrors) then begin
            if ThrowFirstUserError(ResponseDataItemUserErrors) then;
            exit(false);
        end;
        exit(true);
    end;

    local procedure ChangeAddressInShopify(ShopifyStoreCode: Code[20]; WebhookID: Text[50]; NotificationUrl: Text): Boolean
    var
        NcTask: Record "NPR Nc Task";
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
        QueryStream: OutStream;
        ResponseDataItemUserErrors: JsonToken;
        ShopifyResponse: JsonToken;
    begin
        NcTask."Store Code" := ShopifyStoreCode;
        NcTask."Data Output".CreateOutStream(QueryStream, TextEncoding::UTF8);
        ShopifyWebhookSubscriptionUpdateQuery(WebhookID, NotificationUrl, QueryStream);
        if not GetGraphQLClient().ExecuteRequest(NcTask, true, ShopifyResponse) then
            exit(false);
        if SpfyCommunicationHandler.UserErrorsExistInGraphQLResponse(ShopifyResponse, ResponseDataItemUserErrors) then begin
            if ThrowFirstUserError(ResponseDataItemUserErrors) then;
            exit(false);
        end;
        exit(true);
    end;

    local procedure ShopifyWebhookSubscriptionUpdateQuery(WebhookID: Text[50]; NotificationUrl: Text; var QueryStream: OutStream)
    var
        RequestJson: JsonObject;
        VariablesJson: JsonObject;
        WebhookSubscriptionDetails: JsonObject;
        QueryTok: Label 'mutation UpdateWebhookSubscription($id: ID!, $webhookSubscription: WebhookSubscriptionInput!) {webhookSubscriptionUpdate(id: $id, webhookSubscription: $webhookSubscription) {webhookSubscription{id topic includeFields uri} userErrors{field message}}}', Locked = true;
    begin
        // Only the address is sent, so the fields and the format of the subscription stay as they are.
        WebhookSubscriptionDetails.Add('uri', NotificationUrl);
        VariablesJson.Add('id', StrSubstNo('gid://shopify/WebhookSubscription/%1', WebhookID));
        VariablesJson.Add('webhookSubscription', WebhookSubscriptionDetails);

        RequestJson.Add('query', QueryTok);
        RequestJson.Add('variables', VariablesJson);
        RequestJson.WriteTo(QueryStream);
    end;

    local procedure ShopifyWebhookSubscriptionDeleteQuery(WebhookID: Text[50]; var QueryStream: OutStream)
    var
        RequestJson: JsonObject;
        VariablesJson: JsonObject;
        QueryTok: Label 'mutation webhookSubscriptionDelete($id: ID!) {webhookSubscriptionDelete(id: $id) {deletedWebhookSubscriptionId userErrors{field message}}}', Locked = true;
    begin
        VariablesJson.Add('id', StrSubstNo('gid://shopify/WebhookSubscription/%1', WebhookID));

        RequestJson.Add('query', QueryTok);
        RequestJson.Add('variables', VariablesJson);
        RequestJson.WriteTo(QueryStream);
    end;

    local procedure TopicsToJsonArray(Topics: List of [Enum "NPR Spfy Webhook Topic"]): JsonArray
    var
        Topic: Enum "NPR Spfy Webhook Topic";
        TopicsJsonArray: JsonArray;
    begin
        TopicsJsonArray.ReadFrom('[]');
        foreach Topic in Topics do
            TopicsJsonArray.Add(SpfyWebhookTopicName(Topic, true));
        exit(TopicsJsonArray);
    end;

    local procedure IncludeFieldsToJsonArray(IncludeFields: List of [Text]): JsonArray
    var
        FieldName: Text;
        IncludeFieldsJsonArray: JsonArray;
    begin
        IncludeFieldsJsonArray.ReadFrom('[]');
        foreach FieldName in IncludeFields do
            if FieldName <> '' then
                IncludeFieldsJsonArray.Add(FieldName);
        exit(IncludeFieldsJsonArray);
    end;

    [TryFunction]
    local procedure ThrowFirstUserError(ResponseDataItemUserErrors: JsonToken)
    var
        JsonHelper: Codeunit "NPR Json Helper";
        UserError: JsonToken;
        ErrorMessage: Text;
        UnknownErr: Label 'An unknown error occurred while processing the Shopify request.';
    begin
        foreach UserError in ResponseDataItemUserErrors.AsArray() do begin
            ErrorMessage := JsonHelper.GetJText(UserError, 'message', false);
            if ErrorMessage <> '' then
                Error(ErrorMessage);
        end;
        Error(UnknownErr);
    end;

    local procedure RegisterWebhookAtShopify(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; IncludeFields: List of [Text]; NotificationUrl: Text): Integer
    var
        NcTask: Record "NPR Nc Task";
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        ResponseDataItemUserErrors: JsonToken;
        ShopifyResponse: JsonToken;
        ShopifyWebhook: JsonToken;
        QueryStream: OutStream;
        ApiVersion: Text[10];
        RegisteredUrl: Text;
        SpfyWebhookId: Text[50];
    begin
        NcTask."Store Code" := ShopifyStoreCode;
        NcTask."Data Output".CreateOutStream(QueryStream, TextEncoding::UTF8);
        ShopifyWebhookSubscriptionCreateQuery(Topic, IncludeFields, NotificationUrl, QueryStream);
        if not GetGraphQLClient().ExecuteRequest(NcTask, true, ShopifyResponse) then
            exit(0);
        if SpfyCommunicationHandler.UserErrorsExistInGraphQLResponse(ShopifyResponse, ResponseDataItemUserErrors) then begin
            if ThrowFirstUserError(ResponseDataItemUserErrors) then;
            exit(0);
        end;

        ShopifyWebhook := JsonHelper.GetJsonToken(ShopifyResponse, 'data.webhookSubscriptionCreate.webhookSubscription');
#pragma warning disable AA0139
        SpfyWebhookId := SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(ShopifyWebhook, 'id', true), '/');
        ApiVersion := JsonHelper.GetJText(ShopifyWebhook, 'apiVersion.displayName', MaxStrLen(ApiVersion), false);
#pragma warning restore AA0139
        RegisteredUrl := JsonHelper.GetJText(ShopifyWebhook, 'uri', false);
        exit(CreateWebhookSubscription(SpfyWebhookId, ApiVersion, ShopifyStoreCode, Topic, RegisteredUrl));
    end;

    local procedure ShopifyWebhookSubscriptionCreateQuery(Topic: Enum "NPR Spfy Webhook Topic"; IncludeFields: List of [Text]; NotificationUrl: Text; var QueryStream: OutStream)
    var
        RequestJson: JsonObject;
        VariablesJson: JsonObject;
        WebhookSubscriptionDetails: JsonObject;
        QueryTok: Label 'mutation CreateWebhookSubscription($topic: WebhookSubscriptionTopic!, $webhookSubscription: WebhookSubscriptionInput!) {webhookSubscriptionCreate(topic: $topic, webhookSubscription: $webhookSubscription) {webhookSubscription{id topic includeFields uri apiVersion{displayName supported}} userErrors{field message}}}', Locked = true;
    begin
        WebhookSubscriptionDetails.Add('format', 'JSON');
        WebhookSubscriptionDetails.Add('uri', NotificationUrl);
        if IncludeFields.Count > 0 then
            WebhookSubscriptionDetails.Add('includeFields', IncludeFieldsToJsonArray(IncludeFields));
        VariablesJson.Add('topic', SpfyWebhookTopicName(Topic, true));
        VariablesJson.Add('webhookSubscription', WebhookSubscriptionDetails);

        RequestJson.Add('query', QueryTok);
        RequestJson.Add('variables', VariablesJson);
        RequestJson.WriteTo(QueryStream);
    end;

    local procedure FilterWebhookSubscription(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; var SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription")
    begin
        SpfyWebhookSubscription.SetRange("Store Code", ShopifyStoreCode);
        SpfyWebhookSubscription.SetRange(Topic, Topic);
    end;

    local procedure CreateWebhookSubscription(SpfyWebhookId: Text[50]; ApiVersion: Text[10]; ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; NotificationUrl: Text): Integer
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        SpfyWebhookSubscription.Init();
        SpfyWebhookSubscription."Entry No." := 0;
        SpfyWebhookSubscription."Webhook ID" := SpfyWebhookId;
        SpfyWebhookSubscription.Topic := Topic;
        SpfyWebhookSubscription."Store Code" := ShopifyStoreCode;
        SpfyWebhookSubscription."Api Version" := ApiVersion;
        SpfyWebhookSubscription.Address := CopyStr(NotificationUrl, 1, MaxStrLen(SpfyWebhookSubscription.Address));
        SpfyWebhookSubscription.Insert();

        exit(SpfyWebhookSubscription."Entry No.");
    end;

    local procedure SpfyWebhookTopicName(Topic: Enum "NPR Spfy Webhook Topic"; GraphQLName: Boolean) Result: Text
    var
        SpfyIntegrationEvents: Codeunit "NPR Spfy Integration Events";
    begin
        SpfyIntegrationEvents.OnSpfyWebhookTopicName(Topic, GraphQLName, Result);
        if Result <> '' then
            exit;

        if GraphQLName then
            case Topic of
                Topic::"products/create":
                    Result := 'PRODUCTS_CREATE';
                Topic::"products/delete":
                    Result := 'PRODUCTS_DELETE';
                Topic::"products/update":
                    Result := 'PRODUCTS_UPDATE';
                Topic::"customers/create":
                    Result := 'CUSTOMERS_CREATE';
                Topic::"customers/delete":
                    Result := 'CUSTOMERS_DELETE';
                Topic::"customers/update":
                    Result := 'CUSTOMERS_UPDATE';
            end;
        if Result <> '' then
            exit;

        Topic.Names().Get(Topic.Ordinals().IndexOf(Topic.AsInteger()), Result);
    end;

    /// <summary>
    /// The address Shopify delivers the store's notifications for this company to. The Shopify webhook service gives it, and gives the same address every time.
    /// When the service cannot be asked, or cannot pass a test notification on to this company, the address of the Azure Function is used, so that a webhook can still be turned on;
    /// the subscription is moved to the service later.
    /// The Azure Function serves Business Central online only and checks no signature, so a Business Central server and a store with the signature check on get an address
    /// from the service or none. So does a sandbox that the Azure Function cannot sign in to: nothing would arrive through its address.
    /// A sandbox that waits for the Entra app of the service gets no address at all: a webhook that is turned on there would add one more subscription to the Azure Function,
    /// so the user is told to register the app first.
    /// Neither does a user of a sandbox who cannot read which Entra apps are registered in it: whether anything can deliver there is not known.
    /// </summary>
    local procedure GetNotificationUrl(ShopifyStoreCode: Code[20]) NotificationUrl: Text
    var
        ServiceErrorText: Text;
        SignatureCheck: Boolean;
    begin
        EnsureCurrentDestination();
        if _WebhookWorker.CannotTellRegisteredApps() then
            Error(_WebhookWorker.AppsNotReadableErrorText());
        if _WebhookWorker.WaitsForHandlerApp() then
            Error(_WebhookWorker.HandlerAppMissingErrorText());
        if _WebhookWorker.IsOnPrem() or _WebhookWorker.IsAvailable() then begin
            SignatureCheck := SignatureCheckIsOn(ShopifyStoreCode);
            if TryGetServiceUrl(ShopifyStoreCode, SignatureCheck, NotificationUrl, ServiceErrorText) then
                if TryConfirmDelivery(NotificationUrl, SignatureCheck, ServiceErrorText) then
                    exit(NotificationUrl);
            if _WebhookWorker.IsOnPrem() or SignatureCheck or not _WebhookWorker.FunctionCanDeliver() then
                Error(ServiceErrorText);
        end;
        if TryGetFunctionNotificationUrl(NotificationUrl) then
            exit(NotificationUrl);
        if ServiceErrorText <> '' then
            Error(ServiceErrorText);
        Error(GetLastErrorText());
    end;

    [TryFunction]
    [NonDebuggable]
    local procedure TryGetFunctionNotificationUrl(var NotificationUrl: Text)
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
        KeyNameLbl: Label 'NPShopifyAFCode', Locked = True;
        SaasNotificationUrlTok: Label 'https://npshopifywebhook.azurewebsites.net/api/ShopifyCloud/%1/%2?code=%3&CompanyName=%4', Locked = true,
                                Comment = '%1 - Tenant ID, %2 - Environment, %3 - Azure function authentication code, %4 - Company name';
    begin
        NotificationUrl :=
            StrSubstNo(SaasNotificationUrlTok,
                _CurrentTenantId,
                _CurrentEnvironmentName,
                AzureKeyVaultMgt.GetAzureKeyVaultSecret(KeyNameLbl),
                UrlEncode(_CurrentCompanyName));
    end;

    /// <summary>
    /// Reads the tenant, environment and company that an address of the Azure Function delivers to.
    /// Returns false for any other address, also for one of the Shopify webhook service: see ResolveDestination().
    /// </summary>
    internal procedure ParseNotificationUrl(NotificationUrl: Text; var TenantId: Text; var EnvironmentName: Text; var DestinationCompanyName: Text): Boolean
    var
        TypeHelper: Codeunit "Type Helper";
        PathSegments: List of [Text];
        QueryParameter: Text;
        PathPart: Text;
        QueryPart: Text;
        Position: Integer;
        NotificationUrlPathTok: Label '/api/ShopifyCloud/', Locked = true;
        CompanyNameParamTok: Label 'companyname=', Locked = true;
    begin
        TenantId := '';
        EnvironmentName := '';
        DestinationCompanyName := '';
        Position := LowerCase(NotificationUrl).IndexOf(LowerCase(NotificationUrlPathTok));
        if Position = 0 then
            exit(false);
        SplitUrl(CopyStr(NotificationUrl, Position + StrLen(NotificationUrlPathTok)), PathPart, QueryPart);
        PathSegments := PathPart.Split('/');
        if PathSegments.Count() < 2 then
            exit(false);
        TenantId := PathSegments.Get(1);
        EnvironmentName := PathSegments.Get(2);
        foreach QueryParameter in QueryPart.Split('&') do
            if LowerCase(QueryParameter).StartsWith(CompanyNameParamTok) then begin
                DestinationCompanyName := CopyStr(QueryParameter, StrLen(CompanyNameParamTok) + 1);
                TypeHelper.UrlDecode(DestinationCompanyName);
            end;
        exit((TenantId <> '') and (EnvironmentName <> '') and (DestinationCompanyName <> ''));
    end;

    /// <summary>
    /// Hides the part of a notification address that lets its holder deliver to this company, so the address can be shown to users:
    /// the key of the Azure Function ("code") and the sealed destination of the Shopify webhook service ("token").
    /// </summary>
    internal procedure MaskNotificationUrl(NotificationUrl: Text) MaskedUrl: Text
    var
        QueryParameter: Text;
        PathPart: Text;
        QueryPart: Text;
        Separator: Text;
        CodeParamTok: Label 'code=', Locked = true;
        MaskedCodeParamTok: Label 'code=***', Locked = true;
        TokenParamTok: Label 'token=', Locked = true;
        MaskedTokenParamTok: Label 'token=***', Locked = true;
    begin
        SplitUrl(NotificationUrl, PathPart, QueryPart);
        if QueryPart = '' then
            exit(NotificationUrl);
        MaskedUrl := PathPart;
        Separator := '?';
        foreach QueryParameter in QueryPart.Split('&') do begin
            case true of
                LowerCase(QueryParameter).StartsWith(CodeParamTok):
                    MaskedUrl += Separator + MaskedCodeParamTok;
                LowerCase(QueryParameter).StartsWith(TokenParamTok):
                    MaskedUrl += Separator + MaskedTokenParamTok;
                else
                    MaskedUrl += Separator + QueryParameter;
            end;
            Separator := '&';
        end;
    end;

    local procedure SplitUrl(Url: Text; var PathPart: Text; var QueryPart: Text)
    var
        Position: Integer;
    begin
        Position := Url.IndexOf('?');
        if Position = 0 then begin
            PathPart := Url;
            QueryPart := '';
            exit;
        end;
        PathPart := CopyStr(Url, 1, Position - 1);
        QueryPart := CopyStr(Url, Position + 1);
    end;

    /// <summary>Maps a GraphQL webhook topic (e.g. CUSTOMERS_UPDATE) to the topic enum. Returns false for topics the enum does not know.</summary>
    internal procedure FindTopicByGraphQLName(GraphQLTopicName: Text; var Topic: Enum "NPR Spfy Webhook Topic"): Boolean
    var
        CandidateTopic: Enum "NPR Spfy Webhook Topic";
        Ordinal: Integer;
    begin
        if GraphQLTopicName = '' then
            exit(false);
        foreach Ordinal in Enum::"NPR Spfy Webhook Topic".Ordinals() do begin
            CandidateTopic := Enum::"NPR Spfy Webhook Topic".FromInteger(Ordinal);
            if SpfyWebhookTopicName(CandidateTopic, true) = GraphQLTopicName then begin
                Topic := CandidateTopic;
                exit(true);
            end;
        end;
        exit(false);
    end;

    /// <summary>Topic as Shopify names it in notifications (e.g. customers/update).</summary>
    internal procedure TopicName(Topic: Enum "NPR Spfy Webhook Topic"): Text
    begin
        exit(SpfyWebhookTopicName(Topic, false));
    end;

    local procedure UrlEncode(Value: Text): Text
    var
        TypeHelper: Codeunit "Type Helper";
    begin
        exit(TypeHelper.UrlEncode(Value));
    end;

    local procedure RegisterShopifWebhookListenerWebservice()
    var
        TenantWebService: Record "Tenant Web Service";
        WebServiceManagement: Codeunit "Web Service Management";
    begin
        WebServiceManagement.CreateTenantWebService(TenantWebService."Object Type"::Codeunit, Codeunit::"NPR Spfy Webhook Webservice", ServiceNameTok, true);
    end;

    /// <summary>
    /// Publishes the web service that takes the notifications, and commits it, where it is not there yet: before the first webhook of a tenant,
    /// and on a Business Central server before the sign-in is set.
    /// The test notification that goes ahead of a new address arrives through this web service, in a session of its own, which only sees what is committed.
    /// </summary>
    local procedure PublishListenerWebserviceForTestNotification()
    var
        TenantWebService: Record "Tenant Web Service";
    begin
        if ShopifWebhookListenerWebserviceExists(TenantWebService) then
            if TenantWebService.Published then
                exit;
        RegisterShopifWebhookListenerWebservice();
        Commit();
    end;

    local procedure RemoveShopifWebhookListenerWebservice()
    var
        TenantWebService: Record "Tenant Web Service";
    begin
        if ShopifWebhookSubscriptionsExist() then
            exit;
        if ShopifWebhookListenerWebserviceExists(TenantWebService) then
            TenantWebService.Delete(true);
    end;

    local procedure ShopifWebhookSubscriptionsExist(): Boolean
    var
        Company: Record Company;
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        if not SpfyWebhookSubscription.IsEmpty() then
            exit(true);
        Company.SetFilter(Name, '<>%1', CopyStr(CompanyName(), 1, MaxStrLen(Company.Name)));
        if Company.Find('-') then
            repeat
                SpfyWebhookSubscription.ChangeCompany(Company.Name);
                if not SpfyWebhookSubscription.IsEmpty() then
                    exit(true);
            until Company.Next() = 0;
        exit(false);
    end;

    local procedure ShopifWebhookListenerWebserviceExists(var TenantWebService: Record "Tenant Web Service"): Boolean
    begin
        exit(TenantWebService.Get(TenantWebService."Object Type"::Codeunit, ServiceNameTok));
    end;
}
#endif