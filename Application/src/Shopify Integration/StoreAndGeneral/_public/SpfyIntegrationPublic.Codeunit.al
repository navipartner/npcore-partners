#if not BC17
codeunit 6184805 "NPR Spfy Integration Public"
{
    Access = Public;

    /// <summary>Fills an unposted Shopify gift card line for direct G/L posting from OnBeforeFillInSalesLine.</summary>
    /// <param name="ShopifyStoreCode">Store that owns the order.</param>
    /// <param name="OrderLine">Native Shopify gift card line.</param>
    /// <param name="FulfilledQty">Cumulative quantity fulfilled by Shopify.</param>
    /// <param name="ForPosting">Set when preparing the order for posting.</param>
    /// <param name="SalesHeader">Sales order being imported.</param>
    /// <param name="SalesLine">Line saved by the import after the subscriber sets Handled.</param>
    /// <param name="GLAccountNo">Sales account for the gift card.</param>
    procedure FillGiftCardSalesLine(ShopifyStoreCode: Code[20]; OrderLine: JsonToken; FulfilledQty: Decimal; ForPosting: Boolean; SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line"; GLAccountNo: Code[20])
    var
        DirectGiftCards: Codeunit "NPR Spfy Direct Gift Card Mgt.";
    begin
        DirectGiftCards.FillGiftCardSalesLine(ShopifyStoreCode, OrderLine, FulfilledQty, ForPosting, SalesHeader, SalesLine, GLAccountNo);
    end;

    /// <summary>Imports Shopify payments for a sales order, posting gift card redemptions directly to a G/L account.</summary>
    /// <param name="ShopifyStoreCode">Store that owns the order.</param>
    /// <param name="SalesHeader">Sales order linked to a Shopify order ID.</param>
    /// <param name="GiftCardAccountNo">G/L account required only for gift card redemptions.</param>
    procedure ImportOrderPayments(ShopifyStoreCode: Code[20]; SalesHeader: Record "Sales Header"; GiftCardAccountNo: Code[20])
    var
        CapturePayment: Codeunit "NPR Spfy Task Capture Payment";
    begin
        CapturePayment.ImportOrderPayments(ShopifyStoreCode, SalesHeader, GiftCardAccountNo);
    end;

    /// <summary>
    /// Returns whether the given Shopify integration area is enabled for the given store.
    /// Combines the store-level "Enabled" flag, the area-specific setup checkbox on the store
    /// card, and any extension veto raised via the SpfyIntegrationEvents.OnCheckIntegrationIsEnabled
    /// publisher.
    /// </summary>
    /// <param name="IntegrationArea">The area to query (Items, Inventory Levels, Item Prices, Sales Orders, Retail Vouchers, BC Customer Transactions, or " " meaning "any").</param>
    /// <param name="ShopifyStoreCode">Shopify store code to test. Blank string means "any store".</param>
    /// <returns>True if the area is enabled and not vetoed.</returns>
    procedure IsEnabled(IntegrationArea: Enum "NPR Spfy Integration Area"; ShopifyStoreCode: Code[20]): Boolean
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        exit(SpfyIntegrationMgt.IsEnabled(IntegrationArea, ShopifyStoreCode));
    end;

    /// <summary>
    /// Returns whether the given Shopify integration area is enabled for at least one configured store.
    /// Use this when scheduling or filtering decisions should run as long as any store would consume the
    /// output (e.g. data-log subscriptions, job-queue gating).
    /// </summary>
    /// <param name="IntegrationArea">The area to query.</param>
    /// <returns>True if at least one enabled store has the area enabled.</returns>
    procedure IsEnabledForAnyStore(IntegrationArea: Enum "NPR Spfy Integration Area"): Boolean
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        exit(SpfyIntegrationMgt.IsEnabledForAnyStore(IntegrationArea));
    end;

    /// <summary>
    /// Minimal sanity check that a phone number is in a shape Shopify will accept (E.164-style).
    /// Shopify rejects entire customer requests when the phone is malformed, so callers should
    /// skip the phone field rather than send a known-bad value.
    /// Rules enforced:
    ///   - must start with '+'
    ///   - after the '+', only digits and the separators ' ', '-', '(', ')' are allowed
    ///   - 7..15 digits in total after the '+'
    /// Intentionally not a full E.164 validator (which would require country-specific rules
    /// or an external service); catches the common formatting mistakes that Shopify rejects.
    /// </summary>
    procedure IsValidShopifyPhoneNo(PhoneNo: Text): Boolean
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        exit(SpfyIntegrationMgt.IsValidShopifyPhoneNo(PhoneNo));
    end;

    /// <summary>
    /// Reads the SKU from the given Shopify JSON node and resolves the BC Item Variant it points to.
    /// The SKU is read from the dotted path specified by SkuKeyPath (e.g. 'sku', 'variant.sku', or
    /// 'lineItems.edges[0].node.sku') and looked up case-insensitively against Item.No. and
    /// Item Variant.Code.
    /// </summary>
    /// <param name="ShopifyJToken">JSON token containing the SKU.</param>
    /// <param name="SkuKeyPath">Dotted path inside ShopifyJToken that yields the SKU.</param>
    /// <param name="ItemVariant">Resolved Item Variant. Untouched when the lookup fails.</param>
    /// <param name="Sku">Out: the uppercased SKU that was looked up.</param>
    /// <returns>True if the SKU resolved to a BC Item Variant.</returns>
    [Obsolete('This method does not pass the Shopify store code to the underlying item lookup. Use ParseItem(ShopifyStoreCode, ShopifyJToken, SkuKeyPath, ItemVariant, Sku) instead.', '2026-07-01')]
    procedure ParseItem(ShopifyJToken: JsonToken; SkuKeyPath: Text; var ItemVariant: Record "Item Variant"; var Sku: Text): Boolean
    var
        SpfyItemMgt: Codeunit "NPR Spfy Item Mgt.";
    begin
        exit(SpfyItemMgt.ParseItem('', ShopifyJToken, SkuKeyPath, ItemVariant, Sku));
    end;

    /// <summary>
    /// Reads the SKU from the given Shopify JSON node and resolves the BC Item Variant it points to.
    /// The SKU is read from the dotted path specified by SkuKeyPath (e.g. 'sku', 'variant.sku', or
    /// 'lineItems.edges[0].node.sku') and looked up case-insensitively against Item.No. and
    /// Item Variant.Code.
    /// </summary>
    /// <param name="ShopifyStoreCode">The code of the Shopify store as registered in Business Central.</param>
    /// <param name="ShopifyJToken">JSON token containing the SKU.</param>
    /// <param name="SkuKeyPath">Dotted path inside ShopifyJToken that yields the SKU.</param>
    /// <param name="ItemVariant">Resolved Item Variant. Untouched when the lookup fails.</param>
    /// <param name="Sku">Out: the uppercased SKU that was looked up.</param>
    /// <returns>True if the SKU resolved to a BC Item Variant.</returns>
    procedure ParseItem(ShopifyStoreCode: Code[20]; ShopifyJToken: JsonToken; SkuKeyPath: Text; var ItemVariant: Record "Item Variant"; var Sku: Text): Boolean
    var
        SpfyItemMgt: Codeunit "NPR Spfy Item Mgt.";
    begin
        exit(SpfyItemMgt.ParseItem(ShopifyStoreCode, ShopifyJToken, SkuKeyPath, ItemVariant, Sku));
    end;

    /// <summary>
    /// Returns the URL of the linked Shopify product's primary image, or '' if no image is available.
    /// Internally queries Shopify via GraphQL using the Product GID assigned to the Store-Item Link.
    /// Returns '' immediately when no Shopify Product ID has been assigned to the link record.
    /// </summary>
    /// <param name="SpfyStoreItemLink">The Store-Item Link record identifying which Shopify product to fetch the image for.</param>
    /// <returns>The first image URL from Shopify, or '' if there is none.</returns>
    procedure GetShopifyPictureUrl(SpfyStoreItemLink: Record "NPR Spfy Store-Item Link"): Text
    var
        SpfyItemMgt: Codeunit "NPR Spfy Item Mgt.";
    begin
        exit(SpfyItemMgt.GetShopifyPictureUrl(SpfyStoreItemLink));
    end;

    /// <summary>
    /// Sends a pre-built Shopify GraphQL request and parses the response.
    /// The request payload must already be written to NcTask."Data Output" (use
    /// CreateGraphQLRequestWithOrderIdFilter or build the payload directly). NcTask."Store Code"
    /// must be set so the handler can resolve credentials and endpoints. The HTTP response is
    /// stored on NcTask.Response and parsed into ShopifyResponse for the caller.
    /// </summary>
    /// <param name="NcTask">NC task carrying the request payload, store code, and target for the response.</param>
    /// <param name="CheckIntegrationIsEnabled">When true, the call exits early if integration is disabled for the store.</param>
    /// <param name="ShopifyResponse">Out: the parsed JSON response.</param>
    /// <returns>True on a successful HTTP exchange. False on transport failure or when integration was disabled; call GetLastErrorText for details.</returns>
    [Obsolete('Replaced by the NPR Spfy Task-typed overload; the NaviConnect-typed API is deleted at the NC phase-out.', '2026-09-02')]
    procedure ExecuteShopifyGraphQLRequest(var NcTask: Record "NPR Nc Task"; CheckIntegrationIsEnabled: Boolean; var ShopifyResponse: JsonToken) Success: Boolean
    var
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
    begin
        Success := SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(NcTask, CheckIntegrationIsEnabled, ShopifyResponse);
    end;

    /// <summary>
    /// [Obsolete] Fetches the legacy REST fulfillment_orders payload for a Shopify order.
    /// Use CreateGraphQLRequestWithOrderIdFilter + ExecuteShopifyGraphQLRequest with a fulfillmentOrders
    /// GraphQL query instead — the REST endpoint will be removed by Shopify in a future API version.
    /// </summary>
    /// <param name="ShopifyStoreCode">Shopify store code used to resolve credentials.</param>
    /// <param name="ShopifyOrderID">Numeric Shopify Order ID (no GID prefix).</param>
    /// <param name="ShopifyResponse">Out: parsed JSON response from the REST endpoint.</param>
    [Obsolete('This method uses deprecated Shopify REST fulfillment endpoints. Use CreateGraphQLRequestWithOrderIdFilter and ExecuteShopifyGraphQLRequest instead.', '2026-01-15')]
    procedure GetShopifyOrderFulfillmentOrders(ShopifyStoreCode: Code[20]; ShopifyOrderID: Text[30]; var ShopifyResponse: JsonToken)
    var
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
    begin
        SpfyCommunicationHandler.GetShopifyOrderFulfillmentOrders(ShopifyStoreCode, ShopifyOrderID, ShopifyResponse);
    end;

    /// <summary>
    /// Sets the "Allow Backorder" flag on the NPR Spfy Item Variant Modif. record that overrides the
    /// inventory policy for a specific (Item, Variant, Store) tuple. When true, the inventory level
    /// sync will mark the variant as available even when on-hand quantity is zero.
    /// Creates the modifier record on demand when needed; deletes it when Allow=false would mean
    /// "no override" and no other fields are set.
    /// </summary>
    /// <param name="ItemNo">BC Item No.</param>
    /// <param name="VariantCode">Variant Code; blank for the base item.</param>
    /// <param name="ShopifyStoreCode">Target Shopify store.</param>
    /// <param name="Allow">True to enable backorder for this variant in this store.</param>
    /// <param name="DisableDataLog">When true, the Modify is wrapped in DisableDataLog so the change does not schedule an inventory NcTask.</param>
    procedure SetAllowBackorder(ItemNo: Code[20]; VariantCode: Code[10]; ShopifyStoreCode: Code[20]; Allow: Boolean; DisableDataLog: Boolean)
    var
        SpfyItemVariantModifMgt: Codeunit "NPR Spfy ItemVariantModif Mgt.";
    begin
        SpfyItemVariantModifMgt.SetAllowBackorder(ItemNo, VariantCode, ShopifyStoreCode, Allow, DisableDataLog);
    end;

    /// <summary>
    /// Builds a Shopify GraphQL request for queries filtered by a specific Order GID (e.g. gid://shopify/Order/...).
    /// The generated request payload is written to NcTask."Data Output" and can be executed using the Shopify
    /// GraphQL communication handler.
    /// </summary>
    /// <param name="NcTask">NC task record used to store the generated GraphQL request payload.</param>
    /// <param name="endCursor">Paging cursor (endCursor) from the previous page; leave empty if this is the first page.</param>
    /// <param name="ShopifyStoreCode">Shopify store code used to resolve credentials and endpoints.</param>
    /// <param name="RequestQueryString">GraphQL query text.</param>
    /// <param name="OrderGID">Shopify GraphQL global ID (e.g. gid://shopify/Order/...).</param>
    /// <param name="IncludeCursor">Specifies whether the paging cursor should be included in the request as Header-level queries do not support pagination parameters.</param>
    [Obsolete('Replaced by the NPR Spfy Task-typed overload; the NaviConnect-typed API is deleted at the NC phase-out.', '2026-09-02')]
    procedure CreateGraphQLRequestWithOrderIdFilter(var NcTask: Record "NPR Nc Task"; endCursor: Text; ShopifyStoreCode: Code[20]; RequestQueryString: Text; OrderGID: Text; IncludeCursor: Boolean)
    var
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
    begin
        SpfyCommunicationHandler.CreateGraphQLRequestWithOrderIdFilter(NcTask, endCursor, ShopifyStoreCode, RequestQueryString, OrderGID, IncludeCursor);
    end;

    /// <summary>
    /// Registers or removes a Shopify webhook subscription for the given topic at the given store.
    /// On Enable=true, the subscription is created at Shopify (replacing any existing one for the same
    /// topic), the BC webservice that receives webhook callbacks is registered, and the webhook-processing
    /// job queue entry is ensured. On Enable=false, the subscription is removed from Shopify, the
    /// webservice is unregistered if no other subscriptions remain, and the JQ entry is cancelled.
    /// The call commits. On Enable=true it can also commit before the subscription is created: when the
    /// webservice does not exist yet, it is published and committed first, because a test notification is sent
    /// to the new address before Shopify gets it. What the caller wrote before the call is then committed even
    /// when the subscription cannot be created, so call this before you write anything of your own.
    /// An error is raised when the webhook cannot be turned on (no webhook address can be had, the test
    /// notification does not get through, or the webhook handler app is not registered in a sandbox), and when
    /// it cannot be turned off because the Shopify webhook service cannot say where the existing subscriptions deliver to.
    /// </summary>
    /// <param name="ShopifyStoreCode">Shopify store at which to register/remove the subscription.</param>
    /// <param name="Topic">The webhook topic (e.g. orders/create, customers/update).</param>
    /// <param name="IncludeFields">List of payload fields to include in webhook notifications. Pass an empty list for the full payload.</param>
    /// <param name="Enable">True to register, false to remove.</param>
    /// <returns>The entry number of the resulting NPR Spfy Webhook Subscription row; 0 if no subscription remains.</returns>
    procedure ToggleWebhook(ShopifyStoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; IncludeFields: List of [Text]; Enable: Boolean) WebhookSubscrEntryNo: Integer
    var
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        WebhookSubscrEntryNo := SpfyWebhookMgt.ToggleWebhook(ShopifyStoreCode, Topic, IncludeFields, Enable);
    end;

    /// <summary>
    /// Claims a Shopify task that is part of a batch group handed to a subscriber of
    /// SpfyIntegrationEvents.OnBeforeDispatchShopifyTask, marking it In Flight so the standard engine
    /// does not send it again. Pass the row exactly as read from the work list: the claim is written on the
    /// stored task and reads Entry No., Type, Data Output and Last Processing Started at from the passed row.
    /// The passed row itself is not written back, so it still carries the work-list values after the call.
    /// </summary>
    /// <param name="SpfyTask">The task row to claim.</param>
    /// <returns>True if this session now owns the task; false if another session claimed it first.</returns>
    procedure ClaimShopifyTaskForBatch(var SpfyTask: Record "NPR Spfy Task"): Boolean
    var
        SpfyTaskQueue: Codeunit "NPR Spfy Task Queue";
    begin
        exit(SpfyTaskQueue.ClaimForBatch(SpfyTask));
    end;

    /// <summary>
    /// Completes a task previously claimed with ClaimShopifyTaskForBatch, recording the Shopify response
    /// and either finishing the task or charging it a failed attempt (retry/quarantine handled by the engine).
    /// </summary>
    /// <param name="SpfyTaskEntryNo">Entry No. of the claimed task.</param>
    /// <param name="ResponseJson">The Shopify response to store on the task. May be uninitialized when Success is false.</param>
    /// <param name="Success">True to complete the task; false to record a failed attempt.</param>
    /// <param name="ErrorText">Diagnostic stored on the task whenever it is non-empty, whatever Success says.</param>
    /// <returns>True if the task was completed or failed as requested; false if it was not claimed by this session.</returns>
    procedure CompleteShopifyTaskFromBatch(SpfyTaskEntryNo: BigInteger; ResponseJson: JsonToken; Success: Boolean; ErrorText: Text): Boolean
    var
        CompletedSpfyTask: Record "NPR Spfy Task";
        SpfyTaskQueue: Codeunit "NPR Spfy Task Queue";
        FailedWithoutErrorLbl: Label 'The subscriber extension failed the task without a diagnostic.';
        NoResponseLbl: Label 'The task was completed by a subscriber extension without a Shopify response.';
    begin
        // The response is only written from the token when no error text is given, and writing an uninitialized token errors.
        if ErrorText = '' then
            if not Success then
                ErrorText := FailedWithoutErrorLbl
            else
                if not (ResponseJson.IsObject() or ResponseJson.IsArray() or ResponseJson.IsValue()) then
                    ErrorText := NoResponseLbl;
        if not SpfyTaskQueue.CompleteFromBatch(SpfyTaskEntryNo, ResponseJson, Success, ErrorText, CompletedSpfyTask) then
            exit(false);
        // The outcome of a row the subscriber has already sent must survive a later failure of the same group.
        Commit();
        exit(true);
    end;

    /// <summary>
    /// Enqueues a Shopify task for the given source record.
    /// </summary>
    /// <param name="ShopifyStoreCode">Target Shopify store.</param>
    /// <param name="SourceRecordID">Record ID of the source record the task is about. The record may already be deleted.</param>
    /// <param name="RecordValue">Dedup discriminator for the source record (e.g. the key value the send codeunit needs).</param>
    /// <param name="TaskType">Insert, Modify or Delete.</param>
    /// <param name="NotBeforeDateTime">Earliest send time; pass 0DT to send at the next processing cycle.</param>
    /// <param name="ReuseExistingDelayed">True to merge into an existing future-scheduled task for the same record; false to always create a new row, subject only to ordinary dedup.</param>
    /// <param name="SpfyTaskEntryNo">Out: Entry No. of the task that now covers the request, whether newly created or reused.</param>
    /// <returns>True when a task row now exists for the request; false when nothing was enqueued. False also when the
    /// Shopify task list is not the active send queue in this environment.</returns>
    procedure EnqueueShopifyTask(ShopifyStoreCode: Code[20]; SourceRecordID: RecordId; RecordValue: Text[50]; TaskType: Enum "NPR Spfy Task Op"; NotBeforeDateTime: DateTime; ReuseExistingDelayed: Boolean; var SpfyTaskEntryNo: BigInteger): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyTask: Record "NPR Spfy Task";
        SpfyTaskListFeature: Codeunit "NPR Spfy Task List Feature";
        SpfyTaskQueue: Codeunit "NPR Spfy Task Queue";
        ReuseDelayed: Enum "NPR Spfy Reuse Delayed NC Task";
        SourceRecRef: RecordRef;
    begin
        Clear(SpfyTaskEntryNo);
        if not ShopifyStore.Get(ShopifyStoreCode) then
            exit(false);
        // An environment still sending through NaviConnect would strand the row: nothing drains this queue there.
        if not SpfyTaskListFeature.IsFeatureEnabled() then
            exit(false);
        // TableNo() raises on a blank RecordId, so the emptiness test has to come first for this facade to stay defensive.
        if Format(SourceRecordID) = '' then
            exit(false);
        // Only the table number of the source is used: the request may well be about a record that is already gone.
        SourceRecRef.Open(SourceRecordID.TableNo());
        if ReuseExistingDelayed then
            ReuseDelayed := ReuseDelayed::Later
        else
            ReuseDelayed := ReuseDelayed::No;
        // The queue reports an insert, not coverage: it returns false when it hands back a task it reused instead.
        SpfyTaskQueue.Enqueue(
            ShopifyStoreCode, SourceRecRef, SourceRecordID, RecordValue, TaskType, 0DT, NotBeforeDateTime, ReuseDelayed, 0DT, SpfyTask);
        SpfyTaskEntryNo := SpfyTask."Entry No.";
        exit(SpfyTaskEntryNo <> 0);
    end;

    /// <summary>
    /// Cancels a Shopify task that has not been sent yet.
    /// </summary>
    /// <param name="SpfyTaskEntryNo">Entry No. of the task to cancel.</param>
    /// <param name="CancellationReasonTxt">Reason recorded on the cancelled task.</param>
    /// <returns>True if the task was cancelled; false if it no longer exists, is currently In Flight, or has already been
    /// completed. A quarantined task is still cancellable, even though its last attempt may have reached Shopify.</returns>
    procedure CancelShopifyTask(SpfyTaskEntryNo: BigInteger; CancellationReasonTxt: Text): Boolean
    var
        SpfyTaskQueue: Codeunit "NPR Spfy Task Queue";
    begin
        exit(SpfyTaskQueue.CancelUnsentTask(SpfyTaskEntryNo, CancellationReasonTxt));
    end;

    /// <summary>
    /// Sends a pre-built Shopify GraphQL request carried by a Shopify task and parses the response.
    /// The request payload must already be written to SpfyTask."Data Output" (use
    /// CreateGraphQLRequestWithOrderIdFilter or build the payload directly). SpfyTask."Store Code"
    /// must be set so the handler can resolve credentials and endpoints. The HTTP response is
    /// stored on SpfyTask.Response and parsed into ShopifyResponse for the caller.
    /// </summary>
    /// <param name="SpfyTask">Shopify task carrying the request payload, store code, and target for the response.</param>
    /// <param name="CheckIntegrationIsEnabled">When true, the call exits early if integration is disabled for the store.</param>
    /// <param name="ShopifyResponse">Out: the parsed JSON response.</param>
    /// <returns>True on a successful HTTP exchange. False on transport failure or when integration was disabled; call GetLastErrorText for details.</returns>
    procedure ExecuteShopifyGraphQLRequest(var SpfyTask: Record "NPR Spfy Task"; CheckIntegrationIsEnabled: Boolean; var ShopifyResponse: JsonToken): Boolean
    var
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
    begin
        exit(SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(SpfyTask, CheckIntegrationIsEnabled, ShopifyResponse));
    end;

    /// <summary>
    /// Builds a Shopify GraphQL request for queries filtered by a specific Order GID (e.g. gid://shopify/Order/...).
    /// The generated request payload is written to SpfyTask."Data Output" and can be executed using
    /// ExecuteShopifyGraphQLRequest.
    /// </summary>
    /// <param name="SpfyTask">Shopify task record used to store the generated GraphQL request payload.</param>
    /// <param name="endCursor">Paging cursor (endCursor) from the previous page; leave empty if this is the first page.</param>
    /// <param name="ShopifyStoreCode">Shopify store code used to resolve credentials and endpoints.</param>
    /// <param name="RequestQueryString">GraphQL query text.</param>
    /// <param name="OrderGID">Shopify GraphQL global ID (e.g. gid://shopify/Order/...).</param>
    /// <param name="IncludeCursor">Specifies whether the paging cursor should be included in the request as Header-level queries do not support pagination parameters.</param>
    procedure CreateGraphQLRequestWithOrderIdFilter(var SpfyTask: Record "NPR Spfy Task"; endCursor: Text; ShopifyStoreCode: Code[20]; RequestQueryString: Text; OrderGID: Text; IncludeCursor: Boolean)
    var
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
    begin
        SpfyCommunicationHandler.CreateGraphQLRequestWithOrderIdFilter(SpfyTask, endCursor, ShopifyStoreCode, RequestQueryString, OrderGID, IncludeCursor);
    end;
}
#endif
