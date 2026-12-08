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
    /// Runs the shared refund import for a Return Order entry and records its outcome on the entry; the draft is committed with the entry before it is posted. Errors are left to the caller's failure handling.
    /// </summary>
    local procedure ImportReturn(var LogEntry: Record "NPR Spfy Event Log Entry")
    var
        ShopifyStore: Record "NPR Spfy Store";
        SalesHeader: Record "Sales Header";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        WaitingForOrderEntryMsg: Label 'Waiting until %1 %2 of Shopify order %3 is processed; the return is imported then.', Comment = '%1 = Shopify Event Log Entry table caption, %2 = entry no., %3 = Shopify order id';
        OrderEntryNotRetriedErr: Label 'The return is imported only after its order, but %1 %2 of Shopify order %3 is not processed and is no longer retried, because its %4 of %5 is past the maximum. Process that entry first.', Comment = '%1 = Shopify Event Log Entry table caption, %2 = entry no., %3 = Shopify order id, %4 = Process Retry Count field caption, %5 = retry count';
        // Locked: the Sentry filter matches the English text.
        NoOutcomeErr: Label 'The refund import of Shopify event log entry %1 decided no outcome. This is a programming bug.', Locked = true;
        ClosedBeforeStartDateMsg: Label 'The return was closed before %1 of %2 %3, so it is left to manual handling and not imported.', Comment = '%1 = Get Returns Starting From field caption, %2 = Shopify Store table caption, %3 = Shopify store code';
    begin
        LogEntry.ReadIsolation := IsolationLevel::UpdLock;
        LogEntry.Get(LogEntry."Entry No.");
        if LogEntry."Processing Status" in [LogEntry."Processing Status"::Processed, LogEntry."Processing Status"::"Nothing to Credit"] then
            exit;
        LogEntry.Postponed := false;

        ShopifyStore.Get(LogEntry."Store Code");
        if (LogEntry."Closed Date-Time" <> 0DT) and (LogEntry."Closed Date-Time" < ShopifyStore."Get Returns Starting From") then begin
            LogEntry."Processing Status" := LogEntry."Processing Status"::"Nothing to Credit";
            LogEntry."Outcome Note" := CopyStr(StrSubstNo(ClosedBeforeStartDateMsg, ShopifyStore.FieldCaption("Get Returns Starting From"), ShopifyStore.TableCaption(), ShopifyStore.Code), 1, MaxStrLen(LogEntry."Outcome Note"));
            ClearError(LogEntry);
            LogEntry.Modify();
            exit;
        end;

        if LogEntry."Shopify Order Id" = '' then
            LogEntry."Shopify Order Id" := DeriveOrderId(LogEntry);

        // The return credits what the order's own entry brings into Business Central, so it waits for an unprocessed entry of the order the job still retries.
        // Entries the job gave up on are ignored once another entry of the order is Processed, as the order path ignores them; otherwise the order never made it and the return fails.
        if FindUnprocessedOrderEntry(LogEntry, true, OrderEntry) then begin
            SetWaiting(LogEntry, StrSubstNo(WaitingForOrderEntryMsg, OrderEntry.TableCaption(), OrderEntry."Entry No.", LogEntry."Shopify Order Id"));
            exit;
        end;
        if not HasProcessedOrderEntry(LogEntry) then
            if FindUnprocessedOrderEntry(LogEntry, false, OrderEntry) then
                Error(OrderEntryNotRetriedErr, OrderEntry.TableCaption(), OrderEntry."Entry No.", LogEntry."Shopify Order Id", OrderEntry.FieldCaption("Process Retry Count"), OrderEntry."Process Retry Count");

        TempImportBuffer."Shopify Store Code" := LogEntry."Store Code";
        TempImportBuffer."Source Doc. Type" := TempImportBuffer."Source Doc. Type"::Return;
        TempImportBuffer."Source Doc. ID" := LogEntry."Shopify ID";
        TempImportBuffer."Source Doc. Name" := LogEntry."Document Name";
        TempImportBuffer."Order Id" := LogEntry."Shopify Order Id";
        TempImportBuffer."Sales Header Doc. No." := LogEntry."Return Order No.";
        TempImportBuffer.Insert();
        _RefundImport.Import(TempImportBuffer, SalesHeader);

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
                    SetWaiting(LogEntry, TempImportBuffer."Outcome Message");
                    exit;
                end;
            TempImportBuffer.Outcome::"Nothing to Credit":
                begin
                    LogEntry."Processing Status" := LogEntry."Processing Status"::"Nothing to Credit";
                    LogEntry."Outcome Note" := TempImportBuffer."Outcome Message";
                    ClearError(LogEntry);
                    LogEntry.Modify();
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
    /// Entries logged before the order id was stored carry none, while the wait for the order's entry and the import's own wait check need it.
    /// What is stored costs no request: the settlement row of a draft either engine built for the return, then the return detail an earlier run kept on the entry. Otherwise Shopify is asked for the return.
    /// </summary>
    local procedure DeriveOrderId(var LogEntry: Record "NPR Spfy Event Log Entry"): Text[30]
    var
        Settlement: Record "NPR Spfy Refund Settlement";
        TempReturnBuffer: Record "NPR Spfy Refund Buffer" temporary;
        TempLineBuffer: Record "NPR Spfy Refund Line Buffer" temporary;
        TempRefundTxnBuffer: Record "NPR Spfy Refund Txn Buffer" temporary;
        OrderId: Text[30];
    begin
        if Settlement.Get(LogEntry."Store Code", Settlement."Source Doc. Type"::Return, LogEntry."Shopify ID") then
            if Settlement."Order Id" <> '' then
                exit(Settlement."Order Id");
        if OrderIdFromStoredData(LogEntry, OrderId) then
            exit(OrderId);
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
    /// Finds an Order entry of the return's order that is not processed; with StillRetriedOnly, only one the processing job still picks up by its own retry rule.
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
    /// A waiting return is not failing, so it costs no retry.
    /// </summary>
    local procedure SetWaiting(var LogEntry: Record "NPR Spfy Event Log Entry"; OutcomeMessage: Text)
    var
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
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

    local procedure ClearError(var LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        LogEntry."Last Error Message" := '';
        LogEntry."Last Error Date" := 0D;
    end;
}
