#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6151122 "NPR EcomCreateCouponProcess"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Line";

    var
        _UpdateRetryCount: Boolean;
        _Success: Boolean;
        _ShowError: Boolean;
        _MaxRetryCount: Integer;
        _PrevDocStatusWasError: Boolean;

    trigger OnRun()
    var
        EcomCreateCouponTryProcess: Codeunit "NPR EcomCreateCouponTryProcess";
        EcomCreateCouponTrySave: Codeunit "NPR EcomCreateCouponTrySave";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        Sentry: Codeunit "NPR Sentry";
        SentrySpan: Codeunit "NPR Sentry Span";
        OwnsTransaction: Boolean;
        IssueErrorText: Text;
        IssueErrorCode: Text;
        IssueErrorCallStack: Text;
        SaveErrorText: Text;
        SaveErrorCode: Text;
        SaveErrorCallStack: Text;
        SaveErrorInEnglish: Text;
        SaveRan: Boolean;
        SaveSucceeded: Boolean;
        AttemptRecorded: Boolean;
        PrevDocStatusWasError: Boolean;
        NewStatusIsError: Boolean;
        Attempts: Integer;
        MaxRetryCount: Integer;
        GaveUpErrorCode: Text;
        GaveUpErrorCallStack: Text;
        StatusSaveErrorLbl: Label '%1', Locked = true;
    begin
        ClearLastError();
        Commit();
        OwnsTransaction := EcomSentry.BeginStage(EcomSentry.CouponProcessStage(), Rec, EcomSalesHeader, SentrySpan);

        Clear(EcomCreateCouponTryProcess);
        _Success := EcomCreateCouponTryProcess.Run(Rec);
        if not _Success then begin
            IssueErrorText := GetLastErrorText();
            IssueErrorCode := GetLastErrorCode();
            IssueErrorCallStack := GetLastErrorCallStack();
            EcomSentry.ReportStageBug(EcomSentry.CouponProcessStage(), EcomSalesHeader);
        end;

        if (not _Success) or EcomCreateCouponTryProcess.StatusSaveRequired() then begin
            SaveRan := true;
            EcomCreateCouponTrySave.SetIssueResult(_Success, IssueErrorText, _UpdateRetryCount);
            SaveSucceeded := EcomCreateCouponTrySave.Run(Rec);
            if not SaveSucceeded then begin
                SaveErrorText := GetLastErrorText();
                SaveErrorCode := GetLastErrorCode();
                Sentry.GetLastErrorInEnglish(SaveErrorInEnglish, SaveErrorCallStack);
                AttemptRecorded := RecordFailedAttempt(Rec, EcomCreateCouponTrySave, BuildAttemptErrorText(_Success, IssueErrorText, SaveErrorText));
                EcomSentry.LogStatusSaveFailure(EcomSentry.CouponProcessStage(), Rec, SaveErrorCode, SaveErrorCallStack, SaveErrorInEnglish, AttemptRecorded);
            end;
        end;
        Commit();

        if SaveSucceeded or AttemptRecorded then begin
            EcomCreateCouponTrySave.GetGaveUpContext(PrevDocStatusWasError, NewStatusIsError, Attempts, MaxRetryCount);
            if _Success then begin
                GaveUpErrorCode := SaveErrorCode;
                GaveUpErrorCallStack := SaveErrorCallStack;
            end else begin
                GaveUpErrorCode := IssueErrorCode;
                GaveUpErrorCallStack := IssueErrorCallStack;
            end;
            if EcomSentry.JustGaveUp(_Success and SaveSucceeded, _ShowError, PrevDocStatusWasError, NewStatusIsError) then
                EcomSentry.LogGaveUp(EcomSentry.CouponProcessStage(), Rec, Attempts, MaxRetryCount, GaveUpErrorCode, GaveUpErrorCallStack);
        end;
        EcomSentry.EndStage(OwnsTransaction, SentrySpan);

        if SaveRan and (not SaveSucceeded) then begin
            if _ShowError then
                Error(StatusSaveErrorLbl, SaveErrorText);
            exit;
        end;
        if (not _Success) and _ShowError then
            Error(IssueErrorText);
    end;

    internal procedure HandleResponse(Success: Boolean; var EcomSalesLine: Record "NPR Ecom Sales Line"; UpdateRetryCount: Boolean; IssueErrorText: Text)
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
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        if (not Success) and (EcomSalesLine."Virtual Item Process Status" = EcomSalesLine."Virtual Item Process Status"::Processed) then
            exit;

        if UpdateRetryCount then
            EcomSalesLine."Virtual Item Proc Retry Count" += 1;

        if not Success then begin
            UpdateErrStatus := EcomSalesLine."Virtual Item Proc Retry Count" >= IncEcomSalesDocSetup."Max Virtual Item Retry Count";
            SetSalesDocCouponStatusError(EcomSalesLine, IssueErrorText, UpdateErrStatus);
        end else
            SetSalesDocCouponStatusCreated(EcomSalesLine);
    end;

    internal procedure GetGaveUpContext(var PrevDocStatusWasError: Boolean; var MaxRetryCount: Integer)
    begin
        PrevDocStatusWasError := _PrevDocStatusWasError;
        MaxRetryCount := _MaxRetryCount;
    end;

    local procedure RecordFailedAttempt(var EcomSalesLine: Record "NPR Ecom Sales Line"; var EcomCreateCouponTrySave: Codeunit "NPR EcomCreateCouponTrySave"; AttemptErrorText: Text): Boolean
    begin
        Clear(EcomCreateCouponTrySave);
        EcomCreateCouponTrySave.SetIssueResult(false, AttemptErrorText, _UpdateRetryCount);
        exit(EcomCreateCouponTrySave.Run(EcomSalesLine));
    end;

    local procedure BuildAttemptErrorText(IssueSucceeded: Boolean; IssueErrorText: Text; SaveErrorText: Text): Text
    var
        IssueAndSaveErrorLbl: Label 'Issue: %1 | Save: %2', Locked = true;
    begin
        if IssueSucceeded then
            exit(SaveErrorText);
        exit(StrSubstNo(IssueAndSaveErrorLbl, CopyStr(IssueErrorText, 1, 240), CopyStr(SaveErrorText, 1, 240)));
    end;

    local procedure SetSalesDocCouponStatusError(var EcomSalesLine: Record "NPR Ecom Sales Line"; ErrorMessage: Text; UpdateStatus: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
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
                _PrevDocStatusWasError := EcomSalesHeader."Coupon Processing Status" = EcomSalesHeader."Coupon Processing Status"::Error;
                if EcomSalesHeader."Coupon Processing Status" <> EcomSalesHeader."Coupon Processing Status"::Error then begin
                    EcomSalesHeader."Coupon Processing Status" := EcomSalesHeader."Coupon Processing Status"::Error;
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
    end;

    local procedure SetSalesDocCouponStatusCreated(var CurrEcomSalesLine: Record "NPR Ecom Sales Line")
    var
        DigitalOrderNotifMgt: Codeunit "NPR Digital Order Notif. Mgt.";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomVirtualItemDocStatus: Enum "NPR EcomVirtualItemDocStatus";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        Modi: Boolean;
    begin
        CurrEcomSalesLine."Virtual Item Process Status" := CurrEcomSalesLine."Virtual Item Process Status"::Processed;
        CurrEcomSalesLine."Virtual Item Process ErrMsg" := '';
        CurrEcomSalesLine.Modify(true);

        EcomSalesLine.SetRange("Document Entry No.", CurrEcomSalesLine."Document Entry No.");
        EcomSalesLine.SetFilter(SystemId, '<>%1', CurrEcomSalesLine.SystemId);
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::Coupon);
        EcomSalesLine.SetRange("Virtual Item Process Status", EcomSalesLine."Virtual Item Process Status"::Error);
        EcomSalesLine.SetFilter("Unit Price", '<>%1', 0);
        if not EcomSalesLine.IsEmpty() then
            exit;

        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        if not EcomSalesHeader.Get(CurrEcomSalesLine."Document Entry No.") then
            exit;

        EcomSalesLine.SetRange("Virtual Item Process Status", EcomSalesLine."Virtual Item Process Status"::" ");
        if not EcomSalesLine.IsEmpty() then begin
            Modi := EcomSalesHeader."Coupon Processing Status" <> EcomSalesHeader."Coupon Processing Status"::"Partially Processed";
            if Modi then
                EcomSalesHeader."Coupon Processing Status" := EcomSalesHeader."Coupon Processing Status"::"Partially Processed"
        end else begin
            Modi := EcomSalesHeader."Coupon Processing Status" <> EcomSalesHeader."Coupon Processing Status"::Processed;
            if Modi then
                EcomSalesHeader."Coupon Processing Status" := EcomSalesHeader."Coupon Processing Status"::Processed;
        end;

        EcomVirtualItemDocStatus := EcomVirtualItemMgt.CalculateVirtualItemsDocStatus(EcomSalesHeader);
        if EcomVirtualItemDocStatus <> EcomSalesHeader."Virtual Items Process Status" then begin
            EcomSalesHeader."Virtual Items Process Status" := EcomVirtualItemDocStatus;
            Modi := true;
        end;

        if Modi then
            EcomSalesHeader.Modify(true);

        DigitalOrderNotifMgt.TryCreateEcomDigitalNotification(EcomSalesHeader);
    end;

    internal procedure ShowRelatedCouponsAction(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomCreateCouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        EcomCreateCouponImpl.ShowRelatedCouponsAction(EcomSalesHeader);
    end;

    internal procedure ShowRelatedCouponsAction(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomCreateCouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        EcomCreateCouponImpl.ShowRelatedCouponsAction(EcomSalesLine);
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
}
#endif
