codeunit 6184748 "NPR Ecom Post Retry"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Header";

    trigger OnRun()
    begin
        RetryPosting(Rec);
    end;

    local procedure RetryPosting(SelectedEcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        WebPostDateCheck: Codeunit "NPR Web Post Date Check";
    begin
        if not CanRetry(SelectedEcomSalesHeader, SalesHeader) then
            exit;

        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        if not EcomSalesHeader.Get(SelectedEcomSalesHeader."Entry No.") then
            exit;
        if EcomSalesHeader."Posting Retry Count" <> SelectedEcomSalesHeader."Posting Retry Count" then
            exit;
        if not CanRetry(EcomSalesHeader, SalesHeader) then
            exit;

        EcomSalesHeader."Posting Retry Count" += 1;
        EcomSalesHeader."Last Posting Retry At" := CurrentDateTime();
        if (EcomSalesHeader."Posting Retry Count" >= MaxPostingRetries()) and (EcomSalesHeader."Last Posting Error Message" = '') then
            EcomSalesHeader."Last Posting Error Message" := CopyStr(EcomPostingResult.EmptyPostingErrorMessage(), 1, MaxStrLen(EcomSalesHeader."Last Posting Error Message"));
        EcomSalesHeader.Modify();
        Commit();

        WebPostDateCheck.UpdatePostingDateIfWebOrder(SalesHeader);
        EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);
    end;

    internal procedure WarnIfJustExhausted(SelectedEcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        EcomSentry: Codeunit "NPR Ecom Sentry";
    begin
        if not EcomSalesHeader.Get(SelectedEcomSalesHeader."Entry No.") then
            exit;
        if EcomSalesHeader."Posting Retry Count" = SelectedEcomSalesHeader."Posting Retry Count" then
            exit;
        if EcomSalesHeader."Posting Retry Count" < MaxPostingRetries() then
            exit;
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        if EcomPostingResult.CountPostedDocuments(SalesHeader) <> 0 then
            exit;
        EcomSentry.LogGaveUp(EcomSentry.PostRetryStage(), EcomSalesHeader, EcomSalesHeader."Posting Retry Count", MaxPostingRetries(), '', '');
    end;

    internal procedure SaveRetryRunError(SelectedEcomSalesHeader: Record "NPR Ecom Sales Header"; ErrorText: Text)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        EcomPostingResultWrite: Codeunit "NPR Ecom Posting Result Write";
    begin
        if not EcomSalesHeader.Get(SelectedEcomSalesHeader."Entry No.") then
            exit;
        if EcomSalesHeader."Posting Retry Count" = SelectedEcomSalesHeader."Posting Retry Count" then
            exit;
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        if EcomPostingResult.CountPostedDocuments(SalesHeader) <> 0 then
            exit;
        if ErrorText = '' then
            ErrorText := EcomPostingResult.EmptyPostingErrorMessage();
        EcomPostingResultWrite.SetValues(ErrorText, false, SalesHeader);
        if EcomPostingResultWrite.Run(EcomSalesHeader) then;
    end;

    local procedure CanRetry(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header"): Boolean
    begin
        if not IsDueForRetry(EcomSalesHeader) then
            exit(false);
        exit(FindPostableSalesOrder(EcomSalesHeader, SalesHeader));
    end;

    local procedure IsDueForRetry(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
    begin
        if EcomSalesHeader."Document Type" <> EcomSalesHeader."Document Type"::Order then
            exit(false);
        if EcomSalesHeader."Creation Status" <> EcomSalesHeader."Creation Status"::Created then
            exit(false);
        if EcomSalesHeader."Posting Status" <> EcomSalesHeader."Posting Status"::Pending then
            exit(false);
        if not EcomSalesHeader."Virtual Items Exist" then
            exit(false);
        if EcomSalesHeader."API Version Date" <> EcomSalesDocImplV2.GetApiVersion() then
            exit(false);
        if EcomSalesHeader."Posting Retry Count" >= MaxPostingRetries() then
            exit(false);
        if RetriedRecently(EcomSalesHeader) then
            exit(false);
        exit(not FirstPostStillRunning(EcomSalesHeader));
    end;

    local procedure RetriedRecently(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    begin
        if EcomSalesHeader."Last Posting Retry At" = 0DT then
            exit(false);
        exit(CurrentDateTime() - EcomSalesHeader."Last Posting Retry At" < BackoffDuration(EcomSalesHeader."Posting Retry Count" + 1));
    end;

    local procedure BackoffDuration(RetryNumber: Integer): Duration
    var
        InvalidRetryNumberErr: Label 'Retry number %1 is outside the supported e-commerce posting retry range. This is a programming bug.', Locked = true;
    begin
        case RetryNumber of
            1:
                exit(0);
            2:
                exit(MinutesToDuration(4));
            3:
                exit(MinutesToDuration(10));
            4:
                exit(MinutesToDuration(15));
            5:
                exit(MinutesToDuration(30));
            6:
                exit(MinutesToDuration(60));
            7:
                exit(MinutesToDuration(60));
            8:
                exit(MinutesToDuration(120));
            9:
                exit(MinutesToDuration(120));
            10:
                exit(MinutesToDuration(180));
            else
                Error(InvalidRetryNumberErr, RetryNumber);
        end;
    end;

    local procedure FirstPostStillRunning(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    begin
        if EcomSalesHeader."Created Date" <> 0D then
            exit(false);
        if EcomSalesHeader."Posting Retry Count" > 0 then
            exit(false);
        exit(CurrentDateTime() - EcomSalesHeader.SystemModifiedAt < MinutesToDuration(60));
    end;

    local procedure FindPostableSalesOrder(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header"): Boolean
    var
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
    begin
        SalesHeader.SetRange("Document Type", SalesHeader."Document Type"::Order);
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        if not SalesHeader.FindFirst() then
            exit(false);
        if SalesHeader."On Hold" <> '' then
            exit(false);
        if SalesHeader.Status = SalesHeader.Status::"Pending Approval" then
            exit(false);
        if SalesHeader."Job Queue Status" in [SalesHeader."Job Queue Status"::"Scheduled for Posting", SalesHeader."Job Queue Status"::Posting] then
            exit(false);
        if EcomPostingResult.CountPostedDocuments(SalesHeader) <> 0 then
            exit(false);
        exit(not ShopifyStillRetries(EcomSalesHeader));
    end;

    local procedure ShopifyStillRetries(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        SpfyEventLogEntry.SetRange("Shopify ID", EcomSalesHeader."External No.");
        SpfyEventLogEntry.SetRange("Document Type", SpfyEventLogEntry."Document Type"::Order);
        SpfyEventLogEntry.SetFilter("Processing Status", '<>%1', SpfyEventLogEntry."Processing Status"::Processed);
        if SpfyEventLogEntry.IsEmpty() then
            exit(false);
        SpfyEventLogEntry.SetFilter("Process Retry Count", '<=%1', SpfyIntegrationMgt.GetMaxDocRetryCount());
        exit(not SpfyEventLogEntry.IsEmpty());
    end;

    local procedure MinutesToDuration(Minutes: Integer): Duration
    begin
        exit(Minutes * 60 * 1000);
    end;

    internal procedure MaxPostingRetries(): Integer
    begin
        exit(10);
    end;
}
