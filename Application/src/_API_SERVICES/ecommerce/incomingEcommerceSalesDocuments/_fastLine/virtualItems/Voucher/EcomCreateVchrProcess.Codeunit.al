#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248514 "NPR EcomCreateVchrProcess"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Line";
    trigger OnRun()
    var
        EcomCreateVchrTryProcess: Codeunit "NPR EcomCreateVchrTryProcess";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        SentrySpan: Codeunit "NPR Sentry Span";
        OwnsTransaction: Boolean;
        ErrorCode: Text;
        ErrorCallStack: Text;
        IssueErrorText: Text;
        ProcessorErrorLbl: Label '%1', Locked = true;
    begin

        ClearLastError();
        Commit();
        OwnsTransaction := EcomSentry.BeginStage(EcomSentry.VoucherProcessStage(), Rec, EcomSalesHeader, SentrySpan);

        Clear(EcomCreateVchrTryProcess);
        _Success := EcomCreateVchrTryProcess.Run(Rec);
        if not _Success then begin
            IssueErrorText := GetLastErrorText();
            ErrorCode := GetLastErrorCode();
            ErrorCallStack := GetLastErrorCallStack();
            EcomSentry.ReportStageBug(EcomSentry.VoucherProcessStage(), EcomSalesHeader);
        end;

        HandleResponse(_Success, Rec, _UpdateRetryCount);
        Commit();
        if EcomSentry.JustGaveUp(_Success, _ShowError, _PrevDocStatusWasError, Rec."Virtual Item Process Status" = Rec."Virtual Item Process Status"::Error) then
            EcomSentry.LogGaveUp(EcomSentry.VoucherProcessStage(), Rec, Rec."Virtual Item Proc Retry Count", _MaxRetryCount, ErrorCode, ErrorCallStack);
        EcomSentry.EndStage(OwnsTransaction, SentrySpan);

        if (not _Success) and _ShowError then
            Error(ProcessorErrorLbl, IssueErrorText);
    end;


    internal procedure HandleResponse(Success: Boolean; var EcomSalesLine: Record "NPR Ecom Sales Line"; UpdateRetryCount: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        UpdateErrStatus: Boolean;
    begin
        if not IncEcomSalesDocSetup.Get() then
            IncEcomSalesDocSetup.Init();
        _MaxRetryCount := IncEcomSalesDocSetup."Max Virtual Item Retry Count";
        _PrevDocStatusWasError := true;

        // Lock the header before the line, in the same order as the ticket and capture jobs, to avoid deadlocks.
        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        if EcomSalesHeader.Get(EcomSalesLine."Document Entry No.") then;
        EcomSalesLine.ReadIsolation := EcomSalesLine.ReadIsolation::UpdLock;
        EcomSalesLine.Get(EcomSalesLine.RecordId);
        if (not Success) and (EcomSalesLine."Virtual Item Process Status" = EcomSalesLine."Virtual Item Process Status"::Processed) then
            exit;

        if UpdateRetryCount then
            EcomSalesLine."Virtual Item Proc Retry Count" += 1;

        if not Success then begin
            UpdateErrStatus := EcomSalesLine."Virtual Item Proc Retry Count" >= IncEcomSalesDocSetup."Max Virtual Item Retry Count";
            SetSalesDocVoucherStatusError(EcomSalesLine, CopyStr(GetLastErrorText(), 1, MaxStrLen(EcomSalesLine."Virtual Item Process ErrMsg")), UpdateErrStatus);
        end else
            SetSalesDocVoucherStatusCreated(EcomSalesLine);

    end;

    local procedure SetSalesDocVoucherStatusError(var EcomSalesLine: Record "NPR Ecom Sales Line"; ErrorMessage: Text[500]; UpdateStatus: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomVirtualItemEvents: Codeunit "NPR EcomVirtualItemEvents";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        EcomVirtualItemDocStatus: Enum "NPR EcomVirtualItemDocStatus";
        Modi: Boolean;
    begin
        EcomSalesLine."Virtual Item Process ErrMsg" := CopyStr(ErrorMessage, 1, MaxStrLen(EcomSalesLine."Virtual Item Process ErrMsg"));
        if UpdateStatus then begin
            EcomSalesLine."Virtual Item Process Status" := EcomSalesLine."Virtual Item Process Status"::Error;
            EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
            if EcomSalesHeader.Get(EcomSalesLine."Document Entry No.") then begin
                // Read under the lock, so an Error another session committed does not warn again.
                _PrevDocStatusWasError := EcomSalesHeader."Voucher Processing Status" = EcomSalesHeader."Voucher Processing Status"::Error;

                if EcomSalesHeader."Voucher Processing Status" <> EcomSalesHeader."Voucher Processing Status"::Error then begin
                    EcomSalesHeader."Voucher Processing Status" := EcomSalesHeader."Voucher Processing Status"::Error;
                    Modi := true;
                end;

                EcomVirtualItemDocStatus := EcomVirtualItemMgt.CalculateVirtualItemsDocStatus(EcomSalesHeader);
                if EcomVirtualItemDocStatus <> EcomSalesHeader."Virtual Items Process Status" then begin
                    EcomSalesHeader."Virtual Items Process Status" := EcomVirtualItemDocStatus;
                    Modi := true;
                end;

                if Modi then
                    EcomSalesHeader.Modify(true);
            end;
        end;

        EcomSalesLine.Modify(true);
        EcomVirtualItemEvents.OnAfterSetSalesDocVoucherStatusError(EcomSalesLine, EcomSalesHeader, ErrorMessage, UpdateStatus);
    end;

    local procedure SetSalesDocVoucherStatusCreated(var CurrEcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        EcomVirtualItemEvents: Codeunit "NPR EcomVirtualItemEvents";
        DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
        EcomVirtualItemDocStatus: Enum "NPR EcomVirtualItemDocStatus";
        Modi: Boolean;
    begin
        CurrEcomSalesLine."Virtual Item Process Status" := CurrEcomSalesLine."Virtual Item Process Status"::Processed;
        CurrEcomSalesLine."Virtual Item Process ErrMsg" := '';
        CurrEcomSalesLine.Modify(true);

        EcomSalesLine.Reset();
        EcomSalesLine.SetFilter(SystemId, '<>%1', CurrEcomSalesLine.SystemId);
        EcomSalesLine.SetFilter("Unit Price", '<>0');
        EcomSalesLine.SetFilter(Quantity, '<>0');
        EcomSalesLine.SetRange("Document Entry No.", CurrEcomSalesLine."Document Entry No.");
        EcomSalesLine.SetRange(Type, EcomSalesLine.Type::Voucher);
        EcomSalesLine.SetRange("Virtual Item Process Status", EcomSalesLine."Virtual Item Process Status"::Error);
        if not EcomSalesLine.IsEmpty then
            exit;

        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        if not EcomSalesHeader.Get(CurrEcomSalesLine."Document Entry No.") then
            exit;

        EcomSalesLine.SetRange("Virtual Item Process Status", EcomSalesLine."Virtual Item Process Status"::" ");
        if not EcomSalesLine.IsEmpty then begin
            Modi := EcomSalesHeader."Voucher Processing Status" <> EcomSalesHeader."Voucher Processing Status"::"Partially Processed";
            if Modi then
                EcomSalesHeader."Voucher Processing Status" := EcomSalesHeader."Voucher Processing Status"::"Partially Processed"
        end else begin
            Modi := EcomSalesHeader."Voucher Processing Status" <> EcomSalesHeader."Voucher Processing Status"::Processed;
            if Modi then
                EcomSalesHeader."Voucher Processing Status" := EcomSalesHeader."Voucher Processing Status"::Processed;
        end;

        EcomVirtualItemDocStatus := EcomVirtualItemMgt.CalculateVirtualItemsDocStatus(EcomSalesHeader);
        if EcomVirtualItemDocStatus <> EcomSalesHeader."Virtual Items Process Status" then begin
            EcomSalesHeader."Virtual Items Process Status" := EcomVirtualItemDocStatus;
            Modi := true;
        end;

        if Modi then
            EcomSalesHeader.Modify(true);

        EcomVirtualItemEvents.OnAfterSetSalesDocVoucherStatusCreated(CurrEcomSalesLine, EcomSalesHeader);
        DigitalOrderNotifMgt.TryCreateEcomDigitalNotification(EcomSalesHeader);
    end;

    internal procedure ShowRelatedVouchersAction(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomCreateVchrImpl: Codeunit "NPR EcomCreateVchrImpl";
    begin
        EcomCreateVchrImpl.ShowRelatedVouchersAction(EcomSalesHeader);
    end;

    internal procedure ShowRelatedVouchersAction(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomCreateVchrImpl: Codeunit "NPR EcomCreateVchrImpl";
    begin
        EcomCreateVchrImpl.ShowRelatedVouchersAction(EcomSalesLine);
    end;

    internal procedure SetUpdateRetryCount(UpdateRetryCount: Boolean)
    begin
        _UpdateRetryCount := UpdateRetryCount;
    end;

    internal procedure GetUpdateRetryCount() UpdateRetryCount: Boolean
    begin
        UpdateRetryCount := _UpdateRetryCount;
    end;

    internal procedure SetShowError(ShowError: Boolean)
    begin
        _ShowError := ShowError;
    end;

    internal procedure GetShowError() ShowError: Boolean
    begin
        ShowError := _ShowError;
    end;

    var
        _UpdateRetryCount: Boolean;
        _Success: Boolean;
        _ShowError: Boolean;
        _MaxRetryCount: Integer;
        _PrevDocStatusWasError: Boolean;
}
#endif