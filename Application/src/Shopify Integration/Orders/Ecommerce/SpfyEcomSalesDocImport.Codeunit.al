#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248587 "NPR Spfy Ecom Sales Doc Import"
{
    Access = Internal;
    TableNo = "NPR Spfy Event Log Entry";

    trigger OnRun()
    var
        CompletionNote: Text;
        ReturnOrderEntryErr: Label 'A %1 log entry reached the order importer, but returns and refunds are imported by the refund engine. This is a programming bug.', Locked = true;
    begin
        if Rec.IsRefundEngineEntry() then
            Error(ReturnOrderEntryErr, Format(Rec."Document Type"));
        Rec.ReadIsolation := IsolationLevel::UpdLock;
        Rec.Get(Rec."Entry No.");
        if Rec."Processing Status" in [Rec."Processing Status"::Processed, Rec."Processing Status"::"Nothing to Credit"] then
            exit;
        if Rec.Postponed then begin
            Rec.Postponed := false;
            Rec.Modify();
            // Committed now, or a failure later in this run would roll it back and be recorded as the earlier postponement.
            Commit();
            Rec.Get(Rec."Entry No.");
        end;
        ClearLastError();
        if _SpfyEcomSalesDocPrcssr.MarkProcessedIfDocumentAlreadyExists(Rec) then
            exit;
        CompletionNote := Process(Rec);
        Rec.Get(Rec."Entry No.");
        if CompletionNote <> '' then begin
            _SpfyEcomSalesDocPrcssr.CheckNoSalesDocumentOutsideEcommerceFlow(Rec);
            _SpfyEcomSalesDocPrcssr.MarkProcessedWithNote(Rec, CompletionNote);
        end else
            _SpfyEcomSalesDocPrcssr.HandleShopifyLog(true, GetLastErrorText(), Rec);
    end;

    /// <summary>
    /// Returns a note when the entry is done without anything having been imported, so the entry can say why.
    /// </summary>
    local procedure Process(var LogEntry: Record "NPR Spfy Event Log Entry") CompletionNote: Text
    begin
        case LogEntry."Document Status" of
            LogEntry."Document Status"::Open:
                CompletionNote := ProcessOpenLogEntry(LogEntry);
            LogEntry."Document Status"::Closed:
                CompletionNote := ProcessClosedLogEntry(LogEntry);
            LogEntry."Document Status"::Cancelled:
                CompletionNote := ProcessCancelledLogEntry(LogEntry);
        end;
    end;

    local procedure ProcessOpenLogEntry(var LogEntry: Record "NPR Spfy Event Log Entry"): Text
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderCancelCheck: Codeunit "NPR Spfy Order Cancel Check";
    begin
        if _SpfyEcomSalesDocPrcssr.EcommerceDocAlreadyProcessed(LogEntry, EcomSalesHeader, true) then
            exit;
        if OrderIsCancelledInShopify(LogEntry) then
            exit(SpfyOrderCancelCheck.NoDocumentCreatedMsg());
        CreateDocument(LogEntry, FulfillmentCache);
    end;

    local procedure ProcessClosedLogEntry(var LogEntry: Record "NPR Spfy Event Log Entry"): Text
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderCancelCheck: Codeunit "NPR Spfy Order Cancel Check";
        UnprocessedEntriesErr: Label 'Processing is postponed until all related event log entries are completed.';
        DelayProcessingErr: Label 'Processing is postponed because dependent Ecommerce processes are still running.';
    begin
        if not _SpfyEcomSalesDocPrcssr.TryCheckForUnprocessedEntry(LogEntry) then begin
            AddTimeForEcommerceProcessing(LogEntry, UnprocessedEntriesErr, SiblingWaitBackoff());
            exit;
        end;
        if not _SpfyEcomSalesDocPrcssr.EcommerceDocAlreadyProcessed(LogEntry, EcomSalesHeader, false) then begin
            if OrderIsCancelledInShopify(LogEntry) then
                exit(SpfyOrderCancelCheck.NoDocumentCreatedMsg());
            if not CreateAndProcess(LogEntry, FulfillmentCache) then
                AddTimeForEcommerceProcessing(LogEntry, DelayProcessingErr);
            exit;
        end;
        if EcomSalesHeader."Posting Status" = EcomSalesHeader."Posting Status"::Invoiced then
            exit; // The document is posted, so the entry has done its job. Re-fetching the order from Shopify would change nothing.
        if not IsSalesDocumentReady(EcomSalesHeader, LogEntry) then
            exit;
        UpdateAndProcess(LogEntry, FulfillmentCache);
    end;

    local procedure ProcessCancelledLogEntry(var LogEntry: Record "NPR Spfy Event Log Entry"): Text
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        UnprocessedEntriesErr: Label 'Processing is postponed until all related event log entries are completed.';
        NothingToProcessMsg: Label 'The order was canceled in Shopify before it was processed. There is nothing to process here.';
    begin
        if not _SpfyEcomSalesDocPrcssr.TryCheckForUnprocessedEntry(LogEntry) then begin
            AddTimeForEcommerceProcessing(LogEntry, UnprocessedEntriesErr, SiblingWaitBackoff());
            exit;
        end;
        if not _SpfyEcomSalesDocPrcssr.EcommerceDocAlreadyProcessed(LogEntry, EcomSalesHeader, false) then
            exit(NothingToProcessMsg);
        if not IsSalesDocumentReady(EcomSalesHeader, LogEntry) then
            exit;
        DeleteDocument(LogEntry);
    end;

    local procedure OrderIsCancelledInShopify(LogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        SpfyOrderCancelCheck: Codeunit "NPR Spfy Order Cancel Check";
    begin
        // A return entry carries the id of the return, not of an order.
        if LogEntry."Document Type" <> LogEntry."Document Type"::Order then
            exit(false);
        // Asked separately from the order details, because those may be replayed from data stored on an earlier attempt.
        // Committed first, so the entry's row lock is not held while Shopify answers.
        Commit();
        exit(SpfyOrderCancelCheck.IsCancelled(LogEntry."Store Code", LogEntry."Shopify ID"));
    end;

    local procedure CreateAndProcessEcommerceDocument(var LogEntry: Record "NPR Spfy Event Log Entry"; var DetailsResponse: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        EcomSalesDocApiAgentV2: Codeunit "NPR EcomSalesDocApiAgentV2";
    begin
        _SpfyEcomSalesDocPrcssr.CheckIfSalesDocumentCreatedOutsideEcommerceFlow(LogEntry);

        if not CreateDocument(LogEntry, DetailsResponse, EcomSalesHeader, FulfillmentCache) then
            if LogEntry.Postponed then
                exit(false)
            else
                Error(GetLastErrorText());

        Commit();
        LogEntry.ReadIsolation := IsolationLevel::UpdLock;
        LogEntry.Get(LogEntry."Entry No.");
        EcomSalesDocApiAgentV2.PreProcessDocument(EcomSalesHeader);
        EcomSalesDocApiAgentV2.AssignBucketId(EcomSalesHeader); // Makes the document visible to the Ecommerce job queues.
        exit(true);
    end;

    local procedure CreateAndProcess(var LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        DetailsResponse: JsonToken;
    begin
        if not CreateAndProcessEcommerceDocument(LogEntry, DetailsResponse, EcomSalesHeader, FulfillmentCache) then
            exit(false);

        LogEntry.Get(LogEntry.RecordId);
        LogEntry.CalcFields("Creation Status");
        if LogEntry."Creation Status" <> LogEntry."Creation Status"::Created then
            exit(false);

        LogEntry.CalcFields("Posting Status");
        if LogEntry."Posting Status" = LogEntry."Posting Status"::Invoiced then
            exit(true);

        LogEntry.CalcFields("Created Sales Doc No.");
        SalesHeader.ReadIsolation := IsolationLevel::UpdLock;
        SalesHeader.Get(_SpfyEcomSalesDocPrcssr.MapSalesDocumentType(LogEntry."Document Type"), LogEntry."Created Sales Doc No.");
        if LogEntry."Document Type" = LogEntry."Document Type"::Order then begin
            ReopenToSetLocationFromFulfillment(LogEntry, SalesHeader);
            RefreshCreatedOrder(LogEntry, SalesHeader, DetailsResponse, FulfillmentCache);
        end;

        PostAndDeleteDocument(LogEntry, SalesHeader);

        exit(true);
    end;

    /// <summary>
    /// Brings an order created from its Ecommerce document in line with Shopify before it is posted. The Ecommerce document does not take
    /// Shopify's refunds into account, so they come off here.
    /// </summary>
    local procedure RefreshCreatedOrder(LogEntry: Record "NPR Spfy Event Log Entry"; SalesHeader: Record "Sales Header"; Response: JsonToken; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        UpdateSalesLines(LogEntry, SalesHeader, Response, FulfillmentCache, true);
        UpdatePaymentLines(LogEntry, SalesHeader, Response);
    end;

    internal procedure RefreshCreatedOrderFromJson(SalesHeader: Record "Sales Header"; Response: JsonToken; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
    begin
        _SpfyAPIOrderHelper.BuildFulfillmentCacheFromOrderJson(Response, FulfillmentCache);
        RefreshCreatedOrder(LogEntry, SalesHeader, Response, FulfillmentCache);
    end;

    local procedure ReopenToSetLocationFromFulfillment(LogEntry: Record "NPR Spfy Event Log Entry"; var SalesHeader: Record "Sales Header")
    var
        ReleaseSalesDoc: Codeunit "Release Sales Document";
    begin
        if SalesHeader.Status <> SalesHeader.Status::Released then
            exit;
        if not SpfyIntegrationMgt.IsSetLocationFromFulfillment(LogEntry."Store Code") then
            exit;
        SalesHeader.SetHideValidationDialog(true);
        ReleaseSalesDoc.PerformManualReopen(SalesHeader);
    end;

    internal procedure IsSalesDocumentReady(EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        MissingSalesDocErr: Label 'Processing cannot continue because the related Sales Document has not been created.';
    begin
        if (EcomSalesHeader."Created Doc No." <> '') then
            exit(true);
        ClearLastError();
        if (_SpfyEcomSalesDocPrcssr.CheckForSaleDocumentWithAssignedShopifyID(LogEntry)) then
            AddTimeForEcommerceProcessing(LogEntry, MissingSalesDocErr)
        else
            Error(GetLastErrorText());
    end;

    local procedure AddTimeForEcommerceProcessing(var LogEntry: Record "NPR Spfy Event Log Entry"; LogMessage: Text)
    var
        JobQueueManagement: Codeunit "NPR Job Queue Management";
    begin
        AddTimeForEcommerceProcessing(LogEntry, LogMessage, JobQueueManagement.MinutesToDuration(1));
    end;

    local procedure AddTimeForEcommerceProcessing(var LogEntry: Record "NPR Spfy Event Log Entry"; LogMessage: Text; Backoff: Duration)
    begin
        if LogEntry.Postponed then
            exit;

        LogEntry.Postponed := true;
        LogEntry."Not Before Date-Time" := CurrentDateTime() + Backoff;
        LogEntry."Last Error Message" := CopyStr(LogMessage, 1, MaxStrLen(LogEntry."Last Error Message"));
        LogEntry.Modify();
    end;

    internal procedure SiblingWaitBackoff(): Duration
    var
        JobQueueManagement: Codeunit "NPR Job Queue Management";
    begin
        // The waiter must not come back faster than what it waits for can finish; an order entry also spends a retry on each postponement.
        exit(JobQueueManagement.MinutesToDuration(5));
    end;

    internal procedure DeleteDocument(var LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SalesHeader: Record "Sales Header";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SpfyDeleteOrder: Codeunit "NPR Spfy Delete Order";
        ErrMissing: Label 'Ecommerce document not found for Shopify order %1.', Comment = 'Shopify ID';
        ErrPending: Label 'Sales document cannot be deleted because it is not created yet.';
    begin
        if not GetEcomSalesDocument(EcomSalesHeader, LogEntry) then
            Error(ErrMissing, LogEntry."Shopify ID");
        case EcomSalesHeader."Creation Status" of
            EcomSalesHeader."Creation Status"::Created:
                begin
                    if EcomSalesHeader."Posting Status" = EcomSalesHeader."Posting Status"::Invoiced then
                        exit; // Nothing to delete.
                    SalesHeader.ReadIsolation := IsolationLevel::UpdLock;
                    SalesHeader.Get(_SpfyEcomSalesDocPrcssr.MapSalesDocumentType(LogEntry."Document Type"), EcomSalesHeader."Created Doc No.");
                    SpfyDeleteOrder.DeleteOrder(SalesHeader);
                end;
            EcomSalesHeader."Creation Status"::Canceled:
                exit; // Already deleted.
            EcomSalesHeader."Creation Status"::Error,
            EcomSalesHeader."Creation Status"::Pending:
                Error(ErrPending);
        end;
    end;

    local procedure GetEcomSalesDocument(var EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        EcomDocType: Enum "NPR Ecom Sales Doc Type";
    begin
        Clear(EcomSalesHeader);
        if not _SpfyEcomSalesDocPrcssr.GetEcommerceDocType(LogEntry."Document Type", EcomDocType) then
            exit(false);
        EcomSalesHeader.ReadIsolation := IsolationLevel::ReadCommitted;
        EcomSalesHeader.SetCurrentKey("External No.", "Document Type");
        EcomSalesHeader.SetRange("External No.", LogEntry."Shopify ID");
        EcomSalesHeader.SetRange("Document Type", EcomDocType);
        exit(EcomSalesHeader.FindFirst());
    end;

    local procedure CreateDocument(var LogEntry: Record "NPR Spfy Event Log Entry"; var DetailsResponse: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    begin
        if GetShopifyOrderDetails(LogEntry, DetailsResponse, FulfillmentCache) then
            if not LogEntry.Postponed then
                exit(CreateEcommerceDocument(LogEntry, DetailsResponse, EcomSalesHeader, FulfillmentCache));
        exit(false);
    end;

    local procedure GetShopifyOrderDetails(var LogEntry: Record "NPR Spfy Event Log Entry"; var ShopifyResponse: JsonToken; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        SpfyAPIOrderHelper: Codeunit "NPR Spfy Order ApiHelper";
    begin
        Clear(ShopifyResponse);
        FulfillmentCache.ClearCache();
        ClearLastError();
        Commit();
        SpfyAPIOrderHelper.SetFulfillmentCache(FulfillmentCache);
        if not SpfyAPIOrderHelper.Run(LogEntry) then
            Error(GetLastErrorText());
        SpfyAPIOrderHelper.GetFulfillmentCache(FulfillmentCache);
        LogEntry.ReadIsolation := IsolationLevel::UpdLock;
        LogEntry.Get(LogEntry."Entry No.");
        ShopifyResponse := SpfyAPIOrderHelper.GetResponse();
        exit(not LogEntry.Postponed);
    end;

    local procedure CreateDocument(var LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        DetailsResponse: JsonToken;
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        exit(CreateAndProcessEcommerceDocument(LogEntry, DetailsResponse, EcomSalesHeader, FulfillmentCache));
    end;

    local procedure UpdateAndProcess(var LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        DetailsResponse: JsonToken;
    begin
        if GetShopifyOrderDetails(LogEntry, DetailsResponse, FulfillmentCache) then
            if not LogEntry.Postponed then
                exit(UpdateFromShopifyAndProcess(LogEntry, DetailsResponse, FulfillmentCache));
        exit(false);
    end;

    internal procedure CreateEcommerceDocumentFromJson(var LogEntry: Record "NPR Spfy Event Log Entry"; Response: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
    begin
        _SpfyAPIOrderHelper.BuildFulfillmentCacheFromOrderJson(Response, FulfillmentCache);
        exit(CreateEcommerceDocument(LogEntry, Response, EcomSalesHeader, FulfillmentCache));
    end;

    internal procedure UpdateSalesLinesFromJson(var SalesHeader: Record "Sales Header"; Response: JsonToken; LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        UpdateSalesLinesFromJson(SalesHeader, Response, LogEntry, false);
    end;

    internal procedure UpdateSalesLinesFromJson(var SalesHeader: Record "Sales Header"; Response: JsonToken; LogEntry: Record "NPR Spfy Event Log Entry"; IsCreatePath: Boolean)
    var
        Header: RecordRef;
        FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
    begin
        _SpfyAPIOrderHelper.BuildFulfillmentCacheFromOrderJson(Response, FulfillmentCache);
        SetQuantities(SalesHeader);
        Header.GetTable(SalesHeader);
        ProcessEcommerceSaleLines(Response, Header, LogEntry, FulfillmentCache, IsCreatePath);
        ProcessEcommerceShippingLines(Response, Header, LogEntry, FulfillmentCache);
    end;

    [CommitBehavior(CommitBehavior::Error)]
    local procedure CreateEcommerceDocument(var LogEntry: Record "NPR Spfy Event Log Entry"; Response: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    begin
        Clear(EcomSalesHeader);
        ProcessEcommerceHeader(Response, EcomSalesHeader, LogEntry);
        ProcessLines(Response, EcomSalesHeader, LogEntry, FulfillmentCache);
        CheckVirtualItemsArePaid(Response, EcomSalesHeader);
        ProcessEcommercePaymentLines(Response, EcomSalesHeader, LogEntry);
        CheckPendingManualSaleIsMapped(Response, EcomSalesHeader, LogEntry);
        ProcessEcommerceComment(Response, EcomSalesHeader);
        exit(true);
    end;

    local procedure CheckPendingManualSaleIsMapped(Response: JsonToken; EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        PaymentMethod: Record "Payment Method";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        Transaction: JsonToken;
    begin
        if EcomSalesHeader."Document Type" <> EcomSalesHeader."Document Type"::Order then
            exit;
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesPmtLine.SetRange("Payment Method Type", EcomSalesPmtLine."Payment Method Type"::"Payment Method");
        if not EcomSalesPmtLine.IsEmpty() then
            exit;
        if not _SpfyEcomSalesDocPrcssr.FindPendingManualSale(JsonHelper.GetJsonToken(Response, 'data.order.transactions').AsArray(), Transaction) then
            exit;
        SpfyCapturePayment.GetPaymentMapping(Transaction, LogEntry."Store Code", PaymentMapping);
        GetMappedPaymentMethod(PaymentMapping, PaymentMethod);
    end;

    local procedure GetMappedPaymentMethod(PaymentMapping: Record "NPR Magento Payment Mapping"; var PaymentMethod: Record "Payment Method")
    var
        ExternalPaymentMethodNotSetupErr: Label 'External payment method type: %1, external payment method code: %2 is not set up for payment.', Comment = '%1 - external payment method type, %2 - external payment method code';
    begin
        if not PaymentMethod.Get(PaymentMapping."Payment Method Code") then
            Error(ExternalPaymentMethodNotSetupErr, PaymentMapping."External Payment Type", PaymentMapping."External Payment Method Code");
    end;

    [CommitBehavior(CommitBehavior::Error)]
    local procedure UpdateSalesDocument(var LogEntry: Record "NPR Spfy Event Log Entry"; Response: JsonToken; var SalesHeader: Record "Sales Header"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        UpdateSalesHeader(LogEntry, SalesHeader, Response);
        UpdateSalesLines(LogEntry, SalesHeader, Response, FulfillmentCache, false);
        UpdatePaymentLines(LogEntry, SalesHeader, Response);
    end;

    local procedure UpdateFromShopifyAndProcess(var LogEntry: Record "NPR Spfy Event Log Entry"; Response: JsonToken; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache") Success: Boolean
    var
        SalesHeader: Record "Sales Header";
    begin
        LogEntry.CalcFields("Posting Status");
        if LogEntry."Posting Status" = LogEntry."Posting Status"::Invoiced then
            exit(true);
        UpdateSalesDocument(LogEntry, Response, SalesHeader, FulfillmentCache);
        PostAndDeleteDocument(LogEntry, SalesHeader);
        Success := true;
    end;

    local procedure UpdateSalesHeader(var LogEntry: Record "NPR Spfy Event Log Entry"; var SalesHeader: Record "Sales Header"; Response: JsonToken)
    var
        ReleaseSalesDoc: Codeunit "Release Sales Document";
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        OrderToken: JsonToken;
        ClosedDate: Date;
    begin
        SpfyAPIEventLogMgt.ResolveCurrencyIfPending(LogEntry, Response);
        LogEntry.CalcFields("Created Sales Doc No.");
        Response.SelectToken('data.order', OrderToken);
        SalesHeader.ReadIsolation := IsolationLevel::UpdLock;
        SalesHeader.Get(_SpfyEcomSalesDocPrcssr.MapSalesDocumentType(LogEntry."Document Type"), LogEntry."Created Sales Doc No.");

        SalesHeader.SetHideValidationDialog(true);
        if SalesHeader.Status = SalesHeader.Status::Released then
            ReleaseSalesDoc.PerformManualReopen(SalesHeader);

        ClosedDate := DT2Date(LogEntry."Closed Date-Time");
        if SalesHeader."Posting Date" <> ClosedDate then begin
            SalesHeader.Validate("Posting Date", ClosedDate);
            SalesHeader.Modify();
        end;
        OrderMgt.InsertComments(OrderToken, SalesHeader);
        SpfyIntegrationEvents.OnUpdateSalesHeader(OrderToken, SalesHeader);
    end;

    local procedure UpdatePaymentLines(LogEntry: Record "NPR Spfy Event Log Entry"; var SalesHeader: Record "Sales Header"; Response: JsonToken)
    var
        Header: RecordRef;
    begin
        Header.GetTable(SalesHeader);
        ProcessPaymentLines(Response, Header, LogEntry);
    end;

    local procedure UpdateSalesLines(LogEntry: Record "NPR Spfy Event Log Entry"; SalesHeader: Record "Sales Header"; Response: JsonToken; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"; IsCreatePath: Boolean)
    var
        Header: RecordRef;
    begin
        SetQuantities(SalesHeader);
        Header.GetTable(SalesHeader);
        ProcessEcommerceSaleLines(Response, Header, LogEntry, FulfillmentCache, IsCreatePath);
        ProcessEcommerceShippingLines(Response, Header, LogEntry, FulfillmentCache);
    end;

    local procedure AddNewSaleLine(var SalesLine: Record "Sales Line"; SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; ItemVariant: Record "Item Variant"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        LocationCode: Code[10];
        VATPct: Decimal;
    begin
        SalesLine.Validate(Type, SalesLine.Type::Item);
        SalesLine.Validate("No.", ItemVariant."Item No.");
        SalesLine."Variant Code" := ItemVariant.Code;
        SalesLine.Validate(Quantity, _SpfyAPIOrderHelper.LineOpenQuantity(SalesLineJsonToken) + TempSpfyFulfillmentBuffer."Fulfilled Quantity");
#pragma warning disable AA0139
        SalesLine.Description := JsonHelper.GetJText(SalesLineJsonToken, 'title', MaxStrLen(SalesLine.Description), true);
        SalesLine."Description 2" := JsonHelper.GetJText(SalesLineJsonToken, 'variantTitle', MaxStrLen(SalesLine."Description 2"), false);
#pragma warning restore AA0139
        OrderMgt.SetOrderLineUnitPriceAndDiscount(SalesHeader, LogEntry."Store Code", JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true), CalcLineDiscountAmount(SalesLineJsonToken, SalesLine), SalesLine);

        // Shopify's tax data wins over the VAT posting setup, and it wins even when it reports no tax at all:
        // CalculateVAT returns 0 both for an empty taxLines array and for tax lines of zero amount, and the write stays
        // unconditional so the document always matches what the customer was charged in Shopify. Deliberate, and the
        // same as AddNewShippingLine and the Ecommerce create path do it - pinned by
        // AddNewSaleLine_ShopifyReportsNoTax_ForcesZeroVATPercent.
        VATPct := CalculateVAT(SalesLineJsonToken);
        SalesLine.Validate("VAT %", VATPct);

        LocationCode := SingleFulfillmentLocation(LogEntry."Store Code", ItemVariant."Item No.", TempSpfyFulfillmentBuffer."Order Line ID", SalesHeader."Location Code", FulfillmentCache);
        if LocationCode = '' then
            LocationCode := SalesHeader."Location Code";
        if LocationCode <> '' then
            SalesLine.Validate("Location Code", LocationCode);
        if SpfyIntegrationMgt.IsSetLocationFromFulfillment(LogEntry."Store Code") then
            _SpfyEcomSalesDocPrcssr.ClearLocationOnNonInventoryLine(SalesLine);

        SetQuantityToShip(SalesLine, TempSpfyFulfillmentBuffer);
        SalesLine.Modify(true);
        SpfyAssignedIDMgt.AssignShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", TempSpfyFulfillmentBuffer."Order Line ID", false);
    end;

    local procedure InitNewSalesLine(var SalesLine: record "Sales Line"; SalesHeader: Record "Sales Header")
    begin
        SalesLine.Init();
        SalesLine."Document Type" := SalesHeader."Document Type";
        SalesLine."Document No." := SalesHeader."No.";
        SalesLine."Line No." := _IncEcomSalesDocUtils.GetInternalSalesDocumentLastLineNo(SalesHeader) + 10000;
        SalesLine.Insert(true);
    end;

    local procedure SetQuantities(SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.ReadIsolation := IsolationLevel::UpdLock;
        if not SalesLine.FindSet() then
            exit;

        repeat
            if not IsVirtualItemSalesLine(SalesLine) then
                if (SalesLine."Qty. to Ship" <> 0) or (SalesLine."Qty. to Invoice" <> 0) then begin
                    if SalesLine."Qty. to Ship" <> 0 then
                        SalesLine.Validate("Qty. to Ship", 0);
                    if SalesLine."Qty. to Invoice" <> 0 then
                        SalesLine.Validate("Qty. to Invoice", 0);
                    SalesLine.Modify(true);
                end;
        until SalesLine.Next() = 0;
    end;

    local procedure IsVirtualItemSalesLine(SalesLine: Record "Sales Line"): Boolean
    var
        Item: Record Item;
        MMMembershipAlterationSetup: Record "NPR MM Members. Alter. Setup";
        MMMembershipSalesSetup: Record "NPR MM Members. Sales Setup";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
    begin
        // Detect vouchers via the same NpRv link pattern as MagentoSalesOrderMgt.IsRetailVoucherLine
        // (Document Source = "Sales Document" + Document Type/No./Line No.).
        NpRvSalesLine.SetRange("Document Source", NpRvSalesLine."Document Source"::"Sales Document");
        NpRvSalesLine.SetRange("Document Type", SalesLine."Document Type");
        NpRvSalesLine.SetRange("Document No.", SalesLine."Document No.");
        NpRvSalesLine.SetRange("Document Line No.", SalesLine."Line No.");
        if not NpRvSalesLine.IsEmpty() then
            exit(true);

        // Detect tickets via Item."NPR Ticket Type", mirroring MagentoSalesOrderMgt.IsTicketLine.
        if SalesLine.Type = SalesLine.Type::Item then
            if Item.Get(SalesLine."No.") then
                if Item."NPR Ticket Type" <> '' then
                    exit(true);

        // Detect memberships via MM setup, mirroring MagentoSalesOrderMgt.IsMembershipLine.
        case SalesLine.Type of
            SalesLine.Type::"G/L Account":
                if MMMembershipSalesSetup.Get(MMMembershipSalesSetup.Type::ACCOUNT, SalesLine."No.") then
                    exit(true);
            SalesLine.Type::Item:
                begin
                    if MMMembershipSalesSetup.Get(MMMembershipSalesSetup.Type::ITEM, SalesLine."No.") then
                        exit(true);
                    MMMembershipAlterationSetup.SetRange("Sales Item No.", SalesLine."No.");
                    if not MMMembershipAlterationSetup.IsEmpty() then
                        exit(true);
                end;
        end;

        exit(false);
    end;

    internal procedure CalcLineDiscountAmount(OrderLine: JsonToken; SalesLine: Record "Sales Line") LineDiscountAmount: Decimal
    var
        OriginalOrderQty: Decimal;
    begin
        OriginalOrderQty := _SpfyAPIOrderHelper.LineDiscountBaseQuantity(OrderLine);
        exit(CalcProratedLineDiscount(OrderLine, SalesLine.Quantity, OriginalOrderQty));
    end;

    local procedure SetQuantityToShip(var SalesLine: Record "Sales Line"; TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary)
    var
        QtyToShip: Decimal;
    begin
        QtyToShip := TempSpfyFulfillmentBuffer."Fulfilled Quantity" - SalesLine."Quantity Shipped";
        if QtyToShip < 0 then
            QtyToShip := 0;

        if SalesLine."Qty. to Ship" <> QtyToShip then
            SalesLine.Validate("Qty. to Ship", QtyToShip);
    end;

    local procedure ProcessEcommercePaymentLines(Response: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry");
    var
        Header: RecordRef;
    begin
        Header.GetTable(EcomSalesHeader);
        ProcessPaymentLines(Response, Header, LogEntry)
    end;

    /// <summary>
    /// If the store does not let Business Central send capture requests, the payment can only count as settled when the payment mapping declares that it is
    /// captured outside Business Central.
    /// </summary>
    internal procedure CheckVirtualItemsCanBeCaptured(EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        ShopifyStore: Record "NPR Spfy Store";
        CaptureNotAllowedErr: Label 'The order contains virtual items, which cannot be issued before the payment has been captured. "%1" is disabled for Shopify store %2, and the payment mapping of "%3"/"%4" is not marked as "%5".', Comment = '%1 - Send Payment Capture Requests fieldcaption, %2 - Shopify store code, %3 - external payment method code, %4 - external payment type, %5 - Captured Externally fieldcaption';
    begin
        if not EcomSalesHeader."Virtual Items Exist" then
            exit;
        if SpfyIntegrationMgt.IsEnabled("NPR Spfy Integration Area"::"Payment Capture Requests", LogEntry."Store Code") then
            exit;

        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesPmtLine.SetRange("Payment Method Type", EcomSalesPmtLine."Payment Method Type"::"Payment Method");
        EcomSalesPmtLine.SetFilter(Amount, '<>%1', 0);
        if not EcomSalesPmtLine.FindSet() then
            exit;
        repeat
            if FindPaymentMapping(EcomSalesPmtLine, PaymentMapping) then
                if not PaymentMapping."Captured Externally" then
                    Error(CaptureNotAllowedErr, ShopifyStore.FieldCaption("Send Payment Capture Requests"), LogEntry."Store Code", EcomSalesPmtLine."External Payment Method Code", EcomSalesPmtLine."External Payment Type", PaymentMapping.FieldCaption("Captured Externally"));
        until EcomSalesPmtLine.Next() = 0;
    end;

    local procedure CheckVirtualItemsArePaid(Response: JsonToken; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomCaptureImpl: Codeunit "NPR EcomCaptureImpl";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        TransactionsToken: JsonToken;
        TransactionToken: JsonToken;
        FinancialStatus: Text;
        TransactionKind: Text;
        SaleMoney: Decimal;
        VirtualAmount: Decimal;
        HasAuthorization: Boolean;
        HasSale: Boolean;
        Refused: Boolean;
        VirtualItemsNotPaidErr: Label 'Shopify order %1 contains virtual items, which cannot be issued before Shopify has received the payment. The financial status of the order in Shopify is %2. After the payment, run "Get Order from Shopify" and then "Process Document" on this event.', Comment = '%1 - Shopify order ID, %2 - Shopify financial status of the order';
        VirtualItemsNoPaymentErr: Label 'Shopify order %1 contains virtual items, which cannot be issued because the order has no successful payment transaction in Shopify. The financial status of the order in Shopify is %2.', Comment = '%1 - Shopify order ID, %2 - Shopify financial status of the order';
    begin
        if not EcomSalesHeader."Virtual Items Exist" then
            exit;
        VirtualAmount := EcomCaptureImpl.CalculateAmountToCapture(EcomSalesHeader);
        if VirtualAmount <= 0 then
            exit;
        FinancialStatus := JsonHelper.GetJText(Response, 'data.order.displayFinancialStatus', false).ToUpper();
        if FinancialStatus = '' then
            exit;

        if Response.SelectToken('data.order.transactions', TransactionsToken) then
            if TransactionsToken.IsArray() then
                foreach TransactionToken in TransactionsToken.AsArray() do
                    if JsonHelper.GetJText(TransactionToken, 'status', false).ToUpper() = 'SUCCESS' then begin
                        TransactionKind := JsonHelper.GetJText(TransactionToken, 'kind', false).ToUpper();
                        if SpfyCapturePayment.IsAuthorizationTransaction(TransactionKind) then
                            HasAuthorization := true;
                        if SpfyCapturePayment.IsSaleTransaction(TransactionKind) then begin
                            HasSale := true;
                            SaleMoney += JsonHelper.GetJDecimal(TransactionToken, 'amountSet.presentmentMoney.amount', false);
                        end;
                    end;

        case FinancialStatus of
            'PENDING':
                Refused := true;
            'PARTIALLY_PAID':
                Refused := (not HasAuthorization) and (SaleMoney < VirtualAmount);
            else
                if (not HasAuthorization) and (not HasSale) then
                    Error(VirtualItemsNoPaymentErr, EcomSalesHeader."External No.", FinancialStatus);
        end;
        if Refused then
            Error(VirtualItemsNotPaidErr, EcomSalesHeader."External No.", FinancialStatus);
    end;

    local procedure FindPaymentMapping(EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; var PaymentMapping: Record "NPR Magento Payment Mapping"): Boolean
    begin
        PaymentMapping.Reset();
        PaymentMapping.SetRange("External Payment Method Code", EcomSalesPmtLine."External Payment Method Code");
        PaymentMapping.SetRange("External Payment Type", EcomSalesPmtLine."External Payment Type");
        PaymentMapping.SetLoadFields("Captured Externally");
        if PaymentMapping.FindFirst() then
            exit(true);
        PaymentMapping.SetRange("External Payment Type");
        exit(PaymentMapping.FindFirst());
    end;

    local procedure ProcessPaymentLines(Response: JsonToken; Header: RecordRef; LogEntry: Record "NPR Spfy Event Log Entry");
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        PaymentLinesJsonToken: JsonToken;
    begin
        PaymentLinesJsonToken := JsonHelper.GetJsonToken(Response, 'data.order.transactions');
        if (not PaymentLinesJsonToken.IsArray()) then
            Error(NoArrayErr, 'data.order.transactions');

        if ResolveDocumentHeader(Header, SalesHeader, EcomSalesHeader) then
            ProcessSalesPaymentLines(PaymentLinesJsonToken, SalesHeader, LogEntry)
        else
            ProcessEcommerceSalesPaymentLines(PaymentLinesJsonToken, EcomSalesHeader, LogEntry);
    end;

    local procedure ProcessEcommerceSalesPaymentLines(PaymentLinesJsonToken: JsonToken; EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        PaymentLineJsonToken: JsonToken;
        ShopifyTransactionKind: Text;
        IsHandled: Boolean;
    begin
        SpfyIntegrationEvents.OnBeforeInsertEcommerceSalesPaymentLines(LogEntry."Store Code", PaymentLinesJsonToken, EcomSalesHeader, IsHandled);
        if not IsHandled then
            foreach PaymentLineJsonToken in PaymentLinesJsonToken.AsArray() do begin
                ShopifyTransactionKind := JsonHelper.GetJText(PaymentLineJsonToken, 'kind', false).ToUpper();
                if JsonHelper.GetJText(PaymentLineJsonToken, 'status', true).ToUpper() = 'SUCCESS' then
                    if SpfyCapturePayment.IsAuthorizationTransaction(ShopifyTransactionKind) or SpfyCapturePayment.IsSaleTransaction(ShopifyTransactionKind) then
                        InsertEcommerceSalesPaymentLine(PaymentLineJsonToken, PaymentLinesJsonToken.AsArray(), EcomSalesHeader, LogEntry);
            end;
        IsHandled := false;
        SpfyIntegrationEvents.OnAfterInsertEcommercePaymentLines(LogEntry."Store Code", PaymentLinesJsonToken, EcomSalesHeader, IsHandled);
        CheckVirtualItemsCanBeCaptured(EcomSalesHeader, LogEntry);
    end;

    local procedure ProcessSalesPaymentLines(PaymentLinesJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        TempSpfyTransactionBuffer: Record "NPR Spfy Transaction Buffer" temporary;
        NcTask: Record "NPR Nc Task";
        PaymentLineJsonToken: JsonToken;
        SaleChildrenKeyedOnThemselves: JsonArray;
        Handled: Boolean;
    begin
        SpfyIntegrationEvents.OnBeforeUpdatePaymentLines(LogEntry."Store Code", PaymentLinesJsonToken, SalesHeader, Handled);
        if not Handled then begin
            NcTask."Record ID" := SalesHeader.RecordId();
            NcTask."Record Value" := LogEntry."Shopify ID";
            NcTask."Store Code" := LogEntry."Store Code";
            SaleChildrenKeyedOnThemselves := KeySaleChildrenOnThemselves(PaymentLinesJsonToken.AsArray(), SalesHeader);
            foreach PaymentLineJsonToken in SaleChildrenKeyedOnThemselves do
                SpfyCapturePayment.ProcessTransaction(PaymentLineJsonToken, NcTask, TempSpfyTransactionBuffer);
            SpfyCapturePayment.UpdatePmtLines(NcTask, SaleChildrenKeyedOnThemselves, TempSpfyTransactionBuffer);
        end;
        Handled := false;
        SpfyIntegrationEvents.OnAfterUpdatePaymentLines(LogEntry."Store Code", PaymentLinesJsonToken, SalesHeader, Handled);
    end;

    local procedure KeySaleChildrenOnThemselves(Transactions: JsonArray; SalesHeader: Record "Sales Header") Result: JsonArray
    var
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        Transaction: JsonToken;
        ParentTransactionID: Text[30];
    begin
        // A SALE child of a SALE comes from "Mark as paid" of a pending sale; the order's payment line carries the child's own id.
        Result := Transactions.Clone().AsArray();
        foreach Transaction in Result do
            if SpfyCapturePayment.IsSaleTransaction(JsonHelper.GetJText(Transaction, 'kind', false).ToUpper()) then
                if SpfyCapturePayment.IsSaleTransaction(JsonHelper.GetJText(Transaction, 'parentTransaction.kind', false).ToUpper()) then begin
                    ParentTransactionID := CopyStr(SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(Transaction, 'parentTransaction.id', false), '/'), 1, MaxStrLen(ParentTransactionID));
                    if not HasPaymentLineKeyedOn(SalesHeader, ParentTransactionID) then
                        Transaction.AsObject().Remove('parentTransaction');
                end;
    end;

    local procedure HasPaymentLineKeyedOn(SalesHeader: Record "Sales Header"; ShopifyTransactionID: Text[30]): Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
        SalesInvHeader: Record "Sales Invoice Header";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        ShopifyOrderID: Text[30];
        OrderIDRead: Boolean;
    begin
        if ShopifyTransactionID = '' then
            exit(false);
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR Magento Payment Line", "NPR Spfy ID Type"::"Entry ID", ShopifyTransactionID, ShopifyAssignedID);
        if ShopifyAssignedID.FindSet() then
            repeat
                if PaymentLine.Get(ShopifyAssignedID."BC Record ID") then
                    case PaymentLine."Document Table No." of
                        Database::"Sales Header":
                            if (PaymentLine."Document Type" = SalesHeader."Document Type") and (PaymentLine."Document No." = SalesHeader."No.") then
                                exit(true);
                        Database::"Sales Invoice Header":
                            begin
                                if not OrderIDRead then begin
                                    ShopifyOrderID := SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID");
                                    OrderIDRead := true;
                                end;
                                if ShopifyOrderID <> '' then begin
                                    SalesInvHeader."No." := PaymentLine."Document No.";
                                    if SpfyAssignedIDMgt.GetAssignedShopifyID(SalesInvHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID") = ShopifyOrderID then
                                        exit(true);
                                end;
                            end;
                    end;
            until ShopifyAssignedID.Next() = 0;
        exit(false);
    end;

    local procedure InsertEcommerceSalesPaymentLine(PaymentLineJsonToken: JsonToken; OrderTransactions: JsonArray; EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        EcomSalesDocApiAgentV2: Codeunit "NPR EcomSalesDocApiAgentV2";
        IncEcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
    begin
        EcomSalesPmtLine.Init();
        EcomSalesPmtLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesPmtLine."External Document No." := EcomSalesHeader."External No.";
        EcomSalesPmtLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesPmtLine."Line No." := IncEcomSalesDocUtils.GetSalesDocLastPaymentLineLineNo(EcomSalesHeader) + 10000;
        ParseEcommerceSalesPaymentLine(PaymentLineJsonToken, OrderTransactions, EcomSalesPmtLine, LogEntry, EcomSalesHeader);
        CheckIfPaymentLineExists(EcomSalesPmtLine);
        SpfyIntegrationEvents.OnBeforeInsertEcommerceSalesPaymentLine(PaymentLineJsonToken, EcomSalesHeader, EcomSalesPmtLine);
        EcomSalesPmtLine.Insert(true);
        if EcomSalesPmtLine."Payment Method Type" = EcomSalesPmtLine."Payment Method Type"::Voucher then
            EcomSalesDocApiAgentV2.ReserveVoucher(EcomSalesHeader, EcomSalesPmtLine);
    end;

    local procedure ParseEcommerceSalesPaymentLine(PaymentLineJsonToken: JsonToken; OrderTransactions: JsonArray; var EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; LogEntry: Record "NPR Spfy Event Log Entry"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        GiftCardTransaction: Boolean;
    begin
        EcomSalesPmtLine."Shopify ID" := OrderMgt.GetNumericId(JsonHelper.GetJText(PaymentLineJsonToken, 'id', true));
        EcomSalesPmtLine.Amount := JsonHelper.GetJDecimal(PaymentLineJsonToken, 'amountSet.presentmentMoney.amount', false);
        EcomSalesPmtLine."Amount (Store Currency)" := JsonHelper.GetJDecimal(PaymentLineJsonToken, 'amountSet.shopMoney.amount', true);
        EcomSalesPmtLine."Store Currency Code" := SpfyPaymentGatewayHdlr.TranslateCurrencyCode(JsonHelper.GetJText(PaymentLineJsonToken, 'amountSet.shopMoney.currencyCode', false));
        EcomSalesPmtLine."External Payment Gateway" := CopyStr(JsonHelper.GetJText(PaymentLineJsonToken, 'gateway', false), 1, MaxStrLen(EcomSalesPmtLine."External Payment Gateway"));
        if SpfyCapturePayment.IsSaleTransaction(JsonHelper.GetJText(PaymentLineJsonToken, 'kind', false).ToUpper()) then
            GiftCardTransaction := AddVoucherPaymentLine(PaymentLineJsonToken, EcomSalesPmtLine, EcomSalesHeader."External No.");
        if not GiftCardTransaction then
            InitCreditCardPaymentLine(PaymentLineJsonToken, OrderTransactions, EcomSalesPmtLine, LogEntry, EcomSalesHeader."External No.");
    end;

    internal procedure SetCardDetailsProvider(Provider: Interface "NPR Spfy ICard Details Provider")
    begin
        _SpfyCardDetailsMgt.SetProvider(Provider);
    end;

    local procedure InitCreditCardPaymentLine(PaymentLineJsonToken: JsonToken; OrderTransactions: JsonArray; var EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; LogEntry: Record "NPR Spfy Event Log Entry"; ExternalNo: Code[20])
    var
        PaymentMethod: Record "Payment Method";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        SpfyUpdateAdyenTrInfo: Codeunit "NPR Spfy Update Adyen Tr. Info";
        CardNumber: Text;
    begin
        EcomSalesPmtLine."Payment Method Type" := EcomSalesPmtLine."Payment Method Type"::"Payment Method";
        _SpfyCardDetailsMgt.EnrichTransaction(PaymentLineJsonToken, OrderTransactions, LogEntry."Store Code");
        SpfyCapturePayment.GetPaymentMapping(PaymentLineJsonToken, LogEntry."Store Code", PaymentMapping);
        GetMappedPaymentMethod(PaymentMapping, PaymentMethod);
#pragma warning disable AA0139
        EcomSalesPmtLine.Description := CopyStr(PaymentMethod.Description + ' ' + ExternalNo, 1, MaxStrLen(EcomSalesPmtLine.Description));
        EcomSalesPmtLine."External Payment Method Code" := PaymentMapping."External Payment Method Code";
        EcomSalesPmtLine."External Payment Type" := PaymentMapping."External Payment Type";
        EcomSalesPmtLine."Date Authorized" := DT2Date(JsonHelper.GetJDT(PaymentLineJsonToken, 'processedAt', false));
        if EcomSalesPmtLine."Date Authorized" = 0D then
            EcomSalesPmtLine."Date Authorized" := DT2Date(JsonHelper.GetJDT(PaymentLineJsonToken, 'createdAt', false));
        EcomSalesPmtLine."Expires At" := JsonHelper.GetJDT(PaymentLineJsonToken, 'authorizationExpiresAt', false);
        EcomSalesPmtLine."Card Brand" := JsonHelper.GetJText(PaymentLineJsonToken, 'paymentDetails.company', MaxStrLen(EcomSalesPmtLine."Card Brand"), false);
        EcomSalesPmtLine."Card Expiry Date" := StrSubstNo('%1/%2', JsonHelper.GetJText(PaymentLineJsonToken, 'paymentDetails.expirationMonth', false).PadLeft(2, '0'), JsonHelper.GetJText(PaymentLineJsonToken, 'paymentDetails.expirationYear', false));
        CardNumber := JsonHelper.GetJText(PaymentLineJsonToken, 'paymentDetails.number', false);
        if StrLen(CardNumber) <= 4 then
            EcomSalesPmtLine."Masked Card Number" := CardNumber
        else
            EcomSalesPmtLine."Masked Card Number" := CopyStr(CardNumber, StrLen(CardNumber) - 3);
        EcomSalesPmtLine."Payment Reference" := JsonHelper.GetJText(PaymentLineJsonToken, 'paymentId', MaxStrLen(EcomSalesPmtLine."Payment Reference"), true, false);
#pragma warning restore AA0139

        SpfyUpdateAdyenTrInfo.UpdatePaymentLineWithDataFromAdyen(EcomSalesPmtLine);
        if EcomSalesPmtLine."Payment Reference" = '' then
            EcomSalesPmtLine."Payment Reference" := EcomSalesPmtLine."Shopify ID";

        SpfyIntegrationEvents.OnAfterParseEcommercePaymentMethodPaymentLine(PaymentLineJsonToken, EcomSalesPmtLine);
    end;

    local procedure AddVoucherPaymentLine(PaymentLineJsonToken: JsonToken; var EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; ExternalNo: Code[20]): Boolean
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        RecRef: RecordRef;
        ReceiptJson: JsonToken;
        ShopifyGiftCardID: Text[30];
        VoucherNotFoundErr: Label 'System could not find a retail voucher with Shopify gift card ID %1';
        VoucherLbl: Label 'Voucher';
    begin
        if not ReceiptJson.ReadFrom(JsonHelper.GetJText(PaymentLineJsonToken, 'receiptJson', false)) then
            exit(false);
        ShopifyGiftCardID := OrderMgt.GetNumericId(JsonHelper.GetJText(ReceiptJson, 'gift_card_id', false));
        if ShopifyGiftCardID = '' then
            exit(false);
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR NpRv Voucher", "NPR Spfy ID Type"::"Entry ID", ShopifyGiftCardID, ShopifyAssignedID);
        if not ShopifyAssignedID.FindLast() then
            Error(VoucherNotFoundErr, ShopifyGiftCardID);

        RecRef.Get(ShopifyAssignedID."BC Record ID");
        RecRef.SetTable(NpRvVoucher);
        EcomSalesPmtLine."Payment Method Type" := EcomSalesPmtLine."Payment Method Type"::Voucher;
        EcomSalesPmtLine."Payment Reference" := NpRvVoucher."Reference No.";
        EcomSalesPmtLine.Description := CopyStr(VoucherLbl + ' ' + ExternalNo, 1, MaxStrLen(EcomSalesPmtLine.Description));
        SpfyIntegrationEvents.OnAfterParseEcommerceVoucherPaymentLine(PaymentLineJsonToken, EcomSalesPmtLine);
        exit(true);
    end;

    local procedure ProcessEcommerceHeader(Response: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var LogEntry: Record "NPR Spfy Event Log Entry");
    var
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
    begin
        SpfyAPIEventLogMgt.ResolveCurrencyIfPending(LogEntry, Response);
        InitEcommerceHeader(LogEntry, EcomSalesHeader, Response);
        EcomSalesHeader."Requested API Version Date" := Today;
        EcomSalesHeader."API Version Date" := EcomSalesDocUtils.GetApiVersionDateByRequest(Today);
        ParseEcommerceHeader(EcomSalesHeader, Response);
        CheckIfEcommerceDocumentAlreadyExist(EcomSalesHeader);
        SpfyIntegrationEvents.OnBeforeInsertEcommerceSalesHeader(EcomSalesHeader, Response);
        EcomSalesHeader.Insert(true);
    end;

    local procedure CheckIfEcommerceDocumentAlreadyExist(EcomHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        AlreadyExistsErr: Label 'Ecommerce document for Shopify order %1 already exists.', Comment = 'Shopify ID';
    begin
        EcomSalesHeader.ReadIsolation := IsolationLevel::ReadCommitted;
        EcomSalesHeader.SetCurrentKey("External No.", "Document Type");
        EcomSalesHeader.SetRange("External No.", EcomHeader."External No.");
        EcomSalesHeader.SetRange("Document Type", EcomHeader."Document Type");
        if EcomSalesHeader.FindFirst() then
            Error(AlreadyExistsErr, EcomSalesHeader."External No.");
    end;

    local procedure ProcessLines(Response: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache");
    var
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        Header: RecordRef;
    begin
        Header.GetTable(EcomSalesHeader);
        ProcessEcommerceSaleLines(Response, Header, LogEntry, FulfillmentCache, false);
        ProcessEcommerceShippingLines(Response, Header, LogEntry, FulfillmentCache);
        EcomVirtualItemMgt.UpdateVirtualItemInformationInHeader(EcomSalesHeader);
    end;

    local procedure ProcessEcommerceShippingLines(Response: JsonToken; Header: RecordRef; LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache");
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        LineToken: JsonToken;
        ShippingLineJsonToken: JsonToken;
        ShippingLinesJsonToken: JsonToken;
        LineType: Enum "NPR Ecom Sales Line Type";
        ApplyToSalesDocument: Boolean;
    begin
        ShippingLinesJsonToken := JsonHelper.GetJsonToken(Response, 'data.order.shippingLines');
        if ShippingLinesJsonToken.AsArray().Count = 0 then
            exit;

        ApplyToSalesDocument := ResolveDocumentHeader(Header, SalesHeader, EcomSalesHeader);

        foreach ShippingLineJsonToken in ShippingLinesJsonToken.AsArray() do begin
            ShippingLineJsonToken.SelectToken('node', LineToken);
            if JsonHelper.GetJDecimal(LineToken, 'originalPriceSet.presentmentMoney.amount', false) <> 0 then
                if ApplyToSalesDocument then
                    ProcessShippingLine(LineToken, SalesHeader, LogEntry."Store Code")
                else
                    InsertEcommerceSalesLine(LineToken, EcomSalesHeader, LogEntry, LineType::"Shipment Fee", FulfillmentCache)
        end;
    end;

    local procedure ProcessEcommerceSaleLines(Response: JsonToken; Header: RecordRef; LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"; IsCreatePath: Boolean);
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        TempPreparedFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        SalesHeader: Record "Sales Header";
        LineToken: JsonToken;
        SalesLineJsonToken: JsonToken;
        SalesLinesJsonToken: JsonToken;
        SalesLineByOrderLineIds: Dictionary of [Text[30], RecordId];
        ApplyToSalesDocument: Boolean;
    begin
        GetSalesLinesJsonToken(SalesLinesJsonToken, Response);
        ApplyToSalesDocument := ResolveDocumentHeader(Header, SalesHeader, EcomSalesHeader);

        if ApplyToSalesDocument then begin
            GetAssignedIdsForExistingSalesLines(SalesHeader, SalesLineByOrderLineIds);
            FulfillmentCache.PrepareFulfillmentBufferSnapshot(TempPreparedFulfillmentBuffer);
        end;

        foreach SalesLineJsonToken in SalesLinesJsonToken.AsArray() do begin
            SalesLineJsonToken.SelectToken('node', LineToken);
            if ApplyToSalesDocument then begin
                if not IsRemovedLineToSkip(LineToken, SalesLineByOrderLineIds) then
                    ProcessSaleLine(LineToken, SalesHeader, LogEntry, SalesLineByOrderLineIds, TempPreparedFulfillmentBuffer, FulfillmentCache, IsCreatePath);
            end else
                if not IsProductRemoved(LineToken) then
                    ProcessEcommerceSalesLine(LineToken, EcomSalesHeader, LogEntry, FulfillmentCache);
        end;
    end;

    local procedure GetAssignedIdsForExistingSalesLines(SalesHeader: Record "Sales Header"; var SalesLineByOrderLineIds: Dictionary of [Text[30], RecordId])
    var
        SalesLine: Record "Sales Line";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyOrderLineId: Text[30];
    begin
        Clear(SalesLineByOrderLineIds);
        Clear(_SplitOrderLineIds);
        SalesLine.Reset();
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        if SalesLine.FindSet() then
            repeat
                SpfyOrderLineId := CopyStr(SpfyAssignedIDMgt.GetAssignedShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 1, 30);
                if SpfyOrderLineId <> '' then
                    if not SalesLineByOrderLineIds.ContainsKey(SpfyOrderLineId) then
                        SalesLineByOrderLineIds.Add(SpfyOrderLineId, SalesLine.RecordId())
                    else
                        if not _SplitOrderLineIds.Contains(SpfyOrderLineId) then
                            _SplitOrderLineIds.Add(SpfyOrderLineId);
            until SalesLine.Next() = 0;
    end;

    local procedure ResolveDocumentHeader(Header: RecordRef; var SalesHeader: Record "Sales Header"; var EcomSalesHeader: Record "NPR Ecom Sales Header") UpdateSalesDoc: Boolean;
    var
        UnsupportedErr: Label 'Unsupported header type %1', Comment = '%1= table ID';
    begin
        case Header.Number() of
            Database::"NPR Ecom Sales Header":
                Header.SetTable(EcomSalesHeader);
            Database::"Sales Header":
                begin
                    Header.SetTable(SalesHeader);
                    UpdateSalesDoc := true;
                end;
            else
                Error(UnsupportedErr, Header.Number());
        end;
    end;

    local procedure ProcessSaleLine(SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; var SalesLineByOrderLineIds: Dictionary of [Text[30], RecordId]; var PreparedFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"; IsCreatePath: Boolean)
    var
        SalesLine: Record "Sales Line";
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        OrderLineId: Text[30];
        IsHandled: Boolean;
        IsNewLine: Boolean;
        SalesLineResolved: Boolean;
    begin
        SpfyIntegrationEvents.OnBeforeUpdateSalesLine(SalesLineJsonToken, SalesHeader, SalesLine, IsHandled);
        if IsHandled then
            exit;

        OrderLineId := CopyStr(OrderMgt.GetNumericId(JsonHelper.GetJText(SalesLineJsonToken, 'id', true)), 1, MaxStrLen(OrderLineId));

        if FulfillmentCache.GetFulfillmentLineFromSnapshot(OrderLineId, PreparedFulfillmentBuffer, TempSpfyFulfillmentBuffer)
        then begin
            if GetSalesLineByOrderLineId(SalesLineByOrderLineIds, TempSpfyFulfillmentBuffer."Order Line ID", SalesLine)
            then
                ValidateAndUpdateExistingSalesLineFromShopify(SalesLine, TempSpfyFulfillmentBuffer, SalesLineJsonToken, SalesHeader, LogEntry, FulfillmentCache, IsCreatePath)
            else begin
                HandleNewSalesLine(SalesLine, SalesLineJsonToken, SalesHeader, LogEntry, TempSpfyFulfillmentBuffer, FulfillmentCache);
                IsNewLine := true;
            end;
            SalesLineResolved := true;
        end else begin
            SalesLineResolved := ResetQuantitiesForLineWithoutFulfillment(OrderLineId, SalesLineJsonToken, SalesHeader, LogEntry, SalesLineByOrderLineIds, SalesLine, FulfillmentCache, IsCreatePath);
            if not SalesLineResolved then begin
                TempSpfyFulfillmentBuffer."Order Line ID" := OrderLineId;
                HandleNewSalesLine(SalesLine, SalesLineJsonToken, SalesHeader, LogEntry, TempSpfyFulfillmentBuffer, FulfillmentCache);
                IsNewLine := true;
                SalesLineResolved := true;
            end;
        end;

        if SalesLineResolved then
            SpfyIntegrationEvents.OnAfterUpdateSalesLine(SalesLineJsonToken, SalesHeader, SalesLine, IsNewLine);
    end;

    local procedure HandleNewSalesLine(var SalesLine: Record "Sales Line"; SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        ItemVariant: Record "Item Variant";
        SalesLineIds: List of [RecordId];
        NewSalesLineId: RecordId;
    begin
        if OrderLineIsVirtualItem(LogEntry."Store Code", SalesLineJsonToken, TempSpfyFulfillmentBuffer."Order Line ID", ItemVariant) then
            Error(VirtualItemExtraErr, JsonHelper.GetJText(SalesLineJsonToken, 'name', false), _SpfyAPIOrderHelper.LineOrderedQuantity(SalesLineJsonToken));

        InitNewSalesLine(SalesLine, SalesHeader);
        AddNewSaleLine(SalesLine, SalesLineJsonToken, SalesHeader, LogEntry, TempSpfyFulfillmentBuffer, ItemVariant, FulfillmentCache);

        if TempSpfyFulfillmentBuffer."Fulfilled Quantity" <= 0 then
            exit;
        if not SpfyIntegrationMgt.IsSetLocationFromFulfillment(LogEntry."Store Code") then
            exit;
        NewSalesLineId := SalesLine.RecordId();
        SalesLineIds.Add(NewSalesLineId);
        if UpdateSalesLinesToShippedLocations(SalesLineJsonToken, SalesHeader, LogEntry, TempSpfyFulfillmentBuffer."Order Line ID", TempSpfyFulfillmentBuffer."Fulfilled Quantity", SalesLineIds, FulfillmentCache) then
            SalesLine.Get(NewSalesLineId);
    end;

    local procedure ValidateAndUpdateExistingSalesLineFromShopify(var SalesLine: Record "Sales Line"; TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"; IsCreatePath: Boolean)
    var
        SalesLineIds: List of [RecordId];
        FirstSalesLineId: RecordId;
        Updated: Boolean;
    begin
        if OrderLineIsVirtualItem(LogEntry."Store Code", SalesLineJsonToken, TempSpfyFulfillmentBuffer."Order Line ID") then begin
            if not IsCreatePath then
                if IsVirtualLineChanged(TempSpfyFulfillmentBuffer, SalesLine, SalesLineJsonToken) then
                    Error(VirtualItemExtraErr, SalesLine.Description, _SpfyAPIOrderHelper.LineOrderedQuantity(SalesLineJsonToken));
            exit;
        end;

        FirstSalesLineId := SalesLine.RecordId();
        if SpfyIntegrationMgt.IsSetLocationFromFulfillment(LogEntry."Store Code") then begin
            GetDocumentSalesLinesForOrderLine(SalesHeader, TempSpfyFulfillmentBuffer."Order Line ID", SalesLineIds);
            Updated := UpdateSalesLinesToShippedLocations(SalesLineJsonToken, SalesHeader, LogEntry, TempSpfyFulfillmentBuffer."Order Line ID", TempSpfyFulfillmentBuffer."Fulfilled Quantity", SalesLineIds, FulfillmentCache);
        end;
        if (not Updated) and _SplitOrderLineIds.Contains(TempSpfyFulfillmentBuffer."Order Line ID") then begin
            GetDocumentSalesLinesForOrderLine(SalesHeader, TempSpfyFulfillmentBuffer."Order Line ID", SalesLineIds);
            SpreadShippedQuantityOverSplitLines(SalesLineJsonToken, SalesHeader, LogEntry, TempSpfyFulfillmentBuffer."Order Line ID", TempSpfyFulfillmentBuffer."Fulfilled Quantity", SalesLineIds);
            Updated := true;
        end;
        if Updated then begin
            SalesLine.Get(FirstSalesLineId);
            exit;
        end;

        UpdateSalesLineFromShopify(SalesLine, TempSpfyFulfillmentBuffer, SalesLineJsonToken, SalesHeader, LogEntry);
    end;

    local procedure GetDocumentSalesLinesForOrderLine(SalesHeader: Record "Sales Header"; ShopifyOrderLineId: Text[30]; var SalesLineIds: List of [RecordId])
    var
        SalesLine: Record "Sales Line";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        Clear(SalesLineIds);
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Line", "NPR Spfy ID Type"::"Entry ID", ShopifyOrderLineId, ShopifyAssignedID);
        if not ShopifyAssignedID.FindSet() then
            exit;
        repeat
            if SalesLine.Get(ShopifyAssignedID."BC Record ID") then
                if (SalesLine."Document Type" = SalesHeader."Document Type") and (SalesLine."Document No." = SalesHeader."No.") then
                    SalesLineIds.Add(SalesLine.RecordId());
        until ShopifyAssignedID.Next() = 0;
    end;

    local procedure UpdateSalesLinesToShippedLocations(SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyOrderLineId: Text[30]; FulfilledQuantity: Decimal; SalesLineIds: List of [RecordId]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        TempSalesLine: Record "Sales Line" temporary;
        ShippedByLocation: Dictionary of [Code[10], Decimal];
        TargetQtyByLineNo: Dictionary of [Integer, Decimal];
        NewLocationByLineNo: Dictionary of [Integer, Code[10]];
        AddedLocationCodes: List of [Code[10]];
        AddedQuantities: List of [Decimal];
        PinnedLineNos: List of [Integer];
    begin
        if not CollectStockSalesLines(SalesLineIds, TempSalesLine) then
            exit(false);
        if not BuildShippedQuantityByLocation(LogEntry."Store Code", ShopifyOrderLineId, FulfilledQuantity, SalesHeader."Location Code", TempSalesLine, ShippedByLocation, FulfillmentCache) then
            exit(false);

        CollectPinnedLines(TempSalesLine, PinnedLineNos);
        KeepPostedQuantities(TempSalesLine, ShippedByLocation, TargetQtyByLineNo);
        AssignShippedQuantities(TempSalesLine, PinnedLineNos, ShippedByLocation, TargetQtyByLineNo, NewLocationByLineNo, AddedLocationCodes, AddedQuantities);
        ApplyShippedQuantities(SalesLineJsonToken, SalesHeader, LogEntry, ShopifyOrderLineId, TempSalesLine, PinnedLineNos, TargetQtyByLineNo, NewLocationByLineNo, AddedLocationCodes, AddedQuantities);
        exit(true);
    end;

    local procedure CollectStockSalesLines(SalesLineIds: List of [RecordId]; var TempSalesLine: Record "Sales Line" temporary): Boolean
    var
        Item: Record Item;
        SalesLine: Record "Sales Line";
        SalesLineId: RecordId;
    begin
        foreach SalesLineId in SalesLineIds do begin
            SalesLine.Get(SalesLineId);
            if SalesLine.Type <> SalesLine.Type::Item then
                exit(false);
            if not Item.Get(SalesLine."No.") then
                exit(false);
            if not CanUseFulfillmentLocation(Item) then
                exit(false);
            TempSalesLine := SalesLine;
            TempSalesLine.Insert();
        end;
        exit(not TempSalesLine.IsEmpty());
    end;

    local procedure CollectPinnedLines(var TempSalesLine: Record "Sales Line" temporary; var PinnedLineNos: List of [Integer])
    begin
        Clear(PinnedLineNos);
        TempSalesLine.FindSet();
        repeat
            if not SalesLineCanChangeLocation(TempSalesLine) then
                PinnedLineNos.Add(TempSalesLine."Line No.");
        until TempSalesLine.Next() = 0;
    end;

    local procedure FirstUnpinnedLineNo(var TempSalesLine: Record "Sales Line" temporary; PinnedLineNos: List of [Integer]): Integer
    begin
        TempSalesLine.FindSet();
        repeat
            if not PinnedLineNos.Contains(TempSalesLine."Line No.") then
                exit(TempSalesLine."Line No.");
        until TempSalesLine.Next() = 0;
        TempSalesLine.FindFirst();
        exit(TempSalesLine."Line No.");
    end;

    local procedure FinalLineQuantity(SalesLine: Record "Sales Line"; TargetQty: Decimal; PinnedLineNos: List of [Integer]): Decimal
    begin
        if PinnedLineNos.Contains(SalesLine."Line No.") and (TargetQty < SalesLine.Quantity) then
            if not SalesLineCanChangeQuantity(SalesLine) then
                exit(SalesLine.Quantity);
        exit(TargetQty);
    end;

    local procedure CanUseFulfillmentLocation(Item: Record Item): Boolean
    begin
        if Item.Type <> Item.Type::Inventory then
            exit(false);
        exit(DetermineItemSubtype(Item) = Enum::"NPR Ecom Sales Line Subtype"::Item);
    end;

    local procedure SalesLineCanChangeLocation(SalesLine: Record "Sales Line"): Boolean
    begin
        if SalesLine."Qty. to Asm. to Order (Base)" <> 0 then
            exit(false);
        exit(SalesLineCanChangeQuantity(SalesLine));
    end;

    local procedure SalesLineCanChangeQuantity(SalesLine: Record "Sales Line"): Boolean
    var
        ReservationEntry: Record "Reservation Entry";
    begin
        if (SalesLine."Purch. Order Line No." <> 0) or (SalesLine."Special Order Purch. Line No." <> 0) then
            exit(false);
        ReservationEntry.SetSourceFilter(Database::"Sales Line", SalesLine."Document Type".AsInteger(), SalesLine."Document No.", SalesLine."Line No.", true);
        ReservationEntry.SetFilter("Item Tracking", '<>%1', ReservationEntry."Item Tracking"::None);
        exit(ReservationEntry.IsEmpty());
    end;

    local procedure BuildShippedQuantityByLocation(ShopifyStoreCode: Code[20]; ShopifyOrderLineId: Text[30]; FulfilledQuantity: Decimal; DocumentLocationCode: Code[10]; var TempSalesLine: Record "Sales Line" temporary; var ShippedByLocation: Dictionary of [Code[10], Decimal]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        TempShippedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        FromFulfillmentOrders: Boolean;
        ShippedQty: Decimal;
    begin
        Clear(ShippedByLocation);
        if not FulfillmentCache.GetShippedLocations(ShopifyOrderLineId, TempShippedLocations) then begin
            if not FulfillmentCache.GetAssignedLocations(ShopifyOrderLineId, TempShippedLocations) then
                exit(false);
            FromFulfillmentOrders := true;
        end;

        TempShippedLocations.FindSet();
        repeat
            if TempShippedLocations."Fulfilled Quantity" > 0 then begin
                AddShippedQuantity(ShippedByLocation, ResolveShippedLocationCode(ShopifyStoreCode, TempShippedLocations."Location ID", DocumentLocationCode, TempSalesLine), TempShippedLocations."Fulfilled Quantity");
                ShippedQty += TempShippedLocations."Fulfilled Quantity";
            end;
        until TempShippedLocations.Next() = 0;

        if ShippedQty > FulfilledQuantity then
            exit(false);
        if ShippedQty < FulfilledQuantity then begin
            if FromFulfillmentOrders then
                exit(false);
            AddShippedQuantity(ShippedByLocation, '', FulfilledQuantity - ShippedQty);
        end;
        exit(ShippedByLocation.Count() > 0);
    end;

    local procedure ResolveShippedLocationCode(ShopifyStoreCode: Code[20]; ShopifyLocationId: Text[30]; DocumentLocationCode: Code[10]; var TempSalesLine: Record "Sales Line" temporary): Code[10]
    var
        Location: Record Location;
    begin
        if not _SpfyStoreLinkMgt.MarkLocationsLinkedToShopifyLocation(ShopifyStoreCode, ShopifyLocationId, Location) then begin
            if ShopifyLocationId = '' then
                exit('');
            exit(DocumentLocationCode);
        end;
        if TempSalesLine.FindSet() then
            repeat
                if Location.Get(TempSalesLine."Location Code") then
                    if Location.Mark() then
                        exit(TempSalesLine."Location Code");
            until TempSalesLine.Next() = 0;
        if DocumentLocationCode <> '' then
            if Location.Get(DocumentLocationCode) then
                if Location.Mark() then
                    exit(DocumentLocationCode);
        Location.FindFirst();
        exit(Location.Code);
    end;

    local procedure AddShippedQuantity(var ShippedByLocation: Dictionary of [Code[10], Decimal]; LocationCode: Code[10]; Quantity: Decimal)
    begin
        if ShippedByLocation.ContainsKey(LocationCode) then
            ShippedByLocation.Set(LocationCode, ShippedByLocation.Get(LocationCode) + Quantity)
        else
            ShippedByLocation.Add(LocationCode, Quantity);
    end;

    local procedure KeepPostedQuantities(var TempSalesLine: Record "Sales Line" temporary; var ShippedByLocation: Dictionary of [Code[10], Decimal]; var TargetQtyByLineNo: Dictionary of [Integer, Decimal])
    var
        LineLocationCodes: List of [Code[10]];
        LocationCode: Code[10];
        QtyLeftToTake: Decimal;
    begin
        TempSalesLine.FindSet();
        repeat
            TargetQtyByLineNo.Add(TempSalesLine."Line No.", TempSalesLine."Quantity Shipped");
            if not LineLocationCodes.Contains(TempSalesLine."Location Code") then
                LineLocationCodes.Add(TempSalesLine."Location Code");
        until TempSalesLine.Next() = 0;

        TempSalesLine.FindSet();
        repeat
            QtyLeftToTake := TakeShippedQuantity(ShippedByLocation, TempSalesLine."Location Code", TempSalesLine."Quantity Shipped");
            foreach LocationCode in ShippedByLocation.Keys() do
                if not LineLocationCodes.Contains(LocationCode) then
                    QtyLeftToTake := TakeShippedQuantity(ShippedByLocation, LocationCode, QtyLeftToTake);
            foreach LocationCode in ShippedByLocation.Keys() do
                QtyLeftToTake := TakeShippedQuantity(ShippedByLocation, LocationCode, QtyLeftToTake);
        until TempSalesLine.Next() = 0;
    end;

    local procedure TakeShippedQuantity(var ShippedByLocation: Dictionary of [Code[10], Decimal]; LocationCode: Code[10]; Quantity: Decimal) QtyLeftToTake: Decimal
    var
        ShippedQty: Decimal;
    begin
        QtyLeftToTake := Quantity;
        if QtyLeftToTake <= 0 then
            exit;
        if not ShippedByLocation.Get(LocationCode, ShippedQty) then
            exit;
        if ShippedQty > QtyLeftToTake then
            ShippedQty := QtyLeftToTake;
        ShippedByLocation.Set(LocationCode, ShippedByLocation.Get(LocationCode) - ShippedQty);
        QtyLeftToTake -= ShippedQty;
    end;

    local procedure AssignShippedQuantities(var TempSalesLine: Record "Sales Line" temporary; PinnedLineNos: List of [Integer]; var ShippedByLocation: Dictionary of [Code[10], Decimal]; var TargetQtyByLineNo: Dictionary of [Integer, Decimal]; var NewLocationByLineNo: Dictionary of [Integer, Code[10]]; var AddedLocationCodes: List of [Code[10]]; var AddedQuantities: List of [Decimal])
    var
        LinesAtShippedLocation: List of [Integer];
        LocationCode: Code[10];
        LineRoom: Decimal;
        ShippedQty: Decimal;
    begin
        TempSalesLine.FindSet();
        repeat
            if PinnedLineNos.Contains(TempSalesLine."Line No.") then begin
                LineRoom := TempSalesLine.Quantity - TargetQtyByLineNo.Get(TempSalesLine."Line No.");
                ShippedQty := LineRoom - TakeShippedQuantity(ShippedByLocation, TempSalesLine."Location Code", LineRoom);
            end else
                ShippedQty := TakeAllShippedQuantity(ShippedByLocation, TempSalesLine."Location Code");
            if ShippedQty > 0 then begin
                TargetQtyByLineNo.Set(TempSalesLine."Line No.", TargetQtyByLineNo.Get(TempSalesLine."Line No.") + ShippedQty);
                LinesAtShippedLocation.Add(TempSalesLine."Line No.");
            end;
        until TempSalesLine.Next() = 0;

        ShippedQty := TakeAllShippedQuantity(ShippedByLocation, '');
        if ShippedQty > 0 then
            AssignUnlinkedShippedQuantity(TempSalesLine, PinnedLineNos, ShippedQty, LinesAtShippedLocation, TargetQtyByLineNo);

        foreach LocationCode in ShippedByLocation.Keys() do begin
            ShippedQty := TakeAllShippedQuantity(ShippedByLocation, LocationCode);
            if ShippedQty > 0 then
                if FindLineToMove(TempSalesLine, PinnedLineNos, TargetQtyByLineNo, NewLocationByLineNo) then begin
                    NewLocationByLineNo.Add(TempSalesLine."Line No.", LocationCode);
                    TargetQtyByLineNo.Set(TempSalesLine."Line No.", ShippedQty);
                end else begin
                    ShippedQty := FillPinnedLines(TempSalesLine, PinnedLineNos, ShippedQty, TargetQtyByLineNo);
                    if ShippedQty > 0 then begin
                        AddedLocationCodes.Add(LocationCode);
                        AddedQuantities.Add(ShippedQty);
                    end;
                end;
        end;
    end;

    local procedure FillPinnedLines(var TempSalesLine: Record "Sales Line" temporary; PinnedLineNos: List of [Integer]; ShippedQty: Decimal; var TargetQtyByLineNo: Dictionary of [Integer, Decimal]) QtyLeft: Decimal
    var
        LineQty: Decimal;
    begin
        QtyLeft := ShippedQty;
        if PinnedLineNos.Count() = 0 then
            exit;
        TempSalesLine.FindSet();
        repeat
            if PinnedLineNos.Contains(TempSalesLine."Line No.") then begin
                LineQty := TempSalesLine.Quantity - TargetQtyByLineNo.Get(TempSalesLine."Line No.");
                if LineQty > QtyLeft then
                    LineQty := QtyLeft;
                if LineQty > 0 then begin
                    TargetQtyByLineNo.Set(TempSalesLine."Line No.", TargetQtyByLineNo.Get(TempSalesLine."Line No.") + LineQty);
                    QtyLeft -= LineQty;
                end;
            end;
        until (TempSalesLine.Next() = 0) or (QtyLeft = 0);
    end;

    local procedure TakeAllShippedQuantity(var ShippedByLocation: Dictionary of [Code[10], Decimal]; LocationCode: Code[10]) ShippedQty: Decimal
    begin
        if not ShippedByLocation.Get(LocationCode, ShippedQty) then
            exit(0);
        ShippedByLocation.Set(LocationCode, 0);
    end;

    local procedure AssignUnlinkedShippedQuantity(var TempSalesLine: Record "Sales Line" temporary; PinnedLineNos: List of [Integer]; ShippedQty: Decimal; LinesAtShippedLocation: List of [Integer]; var TargetQtyByLineNo: Dictionary of [Integer, Decimal])
    var
        LineQty: Decimal;
        FirstOtherLineNo: Integer;
    begin
        TempSalesLine.FindSet();
        repeat
            if not LinesAtShippedLocation.Contains(TempSalesLine."Line No.") then begin
                if (FirstOtherLineNo = 0) and not PinnedLineNos.Contains(TempSalesLine."Line No.") then
                    FirstOtherLineNo := TempSalesLine."Line No.";
                LineQty := TempSalesLine.Quantity - TargetQtyByLineNo.Get(TempSalesLine."Line No.");
                if LineQty > ShippedQty then
                    LineQty := ShippedQty;
                if LineQty > 0 then begin
                    TargetQtyByLineNo.Set(TempSalesLine."Line No.", TargetQtyByLineNo.Get(TempSalesLine."Line No.") + LineQty);
                    ShippedQty -= LineQty;
                end;
            end;
        until (TempSalesLine.Next() = 0) or (ShippedQty = 0);
        if ShippedQty = 0 then
            exit;

        if FirstOtherLineNo = 0 then
            FirstOtherLineNo := FirstUnpinnedLineNo(TempSalesLine, PinnedLineNos);
        TargetQtyByLineNo.Set(FirstOtherLineNo, TargetQtyByLineNo.Get(FirstOtherLineNo) + ShippedQty);
    end;

    local procedure FindLineToMove(var TempSalesLine: Record "Sales Line" temporary; PinnedLineNos: List of [Integer]; TargetQtyByLineNo: Dictionary of [Integer, Decimal]; NewLocationByLineNo: Dictionary of [Integer, Code[10]]): Boolean
    begin
        TempSalesLine.FindSet();
        repeat
            if (TempSalesLine."Quantity Shipped" = 0) and (TargetQtyByLineNo.Get(TempSalesLine."Line No.") = 0) and (not NewLocationByLineNo.ContainsKey(TempSalesLine."Line No.")) and (not PinnedLineNos.Contains(TempSalesLine."Line No.")) then
                exit(true);
        until TempSalesLine.Next() = 0;
        exit(false);
    end;

    local procedure ApplyShippedQuantities(SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyOrderLineId: Text[30]; var TempSalesLine: Record "Sales Line" temporary; PinnedLineNos: List of [Integer]; TargetQtyByLineNo: Dictionary of [Integer, Decimal]; NewLocationByLineNo: Dictionary of [Integer, Code[10]]; AddedLocationCodes: List of [Code[10]]; AddedQuantities: List of [Decimal])
    var
        SalesLine: Record "Sales Line";
        AddedQtyBySourceLineNo: Dictionary of [Integer, Decimal];
        NewLocationCode: Code[10];
        AllocatedDiscount: Decimal;
        AmountRoundingPrecision: Decimal;
        LineQty: Decimal;
        ShippedQty: Decimal;
        TotalDiscount: Decimal;
        TotalQty: Decimal;
        Index: Integer;
        LinesLeftWithQty: Integer;
    begin
        TempSalesLine.FindSet();
        repeat
            CountLineQuantity(TargetQtyByLineNo.Get(TempSalesLine."Line No."), TotalQty, LinesLeftWithQty);
        until TempSalesLine.Next() = 0;
        foreach LineQty in AddedQuantities do
            CountLineQuantity(LineQty, TotalQty, LinesLeftWithQty);
        TotalDiscount := CalcProratedLineDiscount(SalesLineJsonToken, TotalQty, _SpfyAPIOrderHelper.LineDiscountBaseQuantity(SalesLineJsonToken));
        AmountRoundingPrecision := CurrencyAmountRoundingPrecision(SalesHeader."Currency Code");

        TempSalesLine.FindSet();
        repeat
            SalesLine.Get(TempSalesLine."Document Type", TempSalesLine."Document No.", TempSalesLine."Line No.");
            if NewLocationByLineNo.Get(SalesLine."Line No.", NewLocationCode) then
                MoveSalesLineToLocation(SalesLine, NewLocationCode);
            ShippedQty := TargetQtyByLineNo.Get(SalesLine."Line No.");
            LineQty := FinalLineQuantity(TempSalesLine, ShippedQty, PinnedLineNos);
            UpdateShippedSalesLine(SalesLine, SalesLineJsonToken, SalesHeader, LogEntry, LineQty, ShippedQty, WholeLineDiscount(LineDiscountShare(TotalDiscount, ShippedQty, TotalQty, AmountRoundingPrecision, LinesLeftWithQty, AllocatedDiscount), LineQty, ShippedQty, AmountRoundingPrecision));
        until TempSalesLine.Next() = 0;

        for Index := 1 to AddedLocationCodes.Count() do begin
            LineQty := AddedQuantities.Get(Index);
            FindLineThatGaveUpUnits(TempSalesLine, TargetQtyByLineNo, PinnedLineNos, LineQty, AddedQtyBySourceLineNo);
            AddSalesLineAtLocation(TempSalesLine, SalesHeader, ShopifyOrderLineId, AddedLocationCodes.Get(Index), SalesLine);
            UpdateShippedSalesLine(SalesLine, SalesLineJsonToken, SalesHeader, LogEntry, LineQty, LineQty, LineDiscountShare(TotalDiscount, LineQty, TotalQty, AmountRoundingPrecision, LinesLeftWithQty, AllocatedDiscount));
        end;
    end;

    local procedure FindLineThatGaveUpUnits(var TempSalesLine: Record "Sales Line" temporary; TargetQtyByLineNo: Dictionary of [Integer, Decimal]; PinnedLineNos: List of [Integer]; AddedQty: Decimal; var AddedQtyBySourceLineNo: Dictionary of [Integer, Decimal])
    var
        AlreadyAddedQty: Decimal;
    begin
        TempSalesLine.FindSet();
        repeat
            if not AddedQtyBySourceLineNo.Get(TempSalesLine."Line No.", AlreadyAddedQty) then
                AlreadyAddedQty := 0;
            if FinalLineQuantity(TempSalesLine, TargetQtyByLineNo.Get(TempSalesLine."Line No."), PinnedLineNos) + AlreadyAddedQty < TempSalesLine.Quantity then begin
                AddedQtyBySourceLineNo.Set(TempSalesLine."Line No.", AlreadyAddedQty + AddedQty);
                exit;
            end;
        until TempSalesLine.Next() = 0;
        TempSalesLine.FindFirst();
    end;

    local procedure CountLineQuantity(LineQty: Decimal; var TotalQty: Decimal; var LinesWithQty: Integer)
    begin
        TotalQty += LineQty;
        if LineQty > 0 then
            LinesWithQty += 1;
    end;

    local procedure CurrencyAmountRoundingPrecision(CurrencyCode: Code[10]): Decimal
    var
        Currency: Record Currency;
    begin
        if CurrencyCode <> '' then
            if not Currency.Get(CurrencyCode) then
                CurrencyCode := '';
        Currency.Initialize(CurrencyCode);
        exit(Currency."Amount Rounding Precision");
    end;

    local procedure LineDiscountShare(TotalDiscount: Decimal; LineQty: Decimal; TotalQty: Decimal; AmountRoundingPrecision: Decimal; var LinesLeftWithQty: Integer; var AllocatedDiscount: Decimal) LineDiscount: Decimal
    begin
        if (LineQty <= 0) or (TotalQty <= 0) then
            exit(0);
        LinesLeftWithQty -= 1;
        if LinesLeftWithQty = 0 then
            LineDiscount := Round(TotalDiscount - AllocatedDiscount, AmountRoundingPrecision)
        else
            LineDiscount := Round(TotalDiscount * LineQty / TotalQty, AmountRoundingPrecision, '<');
        AllocatedDiscount += LineDiscount;
    end;

    local procedure WholeLineDiscount(ShopifyQtyDiscount: Decimal; LineQty: Decimal; ShopifyQty: Decimal; AmountRoundingPrecision: Decimal): Decimal
    begin
        if (ShopifyQty <= 0) or (LineQty <= ShopifyQty) then
            exit(ShopifyQtyDiscount);
        exit(Round(ShopifyQtyDiscount * LineQty / ShopifyQty, AmountRoundingPrecision));
    end;

    local procedure MoveSalesLineToLocation(var SalesLine: Record "Sales Line"; LocationCode: Code[10])
    begin
        if SalesLine."Location Code" = LocationCode then
            exit;
        CancelSalesLineReservations(SalesLine);
        SalesLine.Find();
        SalesLine.Validate("Location Code", LocationCode);
    end;

    local procedure CancelSalesLineReservations(SalesLine: Record "Sales Line")
    var
        ReservationEntry: Record "Reservation Entry";
        ReservationEngineMgt: Codeunit "Reservation Engine Mgt.";
        SalesLineSideByEntryNo: Dictionary of [Integer, Boolean];
        EntryNo: Integer;
    begin
        ReservationEntry.SetSourceFilter(Database::"Sales Line", SalesLine."Document Type".AsInteger(), SalesLine."Document No.", SalesLine."Line No.", true);
        ReservationEntry.SetRange("Reservation Status", ReservationEntry."Reservation Status"::Reservation);
        if ReservationEntry.FindSet() then
            repeat
                SalesLineSideByEntryNo.Set(ReservationEntry."Entry No.", ReservationEntry.Positive);
            until ReservationEntry.Next() = 0;
        foreach EntryNo in SalesLineSideByEntryNo.Keys() do
            if ReservationEntry.Get(EntryNo, SalesLineSideByEntryNo.Get(EntryNo)) then
                if ReservationEntry."Reservation Status" = ReservationEntry."Reservation Status"::Reservation then
                    ReservationEngineMgt.CancelReservation(ReservationEntry);
    end;

    local procedure AddSalesLineAtLocation(SourceSalesLine: Record "Sales Line"; SalesHeader: Record "Sales Header"; ShopifyOrderLineId: Text[30]; LocationCode: Code[10]; var SalesLine: Record "Sales Line")
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        InitNewSalesLine(SalesLine, SalesHeader);
        SalesLine.Validate(Type, SalesLine.Type::Item);
        SalesLine.Validate("No.", SourceSalesLine."No.");
        SalesLine."Variant Code" := SourceSalesLine."Variant Code";
        SalesLine.Description := SourceSalesLine.Description;
        SalesLine."Description 2" := SourceSalesLine."Description 2";
        if SalesLine."Unit of Measure Code" <> SourceSalesLine."Unit of Measure Code" then
            SalesLine.Validate("Unit of Measure Code", SourceSalesLine."Unit of Measure Code");
        SalesLine."Shortcut Dimension 1 Code" := SourceSalesLine."Shortcut Dimension 1 Code";
        SalesLine."Shortcut Dimension 2 Code" := SourceSalesLine."Shortcut Dimension 2 Code";
        SalesLine."Dimension Set ID" := SourceSalesLine."Dimension Set ID";
        SalesLine.Validate("Location Code", LocationCode);
        SalesLine.Validate("VAT %", SourceSalesLine."VAT %");
        SalesLine."NPR Inc Ecom Sales Line Id" := SourceSalesLine."NPR Inc Ecom Sales Line Id";
        SalesLine.Modify(true);
        SpfyAssignedIDMgt.AssignShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyOrderLineId, false);
    end;

    local procedure UpdateShippedSalesLine(var SalesLine: Record "Sales Line"; SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; LineQty: Decimal; ShippedQty: Decimal; LineDiscountAmount: Decimal)
    var
        TempLineQuantity: Record "NPR Spfy Fulfillment Buffer" temporary;
    begin
        if SalesLine.Quantity <> LineQty then
            SalesLine.Validate(Quantity, LineQty);
        TempLineQuantity."Fulfilled Quantity" := ShippedQty;
        SetQuantityToShip(SalesLine, TempLineQuantity);
        if SalesLine."Qty. to Invoice" <> SalesLine.MaxQtyToInvoice() then
            SalesLine.Validate("Qty. to Invoice", SalesLine.MaxQtyToInvoice());
        GetGLSetup();
        OrderMgt.SetOrderLineUnitPriceAndDiscount(
            SalesHeader, LogEntry."Store Code",
            Round(JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true), GLSetup."Unit-Amount Rounding Precision"),
            LineDiscountAmount, SalesLine);
        SalesLine.Modify(true);
    end;

    local procedure SpreadShippedQuantityOverSplitLines(SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyOrderLineId: Text[30]; FulfilledQuantity: Decimal; SalesLineIds: List of [RecordId])
    var
        TempSalesLine: Record "Sales Line" temporary;
        TargetQtyByLineNo: Dictionary of [Integer, Decimal];
        NewLocationByLineNo: Dictionary of [Integer, Code[10]];
        AddedLocationCodes: List of [Code[10]];
        AddedQuantities: List of [Decimal];
        PinnedLineNos: List of [Integer];
    begin
        if not CopySalesLinesToTemp(SalesLineIds, TempSalesLine) then
            exit;
        CollectPinnedLines(TempSalesLine, PinnedLineNos);
        SpreadQuantityOverLines(TempSalesLine, PinnedLineNos, FulfilledQuantity, TargetQtyByLineNo);
        ApplyShippedQuantities(SalesLineJsonToken, SalesHeader, LogEntry, ShopifyOrderLineId, TempSalesLine, PinnedLineNos, TargetQtyByLineNo, NewLocationByLineNo, AddedLocationCodes, AddedQuantities);
    end;

    local procedure CopySalesLinesToTemp(SalesLineIds: List of [RecordId]; var TempSalesLine: Record "Sales Line" temporary): Boolean
    var
        SalesLine: Record "Sales Line";
        SalesLineId: RecordId;
    begin
        foreach SalesLineId in SalesLineIds do begin
            SalesLine.Get(SalesLineId);
            TempSalesLine := SalesLine;
            TempSalesLine.Insert();
        end;
        exit(not TempSalesLine.IsEmpty());
    end;

    local procedure SpreadQuantityOverLines(var TempSalesLine: Record "Sales Line" temporary; PinnedLineNos: List of [Integer]; TotalQty: Decimal; var TargetQtyByLineNo: Dictionary of [Integer, Decimal])
    var
        LineQty: Decimal;
        QtyLeft: Decimal;
        LeftoverLineNo: Integer;
    begin
        Clear(TargetQtyByLineNo);
        QtyLeft := TotalQty;
        TempSalesLine.FindSet();
        repeat
            TargetQtyByLineNo.Add(TempSalesLine."Line No.", TempSalesLine."Quantity Shipped");
            QtyLeft -= TempSalesLine."Quantity Shipped";
        until TempSalesLine.Next() = 0;
        if QtyLeft <= 0 then
            exit;

        TempSalesLine.FindSet();
        repeat
            LineQty := TempSalesLine.Quantity - TempSalesLine."Quantity Shipped";
            if LineQty > QtyLeft then
                LineQty := QtyLeft;
            if LineQty > 0 then begin
                TargetQtyByLineNo.Set(TempSalesLine."Line No.", TargetQtyByLineNo.Get(TempSalesLine."Line No.") + LineQty);
                QtyLeft -= LineQty;
            end;
        until (TempSalesLine.Next() = 0) or (QtyLeft = 0);
        if QtyLeft > 0 then begin
            LeftoverLineNo := FirstUnpinnedLineNo(TempSalesLine, PinnedLineNos);
            TargetQtyByLineNo.Set(LeftoverLineNo, TargetQtyByLineNo.Get(LeftoverLineNo) + QtyLeft);
        end;
    end;

    local procedure ResizeSplitLinesWithoutFulfillment(SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyOrderLineId: Text[30]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        SalesLine: Record "Sales Line";
        TempSalesLine: Record "Sales Line" temporary;
        SalesLineIds: List of [RecordId];
        TargetQtyByLineNo: Dictionary of [Integer, Decimal];
        AllocatedDiscount: Decimal;
        AmountRoundingPrecision: Decimal;
        LineQty: Decimal;
        TotalDiscount: Decimal;
        TotalQty: Decimal;
        LinesLeftWithQty: Integer;
        PinnedLineNos: List of [Integer];
    begin
        if LogEntry."Document Type" <> LogEntry."Document Type"::Order then
            exit;
        GetDocumentSalesLinesForOrderLine(SalesHeader, ShopifyOrderLineId, SalesLineIds);
        if not CopySalesLinesToTemp(SalesLineIds, TempSalesLine) then
            exit;
        CollectPinnedLines(TempSalesLine, PinnedLineNos);
        if not SizeSplitLinesByLocation(SalesLineJsonToken, SalesHeader, LogEntry, TempSalesLine, TargetQtyByLineNo, FulfillmentCache) then
            SpreadQuantityOverLines(TempSalesLine, PinnedLineNos, _SpfyAPIOrderHelper.LineOrderedQuantity(SalesLineJsonToken), TargetQtyByLineNo);

        TempSalesLine.FindSet();
        repeat
            CountLineQuantity(FinalLineQuantity(TempSalesLine, TargetQtyByLineNo.Get(TempSalesLine."Line No."), PinnedLineNos), TotalQty, LinesLeftWithQty);
        until TempSalesLine.Next() = 0;
        TotalDiscount := CalcProratedLineDiscount(SalesLineJsonToken, TotalQty, _SpfyAPIOrderHelper.LineDiscountBaseQuantity(SalesLineJsonToken));
        AmountRoundingPrecision := CurrencyAmountRoundingPrecision(SalesHeader."Currency Code");

        TempSalesLine.FindSet();
        repeat
            SalesLine.Get(TempSalesLine."Document Type", TempSalesLine."Document No.", TempSalesLine."Line No.");
            LineQty := FinalLineQuantity(TempSalesLine, TargetQtyByLineNo.Get(SalesLine."Line No."), PinnedLineNos);
            ResizeSplitLine(SalesLine, SalesLineJsonToken, SalesHeader, LogEntry, LineQty, LineDiscountShare(TotalDiscount, LineQty, TotalQty, AmountRoundingPrecision, LinesLeftWithQty, AllocatedDiscount));
        until TempSalesLine.Next() = 0;
    end;

    local procedure SizeSplitLinesByLocation(SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; var TempSalesLine: Record "Sales Line" temporary; var TargetQtyByLineNo: Dictionary of [Integer, Decimal]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
        QtyByLocation: Dictionary of [Code[10], Decimal];
        LocationCode: Code[10];
        LineQty: Decimal;
        LocationIndex: Integer;
    begin
        if not BuildFulfillmentLocationSplit(SalesLineJsonToken, LogEntry, Enum::"NPR Ecom Sales Line Type"::Item, SalesHeader."Location Code", LocationCodes, Quantities, FulfillmentCache) then
            exit(false);
        for LocationIndex := 1 to LocationCodes.Count() do begin
            LocationCode := LocationCodes.Get(LocationIndex);
            if LocationCode = '' then
                LocationCode := SalesHeader."Location Code";
            AddShippedQuantity(QtyByLocation, LocationCode, Quantities.Get(LocationIndex));
        end;

        Clear(TargetQtyByLineNo);
        TempSalesLine.FindSet();
        repeat
            LineQty := TakeAllShippedQuantity(QtyByLocation, TempSalesLine."Location Code");
            if LineQty < TempSalesLine."Quantity Shipped" then
                exit(false);
            TargetQtyByLineNo.Add(TempSalesLine."Line No.", LineQty);
        until TempSalesLine.Next() = 0;
        foreach LineQty in QtyByLocation.Values() do
            if LineQty <> 0 then
                exit(false);
        exit(true);
    end;

    local procedure ResizeSplitLine(var SalesLine: Record "Sales Line"; SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; LineQty: Decimal; LineDiscountAmount: Decimal)
    var
        PrevSalesLine: Text;
    begin
        PrevSalesLine := Format(SalesLine);
        if SalesLine.Quantity <> LineQty then
            SalesLine.Validate(Quantity, LineQty);
        GetGLSetup();
        OrderMgt.SetOrderLineUnitPriceAndDiscount(
            SalesHeader, LogEntry."Store Code",
            Round(JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true), GLSetup."Unit-Amount Rounding Precision"),
            LineDiscountAmount, SalesLine);
        if SalesLine."Qty. to Ship" <> 0 then
            SalesLine.Validate("Qty. to Ship", 0);
        if SalesLine."Qty. to Invoice" <> 0 then
            SalesLine.Validate("Qty. to Invoice", 0);
        if Format(SalesLine) <> PrevSalesLine then
            SalesLine.Modify(true);
    end;

    local procedure SingleFulfillmentLocation(ShopifyStoreCode: Code[20]; ItemNo: Code[20]; ShopifyOrderLineId: Text[30]; DocumentLocationCode: Code[10]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Code[10]
    var
        Item: Record Item;
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
    begin
        if not SpfyIntegrationMgt.IsSetLocationFromFulfillment(ShopifyStoreCode) then
            exit('');
        if not Item.Get(ItemNo) then
            exit('');
        if not CanUseFulfillmentLocation(Item) then
            exit('');
        if not FulfillmentCache.GetAssignedLocations(ShopifyOrderLineId, TempAssignedLocations) then
            exit('');
        if TempAssignedLocations.Count() <> 1 then
            exit('');
        TempAssignedLocations.FindFirst();
        exit(_SpfyStoreLinkMgt.GetLocationCodeFromShopifyLocationID(ShopifyStoreCode, TempAssignedLocations."Location ID", DocumentLocationCode));
    end;

    local procedure GetSalesLineByOrderLineId(var SalesLineByOrderLineId: Dictionary of [Text[30], RecordId]; OrderLineId: Text[30]; var SalesLine: Record "Sales Line"): Boolean
    var
        SalesLineRecId: RecordId;
    begin
        if not SalesLineByOrderLineId.Get(OrderLineId, SalesLineRecId) then
            exit(false);
        SalesLine.Get(SalesLineRecId);
        exit(true);
    end;

    local procedure ResetQuantitiesForLineWithoutFulfillment(OrderLineId: Text[30]; SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; var SalesLineByOrderLineId: Dictionary of [Text[30], RecordId]; var SalesLine: Record "Sales Line"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"; IsCreatePath: Boolean): Boolean
    var
        SalesLineRecId: RecordId;
        OrderedQty: Decimal;
        PrevSalesLine: Text;
        QuantityTakenFromShopify: Boolean;
    begin
        if not SalesLineByOrderLineId.Get(OrderLineId, SalesLineRecId) then
            exit(false);

        SalesLine.Get(SalesLineRecId);
        if IsCreatePath and IsVirtualItemSalesLine(SalesLine) then
            exit(true);
        if _SplitOrderLineIds.Contains(OrderLineId) then begin
            ResizeSplitLinesWithoutFulfillment(SalesLineJsonToken, SalesHeader, LogEntry, OrderLineId, FulfillmentCache);
            SalesLine.Get(SalesLineRecId);
            exit(true);
        end;
        OrderedQty := QuantityForLineWithoutFulfillment(SalesLineJsonToken, LogEntry, SalesLine, QuantityTakenFromShopify);
        PrevSalesLine := Format(SalesLine);

        if SalesLine.Quantity <> OrderedQty then
            SalesLine.Validate(Quantity, OrderedQty);

        // Where the quantity came from, the price comes from too. Taking it from Shopify means re-syncing it whether or
        // not it moved, so a price or discount edit on a still-unfulfilled line reaches BC. Keeping the Business Central
        // quantity means leaving the amounts alone as well - and the virtual line is why that matters: the fulfilled
        // path refuses exactly this delta with VirtualItemExtraErr (IsVirtualLineChanged compares Unit Price and Line
        // Discount Amount), so repricing here would invoice a provisioned ticket or voucher at an amount it was never
        // issued for.
        if QuantityTakenFromShopify then begin
            GetGLSetup();
            OrderMgt.SetOrderLineUnitPriceAndDiscount(SalesHeader, LogEntry."Store Code", Round(JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true), GLSetup."Unit-Amount Rounding Precision"),
                Round(CalcLineDiscountAmount(SalesLineJsonToken, SalesLine), GLSetup."Amount Rounding Precision"), SalesLine);
        end;
        if not IsVirtualItemSalesLine(SalesLine) then begin
            if SalesLine."Qty. to Ship" <> 0 then
                SalesLine.Validate("Qty. to Ship", 0);
            if SalesLine."Qty. to Invoice" <> 0 then
                SalesLine.Validate("Qty. to Invoice", 0);
        end;

        if Format(SalesLine) <> PrevSalesLine then
            SalesLine.Modify(true);

        exit(true);
    end;

    /// <summary>
    /// The quantity the line should carry when Shopify reports no fulfillment for it. "Without fulfillment" is the
    /// precondition of the whole path, not what this flag is about: within it the quantity is either taken from Shopify
    /// (the ordinary line) or kept at what Business Central already has - for a virtual item, or when the
    /// item could not be resolved. QuantityTakenFromShopify says which of the two happened, so the caller can source
    /// the price from the same place it sourced the quantity.
    /// </summary>
    local procedure QuantityForLineWithoutFulfillment(SalesLineJsonToken: JsonToken; LogEntry: Record "NPR Spfy Event Log Entry"; SalesLine: Record "Sales Line"; var QuantityTakenFromShopify: Boolean) OrderedQty: Decimal
    var
        LineIsVirtualItem: Boolean;
        ShopifyQty: Decimal;
        VirtualItemCheckSkippedLbl: Label 'Log entry %1, store %2: the virtual item check of an order line was skipped because the item could not be resolved, so the line keeps the quantity Business Central already has. %3', Locked = true;
    begin
        QuantityTakenFromShopify := false;
        if not TryOrderLineIsVirtualItem(LogEntry."Store Code", SalesLineJsonToken, LineIsVirtualItem) then begin
            // Tolerated on purpose - an unresolvable item, usually an unsynced SKU, must not block the whole order -
            // but not silently: the quantity below stays frozen at what BC has, and the virtual-item guard cannot run
            // at all, so the reason has to leave a trace before ClearLastError discards it.
            _SpfyEcomSalesDocPrcssr.LogTelemetry(
                StrSubstNo(VirtualItemCheckSkippedLbl, LogEntry."Entry No.", LogEntry."Store Code", GetLastErrorText()),
                'NPR_ShopifyAPI_VirtualItemCheckSkipped');
            ClearLastError();
            exit(SalesLine.Quantity);
        end;
        if LineIsVirtualItem then begin
            ShopifyQty := _SpfyAPIOrderHelper.LineOrderedQuantity(SalesLineJsonToken);
            if (ShopifyQty > 0) and (ShopifyQty <> SalesLine.Quantity) then
                Error(VirtualItemExtraErr, SalesLine.Description, ShopifyQty);
            exit(SalesLine.Quantity);
        end;

        QuantityTakenFromShopify := true;
        OrderedQty := _SpfyAPIOrderHelper.LineOrderedQuantity(SalesLineJsonToken);
        if OrderedQty < SalesLine."Quantity Shipped" then
            OrderedQty := SalesLine."Quantity Shipped";
    end;

    [TryFunction]
    local procedure TryOrderLineIsVirtualItem(ShopifyStoreCode: Code[20]; SalesLineJsonToken: JsonToken; var LineIsVirtualItem: Boolean)
    begin
        LineIsVirtualItem := OrderLineIsVirtualItem(ShopifyStoreCode, SalesLineJsonToken, '');
    end;

    local procedure UpdateSalesLineFromShopify(var SalesLine: Record "Sales Line"; TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; SalesLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        ExpectedUnitPrice: Decimal;
        ExpectedDiscount: Decimal;
    begin
        if SalesLine.Quantity <> TempSpfyFulfillmentBuffer."Fulfilled Quantity" then
            SalesLine.Validate(Quantity, TempSpfyFulfillmentBuffer."Fulfilled Quantity");
        SetQuantityToShip(SalesLine, TempSpfyFulfillmentBuffer);
        ExpectedUnitPrice := JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true);
        ExpectedDiscount := CalcLineDiscountAmount(SalesLineJsonToken, SalesLine);
        GetGLSetup();
        OrderMgt.SetOrderLineUnitPriceAndDiscount(
            SalesHeader, LogEntry."Store Code",
            Round(ExpectedUnitPrice, GLSetup."Unit-Amount Rounding Precision"),
            Round(ExpectedDiscount, GLSetup."Amount Rounding Precision"), SalesLine);
        SalesLine.Modify(true);
    end;

    internal procedure OrderLineIsVirtualItem(ShopifyStoreCode: Code[20]; SalesLineJsonToken: JsonToken; ShopifyOrderLineId: Text; var ItemVariant: Record "Item Variant"): Boolean
    var
        Item: Record Item;
    begin
        If EvaluateLineType(SalesLineJsonToken) = Enum::"NPR Ecom Sales Line Type"::Voucher then
            exit(true);
        ResolveShopifyItem(ShopifyStoreCode, SalesLineJsonToken, ShopifyOrderLineId, ItemVariant, Item);
        If DetermineItemSubtype(Item) in [Enum::"NPR Ecom Sales Line Subtype"::Membership, Enum::"NPR Ecom Sales Line Subtype"::Ticket, Enum::"NPR Ecom Sales Line Subtype"::Voucher] then
            exit(true);
        exit(false);
    end;

    internal procedure OrderLineIsVirtualItem(ShopifyStoreCode: Code[20]; SalesLineJsonToken: JsonToken; ShopifyOrderLineId: Text): Boolean
    var
        ItemVariant: Record "Item Variant";
    begin
        exit(OrderLineIsVirtualItem(ShopifyStoreCode, SalesLineJsonToken, ShopifyOrderLineId, ItemVariant));
    end;

    local procedure IsVirtualLineChanged(TempBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; SalesLine: Record "Sales Line"; SalesLineJsonToken: JsonToken): Boolean
    begin
        if SalesLine.Quantity <> TempBuffer."Fulfilled Quantity" then
            exit(true);

        if SalesLine."Line Discount Amount" <> CalcLineDiscountAmount(SalesLineJsonToken, SalesLine) then
            exit(true);

        GetGLSetup();
        if Round(SalesLine."Unit Price", GLSetup."Unit-Amount Rounding Precision") <> Round(JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true), GLSetup."Unit-Amount Rounding Precision") then
            exit(true);

        exit(false);
    end;

    internal procedure GetGLSetup()
    begin
        if GLSetupRetrieved then
            exit;

        GLSetup.Get();
        GLSetupRetrieved := true;
    end;

    local procedure ProcessShippingLine(ShippingLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; ShopifyStoreCode: Code[20])
    var
        SalesLine: Record "Sales Line";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        ShipmentFee: Decimal;
    begin
        ShipmentFee := JsonHelper.GetJDecimal(ShippingLineJsonToken, 'originalPriceSet.presentmentMoney.amount', false);
        if ShipmentFee = 0 then
            exit;

        if not GetShippingLineAssignedId(ShippingLineJsonToken, ShopifyAssignedID) then begin
            if AddNewShippingLine(SalesLine, ShippingLineJsonToken, SalesHeader, ShopifyStoreCode) then
                exit;
        end;

        SalesLine.Get(ShopifyAssignedID."BC Record ID");
        SetQtyAndPriceShippingLine(SalesLine, ShipmentFee, ShippingLineJsonToken);
        SalesLine.Modify(true);
        SpfyIntegrationEvents.OnAfterUpdateSalesLineShipmentFee(SalesHeader, SalesLine, false);
    end;

    local procedure GetShippingLineAssignedId(ShippingLineJsonToken: JsonToken; var ShopifyAssignedID: Record "NPR Spfy Assigned ID"): Boolean
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Line", "NPR Spfy ID Type"::"Entry ID", OrderMgt.GetNumericId(JsonHelper.GetJText(ShippingLineJsonToken, 'id', true)), ShopifyAssignedID);
        exit(ShopifyAssignedID.FindFirst());
    end;

    local procedure AddNewShippingLine(SalesLine: Record "Sales Line"; ShippingLineJsonToken: JsonToken; SalesHeader: Record "Sales Header"; ShopifyStoreCode: Code[20]): Boolean
    var
        ShipmentMapping: Record "NPR Magento Shipment Mapping";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        ShipmentFee: Decimal;
        ShipmentFeeTitle: Text;
        DeliveryLocationId: Code[50];
    begin
        InitNewSalesLine(SalesLine, SalesHeader);

        ShipmentFee := JsonHelper.GetJDecimal(ShippingLineJsonToken, 'originalPriceSet.presentmentMoney.amount', false);
        OrderMgt.FindShipmentMapping(ShippingLineJsonToken, ShipmentMapping, DeliveryLocationId);
        ShipmentMapping.TestField("Shipment Fee No.");
        ShipmentFeeTitle := JsonHelper.GetJText(ShippingLineJsonToken, 'title', false);
        case ShipmentMapping."Shipment Fee Type" of
            ShipmentMapping."Shipment Fee Type"::"G/L Account":
                SalesLine.Validate(Type, SalesLine.Type::"G/L Account");
            ShipmentMapping."Shipment Fee Type"::Item:
                SalesLine.Validate(Type, SalesLine.Type::Item);
            ShipmentMapping."Shipment Fee Type"::Resource:
                SalesLine.Validate(Type, SalesLine.Type::Resource);
            ShipmentMapping."Shipment Fee Type"::"Fixed Asset":
                SalesLine.Validate(Type, SalesLine.Type::"Fixed Asset");
            ShipmentMapping."Shipment Fee Type"::"Charge (Item)":
                SalesLine.Validate(Type, SalesLine.Type::"Charge (Item)");
        end;
        SalesLine.Validate("No.", ShipmentMapping."Shipment Fee No.");
        SalesLine.Validate(Quantity, 1);
        SetQtyAndPriceShippingLine(SalesLine, ShipmentFee, ShippingLineJsonToken);
        SalesLine.Validate("VAT %", CalculateVAT(ShippingLineJsonToken));
        if ShipmentFeeTitle <> '' then begin
            SalesLine.Description := CopyStr(ShipmentFeeTitle, 1, MaxStrLen(SalesLine.Description));
            SalesLine."Description 2" := CopyStr(ShipmentFeeTitle, MaxStrLen(SalesLine.Description) + 1, MaxStrLen(SalesLine."Description 2"));
        end;
        SalesLine.Modify(true);
        if SpfyIntegrationMgt.IsSetLocationFromFulfillment(ShopifyStoreCode) then
            _SpfyEcomSalesDocPrcssr.ClearLocationOnNonInventoryLine(SalesLine);
        SpfyAssignedIDMgt.AssignShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", OrderMgt.GetNumericId(JsonHelper.GetJText(ShippingLineJsonToken, 'id', true)), false);
        SpfyIntegrationEvents.OnAfterUpdateSalesLineShipmentFee(SalesHeader, SalesLine, true);
        exit(true);
    end;

    local procedure SetQtyAndPriceShippingLine(var SalesLine: Record "Sales Line"; ShipmentFee: Decimal; ShippingLineJsonToken: JsonToken)
    var
        LineDiscountAmount: Decimal;
    begin
        SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity");
        SalesLine.Validate("Qty. to Invoice", SalesLine."Outstanding Quantity");
        if SalesLine."Unit Price" <> ShipmentFee then
            SalesLine.Validate("Unit Price", ShipmentFee);
        LineDiscountAmount := CalcLineDiscountAmount(ShippingLineJsonToken, SalesLine);
        if SalesLine."Line Discount Amount" <> LineDiscountAmount then
            SalesLine.Validate("Line Discount Amount", LineDiscountAmount);
    end;

    local procedure GetSalesLinesJsonToken(var SalesLinesJsonToken: JsonToken; Response: JsonToken)
    begin
        SalesLinesJsonToken := JsonHelper.GetJsonToken(Response, 'data.order.lineItems');
        if (not SalesLinesJsonToken.IsArray()) then
            Error(NoArrayErr, 'lineItems');
    end;

    internal procedure ProcessEcommerceSalesLine(SalesLineJsonToken: JsonToken; EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        LineType: Enum "NPR Ecom Sales Line Type";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        LineType := EvaluateLineType(SalesLineJsonToken);
        if BuildFulfillmentLocationSplit(SalesLineJsonToken, LogEntry, LineType, _IncEcomSalesDocUtils.GetSalesLocationCode(EcomSalesHeader), LocationCodes, Quantities, FulfillmentCache) then begin
            InsertFulfillmentLocationSalesLines(SalesLineJsonToken, EcomSalesHeader, LogEntry, LineType, LocationCodes, Quantities, FulfillmentCache);
            exit;
        end;
        InsertEcommerceSalesLine(SalesLineJsonToken, EcomSalesHeader, LogEntry, LineType, FulfillmentCache);
    end;

    internal procedure BuildFulfillmentLocationSplit(SalesLineJsonToken: JsonToken; LogEntry: Record "NPR Spfy Event Log Entry"; LineType: Enum "NPR Ecom Sales Line Type"; DocumentLocationCode: Code[10]; var LocationCodes: List of [Code[10]]; var Quantities: List of [Decimal]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        AssignedQty: Decimal;
        LocationQty: Decimal;
        TotalQty: Decimal;
        ShopifyOrderLineId: Text[30];
    begin
        Clear(LocationCodes);
        Clear(Quantities);

        if LineType <> LineType::Item then
            exit(false);
        if not SpfyIntegrationMgt.IsSetLocationFromFulfillment(LogEntry."Store Code") then
            exit(false);

        ShopifyOrderLineId := OrderMgt.GetNumericId(JsonHelper.GetJText(SalesLineJsonToken, 'id', true));
        if not FulfillmentCache.GetAssignedLocations(ShopifyOrderLineId, TempAssignedLocations) then
            exit(false);
        if not LineCanUseFulfillmentLocation(LogEntry."Store Code", SalesLineJsonToken) then
            exit(false);

        TotalQty := OrderLineQuantity(SalesLineJsonToken, ShopifyOrderLineId, FulfillmentCache);
        if TotalQty <= 0 then
            exit(false);

        TempAssignedLocations.FindSet();
        repeat
            LocationQty := TempAssignedLocations."Fulfilled Quantity" + TempAssignedLocations."Fulfillable Quantity";
            if LocationQty > 0 then begin
                AddLocationQuantity(LocationCodes, Quantities, _SpfyStoreLinkMgt.GetLocationCodeFromShopifyLocationID(LogEntry."Store Code", TempAssignedLocations."Location ID", DocumentLocationCode), LocationQty);
                AssignedQty += LocationQty;
            end;
        until TempAssignedLocations.Next() = 0;

        if AssignedQty > TotalQty then
            exit(false);
        if AssignedQty < TotalQty then
            AddLocationQuantity(LocationCodes, Quantities, '', TotalQty - AssignedQty);

        if LocationCodes.Count() = 0 then
            exit(false);
        exit((LocationCodes.Count() > 1) or (LocationCodes.Get(1) <> ''));
    end;

    local procedure AddLocationQuantity(var LocationCodes: List of [Code[10]]; var Quantities: List of [Decimal]; LocationCode: Code[10]; Quantity: Decimal)
    var
        LocationIndex: Integer;
    begin
        LocationIndex := LocationCodes.IndexOf(LocationCode);
        if LocationIndex > 0 then begin
            Quantities.Set(LocationIndex, Quantities.Get(LocationIndex) + Quantity);
            exit;
        end;
        LocationCodes.Add(LocationCode);
        Quantities.Add(Quantity);
    end;

    local procedure LineCanUseFulfillmentLocation(ShopifyStoreCode: Code[20]; SalesLineJsonToken: JsonToken): Boolean
    var
        Item: Record Item;
        ItemVariant: Record "Item Variant";
        SpfyItemMgt: Codeunit "NPR Spfy Item Mgt.";
        Sku: Text;
    begin
        if not SpfyItemMgt.ParseItemForDocumentImport(ShopifyStoreCode, SalesLineJsonToken, ItemVariant, Item, Sku) then
            exit(false);
        exit(CanUseFulfillmentLocation(Item));
    end;

    local procedure InsertFulfillmentLocationSalesLines(SalesLineJsonToken: JsonToken; EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; LineType: Enum "NPR Ecom Sales Line Type"; LocationCodes: List of [Code[10]]; Quantities: List of [Decimal]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        AllocatedDiscount: Decimal;
        AmountRoundingPrecision: Decimal;
        LineDiscountAmount: Decimal;
        LocationQty: Decimal;
        TotalDiscount: Decimal;
        TotalQty: Decimal;
        LinesLeftWithQty: Integer;
        LocationIndex: Integer;
    begin
        foreach LocationQty in Quantities do
            CountLineQuantity(LocationQty, TotalQty, LinesLeftWithQty);
        TotalDiscount := CalcProratedLineDiscount(SalesLineJsonToken, TotalQty, _SpfyAPIOrderHelper.LineDiscountBaseQuantity(SalesLineJsonToken));
        AmountRoundingPrecision := CurrencyAmountRoundingPrecision(EcomSalesHeader."Currency Code");

        for LocationIndex := 1 to LocationCodes.Count() do begin
            LocationQty := Quantities.Get(LocationIndex);
            LineDiscountAmount := LineDiscountShare(TotalDiscount, LocationQty, TotalQty, AmountRoundingPrecision, LinesLeftWithQty, AllocatedDiscount);
            InsertEcommerceSalesLine(SalesLineJsonToken, EcomSalesHeader, LogEntry, LineType, LocationCodes.Get(LocationIndex), LocationQty, LineDiscountAmount, FulfillmentCache);
        end;
    end;

    local procedure OrderLineQuantity(SalesLineJsonToken: JsonToken; ShopifyOrderLineId: Text[30]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Decimal
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
    begin
        if not FulfillmentCache.GetLineFromCache(ShopifyOrderLineId, TempSpfyFulfillmentBuffer) then
            TempSpfyFulfillmentBuffer.Init();
        exit(_SpfyAPIOrderHelper.LineOpenQuantity(SalesLineJsonToken) + TempSpfyFulfillmentBuffer."Fulfilled Quantity");
    end;

    local procedure IsProductRemoved(SalesLineJsonToken: JsonToken): Boolean
    var
        Handled: Boolean;
        Skip: Boolean;
    begin
        SpfyIntegrationEvents.OnCheckIfSkipLine(SalesLineJsonToken, Skip, Handled);
        if not Handled then
            Skip := _SpfyAPIOrderHelper.LineIsNoLongerOnOrder(SalesLineJsonToken);
        exit(Skip);
    end;

    local procedure IsRemovedLineToSkip(LineToken: JsonToken; var SalesLineByOrderLineIds: Dictionary of [Text[30], RecordId]): Boolean
    var
        SalesLine: Record "Sales Line";
        OrderLineId: Text[30];
    begin
        if not IsProductRemoved(LineToken) then
            exit(false);
        // A removed line already on the Sales Order is still sized from Shopify, or it keeps a quantity nobody will ship.
        // Virtual lines are left as Business Central has them, as before.
        OrderLineId := CopyStr(OrderMgt.GetNumericId(JsonHelper.GetJText(LineToken, 'id', true)), 1, MaxStrLen(OrderLineId));
        if not GetSalesLineByOrderLineId(SalesLineByOrderLineIds, OrderLineId, SalesLine) then
            exit(true);
        exit(IsVirtualItemSalesLine(SalesLine));
    end;

    local procedure InsertEcommerceSalesLine(SalesLineJsonToken: JsonToken; EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; LineType: Enum "NPR Ecom Sales Line Type"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        InsertEcommerceSalesLine(SalesLineJsonToken, EcomSalesHeader, LogEntry, LineType, '', 0, 0, FulfillmentCache);
    end;

    local procedure InsertEcommerceSalesLine(SalesLineJsonToken: JsonToken; EcomSalesHeader: Record "NPR Ecom Sales Header"; LogEntry: Record "NPR Spfy Event Log Entry"; LineType: Enum "NPR Ecom Sales Line Type"; LocationCode: Code[10]; SplitQuantity: Decimal; SplitDiscountAmount: Decimal; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        IncEcomSalesLine: Record "NPR Ecom Sales Line";
        PropertyDict: Dictionary of [Text, Text];
    begin
        IncEcomSalesLine.Init();
        IncEcomSalesLine."Document Type" := EcomSalesHeader."Document Type";
        IncEcomSalesLine."External Document No." := EcomSalesHeader."External No.";
        IncEcomSalesLine."Document Entry No." := EcomSalesHeader."Entry No.";
        IncEcomSalesLine.Type := LineType;
        IncEcomSalesLine."Location Code" := LocationCode;
        IncEcomSalesLine."Line No." := _IncEcomSalesDocUtils.GetSalesDocLastSalesLineLineNo(EcomSalesHeader) + 10000;
        ParseEcommerceSalesLine(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry, SplitQuantity, SplitDiscountAmount, PropertyDict, FulfillmentCache);
        SpfyIntegrationEvents.OnBeforeInsertEcommerceSalesLine(SalesLineJsonToken, EcomSalesHeader, IncEcomSalesLine);
        IncEcomSalesLine.Insert(true);
        if IncEcomSalesLine.Type = IncEcomSalesLine.Type::Voucher then
            ReserveVouchers(EcomSalesHeader, IncEcomSalesLine, PropertyDict, FulfillmentCache);
    end;

    local procedure SetTicketReservationLineId(SalesLineJsonToken: JsonToken; var EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        TicketReservationLineId: Guid;
        ShopifyLineItemGid: Text;
        LineIdText: Text;
        MissingReservationLineErr: Label 'No ticket reservation line was found for Shopify line item "%1". The order cannot be imported until ticket processing provides a reservation line for every ticket line.', Comment = '%1 = Shopify line item GID';
        MissingLineIdPropertyErr: Label 'No %1 was found in the _lineId property of Shopify line item "%2". The order cannot be imported until every ticket line has a _lineId property.', Comment = '%1 = Ticket Reservation Line Id field caption, %2 = Shopify line item GID. Do not translate _lineId.';
        InvalidReservationLineIdErr: Label 'The %1 "%2" for Shopify line item "%3" is invalid.', Comment = '%1 = Ticket Reservation Line Id field caption, %2 = reservation line ID, %3 = Shopify line item GID';
    begin
        ShopifyLineItemGid := JsonHelper.GetJText(SalesLineJsonToken, 'id', true);

        if _TicketLineIdsFromAttributes then begin
            LineIdText := GetCustomAttributeValue(SalesLineJsonToken, '_lineId');
            if LineIdText = '' then
                Error(MissingLineIdPropertyErr, EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), ShopifyLineItemGid);
            if (not Evaluate(TicketReservationLineId, LineIdText)) or IsNullGuid(TicketReservationLineId) then
                Error(InvalidReservationLineIdErr, EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), LineIdText, ShopifyLineItemGid);
        end else
            if not _TicketReservationLineIds.Get(ShopifyLineItemGid, TicketReservationLineId) then
                Error(MissingReservationLineErr, ShopifyLineItemGid);

        EcomSalesLine."Ticket Reservation Line Id" := TicketReservationLineId;
    end;

    local procedure GetCustomAttributeValue(ParentToken: JsonToken; AttributeKey: Text): Text
    var
        AttributesToken: JsonToken;
        AttributeToken: JsonToken;
        AttributeValue: Text;
    begin
        // OrderMgt.GetOrderLineProperties is not used here: it parses any json_data attribute and fails on invalid JSON.
        if not ParentToken.SelectToken('customAttributes', AttributesToken) then
            exit('');
        if not AttributesToken.IsArray() then
            exit('');

        foreach AttributeToken in AttributesToken.AsArray() do
            if JsonHelper.GetJText(AttributeToken, 'key', false).ToLower() = AttributeKey.ToLower() then begin
                AttributeValue := JsonHelper.GetJText(AttributeToken, 'value', false).Trim();
                if AttributeValue <> '' then
                    exit(AttributeValue);
            end;
    end;

    local procedure PopulateItemLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry"; SplitQuantity: Decimal; SplitDiscountAmount: Decimal; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        ResolveItem(LogEntry."Store Code", SalesLineJsonToken, IncEcomSalesLine);

        case IncEcomSalesLine.Subtype of
            IncEcomSalesLine.Subtype::Item:
                DeserializeItemLine(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry, SplitQuantity, SplitDiscountAmount, FulfillmentCache);
            IncEcomSalesLine.Subtype::Ticket:
                DeserializeTicketLine(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry, FulfillmentCache);
            IncEcomSalesLine.Subtype::Membership:
                DeserializeMembershipLine(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry);
        end;
    end;

    local procedure ResolveItem(ShopifyStoreCode: Code[20]; SalesLineJsonToken: JsonToken; var EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        Item: Record Item;
        ItemVariant: Record "Item Variant";
    begin
        ResolveShopifyItem(ShopifyStoreCode, SalesLineJsonToken, EcomSalesLine."Shopify ID", ItemVariant, Item);

        EcomSalesLine."No." := ItemVariant."Item No.";
        EcomSalesLine."Variant Code" := ItemVariant.Code;
        EcomSalesLine.Subtype := DetermineItemSubtype(Item);
    end;

    local procedure ResolveShopifyItem(ShopifyStoreCode: Code[20]; SalesLineJsonToken: JsonToken; ShopifyLineId: Text; var ItemVariant: Record "Item Variant"; var Item: Record Item)
    var
        SpfyItemMgt: Codeunit "NPR Spfy Item Mgt.";
        Sku: Text;
        UnknownIdErr: Label 'Unknown %1: %2%3';
    begin
        if not SpfyItemMgt.ParseItemForDocumentImport(ShopifyStoreCode, SalesLineJsonToken, ItemVariant, Item, Sku) then
            Error(UnknownIdErr, 'sku', Sku, StrSubstNo(' (line ID: %1, name: %2)', ShopifyLineId, JsonHelper.GetJText(SalesLineJsonToken, 'name', false)));
    end;

    local procedure DeserializeTicketLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLineJsonToken: JsonToken; var EcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry"; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        DeserializeItemLine(EcomSalesHeader, SalesLineJsonToken, EcomSalesLine, LogEntry, 0, 0, FulfillmentCache);
        SetTicketReservationLineId(SalesLineJsonToken, EcomSalesLine);
    end;

    local procedure DeserializeItemLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry"; SplitQuantity: Decimal; SplitDiscountAmount: Decimal; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
#pragma warning disable AA0139
        if SplitQuantity > 0 then
            IncEcomSalesLine.Quantity := SplitQuantity
        else
            IncEcomSalesLine.Quantity := OrderLineQuantity(SalesLineJsonToken, IncEcomSalesLine."Shopify ID", FulfillmentCache);
        IncEcomSalesLine.Description := JsonHelper.GetJText(SalesLineJsonToken, 'title', MaxStrLen(IncEcomSalesLine.Description), true);
        IncEcomSalesLine."Description 2" := JsonHelper.GetJText(SalesLineJsonToken, 'variantTitle', MaxStrLen(IncEcomSalesLine."Description 2"), false);
        PopulateAmounts(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry, SplitQuantity, SplitDiscountAmount);
#pragma warning restore AA0139
    end;

    internal procedure PopulateVoucherAmounts(SalesLineJsonToken: JsonToken; LogEntry: Record "NPR Spfy Event Log Entry"; var EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        ActualUnitPrice: Decimal;
        VoucherUnitPrice: Decimal;
        VoucherUnitPriceSCY: Decimal;
        LineDiscountAmount: Decimal;
        TotalQty: Decimal;
    begin
        TotalQty := _SpfyAPIOrderHelper.LineDiscountBaseQuantity(SalesLineJsonToken);
        ActualUnitPrice := JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true);
        GetVoucherPrice(SalesLineJsonToken, VoucherUnitPrice, VoucherUnitPriceSCY);

        LineDiscountAmount := CalcLineDiscountAmount(SalesLineJsonToken, EcomSalesLine, TotalQty);

        if VoucherUnitPrice < ActualUnitPrice then begin
            VoucherUnitPrice := ActualUnitPrice;
            VoucherUnitPriceSCY := JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.shopMoney.amount', true);
        end;

        if VoucherUnitPrice > ActualUnitPrice then
            LineDiscountAmount += Round((VoucherUnitPrice - ActualUnitPrice) * EcomSalesLine.Quantity, GLSetup."Amount Rounding Precision");

        EcomSalesLine."Unit Price" := VoucherUnitPrice;
        // The card's value in the shop currency belongs to Shopify's rate, so it is only kept when the document carries that rate.
        if (VoucherUnitPriceSCY <> 0) and SpfyAPIEventLogMgt.CurrencyFactorFromShopify(LogEntry) then begin
            EcomSalesLine."Unit Price (Store Currency)" := VoucherUnitPriceSCY;
            EcomSalesLine."Store Currency Code" := LogEntry."Store Currency Code";
        end;
        EcomSalesLine."Line Discount Amount" := LineDiscountAmount;
        EcomSalesLine."Line Amount" := EcomSalesLine."Unit Price" * EcomSalesLine.Quantity - EcomSalesLine."Line Discount Amount";
        EcomSalesLine."VAT %" := CalculateVAT(SalesLineJsonToken);
    end;

    /// <summary>
    /// The card's denomination in the presentment currency and, when Shopify gives the line in its shop currency, as Shopify values it there.
    /// </summary>
    local procedure GetVoucherPrice(SalesLineJsonToken: JsonToken; var PricePCY: Decimal; var PriceSCY: Decimal)
    var
        VariantPriceInShopCurrency: Decimal;
        LinePriceInShopCurrency: Decimal;
        LinePriceInPresentmentCurrency: Decimal;
    begin
        GetGLSetup();
        VariantPriceInShopCurrency := JsonHelper.GetJDecimal(SalesLineJsonToken, 'variant.price', true);
        LinePriceInShopCurrency := JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.shopMoney.amount', true);
        LinePriceInPresentmentCurrency := JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true);
        if LinePriceInShopCurrency = 0 then begin
            PricePCY := LinePriceInPresentmentCurrency;
            PriceSCY := 0;
            exit;
        end;
        PricePCY := Round(VariantPriceInShopCurrency * LinePriceInPresentmentCurrency / LinePriceInShopCurrency, GLSetup."Unit-Amount Rounding Precision");
        PriceSCY := VariantPriceInShopCurrency;
    end;

    local procedure DeserializeMembershipLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        EcomCreateMMShipImpl: Codeunit "NPR EcomCreateMMShipImpl";
        PropertyDict: Dictionary of [Text, Text];
    begin
        OrderMgt.GetOrderLineProperties(SalesLineJsonToken, PropertyDict, 'customAttributes', 'key');

        // An alteration line names the membership and the alteration option it acts on; a creation line names
        // neither. DetermineMembershipOperation tells the two apart by "Membership Id" and picks the alteration
        // type from "Alteration Option System Id", so both have to be read off the line before it is called.
        ParseMembershipAlterationFields(PropertyDict, IncEcomSalesLine);

        IncEcomSalesLine."Membership Operation" := EcomCreateMMShipImpl.DetermineMembershipOperation(IncEcomSalesLine);
        if IncEcomSalesLine."Membership Operation" = IncEcomSalesLine."Membership Operation"::CreateMembership then
            ParseMemberCreationFields(PropertyDict, IncEcomSalesLine);

        // Membership lines are not fulfillment-driven, so they take the ordered quantity directly rather than
        // going through the fulfillment cache the item and ticket paths use.
        IncEcomSalesLine.Quantity := JsonHelper.GetJDecimal(SalesLineJsonToken, 'currentQuantity', true);
#pragma warning disable AA0139
        IncEcomSalesLine.Description := JsonHelper.GetJText(SalesLineJsonToken, 'title', MaxStrLen(IncEcomSalesLine.Description), true);
        IncEcomSalesLine."Description 2" := JsonHelper.GetJText(SalesLineJsonToken, 'variantTitle', MaxStrLen(IncEcomSalesLine."Description 2"), false);
#pragma warning restore AA0139
        PopulateAmounts(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry);
    end;

    internal procedure ParseMembershipAlterationFields(var PropertyDict: Dictionary of [Text, Text]; var EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        MembershipId: Text;
        OptionId: Text;
        InvalidAlterationOptionIdErr: Label 'The %1 ''%2'' on Shopify line item "%3" is not a valid id.', Comment = '%1 - Alteration Option System Id field caption, %2 - alteration option id received from Shopify, %3 - Shopify line item id';
        InvalidMembershipIdErr: Label 'The %1 ''%2'' on Shopify line item "%3" is not a valid id.', Comment = '%1 - Membership Id field caption, %2 - membership id received from Shopify, %3 - Shopify line item id';
        MembershipIdKeyTok: Label 'membershipid', Locked = true;
        OptionIdKeyTok: Label 'optionid', Locked = true;
        OptionWithoutMembershipErr: Label 'The line custom attribute ''%1'' on Shopify line item "%2" was supplied without ''%3''. An alteration option can only be applied to an existing membership.', Comment = '%1 - alteration option attribute key, %2 - Shopify line item id, %3 - membership id attribute key';
    begin
        // GetOrderLineProperties strips the leading underscore Shopify uses to hide an attribute from the
        // customer and lowercases the key, so '_membershipId' and '_optionId' arrive here as shown above.
        MembershipId := GetTrimmedProperty(PropertyDict, MembershipIdKeyTok);
        OptionId := GetTrimmedProperty(PropertyDict, OptionIdKeyTok);

        if MembershipId = '' then begin
            if OptionId <> '' then
                Error(OptionWithoutMembershipErr, OptionIdKeyTok, EcomSalesLine."Shopify ID", MembershipIdKeyTok);
            exit;
        end;

        if not Evaluate(EcomSalesLine."Membership Id", MembershipId) then
            Error(InvalidMembershipIdErr, EcomSalesLine.FieldCaption("Membership Id"), MembershipId, EcomSalesLine."Shopify ID");

        if OptionId <> '' then
            if not Evaluate(EcomSalesLine."Alteration Option System Id", OptionId) then
                Error(InvalidAlterationOptionIdErr, EcomSalesLine.FieldCaption("Alteration Option System Id"), OptionId, EcomSalesLine."Shopify ID");
    end;

    local procedure GetTrimmedProperty(var PropertyDict: Dictionary of [Text, Text]; PropertyKey: Text) PropertyValue: Text
    begin
        if not PropertyDict.Get(PropertyKey, PropertyValue) then
            exit('');
        exit(PropertyValue.Trim());
    end;

    internal procedure ParseMemberCreationFields(var PropertyDict: Dictionary of [Text, Text]; var EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        PropertyKey: Text;
        PropertyValue: Text;
    begin
        if PropertyDict.Count() = 0 then
            exit;

        foreach PropertyKey in PropertyDict.Keys() do begin
            PropertyValue := PropertyDict.Get(PropertyKey).Trim();
            if PropertyValue <> '' then
                case PropertyKey of
                    'first_name':
                        EcomSalesLine."Member First Name" := CopyStr(PropertyValue, 1, MaxStrLen(EcomSalesLine."Member First Name"));
                    'last_name':
                        EcomSalesLine."Member Last Name" := CopyStr(PropertyValue, 1, MaxStrLen(EcomSalesLine."Member Last Name"));
                    'email':
                        EcomSalesLine."Member Email" := CopyStr(PropertyValue, 1, MaxStrLen(EcomSalesLine."Member Email"));
                    'phone':
                        EcomSalesLine."Member Phone No." := CopyStr(PropertyValue, 1, MaxStrLen(EcomSalesLine."Member Phone No."));
                    'city':
                        EcomSalesLine."Member City" := CopyStr(PropertyValue, 1, MaxStrLen(EcomSalesLine."Member City"));
                    'zip_code':
                        EcomSalesLine."Member Post Code" := CopyStr(PropertyValue, 1, MaxStrLen(EcomSalesLine."Member Post Code"));
                    'country':
                        EcomSalesLine."Member Country" := CopyStr(PropertyValue, 1, MaxStrLen(EcomSalesLine."Member Country"));
                    'date_of_birth':
                        EcomSalesLine."Member Birthday" := ParseMemberBirthday(PropertyValue, EcomSalesLine);
                end;
        end;
    end;

    local procedure ParseMemberBirthday(PropertyValue: Text; var EcomSalesLine: Record "NPR Ecom Sales Line") Birthday: Date
    var
        DatePart: Text;
        InvalidBirthdayErr: Label 'The %1 ''%2'' on Shopify line item "%3" is not a valid date. Expected format: yyyy-mm-dd.', Comment = '%1 - Member Birthday field caption, %2 - date of birth received from Shopify, %3 - Shopify line item id';
    begin
        DatePart := PropertyValue.Trim();
        if StrLen(DatePart) > 10 then
            if DatePart[11] in ['T', ' '] then
                DatePart := CopyStr(DatePart, 1, 10);

        if not Evaluate(Birthday, DatePart, 9) then
            Error(InvalidBirthdayErr, EcomSalesLine.FieldCaption("Member Birthday"), PropertyValue, EcomSalesLine."Shopify ID");
    end;

    local procedure PopulateVoucherLine(SalesLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry"; var PropertyDict: Dictionary of [Text, Text])
    var
        VoucherType: Record "NPR NpRv Voucher Type";
    begin
        OrderMgt.GetOrderLineProperties(SalesLineJsonToken, PropertyDict, 'customAttributes', 'key');
        OrderMgt.GetVoucherType(LogEntry."Store Code", PropertyDict, VoucherType);
        VoucherType.TestField("Reference No. Pattern");
        IncEcomSalesLine.Subtype := IncEcomSalesLine.Subtype::Voucher;
        IncEcomSalesLine."Voucher Type" := VoucherType.Code;
        IncEcomSalesLine.Description := CopyStr(JsonHelper.GetJText(SalesLineJsonToken, 'name', MaxStrLen(IncEcomSalesLine.Description), false), 1, MaxStrLen(IncEcomSalesLine.Description));
        IncEcomSalesLine.Quantity := _SpfyAPIOrderHelper.LineOrderedQuantity(SalesLineJsonToken);
        PopulateVoucherAmounts(SalesLineJsonToken, LogEntry, IncEcomSalesLine);
    end;

    local procedure ReserveVouchers(EcomSalesHeader: Record "NPR Ecom Sales Header"; IncEcomSalesLine: Record "NPR Ecom Sales Line"; PropertyDict: Dictionary of [Text, Text]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        ReferenceNo: Code[50];
        GiftCardId: Text[30];
        Qty: Integer;
        i: Integer;
    begin
        if IncEcomSalesLine."Voucher Type" = '' then
            exit;

        VoucherType.Get(IncEcomSalesLine."Voucher Type");
        Qty := IncEcomSalesLine.Quantity;

        for i := 1 to Qty do begin
            Clear(ReferenceNo);
            Clear(GiftCardId);
            FulfillmentCache.GetVocherReferenceNo(IncEcomSalesLine."Shopify ID", ReferenceNo, GiftCardId);
            ReserveVoucher(EcomSalesHeader, IncEcomSalesLine, VoucherType, PropertyDict, ReferenceNo, GiftCardId);
        end;
    end;

    local procedure ReserveVoucher(EcomSalesHeader: Record "NPR Ecom Sales Header"; IncEcomSalesLine: Record "NPR Ecom Sales Line"; VoucherType: Record "NPR NpRv Voucher Type"; PropertyDict: Dictionary of [Text, Text]; ReferenceNo: Code[50]; GiftCardId: Text[30])
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Voucher: Record "NPR NpRv Voucher";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        SpfySuspendVouchRefVal: Codeunit "NPR Spfy Suspend Vouch.Ref.Val";
        VoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        EcomCreateVchrImpl: Codeunit "NPR EcomCreateVchrImpl";
        IsTopUp: Boolean;
    begin
        IsTopUp := ResolveTopUpVoucher(GiftCardId, Voucher);

        if not IsTopUp then begin
            VoucherMgt.CheckVoucherTypeQty(VoucherType);
            BindSubscription(SpfySuspendVouchRefVal);
            VoucherMgt.InitVoucher(VoucherType, '', ReferenceNo, 0DT, false, Voucher);
            UnbindSubscription(SpfySuspendVouchRefVal);
        end;

        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        if IsTopUp then
            NpRvSalesLine.Type := NpRvSalesLine.Type::"Top-up"
        else
            NpRvSalesLine.Type := NpRvSalesLine.Type::"New Voucher";
        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Sales Document";
        NpRvSalesLine."Voucher Type" := VoucherType.Code;
        NpRvSalesLine."Voucher No." := Voucher."No.";
        NpRvSalesLine."Reference No." := Voucher."Reference No.";
        NpRvSalesLine."NPR Inc Ecom Sales Line Id" := IncEcomSalesLine.SystemId;
#pragma warning disable AA0139
        NpRvSalesLine."External Document No." := EcomSalesHeader."External No.";
#pragma warning restore AA0139
        NpRvSalesLine.Amount := EcomCreateVchrImpl.CalculateVoucherFaceValueLCY(EcomSalesHeader, IncEcomSalesLine);
        NpRvSalesLine.Description := CopyStr(IncEcomSalesLine.Description, 1, MaxStrLen(NpRvSalesLine.Description));
        NpRvSalesLine."Spfy Initiated in Shopify" := not CheckIsNpGiftCard(PropertyDict);
        NpRvSalesLine."Spfy Gift Card ID" := GiftCardId;
        NpRvSalesLine.Validate("Customer No.", EcomSalesHeader."Sell-to Customer No.");
        OrderMgt.UpdateVoucherRecipient(PropertyDict, not NpRvSalesLine."Spfy Initiated in Shopify", NpRvSalesLine);
        NpRvSalesLine.Insert();

        NpRvSalesDocMgt.InsertNpRVSalesLineReference(NpRvSalesLine, Voucher);
    end;

    internal procedure ResolveTopUpVoucher(GiftCardId: Text[30]; var Voucher: Record "NPR NpRv Voucher"): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        if GiftCardId = '' then
            exit(false);
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR NpRv Voucher", "NPR Spfy ID Type"::"Entry ID", GiftCardId, ShopifyAssignedID);
        if not ShopifyAssignedID.FindLast() then
            exit(false);
        exit(Voucher.Get(ShopifyAssignedID."BC Record ID"));
    end;

    local procedure PopulateAmounts(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        PopulateAmounts(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry, 0, 0);
    end;

    local procedure PopulateAmounts(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry"; SplitQuantity: Decimal; SplitDiscountAmount: Decimal)
    var
        LineDiscountAmount: Decimal;
    begin
        if SplitQuantity > 0 then
            LineDiscountAmount := SplitDiscountAmount
        else
            LineDiscountAmount := CalcLineDiscountAmount(SalesLineJsonToken, IncEcomSalesLine, _SpfyAPIOrderHelper.LineDiscountBaseQuantity(SalesLineJsonToken));
        SetOrderLineUnitPriceAndDiscount(EcomSalesHeader, LogEntry."Store Code", JsonHelper.GetJDecimal(SalesLineJsonToken, 'originalUnitPriceSet.presentmentMoney.amount', true),
            LineDiscountAmount, IncEcomSalesLine);
        IncEcomSalesLine."Line Amount" := IncEcomSalesLine."Unit Price" * IncEcomSalesLine.Quantity - IncEcomSalesLine."Line Discount Amount";
        IncEcomSalesLine."VAT %" := CalculateVAT(SalesLineJsonToken);
    end;


    internal procedure CalculateVAT(SalesLineJsonToken: JsonToken) VATP: Decimal
    var
        TaxLine: JsonToken;
        TaxLines: JsonToken;
    begin
        TaxLines := JsonHelper.GetJsonToken(SalesLineJsonToken, 'taxLines');
        if TaxLines.AsArray().Count = 0 then
            exit;

        foreach TaxLine in TaxLines.AsArray() do
            if JsonHelper.GetJDecimal(TaxLine, 'priceSet.presentmentMoney.amount', false) <> 0 then
                VATP += JsonHelper.GetJDecimal(TaxLine, 'ratePercentage', false);
    end;

    local procedure PopulateShipmentFeeLine(ShippingLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line")
    var
        ShipmentMapping: Record "NPR Magento Shipment Mapping";
        DeliveryLocationId: Code[50];
        ShipmentFee: Decimal;
        ShipmentFeeTitle: Text;
    begin
        ShipmentFee := JsonHelper.GetJDecimal(ShippingLineJsonToken, 'originalPriceSet.presentmentMoney.amount', false);
        OrderMgt.FindShipmentMapping(ShippingLineJsonToken, ShipmentMapping, DeliveryLocationId);
        ShipmentMapping.TestField("Shipment Fee No.");
        ShipmentFeeTitle := JsonHelper.GetJText(ShippingLineJsonToken, 'title', false);
        IncEcomSalesLine."No." := ShipmentMapping."External Shipment Method Code";
        if IncEcomSalesLine."No." = '' then
#pragma warning disable AA0139
            IncEcomSalesLine."No." := JsonHelper.GetJText(ShippingLineJsonToken, 'code', false);
#pragma warning restore AA0139
        IncEcomSalesLine.Quantity := 1;
        IncEcomSalesLine."Unit Price" := ShipmentFee;
        IncEcomSalesLine."Line Discount Amount" := CalcLineDiscountAmount(ShippingLineJsonToken);
        IncEcomSalesLine."Line Amount" := IncEcomSalesLine."Unit Price" * IncEcomSalesLine.Quantity - IncEcomSalesLine."Line Discount Amount";
        if ShipmentFeeTitle <> '' then begin
            IncEcomSalesLine.Description := CopyStr(ShipmentFeeTitle, 1, MaxStrLen(IncEcomSalesLine.Description));
            IncEcomSalesLine."Description 2" := CopyStr(ShipmentFeeTitle, MaxStrLen(IncEcomSalesLine.Description) + 1, MaxStrLen(IncEcomSalesLine."Description 2"));
        end;
        IncEcomSalesLine."VAT %" := CalculateVAT(ShippingLineJsonToken);
    end;

    local procedure ProcessEcommerceComment(OrderToken: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header");
    var
        RecordLink: Record "Record Link";
        RecordLinkManagement: Codeunit "Record Link Management";
        LinkID: Integer;
        CommentLine: Text;
        Note: Text;
    begin
        CommentLine := JsonHelper.GetJText(OrderToken, 'data.order.note', false);
        if CommentLine = '' then
            exit;

        LinkID := EcomSalesHeader.AddLink('', EcomSalesHeader."External No.");
        RecordLink.Get(LinkID);
        RecordLink.Type := RecordLink.Type::Note;
        RecordLink."User ID" := SpfyIntegrationMgt.DataProcessingHandlerID(true);
        Note := CommentLine;

        RecordLinkManagement.WriteNote(RecordLink, Note);
        RecordLink.Modify(true);
    end;

    local procedure ParseEcommerceSalesLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLineJsonToken: JsonToken; var IncEcomSalesLine: Record "NPR Ecom Sales Line"; LogEntry: Record "NPR Spfy Event Log Entry"; SplitQuantity: Decimal; SplitDiscountAmount: Decimal; var PropertyDict: Dictionary of [Text, Text]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        NotSupportedLineTypeErr: Label '%1 %2 is not supported', Comment = '%1=IncEcomSalesLine.FieldCaption(Type);%2=IncEcomSalesLine.Type';
    begin
        IncEcomSalesLine."Shopify ID" := OrderMgt.GetNumericId(JsonHelper.GetJText(SalesLineJsonToken, 'id', true));

        case IncEcomSalesLine.Type of
            IncEcomSalesLine.Type::Item:
                PopulateItemLine(EcomSalesHeader, SalesLineJsonToken, IncEcomSalesLine, LogEntry, SplitQuantity, SplitDiscountAmount, FulfillmentCache);
            IncEcomSalesLine.Type::Voucher:
                PopulateVoucherLine(SalesLineJsonToken, IncEcomSalesLine, LogEntry, PropertyDict);
            IncEcomSalesLine.Type::"Shipment Fee":
                PopulateShipmentFeeLine(SalesLineJsonToken, IncEcomSalesLine);
            else
                Error(NotSupportedLineTypeErr, IncEcomSalesLine.FieldCaption(Type), Format(IncEcomSalesLine.Type));
        end;

        SpfyIntegrationEvents.OnAfterParseEcommerceSalesLine(SalesLineJsonToken, IncEcomSalesLine);
    end;

    local procedure EvaluateLineType(SalesLineJsonToken: JsonToken) LineType: Enum "NPR Ecom Sales Line Type";
    begin
        if _SpfyAPIOrderHelper.OrderLineIsGiftCard(SalesLineJsonToken) then
            exit(LineType::Voucher);
        exit(LineType::Item);
    end;

    internal procedure DetermineItemSubtype(Item: Record Item) Subtype: Enum "NPR Ecom Sales Line Subtype"
    var
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
    begin
        if Item."No." = '' then
            exit(Subtype::Item);

        if EcomVirtualItemMgt.IsTicketLine(Item) then
            exit(Subtype::Ticket);

        if EcomVirtualItemMgt.IsMembershipLine(Item."No.") then
            exit(Subtype::Membership);

        exit(Subtype::Item);
    end;

    local procedure CheckIsNpGiftCard(PropertyDict: Dictionary of [Text, Text]): Boolean
    var
        PropertyValue: Text;
    begin
        if not PropertyDict.Get('is_giftcard', PropertyValue) then
            exit(false);
        exit(_SpfyAPIOrderHelper.IsGiftCardPropertyValue(PropertyValue));
    end;


    //Create path skips the check, because the SalesLine amounts differ from raw JSON amounts by design of the fold.
    local procedure SetOrderLineUnitPriceAndDiscount(EcomSalesHeader: Record "NPR Ecom Sales Header"; ShopifyStoreCode: Code[20]; ActualUnitPrice: Decimal; LineDiscountAmount: Decimal; var IncEcomSalesLine: Record "NPR Ecom Sales Line")
    var
        SpfyProductPriceCalc: Codeunit "NPR Spfy Product Price Calc.";
        LineUnitPrice: Decimal;
        CompareAtPrice: Decimal;
        IsItem: Boolean;
    begin
        IsItem := IncEcomSalesLine.Type = IncEcomSalesLine.Type::Item;
        if IsItem and (SpfyIntegrationMgt.OrderLineSalesPriceType(ShopifyStoreCode) = Enum::"NPR Spfy Order Line Price Type"::"Compare-at-Price") then
#pragma warning disable AA0139
            CompareAtPrice := SpfyProductPriceCalc.CalcCompareAtPrice(ShopifyStoreCode, EcomSalesHeader."Currency Code", IncEcomSalesLine."No.", IncEcomSalesLine."Variant Code", EcomSalesHeader."Received Date");
#pragma warning restore AA0139
        LineUnitPrice := OrderMgt.ResolveUnitPriceAndDiscount(IsItem, CompareAtPrice, ActualUnitPrice, IncEcomSalesLine.Quantity, LineDiscountAmount);

        GetGLSetup();
        if Round(IncEcomSalesLine."Unit Price", GLSetup."Unit-Amount Rounding Precision") <> Round(LineUnitPrice, GLSetup."Unit-Amount Rounding Precision") then
            IncEcomSalesLine."Unit Price" := LineUnitPrice;

        if IncEcomSalesLine."Unit Price" <> 0 then
            if Round(IncEcomSalesLine."Line Discount Amount", GLSetup."Amount Rounding Precision") <> Round(LineDiscountAmount, GLSetup."Amount Rounding Precision") then
                IncEcomSalesLine."Line Discount Amount" := LineDiscountAmount;
    end;

    local procedure CalcLineDiscountAmount(OrderLine: JsonToken; IncEcomSalesLine: Record "NPR Ecom Sales Line"; OriginalOrderQty: Decimal): Decimal
    begin
        exit(CalcProratedLineDiscount(OrderLine, IncEcomSalesLine.Quantity, OriginalOrderQty));
    end;

    internal procedure CalcLineDiscountAmount(OrderLine: JsonToken) LineDiscountAmount: Decimal
    var
        Discount: JsonToken;
        Discounts: JsonToken;
    begin
        LineDiscountAmount := 0;
        if OrderLine.SelectToken('discountAllocations', Discounts) and Discounts.IsArray() then
            foreach Discount in Discounts.AsArray() do
                LineDiscountAmount += JsonHelper.GetJDecimal(Discount, 'allocatedAmountSet.presentmentMoney.amount', false);

        exit(LineDiscountAmount);
    end;

    internal procedure CalcProratedLineDiscount(OrderLine: JsonToken; LineQty: Decimal; OriginalOrderQty: Decimal) LineDiscountAmount: Decimal
    begin
        // A line without quantity carries no discount.
        if LineQty = 0 then
            exit(0);
        LineDiscountAmount := CalcLineDiscountAmount(OrderLine);
        if (LineDiscountAmount = 0) or (OriginalOrderQty = 0) or (LineQty >= OriginalOrderQty) then
            exit;

        LineDiscountAmount := LineDiscountAmount / OriginalOrderQty * LineQty;
    end;

    internal procedure InitEcommerceHeader(LogEntry: Record "NPR Spfy Event Log Entry"; var EcomSalesHeader: Record "NPR Ecom Sales Header"; Response: JsonToken)
    var
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        OrderToken: JsonToken;
    begin
        Response.SelectToken('data.order', OrderToken);
        EcomSalesHeader.Init();
        EcomSalesHeader."Document Type" := MapDocumentType(LogEntry);
#pragma warning disable AA0139
        EcomSalesHeader."External No." := LogEntry."Shopify ID";
#pragma warning restore AA0139
        EcomSalesHeader."Ecommerce Store Code" := FindNpEcStore(LogEntry."Store Code", OrderToken);
        EcomSalesHeader."External Document No." := CopyStr(
            SpfyIntegrationMgt.BuildExternalDocumentNo(
                LogEntry."Store Code",
                _SpfyAPIOrderHelper.GetOrderNo(OrderToken, 0),
                _SpfyAPIOrderHelper.GetOrderName(OrderToken, MaxStrLen(EcomSalesHeader."External Document No.")),
                MaxStrLen(EcomSalesHeader."External Document No.")),
            1, MaxStrLen(EcomSalesHeader."External Document No."));
        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::"Shopify";

        if SpfyPaymentGatewayHdlr.IsLCY(LogEntry."Presentment Currency Code") then begin
            if not SpfyIntegrationMgt.CurrencyBlankForLCY(LogEntry."Store Code") then
                EcomSalesHeader."Currency Code" := LogEntry."Presentment Currency Code";
            if EcomSalesHeader."Currency Code" <> '' then
                EcomSalesHeader."Currency Exchange Rate" := 1;
        end else begin
            EcomSalesHeader."Currency Code" := LogEntry."Presentment Currency Code";
            EcomSalesHeader."Currency Exchange Rate" := SpfyAPIEventLogMgt.GetCurrencyFactor(LogEntry);
        end;

        if LogEntry."Closed Date-Time" < LogEntry."Event Date-Time" then begin
            EcomSalesHeader."Received Date" := DT2Date(LogEntry."Event Date-Time");
            EcomSalesHeader."Received Time" := DT2Time(LogEntry."Event Date-Time");
        end else begin
            EcomSalesHeader."Received Date" := DT2Date(LogEntry."Closed Date-Time");
            EcomSalesHeader."Received Time" := DT2Time(LogEntry."Closed Date-Time");
        end;
    end;

    internal procedure MapDocumentType(LogEntry: Record "NPR Spfy Event Log Entry") IncDocType: Enum "NPR Ecom Sales Doc Type"
    var
        NotMappedTypeErr: Label 'The Document Type %1 is not mapped to the Incoming Ecommerce Document Type.';
    begin
        case true of
            LogEntry."Document Type" = LogEntry."Document Type"::Order:
                exit(IncDocType::Order);
            else
                Error(NotMappedTypeErr, Format(LogEntry."Document Type"));
        end;
    end;

    local procedure FindCustomer(NpEcStore: Record "NPR NpEc Store"; Order: JsonToken; var Customer: Record Customer)
    var
        SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link";
        CountryCode: Code[10];
        ShopifyCustomerID: Text[30];
        BillingAdd1: Text;
        BillingAdd2: text;
        BillingCity: Text;
        CustomerName: Text;
        Email: Text;
        FirstName: Text;
        LastName: Text;
        PostCode: Text;
        Phone: Text;
    begin
        //GraphQL JSON Format
        OrderMgt.GetCustomerIdentifiers(Order, Email, Phone, ShopifyCustomerID, 'customer.defaultAddress.phone', true);
#pragma warning disable AA0139
        FirstName := JsonHelper.GetJText(Order, 'customer.firstName', false);
        LastName := JsonHelper.GetJText(Order, 'customer.lastName', false);
#pragma warning restore AA0139
        if OrderMgt.TryFindCustomer(NpEcStore, Order, ShopifyCustomerID, Email, Phone, FirstName, LastName, Customer, SpfyStoreCustomerLink) then
            exit;
#pragma warning disable AA0139
        CountryCode := OrderMgt.GetCountryCode(NpEcStore, Order, 'billingAddress.countryCodeV2', false);
        PostCode := JsonHelper.GetJCode(Order, 'billingAddress.zip', MaxStrLen(Customer."Post Code"), false);
        BillingAdd1 := JsonHelper.GetJText(Order, 'billingAddress.address1', MaxStrLen(Customer.Address), false);
        BillingAdd2 := JsonHelper.GetJText(Order, 'billingAddress.address2', MaxStrLen(Customer."Address 2"), false);
        BillingCity := JsonHelper.GetJText(Order, 'billingAddress.city', MaxStrLen(Customer.City), false);
        CustomerName := FirstName + ' ' + LastName.Trim();
#pragma warning restore AA0139
        OrderMgt.ResolveCustomer(NpEcStore, Email, Phone, BillingCity, BillingAdd1, BillingAdd2, CountryCode, PostCode, ShopifyCustomerID, CustomerName, Customer, SpfyStoreCustomerLink);
    end;

    local procedure FindNpEcStore(ShopifyStoreCode: Code[20]; Order: JsonToken): Code[20]
    var
        NpEcStore: Record "NPR NpEc Store";
        StoreSourceName: Text;
    begin
        StoreSourceName := JsonHelper.GetJText(Order, 'sourceName', true);
        OrderMgt.FindNpEcStore(ShopifyStoreCode, StoreSourceName, NpEcStore);
        exit(NpEcStore.Code);
    end;

    local procedure ParseEcommerceHeader(var EcomSalesHeader: Record "NPR Ecom Sales Header"; OrderJsonToken: JsonToken)
    var
        NpEcStore: Record "NPR NpEc Store";
        LocationMapping: Record "NPR Spfy Location Mapping";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        HeaderToken: JsonToken;
        IsShpmtMappingLocation: Boolean;
        IsShpmtMappingShipAgent: Boolean;
    begin
        OrderJsonToken.SelectToken('data.order', HeaderToken);
        EcomSalesHeader."Price Excl. VAT" := not JsonHelper.GetJBoolean(HeaderToken, 'taxesIncluded', false);
        EcomSalesHeader."External Document Id" := CopyStr(JsonHelper.GetJText(HeaderToken, 'id', true), 1, MaxStrLen(EcomSalesHeader."External Document Id"));
        GetEcStore(NpEcStore, EcomSalesHeader);
        GetCustomerAndPostingDate(NpEcStore, EcomSalesHeader, HeaderToken);
        SetShipmentMethod(HeaderToken, EcomSalesHeader, IsShpmtMappingLocation, IsShpmtMappingShipAgent);
        if not (IsShpmtMappingLocation and IsShpmtMappingShipAgent) then begin
            SpfyOrderMgt.FindLocationMapping(NpEcStore, LocationMapping, OrderMgt.GetCountryCode(NpEcStore, HeaderToken, 'shippingAddress.countryCodeV2', false), JsonHelper.GetJCode(HeaderToken, 'shippingAddress.zip', MaxStrLen(LocationMapping."From Post Code"), false));
            if (LocationMapping."Location Code" <> '') and not IsShpmtMappingLocation then
                EcomSalesHeader."Location Code" := LocationMapping."Location Code";
        end;
        ParseTicketMetafields(HeaderToken, EcomSalesHeader);
        SpfyIntegrationEvents.OnAfterParseEcommerceSalesHeader(EcomSalesHeader, HeaderToken);
    end;

    local procedure ParseTicketMetafields(OrderToken: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        ReservationToken: Text;
    begin
        Clear(_TicketReservationLineIds);

        // Token and line IDs always come from the same source: the reservationToken order attribute with a _lineId
        // property on each ticket line, or, when that attribute is missing, the np-ticket metafields.
        ReservationToken := GetCustomAttributeValue(OrderToken, 'reservationToken');
        _TicketLineIdsFromAttributes := ReservationToken <> '';
        if _TicketLineIdsFromAttributes then begin
            EcomSalesHeader."Ticket Reservation Token" := CopyStr(ReservationToken, 1, MaxStrLen(EcomSalesHeader."Ticket Reservation Token"));
            exit;
        end;

        EcomSalesHeader."Ticket Reservation Token" := CopyStr(JsonHelper.GetJText(OrderToken, 'reservationToken.value', false), 1, MaxStrLen(EcomSalesHeader."Ticket Reservation Token"));
        if EcomSalesHeader."Ticket Reservation Token" = '' then
            exit;

        ParseTicketLineItemsData(JsonHelper.GetJText(OrderToken, 'lineItemsData.value', false));
    end;

    local procedure ParseTicketLineItemsData(LineItemsDataText: Text)
    var
        LineItemsData: JsonObject;
        ShopifyLineItemGid: Text;
        InvalidLineItemsDataErr: Label 'The Ticket line item data is not valid JSON.';
    begin
        if LineItemsDataText = '' then
            exit;

        if not LineItemsData.ReadFrom(LineItemsDataText) then
            Error(InvalidLineItemsDataErr);

        foreach ShopifyLineItemGid in LineItemsData.Keys() do
            ParseTicketLineItemData(LineItemsData, ShopifyLineItemGid);
    end;

    local procedure ParseTicketLineItemData(LineItemsData: JsonObject; ShopifyLineItemGid: Text)
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LineItemDataToken: JsonToken;
        LineIdToken: JsonToken;
        TicketReservationLineId: Guid;
        LineIdText: Text;
        MissingReservationLineIdErr: Label 'The Ticket line item data for Shopify line item "%1" does not contain a reservation line ID.', Comment = '%1 = Shopify line item GID';
        InvalidReservationLineIdErr: Label 'The %1 "%2" for Shopify line item "%3" is invalid.', Comment = '%1 = Ticket Reservation Line Id field caption, %2 = reservation line ID, %3 = Shopify line item GID';
    begin
        if not LineItemsData.Get(ShopifyLineItemGid, LineItemDataToken) then
            exit;

        if not LineItemDataToken.IsObject() then
            Error(MissingReservationLineIdErr, ShopifyLineItemGid);
        if not LineItemDataToken.AsObject().Get('lineId', LineIdToken) then
            Error(MissingReservationLineIdErr, ShopifyLineItemGid);
        if not LineIdToken.IsValue() then
            Error(MissingReservationLineIdErr, ShopifyLineItemGid);
        if LineIdToken.AsValue().IsNull() then
            Error(MissingReservationLineIdErr, ShopifyLineItemGid);

        LineIdText := LineIdToken.AsValue().AsText();
        if LineIdText = '' then
            Error(MissingReservationLineIdErr, ShopifyLineItemGid);
        if not Evaluate(TicketReservationLineId, LineIdText) then
            Error(InvalidReservationLineIdErr, EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), LineIdText, ShopifyLineItemGid);

        _TicketReservationLineIds.Set(ShopifyLineItemGid, TicketReservationLineId);
    end;

    local procedure GetCustomerAndPostingDate(NpEcStore: Record "NPR NpEc Store"; var EcomSalesHeader: Record "NPR Ecom Sales Header"; HeaderToken: JsonToken)
    var
        ClosedAt: Date;
    begin
        SetSellToCustomer(NpEcStore, HeaderToken, EcomSalesHeader);
        SetShipToCustomer(NpEcStore, HeaderToken, EcomSalesHeader);
        ClosedAt := DT2Date(JsonHelper.GetJDT(HeaderToken, 'closedAt', false));
        if ClosedAt > EcomSalesHeader."Received Date" then
            EcomSalesHeader."Received Date" := ClosedAt;
    end;

    local procedure SetShipmentMethod(Order: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var IsShpmtMappingLocation: Boolean; var IsShpmtMappingShipAgent: Boolean)
    var
        CollectStore: Record "NPR NpCs Store";
        ShipmentMapping: Record "NPR Magento Shipment Mapping";
        ShippingNodeLine: JsonToken;
        ShippingLine: JsonToken;
        ShippingLines: JsonToken;
        DeliveryLocationId: Code[50];
        FoundShipmentMapping: Boolean;
    begin
        if Order.SelectToken('shippingLines', ShippingLines) and ShippingLines.IsArray() then
            foreach ShippingLine in ShippingLines.AsArray() do begin
                ShippingLine.SelectToken('node', ShippingNodeLine);
                FoundShipmentMapping := OrderMgt.FindShipmentMapping(ShippingNodeLine, ShipmentMapping, DeliveryLocationId);
                if FoundShipmentMapping then begin
                    EcomSalesHeader."Shipment Method Code" := ShipmentMapping."External Shipment Method Code";
                    if DeliveryLocationId <> '' then
                        EcomSalesHeader."Shipment Service" := DeliveryLocationId;
                    IsShpmtMappingShipAgent := ShipmentMapping."Shipping Agent Code" <> '';
                    IsShpmtMappingLocation := ShipmentMapping."Spfy Location Code" <> '';
                    if IsShpmtMappingLocation then
                        EcomSalesHeader."Location Code" := ShipmentMapping."Spfy Location Code"
                    else
                        if ShipmentMapping."Spfy Collect Store" <> '' then
                            if CollectStore.Get(ShipmentMapping."Spfy Collect Store") and (CollectStore."Location Code" <> '') then
                                EcomSalesHeader."Location Code" := CollectStore."Location Code";
                end;
            end;
    end;

    local procedure GetEcStore(var NpEcStore: Record "NPR NpEc Store"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        NpEcStore.Get(EcomSalesHeader."Ecommerce Store Code");
        NpEcStore.TestField("Salesperson/Purchaser Code")
    end;

    internal procedure SetSellToCustomer(NpEcStore: Record "NPR NpEc Store"; Order: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        Customer: Record Customer;
        IsHandled: Boolean;
        BillingAddress: JsonToken;
        Company: Text;
        SellToName: Text;
    begin
        IsHandled := false;
        SpfyIntegrationEvents.OnBeforeFindCustomerInEcommerceDocument(Order, Customer, EcomSalesHeader, IsHandled);
        if not IsHandled then
            FindCustomer(NpEcStore, Order, Customer);

        if EcomSalesHeader."Sell-to Customer No." <> Customer."No." then
            EcomSalesHeader."Sell-to Customer No." := Customer."No.";
#pragma warning disable AA0139
        EcomSalesHeader."Sell-to Email" := _IncEcomSalesDocUtils.NormalizeEmail(Customer."E-Mail");
        EcomSalesHeader."Sell-to Phone No." := Customer."Phone No.";
#pragma warning restore AA0139
        if Order.SelectToken('billingAddress', BillingAddress) then begin
            SellToName := JsonHelper.GetJText(BillingAddress, 'firstName', false);
            if JsonHelper.GetJText(BillingAddress, 'lastName', false) <> '' then begin
                if SellToName <> '' then
                    SellToName += ' ';
                SellToName += JsonHelper.GetJText(BillingAddress, 'lastName', false);
            end;
            Company := JsonHelper.GetJText(BillingAddress, 'company', false);
            if Company = '' then begin
                EcomSalesHeader."Sell-to Name" := CopyStr(SellToName, 1, MaxStrLen(EcomSalesHeader."Sell-to Name"));
            end else begin
                EcomSalesHeader."Sell-to Name" := CopyStr(Company, 1, MaxStrLen(EcomSalesHeader."Sell-to Name"));
                EcomSalesHeader."Sell-to Contact" := CopyStr(SellToName, 1, MaxStrLen(EcomSalesHeader."Sell-to Contact"));
            end;
#pragma warning disable AA0139
            EcomSalesHeader."Sell-to Address" := JsonHelper.GetJText(BillingAddress, 'address1', MaxStrLen(EcomSalesHeader."Sell-to Address"), false);
            EcomSalesHeader."Sell-to Address 2" := JsonHelper.GetJText(BillingAddress, 'address2', MaxStrLen(EcomSalesHeader."Sell-to Address 2"), false);
            EcomSalesHeader."Sell-to Post Code" := JsonHelper.GetJCode(BillingAddress, 'zip', MaxStrLen(EcomSalesHeader."Sell-to Post Code"), false);
            EcomSalesHeader."Sell-to City" := JsonHelper.GetJText(BillingAddress, 'city', MaxStrLen(EcomSalesHeader."Sell-to City"), false);
            EcomSalesHeader."Sell-to Country Code" := OrderMgt.GetCountryCode(NpEcStore, BillingAddress, 'countryCodeV2', false);
#pragma warning restore AA0139
        end;
        if EcomSalesHeader."Sell-to Contact" = '' then
            EcomSalesHeader."Sell-to Contact" := CopyStr(EcomSalesHeader."Sell-to Name", 1, MaxStrLen(EcomSalesHeader."Sell-to Contact"));
#pragma warning disable AA0139
        EcomSalesHeader."Sell-to Invoice Email" := _IncEcomSalesDocUtils.NormalizeEmail(OrderMgt.GetJTextWithFallback(Order, 'email', 'customer.defaultEmailAddress.emailAddress', MaxStrLen(EcomSalesHeader."Sell-to Invoice Email")));
        EcomSalesHeader."Sell-to Invoice Phone No." := OrderMgt.GetJTextWithFallback(Order, 'phone', 'customer.defaultPhoneNumber.phoneNumber', MaxStrLen(EcomSalesHeader."Sell-to Invoice Phone No."));
#pragma warning restore AA0139
    end;

    local procedure SetShipToCustomer(NpEcStore: Record "NPR NpEc Store"; Order: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        ShippingAddress: JsonToken;
        Company: Text;
        ShipToName: Text;
    begin
        EcomSalesHeader."Ship-to Name" := EcomSalesHeader."Sell-to Name";
        EcomSalesHeader."Ship-to Contact" := EcomSalesHeader."Sell-to Contact";
        EcomSalesHeader."Ship-to Address" := EcomSalesHeader."Sell-to Address";
        EcomSalesHeader."Ship-to Address 2" := EcomSalesHeader."Sell-to Address 2";
        EcomSalesHeader."Ship-to Post Code" := EcomSalesHeader."Sell-to Post Code";
        EcomSalesHeader."Ship-to City" := EcomSalesHeader."Sell-to City";
        EcomSalesHeader."Ship-to Country Code" := EcomSalesHeader."Sell-to Country Code";
        EcomSalesHeader."Ship-to Phone No." := EcomSalesHeader."Sell-to Invoice Phone No.";
        if not Order.SelectToken('shippingAddress', ShippingAddress) or not ShippingAddress.IsObject() then
            exit;

        ShipToName := JsonHelper.GetJText(ShippingAddress, 'firstName', false);
        if JsonHelper.GetJText(ShippingAddress, 'lastName', false) <> '' then begin
            if ShipToName <> '' then
                ShipToName += ' ';
            ShipToName += JsonHelper.GetJText(ShippingAddress, 'lastName', false);
        end;
        Company := JsonHelper.GetJText(ShippingAddress, 'company', false);
        if Company = '' then begin
            EcomSalesHeader."Ship-to Name" := CopyStr(ShipToName, 1, MaxStrLen(EcomSalesHeader."Ship-to Name"));
        end else begin
            EcomSalesHeader."Ship-to Name" := CopyStr(Company, 1, MaxStrLen(EcomSalesHeader."Ship-to Name"));
            EcomSalesHeader."Ship-to Contact" := CopyStr(ShipToName, 1, MaxStrLen(EcomSalesHeader."Ship-to Contact"));
        end;
#pragma warning disable AA0139
        EcomSalesHeader."Ship-to Address" := JsonHelper.GetJText(ShippingAddress, 'address1', MaxStrLen(EcomSalesHeader."Ship-to Address"), false);
        EcomSalesHeader."Ship-to Address 2" := JsonHelper.GetJText(ShippingAddress, 'address2', MaxStrLen(EcomSalesHeader."Ship-to Address 2"), false);
        EcomSalesHeader."Ship-to Post Code" := JsonHelper.GetJCode(ShippingAddress, 'zip', MaxStrLen(EcomSalesHeader."Ship-to Post Code"), false);
        EcomSalesHeader."Ship-to City" := JsonHelper.GetJText(ShippingAddress, 'city', MaxStrLen(EcomSalesHeader."Ship-to City"), false);
#pragma warning restore AA0139
        EcomSalesHeader."Ship-to Country Code" := OrderMgt.GetCountryCode(NpEcStore, ShippingAddress, 'countryCodeV2', false);
#pragma warning disable AA0139
        EcomSalesHeader."Ship-to Phone No." := JsonHelper.GetJText(ShippingAddress, 'phone', MaxStrLen(EcomSalesHeader."Ship-to Phone No."), false);
        if EcomSalesHeader."Ship-to Phone No." = '' then
            EcomSalesHeader."Ship-to Phone No." := JsonHelper.GetJText(Order, 'phone', MaxStrLen(EcomSalesHeader."Ship-to Phone No."), false);
#pragma warning restore AA0139
        if EcomSalesHeader."Ship-to Phone No." = '' then
            EcomSalesHeader."Ship-to Phone No." := EcomSalesHeader."Sell-to Invoice Phone No.";

    end;

    local procedure PostAndDeleteDocument(var LogEntry: Record "NPR Spfy Event Log Entry"; var SalesHeader: Record "Sales Header")
    var
        SalesPostLineGuard: Codeunit "NPR Sales Post Line Guard";
        PostErrorText: Text;
        Posted: Boolean;
    begin
        if LogEntry.Postponed then
            exit;

        if LogEntry."Posting Status" <> LogEntry."Posting Status"::Invoiced then
            if OrderMgt.CheckThereAreLinesToPost(SalesHeader) then begin
                SalesPostLineGuard.RememberPreparedLines(SalesHeader);
                BindSubscription(SalesPostLineGuard);
                Commit();
                if not PostSalesDocument(SalesHeader, PostErrorText) then
                    Error(PostErrorText);
                UnbindSubscription(SalesPostLineGuard);
                Posted := true;
            end;

        if LogEntry."Document Type" = LogEntry."Document Type"::Order then begin
            if not Posted then
                exit;
            if not SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.") then
                exit;
        end;

        if SpfyIntegrationMgt.DeleteAfterFinalPosting(LogEntry."Store Code") then begin
            Commit();
            DeleteDocument(LogEntry);
        end;
    end;

    local procedure PostSalesDocument(var SalesHeader: Record "Sales Header"; var ErrorText: Text) Success: Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesPost: Codeunit "Sales-Post";
        WebPostDateCheck: Codeunit "NPR Web Post Date Check";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        Outcome: Enum "NPR Ecom Post Outcome";
        PostedNew: Boolean;
        PostedBefore: Integer;
        ErrorCode: Text;
        ErrorCallStack: Text;
    begin
        ErrorText := '';
        WebPostDateCheck.UpdatePostingDateIfWebOrder(SalesHeader);

        case SalesHeader."Document Type" of
            SalesHeader."Document Type"::Order:
                begin
                    SalesHeader.Ship := true;
                    SalesHeader.Invoice := true;
                end;
            else begin
                ErrorText := GetLastErrorText();
                exit;
            end;
        end;
        Commit();
        PostedBefore := EcomPostingResult.CountPostedDocuments(SalesHeader);
        Clear(SalesPost);
        Success := SalesPost.Run(SalesHeader);
        if Success then
            exit;
        ErrorText := GetLastErrorText();
        ErrorCode := GetLastErrorCode();
        ErrorCallStack := GetLastErrorCallStack();
        if not EcomSalesHeader.GetBySystemId(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        Outcome := EcomPostingResult.SavePostingResult(EcomSalesHeader, SalesHeader, PostedBefore, true, ErrorText, PostedNew);
        EcomSentry.LogPostingFailure(EcomSalesHeader, SalesHeader, Outcome, PostedNew, true, false, ErrorCode, ErrorCallStack);
    end;

    local procedure CheckIfPaymentLineExists(EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line")
    var
        SalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        AlreadyExistsErr: Label 'A payment line with Shopify ID %1 already exists.', Comment = '%1=EcomSalesPmtLine."Shopify ID"';
    begin
        SalesPmtLine.SetRange("Shopify ID", EcomSalesPmtLine."Shopify ID");
        if SalesPmtLine.FindFirst() then
            Error(AlreadyExistsErr, EcomSalesPmtLine."Shopify ID");
    end;

    var
        GLSetup: Record "General Ledger Setup";
        JsonHelper: Codeunit "NPR Json Helper";
        _SpfyEcomSalesDocPrcssr: Codeunit "NPR Spfy Event Log DocProcessr";
        _SpfyAPIOrderHelper: Codeunit "NPR Spfy Order ApiHelper";
        _SpfyStoreLinkMgt: Codeunit "NPR Spfy Store Link Mgt.";
        _IncEcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        _SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        SpfyIntegrationEvents: Codeunit "NPR Spfy Integration Events";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        _TicketReservationLineIds: Dictionary of [Text, Guid];
        _SplitOrderLineIds: List of [Text[30]];
        _TicketLineIdsFromAttributes: Boolean;
        GLSetupRetrieved: Boolean;
        NoArrayErr: Label 'The %1 property is not an array.', Locked = true;
        VirtualItemExtraErr: Label 'It is not possible to change virtual items (gift cards, tickets, memberships) after the document has already been created. Item: %1, new quantity: %2. Please handle this change manually.', Comment = '%1 = item number or line name, %2 = new quantity reported by Shopify';

}
#endif
