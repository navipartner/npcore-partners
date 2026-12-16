codeunit 6184668 "NPR Ecom Posting Hooks"
{
    Access = Internal;
    SingleInstance = true;
    InherentEntitlements = X;
    InherentPermissions = X;

    var
        _PostedBefore: Dictionary of [Text, Integer];
        _PostedDocumentEcomId: Guid;
        _PostedInvoiceNo: Code[20];
        _PostedCrMemoNo: Code[20];

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Batch Processing Mgt.", 'OnBeforeBatchProcessing', '', false, false)]
    local procedure SnapshotBeforeBatchRecord(var RecRef: RecordRef)
    var
        SalesHeader: Record "Sales Header";
    begin
        if (RecRef.Number <> Database::"Sales Header") or RecRef.IsTemporary() then
            exit;
        RecRef.SetTable(SalesHeader);
        if IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        if not IsPostingBatch(SalesHeader) then
            exit;
        Snapshot(SalesHeader);
    end;

    // A failed run can have no error text; the invoice count distinguishes failures after posting.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Batch Processing Mgt.", 'OnAfterBatchProcessing', '', false, false)]
    local procedure RecordAfterBatchRecord(var RecRef: RecordRef; PostingResult: Boolean)
    var
        SalesHeader: Record "Sales Header";
        ErrorText: Text;
    begin
        if (RecRef.Number <> Database::"Sales Header") or RecRef.IsTemporary() then
            exit;
        RecRef.SetTable(SalesHeader);
        if not _PostedBefore.ContainsKey(Format(SalesHeader.RecordId)) then
            exit;
        if not IsPostingBatch(SalesHeader) then
            exit;
        ErrorText := ErrorInContext(SalesHeader);
        // Sales-Post raises Error('') when the user answers No to a confirm. Nothing was posted, so keep the stored error.
        // A batch without a user, such as a scheduled one, cannot be cancelled that way, so its empty error is recorded.
        if (not PostingResult) and (ErrorText = '') and GuiAllowed() and not PostedSinceSnapshot(SalesHeader) then begin
            ForgetSnapshot(SalesHeader);
            exit;
        end;
        RecordResult(SalesHeader, not PostingResult, ErrorText);
    end;

    // Release and Reopen raise the same batch events; only a posting batch sets the Invoice parameter.
    local procedure IsPostingBatch(SalesHeader: Record "Sales Header"): Boolean
    var
        BatchProcessingMgt: Codeunit "Batch Processing Mgt.";
        Invoice: Boolean;
    begin
        exit(BatchProcessingMgt.GetBooleanParameter(SalesHeader.RecordId, Enum::"Batch Posting Parameter Type"::Invoice, Invoice));
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales Post via Job Queue", 'OnBeforeSetJobQueueStatus', '', false, false)]
    local procedure RecordJobQueuePosting(SalesHeader: Record "Sales Header"; NewJobQueueStatus: Option " ","Scheduled for Posting",Error,Posting)
    begin
        case NewJobQueueStatus of
            NewJobQueueStatus::Posting:
                Snapshot(SalesHeader);
            NewJobQueueStatus::Error:
                RecordFailureKeepLastError(SalesHeader, GetLastErrorText());
            NewJobQueueStatus::" ":
                ForgetSnapshot(SalesHeader);
        end;
    end;

#if not (BC27 or BC28)
    [EventSubscriber(ObjectType::Table, Database::"Sales Header", 'OnBeforeSendToPosting', '', false, false)]
    local procedure SnapshotBeforeSendToPosting(var SalesHeader: Record "Sales Header")
    begin
        if SalesHeader.IsTemporary() then
            exit;
        if not Snapshot(SalesHeader) then
            exit;
        ClearLastError();
    end;

    // Codeunit.Run reports failure even when Error('') follows a committed invoice.
    // Cancelling the Ship/Invoice menu and the job-queue hand-over return normally, so they are successful runs.
    [EventSubscriber(ObjectType::Table, Database::"Sales Header", 'OnSendToPostingOnAfterPost', '', false, false)]
    local procedure RecordAfterSendToPosting(var SalesHeader: Record "Sales Header"; IsSuccess: Boolean)
    var
        EcomSentry: Codeunit "NPR Ecom Sentry";
        ErrorText: Text;
    begin
        if SalesHeader.IsTemporary() then
            exit;
        if not _PostedBefore.ContainsKey(Format(SalesHeader.RecordId)) then
            exit;
        if IsSuccess then begin
            ForgetSnapshot(SalesHeader);
            exit;
        end;
        ErrorText := ErrorInContext(SalesHeader);
        if ErrorText = '' then
            ErrorText := GetLastErrorText();
        // Sales-Post raises Error('') when the user answers No to a confirm. Nothing was posted, so keep the stored error.
        if (ErrorText = '') and not PostedSinceSnapshot(SalesHeader) then begin
            ForgetSnapshot(SalesHeader);
            exit;
        end;
        // Save the original stack in the active handler before a failed recorder can replace it.
        if not TryRegisterPostingError() then begin
            EcomSentry.RestoreLastError(ErrorText);
            exit;
        end;
        RecordResult(SalesHeader, true, ErrorText);
        // ShowErrors uses the captured row. Restoring a synthetic error would add a duplicate.
        ClearLastError();
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryRegisterPostingError()
    var
        ErrorMessageMgt: Codeunit "Error Message Management";
    begin
        ErrorMessageMgt.LogLastError();
    end;
#endif

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterFinalizePostingOnBeforeCommit', '', false, false)]
    local procedure KeepPostedDocumentNo(var SalesHeader: Record "Sales Header"; var SalesInvoiceHeader: Record "Sales Invoice Header"; var SalesCrMemoHeader: Record "Sales Cr.Memo Header"; var PreviewMode: Boolean)
    begin
        if PreviewMode then
            exit;
        if IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        _PostedDocumentEcomId := SalesHeader."NPR Inc Ecom Sale Id";
        _PostedInvoiceNo := SalesInvoiceHeader."No.";
        _PostedCrMemoNo := SalesCrMemoHeader."No.";
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnCodeOnBeforeFillTempLines', '', false, false)]
    local procedure ClearDeferralCodeOnZeroAmountLines(var SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        if SalesHeader.IsTemporary() then
            exit;
        if IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        if (SalesHeader."Document Type" <> SalesHeader."Document Type"::Order) or not SalesHeader.Invoice then
            exit;

        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetFilter("Deferral Code", '<>%1', '');
        SalesLine.SetFilter("Qty. to Invoice", '<>0');
        if SalesLine.FindSet(true) then
            repeat
                if (SalesLine."Unit Price" = 0) or (SalesLine.GetDeferralAmount() = 0) then begin
                    SalesLine.Validate("Deferral Code", '');
                    SalesLine.Modify(true);
                end;
            until SalesLine.Next() = 0;
    end;

    internal procedure GetPostedDocumentNo(SalesHeader: Record "Sales Header"; var DocumentNo: Code[20]): Boolean
    begin
        if IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") or (SalesHeader."NPR Inc Ecom Sale Id" <> _PostedDocumentEcomId) then
            exit(false);
        if SalesHeader."Document Type" = SalesHeader."Document Type"::"Return Order" then
            DocumentNo := _PostedCrMemoNo
        else
            DocumentNo := _PostedInvoiceNo;
        exit(DocumentNo <> '');
    end;

    local procedure Snapshot(SalesHeader: Record "Sales Header"): Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
    begin
        EcomSalesHeader.SetLoadFields("Entry No.");
        if not FindEcomSalesHeader(SalesHeader, EcomSalesHeader) then
            exit(false);
        _PostedBefore.Set(Format(SalesHeader.RecordId), EcomPostingResult.CountPostedDocuments(SalesHeader));
        exit(true);
    end;

    // Codeunit 88 raises the ambient error after this hook. Preserve its original text if recording fails.
    // AL cannot restore the original code or call stack after another error replaces them.
    local procedure RecordFailureKeepLastError(SalesHeader: Record "Sales Header"; ErrorText: Text)
    var
        EcomSentry: Codeunit "NPR Ecom Sentry";
    begin
        RecordResult(SalesHeader, true, ErrorText);
        EcomSentry.RestoreLastError(ErrorText);
    end;

    local procedure ForgetSnapshot(SalesHeader: Record "Sales Header")
    begin
        if _PostedBefore.ContainsKey(Format(SalesHeader.RecordId)) then
            _PostedBefore.Remove(Format(SalesHeader.RecordId));
    end;

    local procedure PostedSinceSnapshot(SalesHeader: Record "Sales Header"): Boolean
    var
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        PostedBefore: Integer;
    begin
        if not _PostedBefore.Get(Format(SalesHeader.RecordId), PostedBefore) then
            exit(false);
        exit(EcomPostingResult.PostedSince(SalesHeader, PostedBefore));
    end;

    local procedure RecordResult(SalesHeader: Record "Sales Header"; RunFailed: Boolean; ErrorText: Text)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        SnapshotKey: Text;
        PostedBefore: Integer;
    begin
        SnapshotKey := Format(SalesHeader.RecordId);
        if not _PostedBefore.Get(SnapshotKey, PostedBefore) then
            exit;
        _PostedBefore.Remove(SnapshotKey);
        if not FindEcomSalesHeader(SalesHeader, EcomSalesHeader) then
            exit;
        EcomPostingResult.SavePostingResult(EcomSalesHeader, SalesHeader, PostedBefore, RunFailed, ErrorText);
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'R')]
    local procedure FindEcomSalesHeader(SalesHeader: Record "Sales Header"; var EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    begin
        if IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") then
            exit(false);
        if not (SalesHeader."Document Type" in [SalesHeader."Document Type"::Order, SalesHeader."Document Type"::"Return Order"]) then
            exit(false);
        exit(EcomSalesHeader.GetBySystemId(SalesHeader."NPR Inc Ecom Sale Id"));
    end;

    local procedure ErrorInContext(SalesHeader: Record "Sales Header"): Text
    var
        TempErrorMessage: Record "Error Message" temporary;
        ErrorMessageMgt: Codeunit "Error Message Management";
    begin
        ErrorMessageMgt.GetErrorsInContext(SalesHeader.RecordId, TempErrorMessage);
        TempErrorMessage.SetRange("Message Type", TempErrorMessage."Message Type"::Error);
        if TempErrorMessage.FindFirst() then
            exit(TempErrorMessage."Message");
        exit('');
    end;
}
