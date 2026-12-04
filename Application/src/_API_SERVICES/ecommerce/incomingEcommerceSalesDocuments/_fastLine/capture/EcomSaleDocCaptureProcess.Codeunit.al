#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248656 "NPR EcomSaleDocCaptureProcess"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Header";
    trigger OnRun()
    var
        EcomTryCapture: Codeunit "NPR Ecom Try Capture";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        SentrySpan: Codeunit "NPR Sentry Span";
        OwnsTransaction: Boolean;
        ErrorCode: Text;
        ErrorCallStack: Text;
    begin
        ClearLastError();
        Commit();
        OwnsTransaction := EcomSentry.BeginStage(EcomSentry.CaptureProcessStage(), Rec, SentrySpan);
        Clear(EcomTryCapture);
        _Success := EcomTryCapture.Run(Rec);

        if _Success then begin
            EcomTryCapture.GetResponse(_Success, _ErrorText);
            EcomTryCapture.GetErrorDetails(ErrorCode, ErrorCallStack);
        end else begin
            ErrorCode := GetLastErrorCode();
            ErrorCallStack := GetLastErrorCallStack();
        end;

        if not _Success then
            EcomSentry.ReportStageBug(EcomSentry.CaptureProcessStage(), Rec);

        HandleResponse(_Success, _ErrorText, _UpdateRetryCount, Rec);
        Commit();
        EcomSentry.LogCaptureRetriesSpent(Rec, _Success, _UpdateRetryCount, _MaxCaptureRetryCount);
        if EcomSentry.JustGaveUp(_Success, _ShowError, _PrevStatusWasError, Rec."Capture Processing Status" = Rec."Capture Processing Status"::Error) then
            EcomSentry.LogGaveUp(EcomSentry.CaptureProcessStage(), Rec, Rec."Capture Retry Count", _MaxCaptureRetryCount, ErrorCode, ErrorCallStack);
        EcomSentry.EndStage(OwnsTransaction, SentrySpan);

        if _Success then
            RegisterBillingAfterCapture(Rec);

        if (not _Success) and _ShowError then
            Error(Rec."Last Capture Error Message");
    end;

    local procedure HandleResponse(Success: Boolean; ErrorText: Text; UpdateRetryCount: Boolean; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        EcomLineCaptureProcess: Codeunit "NPR EcomLineCaptureProcess";
        UpdateErrorStatus: Boolean;
        FullAmtCaptured: Boolean;
        LastErrorText: Text;
    begin
        if not IncEcomSalesDocSetup.Get() then
            IncEcomSalesDocSetup.Init();
        _MaxCaptureRetryCount := IncEcomSalesDocSetup."Max Capture Retry Count";

        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        EcomSalesHeader.Get(EcomSalesHeader.RecordId);
        // Read under the lock, so an Error another session committed does not warn again.
        _PrevStatusWasError := EcomSalesHeader."Capture Processing Status" = EcomSalesHeader."Capture Processing Status"::Error;
        if UpdateRetryCount then
            EcomSalesHeader."Capture Retry Count" += 1;

        if not Success then begin
            LastErrorText := ErrorText;
            if LastErrorText = '' then
                LastErrorText := GetLastErrorText();
            UpdateErrorStatus := EcomSalesHeader."Capture Retry Count" >= IncEcomSalesDocSetup."Max Capture Retry Count";
            EcomLineCaptureProcess.UpdateEcomSalesLineCaptureStatusProcessed(EcomSalesHeader, FullAmtCaptured);
            EcomLineCaptureProcess.SetSalesDocCaptureProcessingStatusError(EcomSalesHeader, CopyStr(LastErrorText, 1, MaxStrLen(EcomSalesHeader."Last Capture Error Message")), UpdateErrorStatus);
        end else
            EcomLineCaptureProcess.SetSalesDocCaptureProcessingStatusProcessed(EcomSalesHeader);

        UpdateTicketReservationExpiryTimeAfterCapture(EcomSalesHeader);
    end;

    /// <summary>
    /// Registers the captured amount for an Entria order, isolated from the capture outcome.
    /// </summary>
    local procedure RegisterBillingAfterCapture(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomBillingMgt: Codeunit "NPR Ecom Billing Mgt.";
    begin
        EcomBillingMgt.RegisterAmountEvent(EcomSalesHeader);
    end;

    local procedure UpdateTicketReservationExpiryTimeAfterCapture(var EcommSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomCreateTicketImpl: Codeunit "NPR EcomCreateTicketImpl";
    begin
        if EcommSalesHeader."Ticket Reservation Token" = '' then
            exit;

        EcomCreateTicketImpl.UpdateExpiryTimeBasedOnCapturedStatus(EcommSalesHeader);
    end;

    internal procedure SetShowError(ShowError: Boolean)
    begin
        _ShowError := ShowError;
    end;

    internal procedure SetUpdateRetryCount(UpdateRetryCount: Boolean)
    begin
        _UpdateRetryCount := UpdateRetryCount;
    end;

    internal procedure GetUpdateRetryCount() UpdateRetryCount: Boolean
    begin
        UpdateRetryCount := _UpdateRetryCount;
    end;

    var
        _Success: Boolean;
        _ShowError: Boolean;
        _UpdateRetryCount: Boolean;
        _MaxCaptureRetryCount: Integer;
        _PrevStatusWasError: Boolean;
        _ErrorText: Text;
}
#endif
