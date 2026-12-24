#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248599 "NPR Spfy Event Log DocProcessr"
{
    Access = Internal;

    internal procedure SetGraphQLClient(GraphQLClient: Interface "NPR Spfy IGraphQL Client")
    begin
        _GraphQLClient := GraphQLClient;
        _GraphQLClientSet := true;
    end;

    local procedure ProcessEcommerceDocument(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry") Success: Boolean
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyEcomReturnImport: Codeunit "NPR Spfy Ecom Return Import";
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        ClearLastError();
        LogEntry.Get(SpfyEventLogEntry."Entry No.");
        // An entry with a review status is never processed: Process on a held entry releases it before it gets here, and an entry credited by hand is never released.
        if LogEntry."Review Status" <> LogEntry."Review Status"::" " then
            exit(true);
        if LogEntry.IsRefundEngineEntry() then begin
            Clear(SpfyEcomReturnImport);
            if _GraphQLClientSet then
                SpfyEcomReturnImport.SetGraphQLClient(_GraphQLClient);
            Success := SpfyEcomReturnImport.Run(LogEntry);
        end else begin
            Clear(SpfyEcomSalesDocImport);
            Success := SpfyEcomSalesDocImport.Run(LogEntry);
        end;
        if not Success then begin
            // Locked, so a marking by the user lands either before this read or after the failure is written.
            LogEntry.ReadIsolation := IsolationLevel::UpdLock;
            LogEntry.Get(SpfyEventLogEntry."Entry No.");
            // The user closed the entry while the import ran, so the import's failure is not the entry's outcome.
            if LogEntry."Review Status" <> LogEntry."Review Status"::" " then
                Success := true
            else begin
                if LogEntry.IsRefundEngineEntry() then begin
                    // A return writes its waits as outcomes, so a rolled-back run may leave an earlier wait behind: the failure is a failure, and that wait's note no longer applies.
                    LogEntry.Postponed := false;
                    LogEntry."Outcome Note" := '';
                end;
                HandleShopifyLog(false, GetLastErrorText(), LogEntry);
                if SpfyAPIEventLogMgt.MaxRetryLimitReached(LogEntry) then
                    if LogEntry.IsRefundEngineEntry() then begin
                        // The job's last attempt runs at the maximum and fails to one above it, so that failure is reported, once.
                        if LogEntry."Process Retry Count" = SpfyIntegrationMgt.GetMaxDocRetryCount() + 1 then
                            ReportReturnFailure(LogEntry);
                    end else
                        EmitSentryError(LogEntry);
            end;
            // Ends the transaction on every path: the next entry's import runs through Codeunit.Run, which an open lock refuses.
            Commit();
        end;
    end;

    /// <summary>
    /// Starts a new pass of the processing job: return and refund failures are reported once per store and error site per pass, as the legacy return job reports once per run.
    /// </summary>
    internal procedure StartPass()
    begin
        Clear(_ReportedToSentry);
    end;

    /// <summary>
    /// Reports a return or refund import that failed on a programming bug, tagged with its Shopify id, once per store and error site in this pass, as the legacy return job does.
    /// </summary>
    local procedure ReportReturnFailure(LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        TransactionNameLbl: Label 'Shopify Ecommerce %1 import failed: %2', Comment = '%1 = Document Type, %2 = Shopify store code', Locked = true;
    begin
        SpfyRefundMgt.ReportProgrammingBugOnce(_ReportedToSentry, LogEntry."Store Code", LogEntry."Shopify ID", LogEntry."Last Error Message", StrSubstNo(TransactionNameLbl, Format(LogEntry."Document Type"), LogEntry."Store Code"), 'bc.shopify.ecomreturn.process.error');
    end;

    local procedure EmitSentryError(LogEntry: Record "NPR Spfy Event Log Entry")
    var
        EcomSentry: Codeunit "NPR Ecom Sentry";
        Sentry: Codeunit "NPR Sentry";
        TransactionNameLbl: Label 'Shopify document processing failed (%1): %2', Comment = '%1 = document type, %2 = Shopify store code', Locked = true;
    begin
        if not ShouldEmitSentryError(LogEntry."Store Code", LogEntry."Document Type") then
            exit;
        Sentry.InitScopeAndTransaction(StrSubstNo(TransactionNameLbl, Format(LogEntry."Document Type"), LogEntry."Store Code"), 'bc.shopify.order.process.error');
        Sentry.AddTransactionTag('shopify.store_code', LogEntry."Store Code");
        Sentry.AddTransactionTag('shopify.doc_type', Format(LogEntry."Document Type"));
        EcomSentry.LogShopifyJobFailure('shopify.order.process', 'document_processing_failed', LogEntry."Store Code", LogEntry."Document Type");
        Sentry.FinalizeScope();
    end;

    local procedure ShouldEmitSentryError(StoreCode: Code[20]; DocType: Enum "NPR SpfyEventLogDocType"): Boolean
    begin
        exit(ShouldEmitSentryError(StoreCode, DocType, CurrentDateTime()));
    end;

    internal procedure ShouldEmitSentryError(StoreCode: Code[20]; DocType: Enum "NPR SpfyEventLogDocType"; NowDT: DateTime): Boolean
    var
        LastEmitAt: DateTime;
        ThrottleWindow: Duration;
        ThrottleKey: Text;
    begin
        ThrottleWindow := 60 * 60 * 1000;
        ThrottleKey := StrSubstNo('%1|%2', StoreCode, DocType.AsInteger());
        if not _LastSentryEmitAt.ContainsKey(ThrottleKey) then begin
            _LastSentryEmitAt.Add(ThrottleKey, NowDT);
            exit(true);
        end;
        LastEmitAt := _LastSentryEmitAt.Get(ThrottleKey);
        if (NowDT - LastEmitAt) < ThrottleWindow then
            exit(false);
        _LastSentryEmitAt.Set(ThrottleKey, NowDT);
        exit(true);
    end;

    [TryFunction]
    internal procedure CheckForSaleDocumentWithAssignedShopifyID(LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        CheckIfSalesDocumentCreatedOutsideEcommerceFlow(LogEntry);
    end;

    internal procedure EcommerceDocAlreadyProcessed(LogEntry: Record "NPR Spfy Event Log Entry"; var EcomSalesHeader: Record "NPR Ecom Sales Header"; RaiseError: Boolean): Boolean
    var
        AlreadyExistsErr: Label 'Ecommerce document with Shopify ID %1 already exists as %2 No. %3', Comment = '%1=Shopify ID, %2=Document Type, %3=Document No.';
        EcomDocType: Enum "NPR Ecom Sales Doc Type";
    begin
        Clear(EcomSalesHeader);
        if not GetEcommerceDocType(LogEntry."Document Type", EcomDocType) then
            exit(false);
        EcomSalesHeader.SetCurrentKey("External No.", "Document Type");
        EcomSalesHeader.ReadIsolation := IsolationLevel::ReadUncommitted;
        EcomSalesHeader.SetRange("External No.", LogEntry."Shopify ID");
        EcomSalesHeader.SetRange("Document Type", EcomDocType);
        if not EcomSalesHeader.FindFirst() then
            exit(false);
        if RaiseError then
            if (LogEntry."Document Status" = LogEntry."Document Status"::Open) and (EcomSalesHeader."Creation Status" = EcomSalesHeader."Creation Status"::Created) then
                exit(true)
            else
                Error(AlreadyExistsErr, LogEntry."Shopify ID", EcomSalesHeader."Document Type", EcomSalesHeader."External No.");
        exit(true);

    end;

    internal procedure HandleShopifyLog(Success: Boolean; InputTxt: text; var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
    begin
        SpfyAPIEventLogMgt.UpdateProcessing(Success, InputTxt, SpfyEventLogEntry);
        SpfyEventLogEntry.Modify();
    end;

    internal procedure ProcessLogEntries(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        PostponedCount: Integer;
    begin
        exit(ProcessLogEntries(SpfyEventLogEntry, PostponedCount));
    end;

    /// <summary>
    /// Returns whether the run finished without errors. A postponed entry is not an error, but it is not done either -
    /// nothing was imported for it yet - so it is counted separately instead of being folded into the success answer.
    /// </summary>
    internal procedure ProcessLogEntries(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var PostponedCount: Integer): Boolean
    var
        ProcessedEntry: Record "NPR Spfy Event Log Entry";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        AnyError: Boolean;
    begin
        PostponedCount := 0;
        SpfyIntegrationMgt.SetRereadSetup();
        if not SpfyEventLogEntry.FindSet() then
            exit(true);
        repeat
            ReleaseHold(SpfyEventLogEntry);
            if not (SpfyEventLogEntry."Processing Status" in [SpfyEventLogEntry."Processing Status"::Processed, SpfyEventLogEntry."Processing Status"::"Nothing to Credit"]) then
                TrackEntryOutcome(SpfyEventLogEntry, ProcessedEntry, AnyError, PostponedCount)
            else
                if ReopenForProcessing(SpfyEventLogEntry) then
                    TrackEntryOutcome(SpfyEventLogEntry, ProcessedEntry, AnyError, PostponedCount);
        until SpfyEventLogEntry.Next() = 0;
        exit(not AnyError);
    end;

    /// <summary>
    /// Process on the entry is the user's review of an entry held for it. The processing job never calls ProcessLogEntries, so this is the only release into processing; MarkCreditedByHand, which closes any unfinished return or refund entry, is the other way out of the hold. An entry credited by hand is never released.
    /// </summary>
    local procedure ReleaseHold(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    begin
        if SpfyEventLogEntry."Review Status" <> SpfyEventLogEntry."Review Status"::"Held for Review" then
            exit;
        ReleaseHoldUnderLock(SpfyEventLogEntry."Entry No.");
        // Ends the transaction whether or not the hold was released: the entry's import runs through Codeunit.Run, which an open lock refuses.
        Commit();
    end;

    local procedure ReleaseHoldUnderLock(EntryNo: BigInteger)
    var
        EntryToRelease: Record "NPR Spfy Event Log Entry";
    begin
        EntryToRelease.ReadIsolation := IsolationLevel::UpdLock;
        if not EntryToRelease.Get(EntryNo) then
            exit;
        // The selection may be stale: another user may have marked the entry as credited by hand since.
        if EntryToRelease."Review Status" <> EntryToRelease."Review Status"::"Held for Review" then
            exit;
        EntryToRelease."Review Status" := EntryToRelease."Review Status"::" ";
        EntryToRelease.Modify();
    end;

    /// <summary>
    /// The user's decision that a return or refund was already credited by hand: its unfinished entry is closed as Nothing to Credit with Review Status Credited by Hand and never imported. Refused while a credit document of the import exists, as Dismiss in the legacy return queue is. The row cannot be deleted, so discovery never logs the return or refund again.
    /// </summary>
    internal procedure MarkCreditedByHand(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        EntryToMark: Record "NPR Spfy Event Log Entry";
        Settlement: Record "NPR Spfy Refund Settlement";
        CreditedByHandNoteLbl: Label 'Credited by hand, as marked by user %1 on %2.', Comment = '%1 = user id, %2 = date and time';
    begin
        if not SpfyEventLogEntry.FindSet() then
            exit;
        // Every entry is locked and checked before any is changed.
        EntryToMark.ReadIsolation := IsolationLevel::UpdLock;
        repeat
            EntryToMark.Get(SpfyEventLogEntry."Entry No.");
            CheckCanMarkCreditedByHand(EntryToMark);
        until SpfyEventLogEntry.Next() = 0;

        SpfyEventLogEntry.FindSet();
        repeat
            EntryToMark.Get(SpfyEventLogEntry."Entry No.");
            if EntryToMark."Review Status" <> EntryToMark."Review Status"::"Credited by Hand" then begin
                // No draft and no credit memo is left, so nothing is settled by the row any more.
                if Settlement.Get(EntryToMark."Store Code", EntryToMark.RefundSourceDocType(), EntryToMark."Shopify ID") then
                    Settlement.Delete();
                EntryToMark."Processing Status" := EntryToMark."Processing Status"::"Nothing to Credit";
                EntryToMark."Review Status" := EntryToMark."Review Status"::"Credited by Hand";
                EntryToMark."Outcome Note" := CopyStr(StrSubstNo(CreditedByHandNoteLbl, UserId(), Format(CurrentDateTime())), 1, MaxStrLen(EntryToMark."Outcome Note"));
                EntryToMark."Last Error Message" := '';
                EntryToMark."Last Error Date" := 0D;
                EntryToMark.Postponed := false;
                EntryToMark."Not Before Date-Time" := 0DT;
                // The check pass found no open Return Order, so a number left here names a deleted one.
                EntryToMark."Return Order No." := '';
                EntryToMark.Modify();
            end;
        until SpfyEventLogEntry.Next() = 0;
    end;

    /// <summary>
    /// The guards of Dismiss in the legacy return queue: a posted credit memo makes the entry Processed instead (committed before the error), and an open Return Order must be deleted or invoiced first. An entry already credited by hand passes and is left as it is.
    /// </summary>
    local procedure CheckCanMarkCreditedByHand(var EntryToMark: Record "NPR Spfy Event Log Entry")
    var
        SalesHeader: Record "Sales Header";
        SpfyRefundAPI: Codeunit "NPR Spfy Refund API";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        DocumentCaption: Text;
        PostedDocNo: Code[20];
        OpenReturnOrderNo: Code[20];
        IsCreditMemo: Boolean;
        NotReturnOrRefundErr: Label '%1 %2 is not a return or refund entry: its %3 is %4. Only return and refund entries can be marked as credited by hand.', Comment = '%1 = Shopify Event Log table caption, %2 = entry no., %3 = Document Type field caption, %4 = document type';
        AlreadyCreditedErr: Label 'Shopify %1 is already credited by credit memo %2, so the entry is marked as processed instead.', Comment = '%1 = Shopify document caption, e.g. refund 5714 of order #1146, %2 = posted credit memo no.';
        OpenReturnOrderErr: Label 'Shopify %1 still has %2 %3. Delete the draft, or invoice it if the goods have been received, before marking it as credited by hand.', Comment = '%1 = Shopify document caption, e.g. refund 5714 of order #1146, %2 = document type, e.g. Return Order, %3 = Return Order no.';
    begin
        if not EntryToMark.IsRefundEngineEntry() then
            Error(NotReturnOrRefundErr, EntryToMark.TableCaption(), EntryToMark."Entry No.", EntryToMark.FieldCaption("Document Type"), Format(EntryToMark."Document Type"));
        if EntryToMark."Review Status" = EntryToMark."Review Status"::"Credited by Hand" then
            exit;

        SourceDocType := EntryToMark.RefundSourceDocType();
        DocumentCaption := SpfyRefundAPI.DocumentCaption(SourceDocType, EntryToMark."Document Name", EntryToMark."Shopify ID");
        if SpfyRefundMgt.FindPostedDocumentForReturn(EntryToMark."Store Code", SourceDocType, EntryToMark."Shopify ID", PostedDocNo, IsCreditMemo) then
            if IsCreditMemo then begin
                EntryToMark."Processing Status" := EntryToMark."Processing Status"::Processed;
                EntryToMark."Review Status" := EntryToMark."Review Status"::" ";
                EntryToMark.Postponed := false;
                EntryToMark."Outcome Note" := '';
                EntryToMark."Last Error Message" := '';
                EntryToMark."Last Error Date" := 0D;
                EntryToMark.Modify();
                Commit();
                Error(AlreadyCreditedErr, DocumentCaption, PostedDocNo);
            end;
        OpenReturnOrderNo := SpfyRefundMgt.FindOpenReturnOrderNo(EntryToMark."Store Code", SourceDocType, EntryToMark."Shopify ID", EntryToMark."Return Order No.");
        if OpenReturnOrderNo <> '' then
            Error(OpenReturnOrderErr, DocumentCaption, Format(SalesHeader."Document Type"::"Return Order"), OpenReturnOrderNo);
    end;

    local procedure TrackEntryOutcome(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var ProcessedEntry: Record "NPR Spfy Event Log Entry"; var AnyError: Boolean; var PostponedCount: Integer)
    begin
        ProcessLogEntry(SpfyEventLogEntry);
        if not ProcessedEntry.Get(SpfyEventLogEntry."Entry No.") then begin
            // The outcome cannot be read back, so it must not be reported as a success.
            AnyError := true;
            exit;
        end;
        case ProcessedEntry."Processing Status" of
            ProcessedEntry."Processing Status"::Error:
                AnyError := true;
            ProcessedEntry."Processing Status"::Postponed:
                PostponedCount += 1;
        end;
    end;

    local procedure ReopenForProcessing(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry") Reopened: Boolean
    begin
        if not (SpfyEventLogEntry."Processing Status" in [SpfyEventLogEntry."Processing Status"::Processed, SpfyEventLogEntry."Processing Status"::"Nothing to Credit"]) then
            exit(false);
        Reopened := ReopenUnderLock(SpfyEventLogEntry."Entry No.");
        // Ends the transaction whether or not the entry was reopened: the next import runs through Codeunit.Run, which an open lock refuses.
        Commit();
    end;

    local procedure ReopenUnderLock(EntryNo: BigInteger): Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EntryToReopen: Record "NPR Spfy Event Log Entry";
    begin
        // The selection may be stale (another user may have marked or reopened the entry since), so every check runs on the entry as it is under lock.
        EntryToReopen.ReadIsolation := IsolationLevel::UpdLock;
        if not EntryToReopen.Get(EntryNo) then
            exit(false);
        // A Nothing to Credit return or refund may have become creditable since (its order invoiced later), so it runs again; one credited by hand stays closed.
        case EntryToReopen."Processing Status" of
            EntryToReopen."Processing Status"::Processed:
                ;
            EntryToReopen."Processing Status"::"Nothing to Credit":
                if not EntryToReopen.IsRefundEngineEntry() then
                    exit(false);
            else
                exit(false);
        end;
        if EntryToReopen."Review Status" <> EntryToReopen."Review Status"::" " then
            exit(false);
        if not (EntryToReopen."Document Status" in [EntryToReopen."Document Status"::Open, EntryToReopen."Document Status"::Closed]) then
            exit(false);
        if EntryToReopen.IsRefundEngineEntry() then begin
            if ReturnDocumentExists(EntryToReopen) then
                exit(false);
        end else begin
            if AnySalesDocumentExists(EntryToReopen) then
                exit(false);
            if EcommerceDocAlreadyProcessed(EntryToReopen, EcomSalesHeader, false) then
                exit(false);
        end;

        EntryToReopen."Processing Status" := EntryToReopen."Processing Status"::Ready;
        EntryToReopen."Process Retry Count" := 0;
        EntryToReopen.Postponed := false;
        EntryToReopen."Not Before Date-Time" := 0DT;
        EntryToReopen."Last Error Message" := '';
        EntryToReopen."Last Error Date" := 0D;
        EntryToReopen.Modify();
        exit(true);
    end;

    /// <summary>
    /// A return or refund is imported by the refund engine, not as an Ecommerce document, so its own posted document or draft says whether it is done.
    /// </summary>
    local procedure ReturnDocumentExists(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        SalesHeader: Record "Sales Header";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        PostedDocNo: Code[20];
    begin
        if SpfyRefundMgt.FindPostedDocumentForReturn(SpfyEventLogEntry."Store Code", SpfyEventLogEntry.RefundSourceDocType(), SpfyEventLogEntry."Shopify ID", PostedDocNo) then
            exit(true);
        exit(SpfyRefundMgt.FindDraftForReturn(SpfyEventLogEntry."Store Code", SpfyEventLogEntry.RefundSourceDocType(), SpfyEventLogEntry."Shopify ID", SalesHeader));
    end;

    [TryFunction]
    internal procedure TryCheckForUnprocessedEntry(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        PSpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        WaitingErr: label 'Unprocessed Shopify document detected (entry %1, status %2) — waiting for completion.', Comment = '%1 = Entry No. of the blocking log entry, %2 = its Document Status';
    begin
        PSpfyEventLogEntry.ReadIsolation := IsolationLevel::ReadCommitted;
        PSpfyEventLogEntry.SetCurrentKey("Shopify ID", "Document Status", "Store Code", "Processing Status");
        PSpfyEventLogEntry.SetRange("Shopify ID", SpfyEventLogEntry."Shopify ID");
        PSpfyEventLogEntry.SetFilter("Document Status", '1..%1', SpfyEventLogEntry."Document Status".AsInteger());
        PSpfyEventLogEntry.SetFilter("Entry No.", '<>%1', SpfyEventLogEntry."Entry No.");
        PSpfyEventLogEntry.SetRange("Store Code", SpfyEventLogEntry."Store Code");
        PSpfyEventLogEntry.SetRange("Document Type", SpfyEventLogEntry."Document Type");
        PSpfyEventLogEntry.SetFilter("Processing Status", '<>%1&<>%2', PSpfyEventLogEntry."Processing Status"::Processed, PSpfyEventLogEntry."Processing Status"::"Nothing to Credit");
        SpfyEventDocProcessorJQ.SetStillRetriedFilter(PSpfyEventLogEntry);
        If PSpfyEventLogEntry.FindFirst() then
            Error(WaitingErr, PSpfyEventLogEntry."Entry No.", PSpfyEventLogEntry."Document Status");
    end;

    internal procedure ProcessLogEntry(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        EcomSentry: Codeunit "NPR Ecom Sentry";
    begin
        if not ProcessEcommerceDocument(SpfyEventLogEntry) then
            LogError(GetLastErrorText());
        EcomSentry.FlushLeftoverTransaction();
    end;

    local procedure LogError(ErrMsg: text)
    begin
        LogTelemetry(ErrMsg, 'NPR_ShopifyAPI_OrderCreationFailed');
    end;

    internal procedure FindIncomingEcommerceDocument(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        exit(GetCreatedEcommerceDoc(SpfyEventLogEntry, EcomSalesHeader));
    end;

    /// <summary>
    /// The Ecommerce document type of a log entry type. False for a type that never has an Ecommerce document (Refund).
    /// </summary>
    internal procedure GetEcommerceDocType(LogDocType: enum "NPR SpfyEventLogDocType"; var IncDocType: enum "NPR Ecom Sales Doc Type"): Boolean
    begin
        case LogDocType of
            LogDocType::Order:
                IncDocType := IncDocType::Order;
            LogDocType::"Return Order":
                IncDocType := IncDocType::"Return Order";
            else
                exit(false);
        end;
        exit(true);
    end;

    internal procedure MapEcommerceDocumentTypeToSpfy(IncDocType: enum "NPR Ecom Sales Doc Type") LogDocType: enum "NPR SpfyEventLogDocType"
    begin
        case true of
            IncDocType = IncDocType::Order:
                exit(LogDocType::Order);
            IncDocType = IncDocType::"Return Order":
                exit(LogDocType::"Return Order");
            else
                Error(UnSupportedErr);
        end;
    end;

    internal procedure MapSalesDocumentType(LogDocType: enum "NPR SpfyEventLogDocType") DocType: enum "Sales Document Type"
    begin
        case true of
            LogDocType = LogDocType::Order:
                exit(DocType::Order);
            LogDocType = LogDocType::"Return Order":
                exit(DocType::"Return Order");
            LogDocType = LogDocType::Refund:
                exit(DocType::"Return Order");
            else
                Error(UnSupportedErr);
        end;
    end;

    internal procedure LogTelemetry(MessageInput: Text; EventId: Text)
    var
        ActiveSession: Record "Active Session";
        CustomDimensions: Dictionary of [Text, Text];
    begin
        if (not ActiveSession.Get(Database.ServiceInstanceId(), Database.SessionId())) then
            ActiveSession.Init();

        CustomDimensions.Add('NPR_Server', ActiveSession."Server Computer Name");
        CustomDimensions.Add('NPR_Instance', ActiveSession."Server Instance Name");
        CustomDimensions.Add('NPR_TenantId', Database.TenantId());
        CustomDimensions.Add('NPR_CompanyName', CompanyName());
        CustomDimensions.Add('NPR_UserID', ActiveSession."User ID");
        CustomDimensions.Add('NPR_SessionId', Format(Database.SessionId(), 0, 9));
        CustomDimensions.Add('NPR_ErrorText', MessageInput);
        CustomDimensions.Add('NPR_ClientComputerName', ActiveSession."Client Computer Name");

        Session.LogMessage(EventId, MessageInput, Verbosity::Error, DataClassification::SystemMetadata, TelemetryScope::All, CustomDimensions);
    end;

    internal procedure SetupJobQueues()
    var
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        SpfyEcomSalesImportJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        EnableJobQueues: Boolean;
    begin
        SpfyIntegrationMgt.SetRereadSetup();
        EnableJobQueues := SpfyIntegrationMgt.IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Orders");
        if not EnableJobQueues then
            EnableJobQueues := SpfyIntegrationMgt.IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Returns");
        SpfyOrderImportJQ.SetupJobQueue(EnableJobQueues);
        SpfyEcomSalesImportJQ.SetupJobQueue(EnableJobQueues);
    end;

    internal procedure IsShopifyDocument(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    begin
        exit(EcomSalesHeader."Document Source" = EcomSalesHeader."Document Source"::Shopify);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnBeforePostSalesDoc', '', false, false)]
    local procedure ClearBalAccountOfUnpaidShopifyOrder(var SalesHeader: Record "Sales Header")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        MagentoPmtMgt: Codeunit "NPR Magento Pmt. Mgt.";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        IsShopifyOrder: Boolean;
    begin
        if SalesHeader.IsTemporary() then
            exit;
        if (SalesHeader."Document Type" <> SalesHeader."Document Type"::Order) or (not SalesHeader.Invoice) then
            exit;
        if (SalesHeader."Bal. Account No." = '') or IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        if MagentoPmtMgt.HasMagentoPayment(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.", PaymentLine) then
            exit;
        EcomSalesHeader.SetLoadFields("Document Source");
        if EcomSalesHeader.GetBySystemId(SalesHeader."NPR Inc Ecom Sale Id") then
            IsShopifyOrder := IsShopifyDocument(EcomSalesHeader)
        else
            IsShopifyOrder := SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Store Code") <> '';
        if not IsShopifyOrder then
            exit;
        SalesHeader."Bal. Account No." := '';
        SalesHeader.Modify();
    end;

    internal procedure GetShopifyLogEntry(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    begin
        Clear(SpfyEventLogEntry);
        SpfyEventLogEntry.SetCurrentKey("Shopify ID", "Document Type", "Document Status");
        SpfyEventLogEntry.SetRange("Shopify ID", EcomSalesHeader."External No.");
        SpfyEventLogEntry.SetRange("Document Type", MapEcommerceDocumentTypeToSpfy(EcomSalesHeader."Document Type"));
        exit(SpfyEventLogEntry.FindFirst());
    end;

    internal procedure AssignShopifyIDToVoucher(NpRvVoucher: Record "NPR NpRv Voucher"; NpRvSalesLine: Record "NPR NpRv Sales Line")
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        SpfyAssignedIDMgt.AssignShopifyID(NpRvVoucher.RecordId(), "NPR Spfy ID Type"::"Entry ID", NpRvSalesLine."Spfy Gift Card ID", false);
    end;

    internal procedure RefreshShopifyPaymentLinePaymentMethodFields(var PaymentLine: Record "NPR Magento Payment Line"; EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line")
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
    begin
        PaymentLine."Amount (Store Currency)" := EcomSalesPmtLine."Amount (Store Currency)";
        PaymentLine."Requested Amt. (Store Curr.)" := PaymentLine."Amount (Store Currency)";
        PaymentLine."Store Currency Code" := EcomSalesPmtLine."Store Currency Code";
        PaymentLine."Payment Gateway Code" := SpfyCapturePayment.ShopifyPaymentGateway(PaymentLine."Store Currency Code");
        PaymentLine."External Payment Gateway" := EcomSalesPmtLine."External Payment Gateway";
        PaymentLine."External Reference No." := EcomSalesHeader."External No.";
        PaymentLine."Date Authorized" := EcomSalesPmtLine."Date Authorized";
        PaymentLine."Expires At" := EcomSalesPmtLine."Expires At";
        If PaymentLine.Amount <> EcomSalesPmtLine.Amount then
            RoundStoreCurrencyAmount(PaymentLine, EcomSalesPmtLine.Amount);
        SpfyAssignedIDMgt.AssignShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", EcomSalesPmtLine."Shopify ID", false);
    end;

    internal procedure RefreshShopifyPaymentLineVoucherFields(var PaymentLine: Record "NPR Magento Payment Line"; EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; AvailableAmountToCapture: Decimal)
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        PaymentLine."Amount (Store Currency)" := EcomSalesPmtLine."Amount (Store Currency)";
        PaymentLine."Store Currency Code" := EcomSalesPmtLine."Store Currency Code";
        If PaymentLine.Amount <> AvailableAmountToCapture then
            RoundStoreCurrencyAmount(PaymentLine, AvailableAmountToCapture);
        SpfyAssignedIDMgt.AssignShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", EcomSalesPmtLine."Shopify ID", false);
    end;

    internal procedure RefreshShopifyPaymentLineVoucherSalesLineFields(NpRvSalesLine: Record "NPR NpRv Sales Line")
    begin
        NpRvSalesLine."Spfy Initiated in Shopify" := true;
    end;

    local procedure RoundStoreCurrencyAmount(var PaymentLine: Record "NPR Magento Payment Line"; AvailableAmountToCapture: Decimal)
    var
        Currency: Record Currency;
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
    begin
        //Update when PaymentLine.Amount < AvailableAmountToCapture
        if not Currency.Get(PaymentLine."Store Currency Code") then begin
            if not SpfyPaymentGatewayHdlr.IsLCY(PaymentLine."Store Currency Code") then
                Currency.Get(PaymentLine."Store Currency Code"); // raises the standard error
            Currency.InitRoundingPrecision();
        end;
        PaymentLine."Amount (Store Currency)" := Round(PaymentLine."Amount (Store Currency)" * PaymentLine.Amount / AvailableAmountToCapture, Currency."Amount Rounding Precision");
        PaymentLine."Requested Amt. (Store Curr.)" := PaymentLine."Amount (Store Currency)";
    end;

    internal procedure RefreshShopifySalesHeaderPostingDate(var SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
    begin
        if not GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry) then
            exit;
        if SpfyEventLogEntry."Closed Date-Time" > SpfyEventLogEntry."Event Date-Time" then
            SalesHeader.Validate("Posting Date", DT2Date(SpfyEventLogEntry."Closed Date-Time"))
        else
            SalesHeader.Validate("Posting Date", DT2Date(SpfyEventLogEntry."Event Date-Time"));
        SalesHeader.Validate("Order Date", DT2Date(SpfyEventLogEntry."Event Date-Time"));
    end;

    /// <summary>
    /// Marks an order's factor as Shopify's when it came from the order's own totals, so BC does not silently replace it later.
    /// A return takes the factor the order's invoices posted at, so it reverses exactly what they posted.
    /// </summary>
    internal procedure KeepShopifySalesHeaderCurrencyFactor(var SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        SpfyDocumentRate: Codeunit "NPR Spfy Document Rate";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
    begin
        if SalesHeader."Currency Code" = '' then
            exit;
        if not GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry) then
            exit;
        case SalesHeader."Document Type" of
            SalesHeader."Document Type"::Order:
                begin
                    if (EcomSalesHeader."Currency Exchange Rate" <= 0) or (SalesHeader."Currency Factor" <> EcomSalesHeader."Currency Exchange Rate") then
                        exit;
                    if SpfyPaymentGatewayHdlr.IsLCY(SpfyEventLogEntry."Presentment Currency Code") then
                        exit;
                    if not SpfyAPIEventLogMgt.CurrencyFactorFromShopify(SpfyEventLogEntry) then
                        exit;
                    SpfyDocumentRate.SetShopifyCurrencyFactor(SalesHeader);
                end;
            SalesHeader."Document Type"::"Return Order":
                SpfyDocumentRate.KeepOrderInvoiceCurrencyFactor(SpfyEventLogEntry."Store Code", ReturnedOrderId(EcomSalesHeader), SalesHeader);
        end;
    end;

    /// <summary>
    /// The returned order's id, from the Shopify order GID the ecommerce header keeps; the log entry's stored order data may be discarded before the return order is created.
    /// </summary>
    local procedure ReturnedOrderId(EcomSalesHeader: Record "NPR Ecom Sales Header"): Text[30]
    var
        OrderGID: Text;
    begin
        OrderGID := EcomSalesHeader."External Document Id";
        if OrderGID = '' then
            exit('');
        exit(CopyStr(OrderGID.Substring(OrderGID.LastIndexOf('/') + 1), 1, 30));
    end;

    internal procedure AssignShopifyIDAndRefreshShopifySalesHeaderDimensions(var SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        ReturnOrderHeaderErr: Label 'A Shopify Ecommerce Return Order document reached the sales header stamp, but Shopify returns are built by the refund engine. This is a programming bug.', Locked = true;
        NpEcStore: Record "NPR NpEc Store";
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        if EcomSalesHeader."Document Type" = EcomSalesHeader."Document Type"::"Return Order" then
            Error(ReturnOrderHeaderErr);
        if not GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry) then
            exit;
        NpEcStore.Get(EcomSalesHeader."Ecommerce Store Code");
        if NpEcStore."Salesperson/Purchaser Code" <> '' then
            SalesHeader.Validate("Salesperson Code", NpEcStore."Salesperson/Purchaser Code");
        if NpEcStore."Global Dimension 1 Code" <> '' then
            SalesHeader.Validate("Shortcut Dimension 1 Code", NpEcStore."Global Dimension 1 Code");
        if NpEcStore."Global Dimension 2 Code" <> '' then
            SalesHeader.Validate("Shortcut Dimension 2 Code", NpEcStore."Global Dimension 2 Code");

        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", EcomSalesHeader."External No.", false);
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Store Code", SpfyEventLogEntry."Store Code", false);
    end;

    internal procedure RefreshShopifySalesHeaderShipmentAndLocationFields(var SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header"; ShipmentMapping: Record "NPR Magento Shipment Mapping")
    var
        NpEcStore: Record "NPR NpEc Store";
        LocationMapping: Record "NPR Spfy Location Mapping";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
    begin
        SalesHeader.Validate("NPR Delivery Location");
        if ShipmentMapping."External Shipment Method Code" <> '' then
            SpfyOrderMgt.UpdateLocationFromShippingMapping(ShipmentMapping, SalesHeader);
        NpEcStore.Get(EcomSalesHeader."Ecommerce Store Code");
        if not ((ShipmentMapping."Shipping Agent Code" <> '') and (ShipmentMapping."Spfy Location Code" <> '')) then begin
            SpfyOrderMgt.FindLocationMapping(NpEcStore, LocationMapping, EcomSalesHeader."Ship-to Country Code", EcomSalesHeader."Ship-to Post Code");
            if (LocationMapping."Location Code" <> '') and (ShipmentMapping."Spfy Location Code" = '') then begin
                if SalesHeader."Location Code" = '' then
                    SalesHeader.Validate("Location Code", LocationMapping."Location Code");
                if (LocationMapping."Shipping Agent Code" <> '') and (ShipmentMapping."Shipping Agent Code" = '') then begin
                    SalesHeader.Validate("Shipping Agent Code", LocationMapping."Shipping Agent Code");
                    SalesHeader.Validate("Shipping Agent Service Code", LocationMapping."Shipping Agent Service Code");
                end;
            end;
        end;
    end;

    internal procedure IsSetLocationFromFulfillment(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
    begin
        if not GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry) then
            exit(false);
        ShopifyStore.SetLoadFields("Set Location from Fulfillment");
        if not ShopifyStore.Get(SpfyEventLogEntry."Store Code") then
            exit(false);
        exit(ShopifyStore."Set Location from Fulfillment");
    end;

    internal procedure ClearLocationOnNonInventoryLine(var SalesLine: Record "Sales Line")
    var
        Item: Record Item;
    begin
        if SalesLine."Location Code" = '' then
            exit;
        if SalesLine.Type = SalesLine.Type::Item then begin
            Item.SetLoadFields(Type);
            if not Item.Get(SalesLine."No.") then
                exit;
            if Item.Type = Item.Type::Inventory then
                exit;
        end;
        SalesLine.Validate("Location Code", '');
        SalesLine.Modify(true);
    end;

    internal procedure AssignShopifyIdToSalesLine(var SalesLine: Record "Sales Line"; EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        SpfyAssignedIDMgt.AssignShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", EcomSalesLine."Shopify ID", false);
    end;

    internal procedure FinalizeSalesOrder(SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        OrderDataEntry: Record "NPR Spfy Event Log Entry";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
    begin
        if not GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry) then
            exit;
        SpfyEventLogEntry.Modify();
        SpfyEventLogEntry.RegisterEvent(SpfyEventLogEntry);
        SpfyOrderMgt.HandleClickCollectOrder(SpfyEventLogEntry."Store Code", SalesHeader);
        if FindNewestEntryWithOrderData(SpfyEventLogEntry, OrderDataEntry) then
            MarkPaymentLinesCapturedAtImport(SalesHeader, OrderDataEntry);
    end;

    /// <summary>
    /// Each entry of the order stores the order as Shopify answered when the entry was processed, and a later answer only adds what happened since, such as a refund.
    /// The newest stored order is therefore the one that can show an amount is no longer what Shopify kept; the first entry found for the order may be an older Open one.
    /// </summary>
    local procedure FindNewestEntryWithOrderData(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var OrderDataEntry: Record "NPR Spfy Event Log Entry"): Boolean
    begin
        OrderDataEntry.SetRange("Shopify ID", SpfyEventLogEntry."Shopify ID");
        OrderDataEntry.SetRange("Document Type", SpfyEventLogEntry."Document Type");
        OrderDataEntry.SetRange("Store Code", SpfyEventLogEntry."Store Code");
        OrderDataEntry.Ascending(false);
        if OrderDataEntry.FindSet() then
            repeat
                OrderDataEntry.CalcFields("Order Data");
                if OrderDataEntry."Order Data".HasValue() then
                    exit(true);
            until OrderDataEntry.Next() = 0;
        exit(false);
    end;

    /// <summary>Without stored order data or a pending manual sale, the sales order keeps the customer card's payment method.</summary>
    internal procedure SetPaymentMethodFromPendingManualSale(var SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        OrderDataEntry: Record "NPR Spfy Event Log Entry";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        OrderData: JsonToken;
        Transaction: JsonToken;
        Transactions: JsonToken;
    begin
        if not GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry) then
            exit;
        if not FindNewestEntryWithOrderData(SpfyEventLogEntry, OrderDataEntry) then
            exit;
        if not OrderData.ReadFrom(SpfyAPIEventLogMgt.GetOrderData(OrderDataEntry)) then
            exit;
        if not OrderData.SelectToken('data.order.transactions', Transactions) then
            exit;
        if not Transactions.IsArray() then
            exit;
        if not FindPendingManualSale(Transactions.AsArray(), Transaction) then
            exit;
        SpfyCapturePayment.GetPaymentMapping(Transaction, OrderDataEntry."Store Code", PaymentMapping);
        PaymentMapping.TestField("Payment Method Code");
        SalesHeader.Validate("Payment Method Code", PaymentMapping."Payment Method Code");
    end;

    internal procedure FindPendingManualSale(Transactions: JsonArray; var Transaction: JsonToken): Boolean
    var
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
    begin
        foreach Transaction in Transactions do
            if SpfyCapturePayment.IsPendingManualSale(Transaction) then
                exit(true);
        exit(false);
    end;

    internal procedure GetShopifyOrderPaymentMapping(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; var PaymentMapping: Record "NPR Magento Payment Mapping")
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        PaymentDetails: JsonObject;
        Transaction: JsonObject;
        NoLogEntryMappingErr: Label 'There is no payment mapping for Shopify order %1, payment gateway "%2" and credit card company "%3".', Comment = '%1 - Shopify order number, %2 - payment gateway, %3 - credit card company';
    begin
        if UpperCase(EcomSalesPmtLine."External Payment Method Code") <> UpperCase(SpfyCapturePayment.ShopifyExternalPaymentMethodCode()) then begin
            PaymentMapping.Reset();
            PaymentMapping.SetRange("External Payment Method Code", EcomSalesPmtLine."External Payment Method Code");
            if PaymentMapping.FindFirst() then
                exit;
        end;
        if SpfyCapturePayment.GetShopifyPaymentMapping(EcomSalesPmtLine."External Payment Type", PaymentMapping) then
            exit;

        if not GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry) or (SpfyEventLogEntry."Store Code" = '') then
            Error(NoLogEntryMappingErr, EcomSalesHeader."External No.", EcomSalesPmtLine."External Payment Gateway", EcomSalesPmtLine."Card Brand");
        PaymentDetails.Add('company', EcomSalesPmtLine."Card Brand");
        Transaction.Add('gateway', EcomSalesPmtLine."External Payment Gateway");
        Transaction.Add('paymentDetails', PaymentDetails);
        SpfyCapturePayment.GetPaymentMapping(Transaction.AsToken(), SpfyEventLogEntry."Store Code", PaymentMapping);
    end;

    /// <summary>
    /// Marks the order's payment lines captured and bills them when the transactions stored at import show Shopify already took the money, by the same rule the legacy import applies.
    /// A billing event keeps the first amount it is registered with, so a line is billed here only when the stored transactions prove its amount is what Shopify kept; any other line is left to the capture request or posting, as before.
    /// Without stored order data nothing is marked: the capture request finds the money later.
    /// </summary>
    local procedure MarkPaymentLinesCapturedAtImport(SalesHeader: Record "Sales Header"; SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentLineToMark: Record "NPR Magento Payment Line";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        SpfyAPIEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        OrderData: JsonToken;
        Transaction: JsonToken;
        Transactions: JsonToken;
        OrderDataText: Text;
        TransactionID: Text[30];
    begin
        if SalesHeader."Document Type" <> SalesHeader."Document Type"::Order then
            exit;
        OrderDataText := SpfyAPIEventLogMgt.GetOrderData(SpfyEventLogEntry);
        if OrderDataText = '' then
            exit;
        if not OrderData.ReadFrom(OrderDataText) then
            exit;
        if not OrderData.SelectToken('data.order.transactions', Transactions) then
            exit;
        if not Transactions.IsArray() then
            exit;

        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.SetRange("Date Captured", 0D);
        if not PaymentLine.FindSet() then
            exit;
        repeat
            PaymentLineToMark := PaymentLine;
            TransactionID := SpfyAssignedIDMgt.GetAssignedShopifyID(PaymentLineToMark.RecordId(), "NPR Spfy ID Type"::"Entry ID");
            if TransactionID <> '' then
                if FindTransaction(Transactions.AsArray(), TransactionID, Transaction) then
                    if AmountSettledAsOnTheLine(Transactions.AsArray(), Transaction, TransactionID, PaymentLineToMark) then
                        if SpfyCapturePayment.SetPmtLineAsCaptured(Transaction, Transactions.AsArray(), '', TransactionID, PaymentLineToMark) then begin
                            SpfyPaymentGatewayHdlr.RegisterBillingEventsOnConfirmedCapture(PaymentLineToMark);
                            PaymentLineToMark.Modify();
                        end;
        until PaymentLine.Next() = 0;
    end;

    /// <summary>
    /// Whether the line's amount is exactly what Shopify kept of its transaction: the line is the transaction's only payment line, what the sale or the authorization's captures settled equals it, and nothing of it was refunded.
    /// A later refresh or deletion could not take back an amount billed beyond that.
    /// </summary>
    local procedure AmountSettledAsOnTheLine(Transactions: JsonArray; Transaction: JsonToken; TransactionID: Text[30]; PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        CandidateTransaction: JsonToken;
        SettlingTransactionIds: List of [Text];
        Kind: Text;
        ParentId: Text;
        SettledAmount: Decimal;
    begin
        if OtherPaymentLineOfTransactionExists(PaymentLine, TransactionID) then
            exit(false);

        SettlingTransactionIds.Add(TransactionID);
        Kind := JsonHelper.GetJText(Transaction, 'kind', false).ToUpper();
        case true of
            SpfyCapturePayment.IsSaleTransaction(Kind):
                SettledAmount := JsonHelper.GetJDecimal(Transaction, 'amountSet.presentmentMoney.amount', false);
            SpfyCapturePayment.IsAuthorizationTransaction(Kind):
                foreach CandidateTransaction in Transactions do
                    if IsSuccessful(CandidateTransaction, 'CAPTURE') then
                        if SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(CandidateTransaction, 'parentTransaction.id', false), '/') = TransactionID then begin
                            SettledAmount += JsonHelper.GetJDecimal(CandidateTransaction, 'amountSet.presentmentMoney.amount', false);
                            SettlingTransactionIds.Add(SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(CandidateTransaction, 'id', false), '/'));
                        end;
            else
                exit(false);
        end;
        if SettledAmount <> PaymentLine.Amount then
            exit(false);

        foreach CandidateTransaction in Transactions do
            if IsSuccessful(CandidateTransaction, 'REFUND') then begin
                ParentId := SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(CandidateTransaction, 'parentTransaction.id', false), '/');
                if SettlingTransactionIds.Contains(ParentId) then
                    exit(false);
            end;
        exit(true);
    end;

    local procedure IsSuccessful(CandidateTransaction: JsonToken; Kind: Text): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
    begin
        if JsonHelper.GetJText(CandidateTransaction, 'kind', false).ToUpper() <> Kind then
            exit(false);
        exit(JsonHelper.GetJText(CandidateTransaction, 'status', false).ToUpper() = 'SUCCESS');
    end;

    /// <summary>
    /// Billing event ids are kept per transaction, so two lines of one transaction (a virtual item captured on the Ecommerce document and the remainder) cannot both get theirs back if the order is deleted and created again.
    /// </summary>
    local procedure OtherPaymentLineOfTransactionExists(PaymentLine: Record "NPR Magento Payment Line"; TransactionID: Text[30]): Boolean
    var
        SpfyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR Magento Payment Line", "NPR Spfy ID Type"::"Entry ID", TransactionID, SpfyAssignedID);
        if SpfyAssignedID.FindSet() then
            repeat
                if SpfyAssignedID."BC Record ID" <> PaymentLine.RecordId() then
                    exit(true);
            until SpfyAssignedID.Next() = 0;
        exit(false);
    end;

    local procedure FindTransaction(Transactions: JsonArray; TransactionID: Text[30]; var Transaction: JsonToken): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        CandidateTransaction: JsonToken;
    begin
        foreach CandidateTransaction in Transactions do
            if SpfyIntegrationMgt.RemoveUntil(JsonHelper.GetJText(CandidateTransaction, 'id', false), '/') = TransactionID then begin
                Transaction := CandidateTransaction;
                exit(true);
            end;
        exit(false);
    end;

    internal procedure CheckIfShouldReleaseOrder(EcomSaleHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        NpEcStore: Record "NPR NpEc Store";
    begin
        if not NpEcStore.Get(EcomSaleHeader."Ecommerce Store Code") then
            exit(false);
        exit(NpEcStore."Release Order on Import");
    end;

    internal procedure IsSalesDocumentCreated(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        HasLogEntry: Boolean;
    begin
        HasLogEntry := GetShopifyLogEntry(EcomSalesHeader, SpfyEventLogEntry);
        if EcomSalesHeader."Document Type" = EcomSalesHeader."Document Type"::"Return Order" then
            Error(ReturnDocNotProcessedMsg(EcomSalesHeader, HasLogEntry));
        if not HasLogEntry then
            exit;
        CheckIfSalesDocumentCreatedOutsideEcommerceFlow(SpfyEventLogEntry);
    end;

    /// <summary>
    /// Why an old Shopify return document creates no sales document, and where the user finds out whether the return was credited. It never says the return is credited: its entry may still be held for review. Without an entry nothing stops the import from logging the return and crediting it, so only a return the import skips may be credited by hand.
    /// </summary>
    internal procedure ReturnDocNotProcessedMsg(EcomSalesHeader: Record "NPR Ecom Sales Header"; HasLogEntry: Boolean): Text
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        SpfyEcommerceOrderExp: Codeunit "NPR Spfy Ecommerce Order Exp";
        CheckEntryMsg: Label 'Shopify returns are processed from the %1, so Ecommerce document %2 does not create a sales document. Check the entry with %3 %2 there: the return may still have to be processed.', Comment = '%1 = Shopify Event Log table caption, %2 = Ecommerce document external no., which is the Shopify return id, %3 = Shopify ID field caption';
        NoEntryMsg: Label 'Shopify returns are processed from the %1, which has no entry with %3 %2. If the return is not credited yet, set %4 on the %5 to before it was closed, so that the import logs it again. Credit it by hand only if it was closed before %6, or it may be credited twice. The import needs %7 and %8 to be on.', Comment = '%1 = Shopify Event Log table caption, %2 = Ecommerce document external no., which is the Shopify return id, %3 = Shopify ID field caption, %4 = Last Returns Imported At field caption, %5 = Shopify Store table caption, %6 = Get Returns Starting From field caption, %7 = Shopify Ecommerce Order Experience feature description, %8 = Sales Return Order Integration field caption';
    begin
        if HasLogEntry then
            exit(StrSubstNo(CheckEntryMsg, SpfyEventLogEntry.TableCaption(), EcomSalesHeader."External No.", SpfyEventLogEntry.FieldCaption("Shopify ID")));
        exit(StrSubstNo(NoEntryMsg, SpfyEventLogEntry.TableCaption(), EcomSalesHeader."External No.", SpfyEventLogEntry.FieldCaption("Shopify ID"), ShopifyStore.FieldCaption("Last Returns Imported At (FF)"), ShopifyStore.TableCaption(), ShopifyStore.FieldCaption("Get Returns Starting From"), SpfyEcommerceOrderExp.GetFeatureDescription(), ShopifyStore.FieldCaption("Sales Return Order Integration")));
    end;

    /// <summary>
    /// A canceled Shopify return document can never be processed again, so a failed run must not turn it back to Error.
    /// </summary>
    internal procedure IsCanceledReturnDoc(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    begin
        if not IsShopifyDocument(EcomSalesHeader) then
            exit(false);
        exit((EcomSalesHeader."Document Type" = EcomSalesHeader."Document Type"::"Return Order") and (EcomSalesHeader."Creation Status" = EcomSalesHeader."Creation Status"::Canceled));
    end;

    internal procedure MarkProcessedIfDocumentAlreadyExists(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        NothingToImportMsg: Label 'A Business Central sales document already exists for this Shopify document, so there was nothing left to import.';
    begin
        if not DocumentAlreadyHandled(SpfyEventLogEntry) then
            exit(false);
        // An Ecommerce document still around means the regular create/update paths own this entry.
        if EcommerceDocAlreadyProcessed(SpfyEventLogEntry, EcomSalesHeader, false) then
            exit(false);

        MarkProcessedWithNote(SpfyEventLogEntry, NothingToImportMsg);
        exit(true);
    end;

    /// <summary>
    /// Completes an entry that needed nothing imported, keeping the reason on the entry.
    /// </summary>
    internal procedure MarkProcessedWithNote(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; Note: Text)
    begin
        SpfyEventLogEntry."Processing Status" := SpfyEventLogEntry."Processing Status"::Processed;
        SpfyEventLogEntry."Last Error Date" := 0D;
        SpfyEventLogEntry."Last Error Message" := CopyStr(Note, 1, MaxStrLen(SpfyEventLogEntry."Last Error Message"));
        SpfyEventLogEntry.Modify();
    end;

    local procedure DocumentAlreadyHandled(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        UnpostedExists: Boolean;
        PostedExists: Boolean;
    begin
        GetSalesDocumentState(SpfyEventLogEntry, UnpostedExists, PostedExists);
        case SpfyEventLogEntry."Document Status" of
            SpfyEventLogEntry."Document Status"::Open:
                exit(PostedExists);
            SpfyEventLogEntry."Document Status"::Closed:
                exit(PostedExists and not UnpostedExists);
        end;
        // Cancelled keeps its existing behaviour.
        exit(false);
    end;

    local procedure GetSalesDocumentState(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var UnpostedExists: Boolean; var PostedExists: Boolean)
    begin
        UnpostedExists := DocumentExistsForStore(Database::"Sales Header", SpfyEventLogEntry);
        PostedExists := DocumentExistsForStore(Database::"Sales Invoice Header", SpfyEventLogEntry);
    end;

    local procedure DocumentExistsForStore(TableNo: Integer; SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        RecRef: RecordRef;
        DocumentStoreCode: Code[20];
    begin
        SpfyAssignedIDMgt.FilterWhereUsedInTable(TableNo, "NPR Spfy ID Type"::"Entry ID", SpfyEventLogEntry."Shopify ID", ShopifyAssignedID);
        if not ShopifyAssignedID.FindSet() then
            exit(false);
        repeat
            if RecRef.Get(ShopifyAssignedID."BC Record ID") then begin
                if SpfyEventLogEntry."Store Code" = '' then
                    exit(true);
                DocumentStoreCode := CopyStr(SpfyAssignedIDMgt.GetAssignedShopifyID(ShopifyAssignedID."BC Record ID", "NPR Spfy ID Type"::"Store Code"), 1, MaxStrLen(DocumentStoreCode));
                if (DocumentStoreCode = '') or (DocumentStoreCode = SpfyEventLogEntry."Store Code") then
                    exit(true);
            end;
        until ShopifyAssignedID.Next() = 0;
        exit(false);
    end;

    local procedure AnySalesDocumentExists(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        UnpostedExists: Boolean;
        PostedExists: Boolean;
    begin
        GetSalesDocumentState(SpfyEventLogEntry, UnpostedExists, PostedExists);
        exit(UnpostedExists or PostedExists);
    end;

    internal procedure CheckIfSalesDocumentCreatedOutsideEcommerceFlow(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        SalesHeader: Record "Sales Header";
        CreatedDocumentErrorLbl: Label 'This Shopify document was not created by the Ecommerce flow, so the flow will not change it. Post or cancel %1 %2 manually - once it is posted, processing this log entry again completes it.', Comment = '%1 = Sales document type, %2 = Sales document number';
        CreatedDocumentNoRefErrorLbl: Label 'This Shopify document was not created by the Ecommerce flow, so the flow will not change it. Please handle the sales document manually - once it is posted, processing this log entry again completes it.';
    begin
        if not AnySalesDocumentExists(SpfyEventLogEntry) then
            exit;
        if FindUnpostedSalesDocument(SpfyEventLogEntry, SalesHeader) then
            Error(CreatedDocumentErrorLbl, SalesHeader."Document Type", SalesHeader."No.");
        Error(CreatedDocumentNoRefErrorLbl);
    end;

    /// <summary>
    /// For an entry that is about to end without importing anything: fails when a sales document of another routine exists for the order,
    /// so the entry does not report that there was nothing to do.
    /// </summary>
    internal procedure CheckNoSalesDocumentOutsideEcommerceFlow(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        SalesHeader: Record "Sales Header";
        UnpostedExists: Boolean;
        PostedExists: Boolean;
        CanceledUnpostedErr: Label 'The order was canceled in Shopify, but %1 %2 was not created by the Ecommerce flow, so the flow will not delete it. Delete it manually if it is no longer needed - processing this log entry again then completes it.', Comment = '%1 = Sales document type, %2 = Sales document number';
        CanceledUnpostedNoRefErr: Label 'The order was canceled in Shopify, but a sales document for it was not created by the Ecommerce flow, so the flow will not delete it. Delete it manually if it is no longer needed - processing this log entry again then completes it.';
        CanceledPostedErr: Label 'The order was canceled in Shopify after a sales document for it was posted outside the Ecommerce flow. The flow cannot undo a posted document, so it has to be handled manually.';
    begin
        // An open or closed entry completes once the other routine's document is posted, which the existing message says.
        if SpfyEventLogEntry."Document Status" <> SpfyEventLogEntry."Document Status"::Cancelled then begin
            CheckIfSalesDocumentCreatedOutsideEcommerceFlow(SpfyEventLogEntry);
            exit;
        end;
        // A cancelled entry never completes on a posted document, so it must not promise that.
        GetSalesDocumentState(SpfyEventLogEntry, UnpostedExists, PostedExists);
        if UnpostedExists then begin
            if FindUnpostedSalesDocument(SpfyEventLogEntry, SalesHeader) then
                Error(CanceledUnpostedErr, SalesHeader."Document Type", SalesHeader."No.");
            Error(CanceledUnpostedNoRefErr);
        end;
        if PostedExists then
            Error(CanceledPostedErr);
    end;

    local procedure FindUnpostedSalesDocument(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var SalesHeader: Record "Sales Header"): Boolean
    var
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
    begin
        exit(SpfyOrderMgt.FindSalesOrder(SpfyEventLogEntry."Store Code", SpfyEventLogEntry."Shopify ID", SalesHeader));
    end;

    internal procedure EcommerceDocCreated(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        exit(GetCreatedEcommerceDoc(SpfyEventLogEntry, EcomSalesHeader));
    end;

    internal procedure GetCreatedEcommerceDoc(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        EcomDocType: Enum "NPR Ecom Sales Doc Type";
    begin
        EcomSalesHeader.Reset();
        if not GetEcommerceDocType(SpfyEventLogEntry."Document Type", EcomDocType) then
            exit(false);
        EcomSalesHeader.SetCurrentKey("External No.", "Document Type");
        EcomSalesHeader.SetRange("External No.", SpfyEventLogEntry."Shopify ID");
        EcomSalesHeader.SetRange("Document Type", EcomDocType);
        exit(EcomSalesHeader.FindFirst());
    end;

    var
        UnSupportedErr: Label 'Unsupported document type. This is a programming issue.';
        _LastSentryEmitAt: Dictionary of [Text, DateTime];
        _ReportedToSentry: List of [Text];
        _GraphQLClient: Interface "NPR Spfy IGraphQL Client";
        _GraphQLClientSet: Boolean;

}
#endif
