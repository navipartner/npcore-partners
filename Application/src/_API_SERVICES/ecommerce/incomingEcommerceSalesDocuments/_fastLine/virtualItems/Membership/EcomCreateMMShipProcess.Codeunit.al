#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248533 "NPR EcomCreateMMShipProcess"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Line";

    trigger OnRun()
    var
        EcomCreateMMShipTryProcess: Codeunit "NPR EcomCreateMMShipTryProcess";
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
        OwnsTransaction := EcomSentry.BeginStage(EcomSentry.MembershipProcessStage(), Rec, EcomSalesHeader, SentrySpan);

        Clear(EcomCreateMMShipTryProcess);
        _Success := EcomCreateMMShipTryProcess.Run(Rec);
        if not _Success then begin
            IssueErrorText := GetLastErrorText();
            ErrorCode := GetLastErrorCode();
            ErrorCallStack := GetLastErrorCallStack();
            EcomSentry.ReportStageBug(EcomSentry.MembershipProcessStage(), EcomSalesHeader);
        end;

        HandleResponse(_Success, Rec, _UpdateRetryCount);
        Commit();
        if EcomSentry.JustGaveUp(_Success, _ShowError, _PrevDocStatusWasError, Rec."Virtual Item Process Status" = Rec."Virtual Item Process Status"::Error) then
            EcomSentry.LogGaveUp(EcomSentry.MembershipProcessStage(), Rec, Rec."Virtual Item Proc Retry Count", _MaxRetryCount, ErrorCode, ErrorCallStack);
        EcomSentry.EndStage(OwnsTransaction, SentrySpan);

        if (not _Success) and _ShowError then
            Error(ProcessorErrorLbl, IssueErrorText);
    end;

    internal procedure HandleResponse(Success: Boolean; var EcomSalesLine: Record "NPR Ecom Sales Line"; UpdateRetryCount: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        UpdateErrStatus: Boolean;
        ErrorMessage: Text;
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
            ErrorMessage := GetLastErrorText();
            UpdateErrStatus := EcomSalesLine."Virtual Item Proc Retry Count" >= IncEcomSalesDocSetup."Max Virtual Item Retry Count";
            SetSalesDocMembershipStatusError(EcomSalesLine, CopyStr(ErrorMessage, 1, MaxStrLen(EcomSalesLine."Virtual Item Process ErrMsg")), UpdateErrStatus);
        end else
            SetSalesDocMembershipStatusCreated(EcomSalesLine);
    end;

    local procedure SetSalesDocMembershipStatusError(var EcomSalesLine: Record "NPR Ecom Sales Line"; ErrorMessage: Text[500]; UpdateStatus: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomVirtualItemEvents: Codeunit "NPR EcomVirtualItemEvents";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        EcomVirtualItemDocStatus: Enum "NPR EcomVirtualItemDocStatus";
        Modi: Boolean;
    begin
        EcomSalesLine."Virtual Item Process ErrMsg" := ErrorMessage;
        if UpdateStatus then begin
            EcomSalesLine."Virtual Item Process Status" := EcomSalesLine."Virtual Item Process Status"::Error;
            EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
            if EcomSalesHeader.Get(EcomSalesLine."Document Entry No.") then begin
                // Read under the lock, so an Error another session committed does not warn again.
                _PrevDocStatusWasError := EcomSalesHeader."Membership Processing Status" = EcomSalesHeader."Membership Processing Status"::Error;
                if EcomSalesHeader."Membership Processing Status" <> EcomSalesHeader."Membership Processing Status"::Error then begin
                    EcomSalesHeader."Membership Processing Status" := EcomSalesHeader."Membership Processing Status"::Error;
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
        EcomVirtualItemEvents.OnAfterSetSalesDocMembershipStatusError(EcomSalesLine, EcomSalesHeader, ErrorMessage, UpdateStatus);
    end;

    local procedure SetSalesDocMembershipStatusCreated(var CurrEcomSalesLine: Record "NPR Ecom Sales Line")
    var
        DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        EcomVirtualItemEvents: Codeunit "NPR EcomVirtualItemEvents";
        EcomVirtualItemDocStatus: Enum "NPR EcomVirtualItemDocStatus";
        Modi: Boolean;
    begin
        CurrEcomSalesLine."Virtual Item Process Status" := CurrEcomSalesLine."Virtual Item Process Status"::Processed;
        CurrEcomSalesLine."Virtual Item Process ErrMsg" := '';
        CurrEcomSalesLine.Modify(true);

        // Check if any other membership lines for this document are still in error
        EcomSalesLine.Reset();
        EcomSalesLine.SetFilter(SystemId, '<>%1', CurrEcomSalesLine.SystemId);
        EcomSalesLine.SetFilter(Quantity, '<>0');
        EcomSalesLine.SetRange("Document Entry No.", CurrEcomSalesLine."Document Entry No.");
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::Membership);
        EcomSalesLine.SetRange("Virtual Item Process Status", EcomSalesLine."Virtual Item Process Status"::Error);
        if not EcomSalesLine.IsEmpty then
            exit;

        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        if not EcomSalesHeader.Get(CurrEcomSalesLine."Document Entry No.") then
            exit;

        // Check if any membership lines are still pending
        EcomSalesLine.SetRange("Virtual Item Process Status", EcomSalesLine."Virtual Item Process Status"::" ");
        if not EcomSalesLine.IsEmpty then begin
            Modi := EcomSalesHeader."Membership Processing Status" <> EcomSalesHeader."Membership Processing Status"::"Partially Processed";
            if Modi then
                EcomSalesHeader."Membership Processing Status" := EcomSalesHeader."Membership Processing Status"::"Partially Processed";
        end else begin
            Modi := EcomSalesHeader."Membership Processing Status" <> EcomSalesHeader."Membership Processing Status"::Processed;
            if Modi then
                EcomSalesHeader."Membership Processing Status" := EcomSalesHeader."Membership Processing Status"::Processed;
        end;

        EcomVirtualItemDocStatus := EcomVirtualItemMgt.CalculateVirtualItemsDocStatus(EcomSalesHeader);
        if EcomVirtualItemDocStatus <> EcomSalesHeader."Virtual Items Process Status" then begin
            EcomSalesHeader."Virtual Items Process Status" := EcomVirtualItemDocStatus;
            Modi := true;
        end;

        if Modi then
            EcomSalesHeader.Modify(true);

        EcomVirtualItemEvents.OnAfterSetSalesDocMembershipStatusCreated(CurrEcomSalesLine, EcomSalesHeader);
        DigitalOrderNotifMgt.TryCreateEcomDigitalNotification(EcomSalesHeader);
    end;

    internal procedure ShowRelatedMembershipsAction(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomCreateMMShipImpl: Codeunit "NPR EcomCreateMMShipImpl";
    begin
        EcomCreateMMShipImpl.ShowRelatedMembershipsAction(EcomSalesHeader);
    end;

    internal procedure ShowRelatedMembershipsAction(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomCreateMMShipImpl: Codeunit "NPR EcomCreateMMShipImpl";
    begin
        EcomCreateMMShipImpl.ShowRelatedMembershipsAction(EcomSalesLine);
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
