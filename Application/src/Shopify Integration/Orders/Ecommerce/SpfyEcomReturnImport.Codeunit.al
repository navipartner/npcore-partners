codeunit 6184593 "NPR Spfy Ecom Return Import"
{
    Access = Internal;
    TableNo = "NPR Spfy Event Log Entry";

    trigger OnRun()
    begin
        ImportReturn(Rec);
    end;

    var
        _RefundImport: Codeunit "NPR Spfy Refund Import";
        _SpfyRefundAPI: Codeunit "NPR Spfy Refund API";

    internal procedure SetGraphQLClient(GraphQLClient: Interface "NPR Spfy IGraphQL Client")
    begin
        _RefundImport.SetGraphQLClient(GraphQLClient);
        _SpfyRefundAPI.SetGraphQLClient(GraphQLClient);
    end;

    /// <summary>
    /// Runs the shared refund import for a Return Order or Refund entry and records its outcome on the entry; the draft is committed with the entry before it is posted. Errors are left to the caller's failure handling.
    /// </summary>
    local procedure ImportReturn(var LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        ShopifyStore: Record "NPR Spfy Store";
        SalesHeader: Record "Sales Header";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        RefundsStartingFrom: DateTime;
        RefundsStartingFromCaption: Text;
        // Locked: the Sentry filter matches the English text.
        NoOutcomeErr: Label 'The refund import of Shopify event log entry %1 decided no outcome. This is a programming bug.', Locked = true;
        ClosedBeforeStartDateMsg: Label 'The return was closed before %1 of %2 %3, so it is left to manual handling and not imported.', Comment = '%1 = Get Returns Starting From field caption, %2 = Shopify Store table caption, %3 = Shopify store code';
        RefundBeforeStartDateMsg: Label 'The refund was made before %1 of %2 %3, so it is left to manual handling and not imported.', Comment = '%1 = Get Refunds Starting From or Get Returns Starting From field caption, whichever date is later, %2 = Shopify Store table caption, %3 = Shopify store code';
    begin
        LogEntry.ReadIsolation := IsolationLevel::UpdLock;
        LogEntry.Get(LogEntry."Entry No.");
        if LogEntry."Processing Status" in [LogEntry."Processing Status"::Processed, LogEntry."Processing Status"::"Nothing to Credit"] then
            exit;
        LogEntry.Postponed := false;
        SourceDocType := LogEntry.RefundSourceDocType();

        // A return is dated by when it closed, a refund by when it was made.
        ShopifyStore.Get(LogEntry."Store Code");
        if SourceDocType = SourceDocType::Refund then begin
            RefundsStartingFrom := SpfyRefundMgt.RefundsStartingFrom(ShopifyStore, RefundsStartingFromCaption);
            if (LogEntry."Event Date-Time" <> 0DT) and (LogEntry."Event Date-Time" < RefundsStartingFrom) then begin
                SetNothingToCredit(LogEntry, StrSubstNo(RefundBeforeStartDateMsg, RefundsStartingFromCaption, ShopifyStore.TableCaption(), ShopifyStore.Code));
                exit;
            end;
        end else
            if (LogEntry."Closed Date-Time" <> 0DT) and (LogEntry."Closed Date-Time" < ShopifyStore."Get Returns Starting From") then begin
                SetNothingToCredit(LogEntry, StrSubstNo(ClosedBeforeStartDateMsg, ShopifyStore.FieldCaption("Get Returns Starting From"), ShopifyStore.TableCaption(), ShopifyStore.Code));
                exit;
            end;

        TempImportBuffer."Shopify Store Code" := LogEntry."Store Code";
        TempImportBuffer."Source Doc. Type" := SourceDocType;
        TempImportBuffer."Source Doc. ID" := LogEntry."Shopify ID";
        TempImportBuffer."Source Doc. Name" := LogEntry."Document Name";
        TempImportBuffer."Sales Header Doc. No." := LogEntry."Return Order No.";
        TempImportBuffer.Insert();

        // A return or refund that is already done needs neither its order id nor its order entry, so it is closed before either is looked at.
        if not _RefundImport.CloseIfDone(TempImportBuffer, SalesHeader) then begin
            if WaitForOrderEntry(LogEntry, SourceDocType) then
                exit;
            TempImportBuffer."Order Id" := LogEntry."Shopify Order Id";
            // A refund entry is named after its order, so the wait for an open Sales Order names the order before any Shopify request.
            if SourceDocType = SourceDocType::Refund then
                TempImportBuffer."Order No." := LogEntry."Document Name";
            _RefundImport.SetOrderImportFinished(OrderImportFinished(LogEntry));
            _RefundImport.Import(TempImportBuffer, SalesHeader);
        end;

        case TempImportBuffer.Outcome of
            TempImportBuffer.Outcome::"Already Posted":
                begin
                    SetProcessed(LogEntry);
                    exit;
                end;
            TempImportBuffer.Outcome::"Draft Adopted",
            TempImportBuffer.Outcome::"Draft Built":
                begin
                    LogEntry."Return Order No." := TempImportBuffer."Sales Header Doc. No.";
                    LogEntry."Outcome Note" := '';
                    LogEntry.Modify();
                    // The draft must survive a posting failure.
                    Commit();
                end;
            TempImportBuffer.Outcome::Waiting:
                begin
                    // Decided after the engine ran: only the detail tells an order the POS created, and whether the order can still be imported.
                    if OrderNeverImported(LogEntry) then
                        if not OrderCanStillBeImported(ShopifyStore, TempImportBuffer) then begin
                            SetNothingToCredit(LogEntry, NeverImportedNote(LogEntry, SourceDocType));
                            exit;
                        end;
                    SetWaiting(LogEntry, TempImportBuffer."Outcome Message");
                    exit;
                end;
            TempImportBuffer.Outcome::"Nothing to Credit":
                begin
                    SetNothingToCredit(LogEntry, TempImportBuffer."Outcome Message");
                    exit;
                end;
            TempImportBuffer.Outcome::"Draft Reused":
                ; // The entry already names its draft.
            else
                Error(NoOutcomeErr, LogEntry."Entry No.");
        end;

        if ShopifyStore."Post Returns Automatically" then begin
            _RefundImport.PostDraft(SalesHeader);
            LogEntry.ReadIsolation := IsolationLevel::UpdLock;
            LogEntry.Get(LogEntry."Entry No.");
        end;
        SetProcessed(LogEntry);
    end;

    /// <summary>
    /// Derives a missing order id, then sets the entry Waiting and returns true while an order entry the job still retries is unprocessed.
    /// A return or refund credits what the order's own entry brings into Business Central. Entries the job gave up on are ignored once another entry of the order is Processed, as the order path ignores them; otherwise the order never made it and the return or refund fails.
    /// </summary>
    local procedure WaitForOrderEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; SourceDocType: Enum "NPR Spfy Legacy Return Source"): Boolean
    var
        OrderEntry: Record "NPR Spfy Event Log Entry";
        WaitingForOrderEntryMsg: Label 'Waiting until %1 %2 of Shopify order %3 is processed; Shopify %4 is imported then.', Comment = '%1 = Shopify Event Log Entry table caption, %2 = entry no., %3 = Shopify order id, %4 = the waiting Shopify document, e.g. return #1001-R1 or refund 5714 of order #93614';
        OrderEntryNotRetriedErr: Label 'Shopify %6 is imported only after its order, but %1 %2 of Shopify order %3 is not processed and is no longer retried, because its %4 of %5 is past the maximum. Process that entry first.', Comment = '%1 = Shopify Event Log Entry table caption, %2 = entry no., %3 = Shopify order id, %4 = Process Retry Count field caption, %5 = retry count, %6 = the failing Shopify document, e.g. return #1001-R1 or refund 5714 of order #93614';
    begin
        if LogEntry."Shopify Order Id" = '' then
            LogEntry."Shopify Order Id" := DeriveOrderId(LogEntry);

        if FindUnprocessedOrderEntry(LogEntry, true, OrderEntry) then begin
            SetWaiting(LogEntry, StrSubstNo(WaitingForOrderEntryMsg, OrderEntry.TableCaption(), OrderEntry."Entry No.", LogEntry."Shopify Order Id", _SpfyRefundAPI.DocumentCaption(SourceDocType, LogEntry."Document Name", LogEntry."Shopify ID")));
            exit(true);
        end;
        if not HasProcessedOrderEntry(LogEntry) then
            if FindUnprocessedOrderEntry(LogEntry, false, OrderEntry) then
                Error(OrderEntryNotRetriedErr, OrderEntry.TableCaption(), OrderEntry."Entry No.", LogEntry."Shopify Order Id", OrderEntry.FieldCaption("Process Retry Count"), OrderEntry."Process Retry Count", _SpfyRefundAPI.DocumentCaption(SourceDocType, LogEntry."Document Name", LogEntry."Shopify ID"));
        exit(false);
    end;

    /// <summary>
    /// Entries logged before the order id was stored carry none, while the wait for the order's entry and the import's own wait check need it.
    /// What is stored costs no request: the settlement row of a draft either engine built for the return or refund, then the return detail an earlier run kept on the entry. Otherwise Shopify is asked for the return or refund.
    /// </summary>
    local procedure DeriveOrderId(var LogEntry: Record "NPR Spfy Event Log Entry"): Text[30]
    var
        Settlement: Record "NPR Spfy Refund Settlement";
        TempReturnBuffer: Record "NPR Spfy Refund Buffer" temporary;
        TempLineBuffer: Record "NPR Spfy Refund Line Buffer" temporary;
        TempRefundTxnBuffer: Record "NPR Spfy Refund Txn Buffer" temporary;
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        OrderId: Text[30];
    begin
        SourceDocType := LogEntry.RefundSourceDocType();
        if Settlement.Get(LogEntry."Store Code", SourceDocType, LogEntry."Shopify ID") then
            if Settlement."Order Id" <> '' then
                exit(Settlement."Order Id");
        if OrderIdFromStoredData(LogEntry, OrderId) then
            exit(OrderId);
        if SourceDocType = SourceDocType::Refund then
            _SpfyRefundAPI.GetRefundDetail(LogEntry."Store Code", LogEntry."Shopify ID", TempReturnBuffer, TempLineBuffer, TempRefundTxnBuffer)
        else
            _SpfyRefundAPI.GetReturnDetail(LogEntry."Store Code", LogEntry."Shopify ID", TempReturnBuffer, TempLineBuffer, TempRefundTxnBuffer);
        exit(TempReturnBuffer."Order Id");
    end;

    local procedure OrderIdFromStoredData(var LogEntry: Record "NPR Spfy Event Log Entry"; var OrderId: Text[30]): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        OrderData: JsonToken;
        InStr: InStream;
        OrderGid: Text;
    begin
        LogEntry.CalcFields("Order Data");
        if not LogEntry."Order Data".HasValue() then
            exit(false);
        LogEntry."Order Data".CreateInStream(InStr, TextEncoding::UTF8);
        if not OrderData.ReadFrom(InStr) then
            exit(false);
        OrderGid := JsonHelper.GetJText(OrderData, 'data.order.id', false);
        if OrderGid = '' then
            exit(false);
        OrderId := SpfyOrderMgt.GetNumericId(OrderGid);
        exit(OrderId <> '');
    end;

    /// <summary>
    /// Finds an Order entry of the return's or refund's order that is not processed; with StillRetriedOnly, only one the processing job still picks up by its own retry rule.
    /// </summary>
    local procedure FindUnprocessedOrderEntry(LogEntry: Record "NPR Spfy Event Log Entry"; StillRetriedOnly: Boolean; var OrderEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
    begin
        if LogEntry."Shopify Order Id" = '' then
            exit(false);
        FilterOrderEntries(LogEntry, OrderEntry);
        if StillRetriedOnly then
            SpfyEventDocProcessorJQ.SetStillRetriedFilter(OrderEntry);
        OrderEntry.SetFilter("Processing Status", '<>%1', OrderEntry."Processing Status"::Processed);
        exit(OrderEntry.FindFirst());
    end;

    /// <summary>
    /// A refund entry is named after its order; a return entry after the return, so its order goes by its id.
    /// </summary>
    local procedure NeverImportedNote(LogEntry: Record "NPR Spfy Event Log Entry"; SourceDocType: Enum "NPR Spfy Legacy Return Source"): Text
    var
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        OrderName: Text;
        OrderNeverImportedMsg: Label 'Shopify %1 is left to manual handling and not imported: order %2 was never imported into Business Central, which has no %3 entry, %4 or %5 for it. If the order is imported later, run Process Document on this entry again.', Comment = '%1 = Shopify document caption, e.g. refund 5714 of order #1146, %2 = Shopify order name, %3 = Shopify Event Log table caption, %4 = Sales Header table caption, %5 = Sales Invoice Header table caption';
    begin
        OrderName := LogEntry."Document Name";
        if SourceDocType = SourceDocType::Return then
            OrderName := LogEntry."Shopify Order Id";
        exit(StrSubstNo(OrderNeverImportedMsg, _SpfyRefundAPI.DocumentCaption(SourceDocType, LogEntry."Document Name", LogEntry."Shopify ID"), OrderName, LogEntry.TableCaption(), SalesHeader.TableCaption(), SalesInvoiceHeader.TableCaption()));
    end;

    /// <summary>
    /// An order with no entry of its own and no Sales Order, invoice or shipment here has not been imported so far. Whether it still can be is OrderCanStillBeImported.
    /// </summary>
    local procedure OrderNeverImported(LogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        OrderEntry: Record "NPR Spfy Event Log Entry";
        Builder: Codeunit "NPR Spfy Refund Doc. Builder";
    begin
        if LogEntry."Shopify Order Id" = '' then
            exit(false);
        FilterOrderEntries(LogEntry, OrderEntry);
        if not OrderEntry.IsEmpty() then
            exit(false);
        exit(not Builder.OrderHasDocument(LogEntry."Store Code", LogEntry."Shopify Order Id"));
    end;

    /// <summary>
    /// The order import logs an open order only while its payment status is an allowed one, so an order refunded before it was logged is never logged as open. With Post on Completion it is still logged, and invoiced, when it closes, unless it was cancelled or closed before Get Orders Starting From.
    /// Without the detail's order state the order is taken to be still importable, so the entry waits rather than closing.
    /// </summary>
    local procedure OrderCanStillBeImported(ShopifyStore: Record "NPR Spfy Store"; TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary): Boolean
    var
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
    begin
        if not ShopifyStore."Post on Completion" then
            exit(false);
        if not TempImportBuffer."Detail Derived" then
            exit(true);
        if TempImportBuffer."Order Cancelled" then
            exit(false);
        if TempImportBuffer."Order Closed At" = 0DT then
            exit(true);
        exit(DT2Date(TempImportBuffer."Order Closed At") >= DT2Date(SpfyOrderImportJQ.GetDefaultFromDT(ShopifyStore)));
    end;

    local procedure HasProcessedOrderEntry(LogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        OrderEntry: Record "NPR Spfy Event Log Entry";
    begin
        if LogEntry."Shopify Order Id" = '' then
            exit(false);
        FilterOrderEntries(LogEntry, OrderEntry);
        OrderEntry.SetRange("Processing Status", OrderEntry."Processing Status"::Processed);
        exit(not OrderEntry.IsEmpty());
    end;

    /// <summary>
    /// The import has run the order's last step once the order's Closed or Cancelled entry is processed; what it has not invoiced by then it never invoices.
    /// </summary>
    local procedure OrderImportFinished(LogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        OrderEntry: Record "NPR Spfy Event Log Entry";
    begin
        if LogEntry."Shopify Order Id" = '' then
            exit(false);
        FilterOrderEntries(LogEntry, OrderEntry);
        OrderEntry.SetFilter("Document Status", '%1|%2', OrderEntry."Document Status"::Closed, OrderEntry."Document Status"::Cancelled);
        OrderEntry.SetRange("Processing Status", OrderEntry."Processing Status"::Processed);
        exit(not OrderEntry.IsEmpty());
    end;

    local procedure FilterOrderEntries(LogEntry: Record "NPR Spfy Event Log Entry"; var OrderEntry: Record "NPR Spfy Event Log Entry")
    begin
        OrderEntry.Reset();
        OrderEntry.ReadIsolation := IsolationLevel::ReadCommitted;
        OrderEntry.SetCurrentKey("Shopify ID", "Document Status", "Store Code", "Processing Status");
        OrderEntry.SetRange("Shopify ID", LogEntry."Shopify Order Id");
        OrderEntry.SetRange("Store Code", LogEntry."Store Code");
        OrderEntry.SetRange("Document Type", OrderEntry."Document Type"::Order);
    end;

    /// <summary>
    /// A waiting return or refund is not failing, so it costs no retry. The job picks up only entries at most at the retry maximum, so a wait reached by hand after the retries ran out comes back to the maximum, or the job would never look at it again.
    /// </summary>
    local procedure SetWaiting(var LogEntry: Record "NPR Spfy Event Log Entry"; OutcomeMessage: Text)
    var
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        if LogEntry."Process Retry Count" > SpfyIntegrationMgt.GetMaxDocRetryCount() then
            LogEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount();
        LogEntry."Processing Status" := LogEntry."Processing Status"::Postponed;
        LogEntry.Postponed := true;
        LogEntry."Not Before Date-Time" := CurrentDateTime() + SpfyEcomSalesDocImport.SiblingWaitBackoff();
        LogEntry."Outcome Note" := CopyStr(OutcomeMessage, 1, MaxStrLen(LogEntry."Outcome Note"));
        ClearError(LogEntry);
        LogEntry.Modify();
    end;

    local procedure SetProcessed(var LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        // Set again: after posting the entry is read anew.
        LogEntry.Postponed := false;
        LogEntry."Outcome Note" := '';
        ClearError(LogEntry);
        LogEntry.Modify();
    end;

    local procedure SetNothingToCredit(var LogEntry: Record "NPR Spfy Event Log Entry"; OutcomeMessage: Text)
    begin
        LogEntry."Processing Status" := LogEntry."Processing Status"::"Nothing to Credit";
        LogEntry."Outcome Note" := CopyStr(OutcomeMessage, 1, MaxStrLen(LogEntry."Outcome Note"));
        ClearError(LogEntry);
        LogEntry.Modify();
    end;

    local procedure ClearError(var LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        LogEntry."Last Error Message" := '';
        LogEntry."Last Error Date" := 0D;
    end;
}
