codeunit 85615 "NPR Ecom Posting Test Subs"
{
    EventSubscriberInstance = Manual;

    var
        _TargetIds: List of [Guid];
        _FailBeforePostId: Guid;
        _FailAfterFinalizeId: Guid;
        _FailAfterPostSalesDocId: Guid;
        _FailAfterPrepareId: Guid;
        _RejectPostingErrorWriteId: Guid;
        _StaleErrorDuringPostId: Guid;
        _FailStatusRefreshId: Guid;
        _FailRecoveryStatusRefreshId: Guid;
        _FailManualReleaseId: Guid;
        _RejectPostingErrorClearId: Guid;
        _StaleErrorBeforeConfirmId: Guid;
        _FailBeforePostMarker: Text;
        _FailAfterFinalizeSilently: Boolean;
        _SkipAutoPost: Boolean;
        _SuppressErrorUi: Boolean;
        _HandleBatchErrorReset: Boolean;
        _HandleSendToPosting: Boolean;
        _PostCalls: Integer;
        _StatusRefreshCalls: Integer;
        _RecoveryStatusRefreshFailures: Integer;
        _PostingErrorClears: Integer;
        _PostingErrorWrites: Integer;
        _ReleaseFailures: Integer;
        _ShownErrors: Text;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR EcomSalesDocImplEvents", 'OnBeforePostEcomSalesDoc', '', false, false)]
    local procedure SkipAutoPost(var Handled: Boolean)
    begin
        if _SkipAutoPost then
            Handled := true;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR EcomSalesDocImplEvents", 'OnBeforePostEcomSalesDoc_AfterPrepareVirtualItemsForPosting', '', false, false)]
    local procedure OnFailAfterPrepare(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        if IsArmed(_FailAfterPrepareId, EcomSalesHeader.SystemId) then
            Error(MarkerAfterPrepare());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnBeforePostSalesDoc', '', false, false)]
    local procedure CountAndFailBeforePost(var SalesHeader: Record "Sales Header")
    begin
        if not _TargetIds.Contains(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        _PostCalls += 1;
        if IsArmed(_StaleErrorDuringPostId, SalesHeader."NPR Inc Ecom Sale Id") then
            if TryRaiseError() then;
        if IsArmed(_FailBeforePostId, SalesHeader."NPR Inc Ecom Sale Id") then
            Error(_FailBeforePostMarker);
    end;

    [TryFunction]
    local procedure TryRaiseError()
    begin
        Error(MarkerStaleError());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterFinalizePosting', '', false, false)]
    local procedure OnFailAfterFinalize(var SalesHeader: Record "Sales Header")
    begin
        if not IsArmed(_FailAfterFinalizeId, SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        if _FailAfterFinalizeSilently then
            Error('');
        Error(MarkerAfterFinalize());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterPostSalesDoc', '', false, false)]
    local procedure OnFailAfterPostSalesDoc(var SalesHeader: Record "Sales Header")
    begin
        if IsArmed(_FailAfterPostSalesDocId, SalesHeader."NPR Inc Ecom Sale Id") then
            Error(MarkerAfterPostSalesDoc());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Release Sales Document", 'OnBeforeManualReleaseSalesDoc', '', false, false)]
    local procedure CountAndFailManualRelease(var SalesHeader: Record "Sales Header")
    begin
        if not IsArmed(_FailManualReleaseId, SalesHeader."NPR Inc Ecom Sale Id") then
            exit;
        _ReleaseFailures += 1;
        Error(MarkerRelease());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR EcomSalesDocImplEvents", 'OnAfterUpdateSalesDocumentPostingStatusFromSalesHeader', '', false, false)]
    local procedure CountAndFailStatusRefresh(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        if _TargetIds.Contains(EcomSalesHeader.SystemId) then
            _StatusRefreshCalls += 1;
        if IsArmed(_FailRecoveryStatusRefreshId, EcomSalesHeader.SystemId) and (EcomSalesHeader."Last Posting Error Message" <> '') then begin
            _RecoveryStatusRefreshFailures += 1;
            Error(MarkerStatusRefresh());
        end;
        if IsArmed(_FailStatusRefreshId, EcomSalesHeader.SystemId) then
            Error(MarkerStatusRefresh());
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR Ecom Sales Header", 'OnBeforeModifyEvent', '', false, false)]
    local procedure WatchPostingErrorWrite(var Rec: Record "NPR Ecom Sales Header")
    begin
        if Rec.IsTemporary() then
            exit;
        if not _TargetIds.Contains(Rec.SystemId) then
            exit;
        if Rec."Last Posting Error Message" = '' then begin
            if IsArmed(_RejectPostingErrorClearId, Rec.SystemId) then
                if StoredPostingError(Rec.SystemId) <> '' then begin
                    _PostingErrorClears += 1;
                    Error(MarkerRejectedClear());
                end;
            exit;
        end;
        _PostingErrorWrites += 1;
        if IsArmed(_RejectPostingErrorWriteId, Rec.SystemId) then
            Error(MarkerRejectedWrite());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post (Yes/No)", 'OnBeforeConfirmSalesPost', '', false, false)]
    local procedure LeaveStaleErrorOnConfirm(var SalesHeader: Record "Sales Header")
    begin
        if IsArmed(_StaleErrorBeforeConfirmId, SalesHeader."NPR Inc Ecom Sale Id") then
            if TryRaiseError() then;
    end;

    [EventSubscriber(ObjectType::Table, Database::"Error Message", 'OnShowErrorsOnBeforeErrorMessagesRun', '', false, false)]
    local procedure SuppressErrorPage(var ErrorMessage: Record "Error Message"; var IsHandled: Boolean)
    begin
        if not _SuppressErrorUi then
            exit;
        IsHandled := true;
        if ErrorMessage.FindSet() then
            repeat
                _ShownErrors += ErrorMessage."Message" + '|';
            until ErrorMessage.Next() = 0;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Batch Processing Mgt.", 'OnBatchProcessOnBeforeShowMessage', '', false, false)]
    local procedure SuppressBatchMessage(var IsHandled: Boolean)
    begin
        if _SuppressErrorUi then
            IsHandled := true;
    end;

    [EventSubscriber(ObjectType::Table, Database::"Sales Header", 'OnBeforeSendToPosting', '', false, false)]
    local procedure HandleSendToPosting(var IsHandled: Boolean)
    begin
        if _HandleSendToPosting then
            IsHandled := true;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales Post via Job Queue", 'OnBeforeBatchProcessingErrorReset', '', false, false)]
    local procedure HandleBatchErrorReset(var IsHandled: Boolean)
    begin
        if _HandleBatchErrorReset then
            IsHandled := true;
    end;

    local procedure StoredPostingError(EcomId: Guid): Text
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader.SetLoadFields("Last Posting Error Message");
        if EcomSalesHeader.GetBySystemId(EcomId) then
            exit(EcomSalesHeader."Last Posting Error Message");
    end;

    local procedure IsArmed(ArmedId: Guid; EcomId: Guid): Boolean
    begin
        if IsNullGuid(ArmedId) then
            exit(false);
        exit(ArmedId = EcomId);
    end;

    procedure AddTarget(EcomId: Guid)
    begin
        if not _TargetIds.Contains(EcomId) then
            _TargetIds.Add(EcomId);
    end;

    procedure SetSkipAutoPost(Skip: Boolean)
    begin
        _SkipAutoPost := Skip;
    end;

    procedure SetSuppressErrorUi()
    begin
        _SuppressErrorUi := true;
    end;

    procedure SetHandleSendToPosting(Handle: Boolean)
    begin
        _HandleSendToPosting := Handle;
    end;

    procedure SetHandleBatchErrorReset()
    begin
        _HandleBatchErrorReset := true;
    end;

    procedure FailBeforePost(EcomId: Guid; Marker: Text)
    begin
        AddTarget(EcomId);
        _FailBeforePostId := EcomId;
        _FailBeforePostMarker := Marker;
    end;

    procedure FailAfterFinalize(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _FailAfterFinalizeId := EcomId;
    end;

    procedure FailAfterFinalizeSilently(EcomId: Guid)
    begin
        FailAfterFinalize(EcomId);
        _FailAfterFinalizeSilently := true;
    end;

    procedure FailAfterPostSalesDoc(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _FailAfterPostSalesDocId := EcomId;
    end;

    procedure FailAfterPrepare(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _FailAfterPrepareId := EcomId;
    end;

    procedure RejectPostingErrorWrite(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _RejectPostingErrorWriteId := EcomId;
    end;

    procedure LeaveStaleErrorDuringPost(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _StaleErrorDuringPostId := EcomId;
    end;

    procedure FailRecoveryStatusRefresh(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _FailRecoveryStatusRefreshId := EcomId;
    end;

    procedure GetRecoveryStatusRefreshFailures(): Integer
    begin
        exit(_RecoveryStatusRefreshFailures);
    end;

    procedure GetPostingErrorClears(): Integer
    begin
        exit(_PostingErrorClears);
    end;

    procedure FailStatusRefresh(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _FailStatusRefreshId := EcomId;
    end;

    procedure FailManualRelease(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _FailManualReleaseId := EcomId;
    end;

    procedure RejectPostingErrorClear(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _RejectPostingErrorClearId := EcomId;
    end;

    procedure LeaveStaleErrorBeforeConfirm(EcomId: Guid)
    begin
        AddTarget(EcomId);
        _StaleErrorBeforeConfirmId := EcomId;
    end;

    procedure GetShownErrors(): Text
    begin
        exit(_ShownErrors);
    end;

    procedure GetPostCalls(): Integer
    begin
        exit(_PostCalls);
    end;

    procedure GetStatusRefreshCalls(): Integer
    begin
        exit(_StatusRefreshCalls);
    end;

    procedure GetPostingErrorWrites(): Integer
    begin
        exit(_PostingErrorWrites);
    end;

    procedure GetReleaseFailures(): Integer
    begin
        exit(_ReleaseFailures);
    end;

    procedure MarkerAfterPrepare(): Text
    begin
        exit('MARKER-PREPARE failed after preparing virtual items');
    end;

    procedure MarkerAfterFinalize(): Text
    begin
        exit('MARKER-FINALIZE failed after finalize');
    end;

    procedure MarkerAfterPostSalesDoc(): Text
    begin
        exit('MARKER-AFTERPOST failed after posting');
    end;

    local procedure MarkerStaleError(): Text
    begin
        exit('MARKER-STALE trapped error during posting');
    end;

    procedure MarkerStatusRefresh(): Text
    begin
        exit('MARKER-REFRESH failed to update the Posting Status');
    end;

    local procedure MarkerRelease(): Text
    begin
        exit('MARKER-RELEASE failed to release');
    end;

    procedure MarkerRejectedWrite(): Text
    begin
        exit('MARKER-REJECTED posting error write');
    end;

    procedure MarkerRejectedClear(): Text
    begin
        exit('MARKER-REJECTED-CLEAR posting error clear');
    end;
}
