codeunit 6184657 "NPR Ecom Posting Result"
{
    Access = Internal;
    InherentEntitlements = X;
    InherentPermissions = X;
    Permissions = tabledata "Sales Invoice Header" = r,
                  tabledata "Sales Cr.Memo Header" = r;

    // Plain read only: a lock here makes the next trapped posting run escape its trap.
    internal procedure CountPostedDocuments(SalesHeader: Record "Sales Header"): Integer
    var
        EcomSentry: Codeunit "NPR Ecom Sentry";
        Isolation: IsolationLevel;
        LastErrorText: Text;
        PostedCount: Integer;
    begin
        if Database.IsInWriteTransaction() then
            Isolation := IsolationLevel::ReadUncommitted
        else
            Isolation := IsolationLevel::ReadCommitted;
        LastErrorText := GetLastErrorText();
        if TryCountDocuments(SalesHeader, Isolation, PostedCount) then
            exit(PostedCount);
        EcomSentry.RestoreLastError(LastErrorText);
        exit(UnknownPostedCount());
    end;

    internal procedure PostedSince(SalesHeader: Record "Sales Header"; PostedBefore: Integer): Boolean
    var
        EcomSentry: Codeunit "NPR Ecom Sentry";
        LastErrorText: Text;
        PostedCount: Integer;
    begin
        if Database.IsInWriteTransaction() then
            exit(false);
        LastErrorText := GetLastErrorText();
        if not TryCountDocuments(SalesHeader, IsolationLevel::ReadCommitted, PostedCount) then begin
            EcomSentry.RestoreLastError(LastErrorText);
            exit(false);
        end;
        exit(PostedCount > PostedBefore);
    end;

    local procedure UnknownPostedCount(): Integer
    begin
        exit(2147483647);
    end;

    [TryFunction]
    local procedure TryCountDocuments(SalesHeader: Record "Sales Header"; Isolation: IsolationLevel; var PostedCount: Integer)
    begin
        PostedCount := CountDocuments(SalesHeader, Isolation);
    end;

    local procedure CountDocuments(SalesHeader: Record "Sales Header"; Isolation: IsolationLevel): Integer
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
    begin
        if IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") then
            exit(0);
        case SalesHeader."Document Type" of
            SalesHeader."Document Type"::Order:
                begin
                    SalesInvoiceHeader.ReadIsolation := Isolation;
                    SalesInvoiceHeader.SetCurrentKey("NPR Inc Ecom Sale Id");
                    SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", SalesHeader."NPR Inc Ecom Sale Id");
                    exit(SalesInvoiceHeader.Count());
                end;
            SalesHeader."Document Type"::"Return Order":
                begin
                    SalesCrMemoHeader.ReadIsolation := Isolation;
                    SalesCrMemoHeader.SetCurrentKey("NPR Inc Ecom Sale Id");
                    SalesCrMemoHeader.SetRange("NPR Inc Ecom Sale Id", SalesHeader."NPR Inc Ecom Sale Id");
                    exit(SalesCrMemoHeader.Count());
                end;
        end;
        exit(0);
    end;

    internal procedure SavePostingResult(var EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; PostedBefore: Integer; RunFailed: Boolean; ErrorText: Text): Enum "NPR Ecom Post Outcome"
    var
        PostedNew: Boolean;
    begin
        exit(SavePostingResult(EcomSalesHeader, SalesHeader, PostedBefore, RunFailed, ErrorText, PostedNew));
    end;

    // PostedNew tells the caller that a document was posted since PostedBefore was counted, also when the outcome is PersistFailed.
    internal procedure SavePostingResult(var EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; PostedBefore: Integer; RunFailed: Boolean; ErrorText: Text; var PostedNew: Boolean) Outcome: Enum "NPR Ecom Post Outcome"
    var
        CurrentEcomSalesHeader: Record "NPR Ecom Sales Header";
        Writer: Codeunit "NPR Ecom Posting Result Write";
        StatusRefresh: Codeunit "NPR Ecom Posting Result Write";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        LastErrorText: Text;
    begin
        if RunFailed and (ErrorText = '') then
            ErrorText := EmptyPostingErrorMessage();
        PostedNew := PostedSince(SalesHeader, PostedBefore);
        Outcome := DecideOutcome(PostedNew, ErrorText <> '');
        if not (Outcome in [Outcome::Failed, Outcome::FollowUpFailed]) then
            exit;

        if Database.IsInWriteTransaction() then begin
            EcomSentry.LogPostingPersistenceSkipped(EcomSalesHeader, SalesHeader);
            exit(Outcome::PersistFailed);
        end;

        Writer.SetValues(ErrorText, Outcome = Outcome::FollowUpFailed, SalesHeader);
        CurrentEcomSalesHeader := EcomSalesHeader;
        if not Writer.Run(CurrentEcomSalesHeader) then begin
            EcomSentry.LogPostingPersistenceFailure(EcomSalesHeader, SalesHeader);
            exit(Outcome::PersistFailed);
        end;

        if Outcome = Outcome::FollowUpFailed then begin
            StatusRefresh.SetRefreshPostingStatus(SalesHeader);
            if not StatusRefresh.Run(CurrentEcomSalesHeader) then
                EcomSentry.LogPostingStatusRefreshFailure(EcomSalesHeader, SalesHeader);
        end;

        LastErrorText := GetLastErrorText();
        if TryGetCommittedHeader(EcomSalesHeader.RecordId, CurrentEcomSalesHeader) then
            EcomSalesHeader := CurrentEcomSalesHeader
        else
            EcomSentry.RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'R')]
    local procedure TryGetCommittedHeader(HeaderRecordId: RecordId; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::ReadCommitted;
        EcomSalesHeader.Get(HeaderRecordId);
    end;

    local procedure DecideOutcome(PostedNew: Boolean; ErrorCaptured: Boolean): Enum "NPR Ecom Post Outcome"
    begin
        if not ErrorCaptured then begin
            if PostedNew then
                exit(Enum::"NPR Ecom Post Outcome"::Posted);
            exit(Enum::"NPR Ecom Post Outcome"::NothingToRecord);
        end;
        if PostedNew then
            exit(Enum::"NPR Ecom Post Outcome"::FollowUpFailed);
        exit(Enum::"NPR Ecom Post Outcome"::Failed);
    end;

    internal procedure EmptyPostingErrorMessage(): Text
    var
        EmptyPostingErrorLbl: Label 'Posting failed without an error message.', Comment = 'Stored as the posting error when posting failed and left no error text';
    begin
        exit(EmptyPostingErrorLbl);
    end;

    // As a value, not as the format string: a backslash would become a line break.
    internal procedure ShowPostingError(EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        Message('%1', EcomSalesHeader."Last Posting Error Message");
    end;

    internal procedure OpenOrdersFailedToPost()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        SetOrdersFailedToPostFilter(EcomSalesHeader);
        Page.Run(0, EcomSalesHeader);
    end;

    // Same filter as the CalcFormula of "NPR Retail Sales Cue"."Ecom Virt. Item Post Failures": change both together.
    internal procedure SetOrdersFailedToPostFilter(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetRange("Creation Status", EcomSalesHeader."Creation Status"::Created);
        EcomSalesHeader.SetRange("Virtual Items Exist", true);
        EcomSalesHeader.SetRange("Posting Status", EcomSalesHeader."Posting Status"::Pending);
        EcomSalesHeader.SetFilter("Last Posting Error Message", '<>%1', '');
    end;

    // Sales-Post raises this before its last commit, usually after it committed the posted document (not when commits are
    // suppressed). The clear is a plain write with no commit of its own, so it commits or rolls back with the rest of the
    // post, like the Posting Status update on the same event.
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'RM')]
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterFinalizePosting', '', false, false)]
    local procedure ClearPostingErrorOnPost(var SalesHeader: Record "Sales Header"; var SalesInvoiceHeader: Record "Sales Invoice Header"; var SalesCrMemoHeader: Record "Sales Cr.Memo Header"; PreviewMode: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        if PreviewMode then
            exit;
        if IsNullGuid(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        if (SalesInvoiceHeader."No." = '') and (SalesCrMemoHeader."No." = '') then
            exit;
        EcomSalesHeader.SetLoadFields("Last Posting Error Message");
        if not EcomSalesHeader.GetBySystemId(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        if EcomSalesHeader."Last Posting Error Message" = '' then
            exit;
        EcomSalesHeader.SetLoadFields();
        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        if not EcomSalesHeader.GetBySystemId(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        if EcomSalesHeader."Last Posting Error Message" = '' then
            exit;
        EcomSalesHeader."Last Posting Error Message" := '';
        EcomSalesHeader.Modify();
    end;
}
