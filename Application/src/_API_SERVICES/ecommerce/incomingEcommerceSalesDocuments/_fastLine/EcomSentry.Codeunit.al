codeunit 6184688 "NPR Ecom Sentry"
{
    Access = Internal;
    SingleInstance = true;
    InherentEntitlements = X;
    InherentPermissions = X;

    var
        _ClaimedKeys: Dictionary of [Text, Boolean];
        _DedupeFullWarningSent: Boolean;

    #region Events - processing
    internal procedure LogRunFailure(Stage: Text; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        LastErrorText: Text;
        ErrorCode: Text;
        ErrorCallStack: Text;
    begin
        LastErrorText := GetLastErrorText();
        ErrorCode := GetLastErrorCode();
        ErrorCallStack := GetLastErrorCallStack();
        if TryLogRunFailure(Stage, EcomSalesHeader, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogRunFailure(Stage: Text; EcomSalesHeader: Record "NPR Ecom Sales Header"; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
    begin
        if not ClaimOnce(BuildDedupeKey(Stage, RunFailureReasonTok(), EcomSalesHeader."Entry No.", ErrorCode)) then
            exit;

        AddHeaderTags(Tags, EcomSalesHeader);
        Tags.Set('error_code', ErrorCode);
        SendWarning(GetRunFailureTitle(Stage), Stage, RunFailureReasonTok(), Tags, ErrorCallStack);
    end;

    internal procedure LogRunFailure(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        LastErrorText: Text;
        ErrorCode: Text;
        ErrorCallStack: Text;
    begin
        LastErrorText := GetLastErrorText();
        ErrorCode := GetLastErrorCode();
        ErrorCallStack := GetLastErrorCallStack();
        if TryLogRunFailure(Stage, EcomSalesLine, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogRunFailure(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
    begin
        if not ClaimOnce(BuildDedupeKey(Stage, RunFailureReasonTok(), EcomSalesLine."Document Entry No.", ErrorCode)) then
            exit;

        AddLineTags(Tags, EcomSalesLine);
        Tags.Set('e-com.subtype', GetEnumValueName(EcomSalesLine.Subtype.Names(), EcomSalesLine.Subtype.Ordinals(), EcomSalesLine.Subtype.AsInteger()));
        Tags.Set('error_code', ErrorCode);
        SendWarning(GetRunFailureTitle(Stage), Stage, RunFailureReasonTok(), Tags, ErrorCallStack);
    end;

    local procedure GetRunFailureTitle(Stage: Text): Text
    var
        OrderTitleTok: Label 'E-com order run failed', Locked = true;
        VoucherTitleTok: Label 'E-com voucher run failed', Locked = true;
        MembershipTitleTok: Label 'E-com membership run failed', Locked = true;
        CouponTitleTok: Label 'E-com coupon run failed', Locked = true;
        TicketTitleTok: Label 'E-com ticket run failed', Locked = true;
        CaptureTitleTok: Label 'E-com payment capture run failed', Locked = true;
        PostRetryTitleTok: Label 'E-com posting retry run failed', Locked = true;
        OtherTitleTok: Label 'E-com run failed', Locked = true;
    begin
        case Stage of
            OrderProcessStage():
                exit(OrderTitleTok);
            VoucherProcessStage():
                exit(VoucherTitleTok);
            MembershipProcessStage():
                exit(MembershipTitleTok);
            CouponProcessStage():
                exit(CouponTitleTok);
            TicketProcessStage():
                exit(TicketTitleTok);
            CaptureProcessStage():
                exit(CaptureTitleTok);
            PostRetryStage():
                exit(PostRetryTitleTok);
        end;
        exit(OtherTitleTok);
    end;

    local procedure RunFailureReasonTok(): Text
    begin
        exit('run_failed');
    end;

    internal procedure JustGaveUp(RunSucceeded: Boolean; ShowError: Boolean; PrevStatusWasError: Boolean; NewStatusIsError: Boolean): Boolean
    begin
        if RunSucceeded or ShowError then
            exit(false);
        exit((not PrevStatusWasError) and NewStatusIsError);
    end;

    internal procedure LogGaveUp(Stage: Text; EcomSalesHeader: Record "NPR Ecom Sales Header"; Attempts: Integer; RetryLimit: Integer; ErrorCode: Text; ErrorCallStack: Text)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogGaveUp(Stage, EcomSalesHeader, Attempts, RetryLimit, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogGaveUp(Stage: Text; EcomSalesHeader: Record "NPR Ecom Sales Header"; Attempts: Integer; RetryLimit: Integer; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
    begin
        AddHeaderTags(Tags, EcomSalesHeader);
        AddGaveUpTags(Tags, Attempts, RetryLimit, ErrorCode);
        SendWarning(GetGaveUpTitle(Stage), Stage, GaveUpReasonTok(), Tags, ErrorCallStack);
    end;

    internal procedure LogGaveUp(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; Attempts: Integer; RetryLimit: Integer; ErrorCode: Text; ErrorCallStack: Text)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogGaveUp(Stage, EcomSalesLine, Attempts, RetryLimit, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogGaveUp(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; Attempts: Integer; RetryLimit: Integer; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
    begin
        AddLineTags(Tags, EcomSalesLine);
        Tags.Set('e-com.document_type', GetEnumValueName(EcomSalesLine."Document Type".Names(), EcomSalesLine."Document Type".Ordinals(), EcomSalesLine."Document Type".AsInteger()));
        Tags.Set('e-com.subtype', GetEnumValueName(EcomSalesLine.Subtype.Names(), EcomSalesLine.Subtype.Ordinals(), EcomSalesLine.Subtype.AsInteger()));
        AddGaveUpTags(Tags, Attempts, RetryLimit, ErrorCode);
        SendWarning(GetGaveUpTitle(Stage), Stage, GaveUpReasonTok(), Tags, ErrorCallStack);
    end;

    local procedure GetGaveUpTitle(Stage: Text): Text
    var
        OrderTitleTok: Label 'E-com order processing gave up after retries', Locked = true;
        VoucherTitleTok: Label 'E-com voucher creation gave up after retries', Locked = true;
        MembershipTitleTok: Label 'E-com membership creation gave up after retries', Locked = true;
        CouponTitleTok: Label 'E-com coupon creation gave up after retries', Locked = true;
        TicketTitleTok: Label 'E-com ticket creation gave up after retries', Locked = true;
        CaptureTitleTok: Label 'E-com payment capture gave up after retries', Locked = true;
        WalletTitleTok: Label 'E-com wallet creation gave up after retries', Locked = true;
        PostRetryTitleTok: Label 'E-com posting retry gave up after retries', Locked = true;
        OtherTitleTok: Label 'E-com processing gave up after retries', Locked = true;
    begin
        case Stage of
            OrderProcessStage():
                exit(OrderTitleTok);
            VoucherProcessStage():
                exit(VoucherTitleTok);
            MembershipProcessStage():
                exit(MembershipTitleTok);
            CouponProcessStage():
                exit(CouponTitleTok);
            TicketProcessStage():
                exit(TicketTitleTok);
            CaptureProcessStage():
                exit(CaptureTitleTok);
            WalletProcessStage():
                exit(WalletTitleTok);
            PostRetryStage():
                exit(PostRetryTitleTok);
        end;
        exit(OtherTitleTok);
    end;

    local procedure AddGaveUpTags(var Tags: Dictionary of [Text, Text]; Attempts: Integer; RetryLimit: Integer; ErrorCode: Text)
    begin
        Tags.Set('e-com.attempts', Format(Attempts, 0, 9));
        Tags.Set('e-com.retry_limit', Format(RetryLimit, 0, 9));
        Tags.Set('error_code', ErrorCode);
    end;

    local procedure GaveUpReasonTok(): Text
    begin
        exit('retries_exhausted');
    end;

    internal procedure LogStatusSaveFailure(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; ErrorCode: Text; ErrorCallStack: Text; ErrorTextInEnglish: Text; AttemptRecorded: Boolean)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogStatusSaveFailure(Stage, EcomSalesLine, ErrorCode, ErrorCallStack, ErrorTextInEnglish, AttemptRecorded) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogStatusSaveFailure(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; ErrorCode: Text; ErrorCallStack: Text; ErrorTextInEnglish: Text; AttemptRecorded: Boolean)
    var
        Tags: Dictionary of [Text, Text];
        StatusSaveFailedTitleTok: Label 'E-com status save failed', Locked = true;
        StatusSaveFailedReasonTok: Label 'status_save_failed', Locked = true;
    begin
        if not ClaimOnce(BuildDedupeKey(Stage, StatusSaveFailedReasonTok, EcomSalesLine."Document Entry No.", '')) then
            exit;

        AddLineTags(Tags, EcomSalesLine);
        Tags.Set('error_code', ErrorCode);
        // The failed save rolled back, so Sentry is the only place that keeps this text.
        Tags.Set('error_text', ErrorTextInEnglish);
        Tags.Set('e-com.attempt_recorded', Format(AttemptRecorded, 0, 9));
        SendWarning(StatusSaveFailedTitleTok, Stage, StatusSaveFailedReasonTok, Tags, ErrorCallStack);
    end;

    internal procedure LogLinkCountMismatch(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; LinkCount: Integer; ExpectedCount: Integer)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogLinkCountMismatch(Stage, EcomSalesLine, LinkCount, ExpectedCount) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogLinkCountMismatch(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; LinkCount: Integer; ExpectedCount: Integer)
    var
        Tags: Dictionary of [Text, Text];
        LinkCountMismatchTitleTok: Label 'E-com link count mismatch', Locked = true;
        LinkCountMismatchReasonTok: Label 'link_count_mismatch', Locked = true;
    begin
        if not ClaimOnce(BuildDedupeKey(Stage, LinkCountMismatchReasonTok, EcomSalesLine."Document Entry No.", '')) then
            exit;

        AddLineTags(Tags, EcomSalesLine);
        Tags.Set('e-com.link_count', Format(LinkCount, 0, 9));
        Tags.Set('e-com.expected_count', Format(ExpectedCount, 0, 9));
        SendWarning(LinkCountMismatchTitleTok, Stage, LinkCountMismatchReasonTok, Tags, '');
    end;
    #endregion

    #region Events - posting
    internal procedure LogPostingFailure(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; Outcome: Enum "NPR Ecom Post Outcome"; PostedNew: Boolean; PostRunSucceeded: Boolean; SalesOrderNotFound: Boolean; ErrorCode: Text; ErrorCallStack: Text)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogPostingFailure(EcomSalesHeader, SalesHeader, Outcome, PostedNew, PostRunSucceeded, SalesOrderNotFound, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogPostingFailure(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; Outcome: Enum "NPR Ecom Post Outcome"; PostedNew: Boolean; PostRunSucceeded: Boolean; SalesOrderNotFound: Boolean; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
        Reason: Text;
    begin
        Reason := GetPostingFailureReason(Outcome, PostRunSucceeded, SalesOrderNotFound);
        if Reason = '' then
            exit;
        if not ClaimOnce(BuildDedupeKey(PostingStage(), Reason, EcomSalesHeader."Entry No.", ErrorCode)) then
            exit;

        AddHeaderTags(Tags, EcomSalesHeader);
        Tags.Add('e-com.sales_order_no', SalesHeader."No.");
        Tags.Add('e-com.post_outcome', GetEnumValueName(Outcome.Names(), Outcome.Ordinals(), Outcome.AsInteger()));
        Tags.Set('error_code', ErrorCode);
        SendWarning(GetPostingFailureTitle(PostedNew), PostingStage(), Reason, Tags, ErrorCallStack);
    end;

    local procedure GetPostingFailureReason(Outcome: Enum "NPR Ecom Post Outcome"; PostRunSucceeded: Boolean; SalesOrderNotFound: Boolean): Text
    begin
        if not (Outcome in [Outcome::Failed, Outcome::FollowUpFailed, Outcome::PersistFailed]) then
            exit('');
        if not PostRunSucceeded then
            exit('post_prepare_failed');
        if SalesOrderNotFound then
            exit('');
        exit('sales_post_failed');
    end;

    local procedure GetPostingFailureTitle(PostedNew: Boolean): Text
    var
        PostingFailedTitleTok: Label 'E-com order created but its automatic posting failed', Locked = true;
        FollowUpFailedTitleTok: Label 'E-com order posted, but a step after posting failed', Locked = true;
    begin
        if PostedNew then
            exit(FollowUpFailedTitleTok);
        exit(PostingFailedTitleTok);
    end;

    internal procedure LogPostingPersistenceFailure(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        PersistFailedTitleTok: Label 'E-com posting error could not be saved', Locked = true;
        PersistFailedReasonTok: Label 'persist_failed', Locked = true;
    begin
        LogPostingMaintenanceFailure(EcomSalesHeader, SalesHeader, PersistFailedTitleTok, PersistFailedReasonTok);
    end;

    internal procedure LogPostingPersistenceSkipped(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        PersistSkippedTitleTok: Label 'E-com posting error was not saved because the caller had an open write transaction', Locked = true;
        PersistSkippedReasonTok: Label 'persist_skipped', Locked = true;
    begin
        LogPostingMaintenanceFailure(EcomSalesHeader, SalesHeader, PersistSkippedTitleTok, PersistSkippedReasonTok);
    end;

    internal procedure LogPostingStatusRefreshFailure(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        RefreshFailedTitleTok: Label 'E-com posting status could not be updated', Locked = true;
        RefreshFailedReasonTok: Label 'status_refresh_failed', Locked = true;
    begin
        LogPostingMaintenanceFailure(EcomSalesHeader, SalesHeader, RefreshFailedTitleTok, RefreshFailedReasonTok);
    end;

    local procedure LogPostingMaintenanceFailure(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; Title: Text; Reason: Text)
    var
        LastErrorText: Text;
        ErrorCode: Text;
        ErrorCallStack: Text;
    begin
        LastErrorText := GetLastErrorText();
        ErrorCode := GetLastErrorCode();
        ErrorCallStack := GetLastErrorCallStack();
        if TryLogPostingMaintenanceFailure(EcomSalesHeader, SalesHeader, Title, Reason, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogPostingMaintenanceFailure(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; Title: Text; Reason: Text; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
    begin
        if not ClaimOnce(BuildDedupeKey(PostingStage(), Reason, EcomSalesHeader."Entry No.", ErrorCode)) then
            exit;

        AddHeaderTags(Tags, EcomSalesHeader);
        Tags.Add('e-com.sales_order_no', SalesHeader."No.");
        Tags.Set('error_code', ErrorCode);
        SendWarning(Title, PostingStage(), Reason, Tags, ErrorCallStack);
    end;
    #endregion

    #region Events - capture
    internal procedure LogCaptureRetriesSpent(EcomSalesHeader: Record "NPR Ecom Sales Header"; Success: Boolean; UpdateRetryCount: Boolean; MaxCaptureRetryCount: Integer)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogCaptureRetriesSpent(EcomSalesHeader, Success, UpdateRetryCount, MaxCaptureRetryCount) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogCaptureRetriesSpent(EcomSalesHeader: Record "NPR Ecom Sales Header"; Success: Boolean; UpdateRetryCount: Boolean; MaxCaptureRetryCount: Integer)
    var
        Tags: Dictionary of [Text, Text];
        TitleTok: Label 'E-com capture stopped with virtual items not fully captured', Locked = true;
        ReasonTok: Label 'retries_spent', Locked = true;
    begin
        if not IsCaptureRetryBudgetSpent(Success, UpdateRetryCount, EcomSalesHeader."Capture Processing Status", EcomSalesHeader."Capture Retry Count", MaxCaptureRetryCount) then
            exit;
        if not ClaimOnce(StrSubstNo('%1|%2|%3', CaptureProcessStage(), ReasonTok, Format(EcomSalesHeader.SystemId, 0, 4))) then
            exit;

        Tags.Add('e-com.external_no', EcomSalesHeader."External No.");
        Tags.Add('e-com.sales_header_system_id', Format(EcomSalesHeader.SystemId, 0, 4).ToLower());
        Tags.Add('e-com.capture_retry_count', Format(EcomSalesHeader."Capture Retry Count", 0, 9));
        Tags.Add('e-com.max_capture_retry_count', Format(MaxCaptureRetryCount, 0, 9));
        AddSourceTags(Tags, EcomSalesHeader);
        SendWarning(TitleTok, CaptureProcessStage(), ReasonTok, Tags, '');
    end;

    local procedure IsCaptureRetryBudgetSpent(Success: Boolean; UpdateRetryCount: Boolean; CaptureStatus: Enum "NPR Ecom Capture Status"; RetryCount: Integer; MaxRetryCount: Integer): Boolean
    var
        FirstSkippedRetryCount: BigInteger;
    begin
        if not (Success and UpdateRetryCount) then
            exit(false);
        FirstSkippedRetryCount := MaxRetryCount;
        FirstSkippedRetryCount += 1;
        exit((CaptureStatus = CaptureStatus::"Partially Processed") and (RetryCount = FirstSkippedRetryCount));
    end;
    #endregion

    #region Events - notification
    internal procedure LogOrderConfirmationFailure(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogOrderConfirmationFailure(EcomSalesHeader) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogOrderConfirmationFailure(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        ErrorHandling: Codeunit "NPR Sentry Error Handling";
        Tags: Dictionary of [Text, Text];
        CallStack: Text;
        ErrorCode: Text;
        StageTok: Label 'salesdoc.confirmation', Locked = true;
        FailedTok: Label 'E-com order confirmation could not be queued', Locked = true;
        BugTok: Label 'E-com order confirmation could not be queued. This is a programming bug.', Locked = true;
    begin
        CallStack := GetLastErrorCallStack();
        ErrorCode := GetLastErrorCode();
        AddSourceTags(Tags, EcomSalesHeader);
        Tags.Add('e-com.entry_no', Format(EcomSalesHeader."Entry No.", 0, 9));
        Tags.Add('error_code', ErrorCode);
        if (ErrorCode <> 'Dialog') and ErrorHandling.IsLastErrorAProgrammingBug() then
            SendWarning(BugTok, StageTok, 'platform_bug', Tags, CallStack)
        else
            SendWarning(FailedTok, StageTok, 'notification_failed', Tags, CallStack);
    end;

    internal procedure LogNotificationSendExhausted(DigitalNotifEntry: Record "NPR Digital Notification Entry"; MaxAttempts: Integer; ErrorCode: Text; ErrorCallStack: Text)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogNotificationSendExhausted(DigitalNotifEntry, MaxAttempts, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogNotificationSendExhausted(DigitalNotifEntry: Record "NPR Digital Notification Entry"; MaxAttempts: Integer; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
        SendExhaustedTxt: Label 'E-com notification not sent after the last attempt', Locked = true;
    begin
        if not ClaimOnce(StrSubstNo('notification.send|%1|%2', DigitalNotifEntry."Entry No.", ErrorCode)) then
            exit;

        Tags.Add('e-com.notification.entry_no', Format(DigitalNotifEntry."Entry No.", 0, 9));
        Tags.Add('e-com.notification.type', Format(DigitalNotifEntry."Notification Type".AsInteger(), 0, 9));
        Tags.Add('e-com.notification.template_id', DigitalNotifEntry."Email Template Id");
        Tags.Add('e-com.notification.attempt_count', Format(DigitalNotifEntry."Attempt Count", 0, 9));
        Tags.Add('e-com.notification.max_attempts', Format(MaxAttempts, 0, 9));
        Tags.Add('e-com.sales_header_system_id', Format(DigitalNotifEntry."Source Document Id", 0, 4).ToLower());
        if DigitalNotifEntry."Shopify Order ID" <> '' then
            Tags.Add('e-com.external_no', DigitalNotifEntry."Shopify Order ID")
        else
            Tags.Add('e-com.external_no', DigitalNotifEntry."External Order No.");
        Tags.Add('e-com.bucket_id', Format(DigitalNotifEntry."Bucket Id", 0, 9));
        Tags.Add('error_code', ErrorCode);
        AddSourceTagsBySystemId(Tags, DigitalNotifEntry."Source Document Id");
        SendWarning(SendExhaustedTxt, NotificationSendStage(), 'send_attempts_exhausted', Tags, ErrorCallStack);
    end;
    #endregion

    #region Events - payment
    internal procedure LogPaymentCaptureFailed(PaymentLine: Record "NPR Magento Payment Line"; ErrorCode: Text; ErrorCallStack: Text)
    var
        CaptureFailedTxt: Label 'E-com payment capture failed', Locked = true;
    begin
        LogPaymentOperationFailed(PaymentCaptureStage(), CaptureFailedTxt, PaymentLine, ErrorCode, ErrorCallStack);
    end;

    internal procedure LogPaymentRefundFailed(PaymentLine: Record "NPR Magento Payment Line"; ErrorCode: Text; ErrorCallStack: Text)
    var
        RefundFailedTxt: Label 'E-com payment refund failed', Locked = true;
    begin
        LogPaymentOperationFailed(PaymentRefundStage(), RefundFailedTxt, PaymentLine, ErrorCode, ErrorCallStack);
    end;

    internal procedure LogPaymentCancelFailed(PaymentLine: Record "NPR Magento Payment Line"; ErrorCode: Text; ErrorCallStack: Text)
    var
        CancelFailedTxt: Label 'E-com payment cancel failed', Locked = true;
    begin
        LogPaymentOperationFailed(PaymentCancelStage(), CancelFailedTxt, PaymentLine, ErrorCode, ErrorCallStack);
    end;

    local procedure LogPaymentOperationFailed(Stage: Text; Title: Text; PaymentLine: Record "NPR Magento Payment Line"; ErrorCode: Text; ErrorCallStack: Text)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogPaymentOperationFailed(Stage, Title, PaymentLine, ErrorCode, ErrorCallStack) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogPaymentOperationFailed(Stage: Text; Title: Text; PaymentLine: Record "NPR Magento Payment Line"; ErrorCode: Text; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
    begin
        if not IsEcomPaymentLine(PaymentLine) then
            exit;

        if not ClaimOnce(GetPaymentWarningDedupeKey(Stage, PaymentLine, ErrorCode)) then
            exit;

        Tags.Add('e-com.payment.gateway', PaymentLine."Payment Gateway Code");
        Tags.Add('e-com.payment.document_table', Format(PaymentLine."Document Table No.", 0, 9));
        Tags.Add('e-com.payment.document_type', Format(PaymentLine."Document Type".AsInteger(), 0, 9));
        Tags.Add('e-com.payment.document_no', PaymentLine."Document No.");
        Tags.Add('e-com.payment.line_no', Format(PaymentLine."Line No.", 0, 9));
        Tags.Add('e-com.sales_header_system_id', Format(PaymentLine."NPR Inc Ecom Sale Id", 0, 4).ToLower());
        Tags.Add('error_code', ErrorCode);
        if not IsNullGuid(PaymentLine."NPR Inc Ecom Sale Id") then
            AddSourceTagsBySystemId(Tags, PaymentLine."NPR Inc Ecom Sale Id")
        else
            AddSourceTagsByPaymentLineId(Tags, PaymentLine."NPR Inc Ecom Sales Pmt Line Id");
        SendWarning(Title, Stage, 'psp_operation_failed', Tags, ErrorCallStack);
    end;

    local procedure IsEcomPaymentLine(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    begin
        exit((not IsNullGuid(PaymentLine."NPR Inc Ecom Sale Id")) or (not IsNullGuid(PaymentLine."NPR Inc Ecom Sales Pmt Line Id")));
    end;

    local procedure GetPaymentWarningDedupeKey(Stage: Text; PaymentLine: Record "NPR Magento Payment Line"; ErrorCode: Text): Text
    begin
        exit(StrSubstNo('%1|%2|%3|%4|%5|%6', Stage, PaymentLine."Document Table No.", PaymentLine."Document Type".AsInteger(), PaymentLine."Document No.", PaymentLine."Payment Gateway Code", ErrorCode));
    end;
    #endregion

    #region Events - billing
    internal procedure LogBillingError(ErrorText: Text; StoreCode: Code[20]; ExternalNo: Code[20]; ReceivedDate: Date; ErrorCallStack: Text)
    var
        Sentry: Codeunit "NPR Sentry";
        OwnsTransaction: Boolean;
        TransactionNameTok: Label 'Ecommerce Billing Registration: %1', Locked = true;
    begin
        OwnsTransaction := not Sentry.HasActiveTransaction();
        if OwnsTransaction then begin
            Sentry.InitScopeAndTransaction(StrSubstNo(TransactionNameTok, ExternalNo), 'bc.e-com.billing.register');
            Sentry.AddTransactionTag('e-com.store_code', StoreCode);
            Sentry.AddTransactionTag('e-com.external_no', ExternalNo);
            if ReceivedDate <> 0D then
                Sentry.AddTransactionTag('e-com.received_date', Format(ReceivedDate, 0, 9));
        end;
        Sentry.AddError(ErrorText, ErrorCallStack, ForStage(BillingRegisterStage(), Enum::"NPR Ecom Sales Doc Source"::Entria, StoreCode));

        if OwnsTransaction then
            Sentry.FinalizeScope();
    end;
    #endregion

    #region Events - Entria import
    internal procedure LogEntriaCursorReset(StoreCode: Code[20]; ErrorCallStack: Text)
    var
        Tags: Dictionary of [Text, Text];
        CursorResetTitleTxt: Label 'Entria order cursor reset', Locked = true;
        CursorResetNameTxt: Label 'Entria order cursor reset: %1', Comment = '%1 - store code', Locked = true;
    begin
        Tags.Add('entria.store_code', StoreCode);
        Tags.Add('http.status_code', '400');
        AddSourceTags(Tags, Enum::"NPR Ecom Sales Doc Source"::Entria, StoreCode);
        SendWarning(CursorResetTitleTxt, EntriaImportStage(), 'cursor_reset', Tags, ErrorCallStack, StrSubstNo(CursorResetNameTxt, StoreCode), EntriaImportErrorOperationTok(), true);
    end;

    internal procedure LogEntriaListFetchFailed(StoreCode: Code[20]; ErrorCode: Text; ErrorCallStack: Text; HttpStatus: Text; ErrorText: Text; IsPlatformBug: Boolean)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogEntriaListFetchFailed(StoreCode, ErrorCode, ErrorCallStack, HttpStatus, ErrorText, IsPlatformBug) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogEntriaListFetchFailed(StoreCode: Code[20]; ErrorCode: Text; ErrorCallStack: Text; HttpStatus: Text; ErrorText: Text; IsPlatformBug: Boolean)
    begin
        SendEntriaImportFailure(StoreCode, '', '', ErrorCode, ErrorCallStack, HttpStatus, ErrorText, IsPlatformBug);
    end;

    internal procedure LogEntriaOrderImportFailed(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text[100]; ErrorCode: Text; ErrorCallStack: Text; HttpStatus: Text; IsPlatformBug: Boolean)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogEntriaOrderImportFailed(StoreCode, DocumentNo, MedusaOrderId, ErrorCode, ErrorCallStack, HttpStatus, IsPlatformBug) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogEntriaOrderImportFailed(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text[100]; ErrorCode: Text; ErrorCallStack: Text; HttpStatus: Text; IsPlatformBug: Boolean)
    begin
        if not ClaimOnce(StrSubstNo('entria.import|%1|%2|%3|%4', EntriaOrderImportFailedReasonTok(), StoreCode, MedusaOrderId, ErrorCode)) then
            exit;
        SendEntriaImportFailure(StoreCode, DocumentNo, MedusaOrderId, ErrorCode, ErrorCallStack, HttpStatus, '', IsPlatformBug);
    end;

    internal procedure LogEntriaOrderKeepsFailing(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text[100]; RetryCountBeforeReArm: Integer; ReArms: Integer; FailingSince: DateTime)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogEntriaOrderKeepsFailing(StoreCode, DocumentNo, MedusaOrderId, RetryCountBeforeReArm, ReArms, FailingSince) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogEntriaOrderKeepsFailing(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text[100]; RetryCountBeforeReArm: Integer; ReArms: Integer; FailingSince: DateTime)
    var
        Tags: Dictionary of [Text, Text];
        KeepsFailingTitleTxt: Label 'E-com Entria order keeps failing without reaching the retry limit', Locked = true;
    begin
        if not ClaimOnce(StrSubstNo('entria.import|order_keeps_failing|%1|%2', StoreCode, MedusaOrderId)) then
            exit;

        Tags.Add('entria.store_code', StoreCode);
        Tags.Add('entria.order_id', MedusaOrderId);
        Tags.Add('e-com.external_no', DocumentNo);
        Tags.Add('entria.retry_count', Format(RetryCountBeforeReArm, 0, 9));
        Tags.Add('entria.re_arm_count', Format(ReArms, 0, 9));
        Tags.Add('entria.failing_since', Format(FailingSince, 0, 9));
        SendEntriaImportWarning(KeepsFailingTitleTxt, 'order_keeps_failing', StoreCode, Tags, '');
    end;

    internal procedure LogEntriaDuplicateDisplayId(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text; ExistingOrderId: Text)
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryLogEntriaDuplicateDisplayId(StoreCode, DocumentNo, MedusaOrderId, ExistingOrderId) then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryLogEntriaDuplicateDisplayId(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text; ExistingOrderId: Text)
    var
        Tags: Dictionary of [Text, Text];
        DuplicateTitleTxt: Label 'E-com Entria order skipped because its display id belongs to another imported order', Locked = true;
    begin
        if not ClaimOnce(StrSubstNo('entria.import|duplicate_display_id|%1|%2|%3', StoreCode, DocumentNo, MedusaOrderId)) then
            exit;

        Tags.Add('entria.store_code', StoreCode);
        Tags.Add('entria.order_id', MedusaOrderId);
        Tags.Add('entria.existing_order_id', ExistingOrderId);
        Tags.Add('e-com.external_no', DocumentNo);
        SendEntriaImportWarning(DuplicateTitleTxt, 'duplicate_display_id', StoreCode, Tags, '');
    end;

    local procedure SendEntriaImportFailure(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text; ErrorCode: Text; ErrorCallStack: Text; HttpStatus: Text; ErrorText: Text; IsPlatformBug: Boolean)
    begin
        if IsPlatformBug then
            SendEntriaPlatformBug(StoreCode, DocumentNo, MedusaOrderId, ErrorCode, ErrorCallStack)
        else
            SendEntriaImportFailedWarning(StoreCode, DocumentNo, MedusaOrderId, ErrorCode, ErrorCallStack, HttpStatus, ErrorText);
    end;

    local procedure SendEntriaPlatformBug(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text; ErrorCode: Text; ErrorCallStack: Text)
    var
        Sentry: Codeunit "NPR Sentry";
        Tags: Dictionary of [Text, Text];
        ErrorTags: Dictionary of [Text, Text];
        TagKey: Text;
        PlatformBugTxt: Label 'Entria order import failed with a platform error. This is a programming bug.', Locked = true;
    begin
        BuildEntriaFailureTags(StoreCode, DocumentNo, MedusaOrderId, ErrorCode, '', '', GetFirstNonGenericFrame(ErrorCallStack), Tags);
        AddSourceTags(Tags, Enum::"NPR Ecom Sales Doc Source"::Entria, StoreCode);
        ErrorTags := ForStage(EntriaImportStage(), Enum::"NPR Ecom Sales Doc Source"::Entria, StoreCode);
        ErrorTags.Set(ReasonTagTok(), 'platform_bug');
        Sentry.InitScopeAndTransaction(GetEntriaImportTransactionName(StoreCode, DocumentNo, MedusaOrderId), EntriaImportErrorOperationTok());
        Sentry.AddError(PlatformBugTxt, BuildWarningCallStack(EntriaImportStage(), 'platform_bug', ErrorCallStack), ErrorTags);
        foreach TagKey in Tags.Keys() do
            Sentry.AddTransactionTag(TagKey, Tags.Get(TagKey));
        Sentry.FinalizeScope();
    end;

    local procedure SendEntriaImportFailedWarning(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text; ErrorCode: Text; ErrorCallStack: Text; HttpStatus: Text; ErrorText: Text)
    var
        Tags: Dictionary of [Text, Text];
        Title: Text;
        Reason: Text;
        OrderImportFailedTitleTxt: Label 'E-com Entria order import failed; the error text is on the order import failure in Business Central', Locked = true;
        ListFetchFailedTitleTxt: Label 'E-com Entria order list fetch failed', Locked = true;
    begin
        BuildEntriaFailureTags(StoreCode, DocumentNo, MedusaOrderId, ErrorCode, HttpStatus, ErrorText, GetFirstNonGenericFrame(ErrorCallStack), Tags);
        AddSourceTags(Tags, Enum::"NPR Ecom Sales Doc Source"::Entria, StoreCode);

        if MedusaOrderId <> '' then begin
            Title := OrderImportFailedTitleTxt;
            Reason := EntriaOrderImportFailedReasonTok();
        end else begin
            Title := ListFetchFailedTitleTxt;
            Reason := 'list_fetch_failed';
        end;
        SendWarning(Title, EntriaImportStage(), Reason, Tags, ErrorCallStack, GetEntriaImportTransactionName(StoreCode, DocumentNo, MedusaOrderId), EntriaImportErrorOperationTok(), true);
    end;

    local procedure GetEntriaImportTransactionName(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text): Text
    var
        OrderRef: Text;
        OrderImportFailedNameTok: Label 'Entria Order import failed: %1', Locked = true;
        ListFetchFailedNameTok: Label 'Entria Order list fetch failed: %1', Locked = true;
    begin
        OrderRef := DocumentNo;
        if OrderRef = '' then
            OrderRef := MedusaOrderId;
        if OrderRef <> '' then
            exit(StrSubstNo(OrderImportFailedNameTok, OrderRef));
        exit(StrSubstNo(ListFetchFailedNameTok, StoreCode));
    end;

    local procedure EntriaImportErrorOperationTok(): Text
    begin
        exit('bc.entria.order.import.error');
    end;

    local procedure SendEntriaImportWarning(Title: Text; Reason: Text; StoreCode: Code[20]; Tags: Dictionary of [Text, Text]; ErrorCallStack: Text)
    begin
        AddSourceTags(Tags, Enum::"NPR Ecom Sales Doc Source"::Entria, StoreCode);
        SendWarning(Title, EntriaImportStage(), Reason, Tags, ErrorCallStack);
    end;

    local procedure EntriaOrderImportFailedReasonTok(): Text
    begin
        exit('order_import_failed');
    end;

    local procedure GetFirstNonGenericFrame(ErrorCallStack: Text): Text
    var
        Frames: List of [Text];
        Frame: Text;
    begin
        if ErrorCallStack = '' then
            exit('');
        Frames := ErrorCallStack.Split('\');
        foreach Frame in Frames do
            if Frame.StartsWith('"NPR ') and not Frame.StartsWith('"NPR Json Helper"') then
                exit(CleanErrorFrame(Frame));
        exit(CleanErrorFrame(Frames.Get(1)));
    end;

    local procedure BuildEntriaFailureTags(StoreCode: Code[20]; DocumentNo: Code[20]; MedusaOrderId: Text; ErrorCode: Text; HttpStatus: Text; ErrorText: Text; ErrorFrame: Text; var Tags: Dictionary of [Text, Text])
    begin
        Clear(Tags);
        Tags.Add('entria.store_code', StoreCode);
        if MedusaOrderId <> '' then
            Tags.Add('entria.order_id', MedusaOrderId);
        Tags.Add('entria.error_code', ErrorCode);
        if ErrorCode.StartsWith('HttpRequest:') and (ErrorText <> '') then
            Tags.Add('entria.error', CleanMessageValue(ErrorText));
        if HttpStatus <> '' then
            Tags.Add('http.status_code', HttpStatus);
        if ErrorFrame <> '' then
            Tags.Add('entria.error_frame', ErrorFrame);
        if DocumentNo <> '' then
            Tags.Add('e-com.external_no', DocumentNo);
    end;
    #endregion

    internal procedure LogShopifyJobFailure(Stage: Text; FailureReason: Text; StoreCode: Code[20]; DocType: Enum "NPR SpfyEventLogDocType")
    var
        Sentry: Codeunit "NPR Sentry";
        ErrorHandling: Codeunit "NPR Sentry Error Handling";
        Tags: Dictionary of [Text, Text];
        ErrorCode: Text;
        CallStack: Text;
        HttpStatus: Text;
        RequestFailedTok: Label 'E-com Shopify request failed', Locked = true;
        BugTok: Label 'Shopify document operation failed. This is a programming bug.', Locked = true;
    begin
        ErrorCode := GetLastErrorCode();
        CallStack := GetLastErrorCallStack();
        AddSourceTags(Tags, Enum::"NPR Ecom Sales Doc Source"::Shopify, StoreCode);
        Tags.Add('e-com.document_type', GetEnumValueName(DocType.Names(), DocType.Ordinals(), DocType.AsInteger()));
        // The item resolver raises its own Dialog when an extension returns a missing item or variant.
        if (ErrorCode = 'Dialog') and not CallStack.StartsWith('"NPR Spfy Item Mgt."(CodeUnit 6184812).ResolveUnknownItem ') then begin
            // Sales-Post already reported its failure before this Shopify rethrow.
            if CallStack.StartsWith('"NPR Spfy Ecom Sales Doc Import"(CodeUnit 6248587).PostAndDeleteDocument ') then
                exit;
            HttpStatus := ShopifyFailureStatus(GetLastErrorText());
            if HttpStatus = '' then
                exit;
            Tags.Add('http.status_code', HttpStatus);
            Sentry.AddTransactionTag('http.status_code', HttpStatus);
        end;
        if (HttpStatus <> '') or ErrorCode.StartsWith('HttpRequest:') then begin
            SendWarning(RequestFailedTok, Stage, FailureReason, Tags, CallStack);
            exit;
        end;
        if not ErrorHandling.IsLastErrorAProgrammingBug() then
            exit;

        Tags.Set(StageTagTok(), Stage);
        Tags.Set(ReasonTagTok(), 'platform_bug');
        Tags.Set('error_code', ErrorCode);
        Sentry.AddError(BugTok, BuildWarningCallStack(Stage, 'platform_bug', CallStack), Tags);
    end;

    local procedure ShopifyFailureStatus(ErrorText: Text): Text
    var
        Status: Text;
    begin
        // FailedResponseText formats a failed response as "status: reason\body".
        if (CopyStr(ErrorText, 4, 2) <> ': ') or not ErrorText.Contains('\') then
            exit('');
        Status := CopyStr(ErrorText, 1, 3);
        if (DelChr(Status, '=', '0123456789') = '') and (Status >= '400') and (Status <= '599') then
            exit(Status);
    end;

    #region Events - app-set watch
    internal procedure LogAppSetChanged(ChangeDetail: Text)
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        Sentry.InitScopeAndTransaction('E-com App Set Watch', 'bc.e-com.appsetwatch');
        Sentry.AddTransactionTag('appSetChanged', 'E-com job queues detected changes while this background session was running.');
        Sentry.AddTransactionTag('appChange', CopyStr(ChangeDetail, 1, 200));
        Sentry.FinalizeScope();
    end;

    internal procedure LogAppSetReadFailed(BaselineTaken: Boolean)
    var
        Sentry: Codeunit "NPR Sentry";
        ReadFailedBeforeBaselineErrLbl: Label 'The ecommerce job queues cannot read NAV App Installed App, and this session never established a baseline, so it cannot tell whether an extension changed under it. It stops instead of processing records against an app set it cannot verify. Symptom to expect: the loops process nothing and the job queues retry on their next scheduled run until the read succeeds again. Cause: %1. This is a programming bug.', Locked = true;
        ReadFailedAfterBaselineErrLbl: Label 'The ecommerce job queues can no longer read NAV App Installed App, so this session cannot tell whether an extension changed under the baseline it holds. It stops instead of processing further records against an app set it can no longer verify. Symptom to expect: the loops process nothing and the job queues retry on their next scheduled run until the read succeeds again. Cause: %1. This is a programming bug.', Locked = true;
        ErrorText: Text;
        ErrorCallStack: Text;
        MessageTxt: Text;
    begin
        Sentry.GetLastErrorInEnglish(ErrorText, ErrorCallStack);

        if BaselineTaken then
            MessageTxt := StrSubstNo(ReadFailedAfterBaselineErrLbl, ErrorText)
        else
            MessageTxt := StrSubstNo(ReadFailedBeforeBaselineErrLbl, ErrorText);

        Sentry.InitScopeAndTransaction('E-com App Set Watch', 'bc.e-com.appsetwatch');
        Sentry.AddError(MessageTxt, ErrorCallStack);
        Sentry.FinalizeScope();
    end;
    #endregion

    #region API request tracing
    internal procedure LogApiRoute(RoutedTo: Text; HeaderState: Text; RequestedDateText: Text)
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        Sentry.AddTransactionTag('bc.ecom-api.route', RoutedTo);
        Sentry.AddTransactionTag('bc.ecom-api.headerState', HeaderState);
        Sentry.AddTransactionData('bc.ecom-api.requestedDate', RequestedDateText);
    end;
    #endregion

    #region Stage tracing
    internal procedure BeginStage(Stage: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SentrySpan: Codeunit "NPR Sentry Span") OwnsTransaction: Boolean
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        OwnsTransaction := not Sentry.HasActiveTransaction();
        if OwnsTransaction then begin
            Sentry.InitScopeAndTransaction(GetStageTransactionName(Stage), 'bc.e-com.' + Stage);
            Sentry.AddTransactionTag('e-com.external_no', EcomSalesHeader."External No.");
        end;
        Sentry.StartSpan(SentrySpan, 'bc.e-com.' + Stage);
    end;

    internal procedure BeginStage(Stage: Text; EcomSalesLine: Record "NPR Ecom Sales Line"; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SentrySpan: Codeunit "NPR Sentry Span") OwnsTransaction: Boolean
    var
        Sentry: Codeunit "NPR Sentry";
        HeaderFound: Boolean;
    begin
        HeaderFound := FindHeaderForTags(EcomSalesLine."Document Entry No.", EcomSalesHeader);
        OwnsTransaction := not Sentry.HasActiveTransaction();
        if OwnsTransaction then begin
            Sentry.InitScopeAndTransaction(GetStageTransactionName(Stage), 'bc.e-com.' + Stage);
            if HeaderFound then
                Sentry.AddTransactionTag('e-com.external_no', EcomSalesHeader."External No.");
        end;
        Sentry.StartSpan(SentrySpan, 'bc.e-com.' + Stage);
    end;

    internal procedure ReportStageBug(Stage: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        Sentry.AddLastErrorIfProgrammingBug(ForStage(Stage, EcomSalesHeader));
    end;

    internal procedure EndStage(OwnsTransaction: Boolean; var SentrySpan: Codeunit "NPR Sentry Span")
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        SentrySpan.Finish();
        if OwnsTransaction then
            Sentry.FinalizeScope();
    end;

    internal procedure StartMembershipOperationSpan(var SentrySpan: Codeunit "NPR Sentry Span"; OperationName: Text)
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        Sentry.StartSpan(SentrySpan, 'bc.e-com.' + MembershipProcessStage() + '.' + OperationName);
    end;

    local procedure GetStageTransactionName(Stage: Text): Text
    var
        OrderTransactionTok: Label 'E-com Sales Document Process', Locked = true;
        CaptureTransactionTok: Label 'E-com Sales Document Capture Process', Locked = true;
        TicketTransactionTok: Label 'E-com Ticket Process', Locked = true;
        VoucherTransactionTok: Label 'E-com Voucher Process', Locked = true;
        MembershipTransactionTok: Label 'E-com Membership Process', Locked = true;
        CouponTransactionTok: Label 'E-com Coupon Process', Locked = true;
        WalletTransactionTok: Label 'E-com Wallet Process', Locked = true;
    begin
        case Stage of
            OrderProcessStage():
                exit(OrderTransactionTok);
            CaptureProcessStage():
                exit(CaptureTransactionTok);
            TicketProcessStage():
                exit(TicketTransactionTok);
            VoucherProcessStage():
                exit(VoucherTransactionTok);
            MembershipProcessStage():
                exit(MembershipTransactionTok);
            CouponProcessStage():
                exit(CouponTransactionTok);
            WalletProcessStage():
                exit(WalletTransactionTok);
        end;
        exit(Stage);
    end;
    #endregion

    #region Stage names
    internal procedure OrderProcessStage(): Text
    begin
        exit('salesdoc.process');
    end;

    internal procedure VoucherProcessStage(): Text
    begin
        exit('voucher.process');
    end;

    internal procedure MembershipProcessStage(): Text
    begin
        exit('membership.process');
    end;

    internal procedure CouponProcessStage(): Text
    begin
        exit('coupon.process');
    end;

    internal procedure TicketProcessStage(): Text
    begin
        exit('ticket.process');
    end;

    internal procedure CaptureProcessStage(): Text
    begin
        exit('capture.process');
    end;

    internal procedure WalletProcessStage(): Text
    begin
        exit('wallet.process');
    end;

    internal procedure PostRetryStage(): Text
    begin
        exit('salesdoc.postretry');
    end;

    local procedure PostingStage(): Text
    begin
        exit('salesdoc.post');
    end;

    local procedure EntriaImportStage(): Text
    begin
        exit('entria.import');
    end;

    local procedure BillingRegisterStage(): Text
    begin
        exit('billing.register');
    end;

    local procedure NotificationSendStage(): Text
    begin
        exit('notification.send');
    end;

    local procedure PaymentCaptureStage(): Text
    begin
        exit('payment.capture');
    end;

    local procedure PaymentRefundStage(): Text
    begin
        exit('payment.refund');
    end;

    local procedure PaymentCancelStage(): Text
    begin
        exit('payment.cancel');
    end;

    local procedure DedupeStage(): Text
    begin
        exit('warning.dedupe');
    end;
    #endregion

    #region Tags
    local procedure SourceTagTok(): Text
    begin
        exit('e-com.source');
    end;

    local procedure StoreCodeTagTok(): Text
    begin
        exit('e-com.store_code');
    end;

    local procedure StageTagTok(): Text
    begin
        exit('e-com.stage');
    end;

    local procedure ReasonTagTok(): Text
    begin
        exit('e-com.reason');
    end;

    local procedure IsSentryTagKey(TagKey: Text): Boolean
    begin
        exit(TagKey in [SourceTagTok(), StoreCodeTagTok()]);
    end;

    local procedure AddSourceTags(var Tags: Dictionary of [Text, Text]; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        if EcomSalesHeader."Entry No." = 0 then
            exit;
        if not EcomSalesHeader.AreFieldsLoaded("Document Source", "Ecommerce Store Code") then
            exit;
        AddSourceTags(Tags, EcomSalesHeader."Document Source", EcomSalesHeader."Ecommerce Store Code");
    end;

    local procedure AddSourceTags(var Tags: Dictionary of [Text, Text]; DocumentSource: Enum "NPR Ecom Sales Doc Source"; StoreCode: Code[20])
    begin
        Tags.Set(SourceTagTok(), GetEnumValueName(DocumentSource.Names(), DocumentSource.Ordinals(), DocumentSource.AsInteger()));
        if StoreCode <> '' then
            Tags.Set(StoreCodeTagTok(), StoreCode);
    end;

    local procedure ForStage(Stage: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header") Tags: Dictionary of [Text, Text]
    begin
        AddSourceTags(Tags, EcomSalesHeader);
        Tags.Set(StageTagTok(), Stage);
    end;

    local procedure ForStage(Stage: Text; DocumentSource: Enum "NPR Ecom Sales Doc Source"; StoreCode: Code[20]) Tags: Dictionary of [Text, Text]
    begin
        AddSourceTags(Tags, DocumentSource, StoreCode);
        Tags.Set(StageTagTok(), Stage);
    end;

    local procedure AddSourceTagsByEntryNo(var Tags: Dictionary of [Text, Text]; EntryNo: BigInteger)
    begin
        if TryAddSourceTagsByEntryNo(Tags, EntryNo) then;
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'R')]
    local procedure TryAddSourceTagsByEntryNo(var Tags: Dictionary of [Text, Text]; EntryNo: BigInteger)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        if EntryNo = 0 then
            exit;
        EcomSalesHeader.ReadIsolation := IsolationLevel::ReadUncommitted;
        EcomSalesHeader.SetLoadFields("Document Source", "Ecommerce Store Code");
        if EcomSalesHeader.Get(EntryNo) then
            AddSourceTags(Tags, EcomSalesHeader);
    end;

    local procedure AddSourceTagsBySystemId(var Tags: Dictionary of [Text, Text]; HeaderSystemId: Guid)
    begin
        if TryAddSourceTagsBySystemId(Tags, HeaderSystemId) then;
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'R')]
    local procedure TryAddSourceTagsBySystemId(var Tags: Dictionary of [Text, Text]; HeaderSystemId: Guid)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        if IsNullGuid(HeaderSystemId) then
            exit;
        EcomSalesHeader.ReadIsolation := IsolationLevel::ReadUncommitted;
        EcomSalesHeader.SetLoadFields("Document Source", "Ecommerce Store Code");
        if EcomSalesHeader.GetBySystemId(HeaderSystemId) then
            AddSourceTags(Tags, EcomSalesHeader);
    end;

    local procedure AddSourceTagsByPaymentLineId(var Tags: Dictionary of [Text, Text]; PaymentLineSystemId: Guid)
    var
        EntryNo: BigInteger;
    begin
        if TryGetPaymentLineEntryNo(PaymentLineSystemId, EntryNo) then
            AddSourceTagsByEntryNo(Tags, EntryNo);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Pmt. Line", 'R')]
    local procedure TryGetPaymentLineEntryNo(PaymentLineSystemId: Guid; var EntryNo: BigInteger)
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
    begin
        EntryNo := 0;
        if IsNullGuid(PaymentLineSystemId) then
            exit;
        EcomSalesPmtLine.ReadIsolation := IsolationLevel::ReadUncommitted;
        EcomSalesPmtLine.SetLoadFields("Document Entry No.");
        if EcomSalesPmtLine.GetBySystemId(PaymentLineSystemId) then
            EntryNo := EcomSalesPmtLine."Document Entry No.";
    end;

    local procedure FindHeaderForTags(EntryNo: BigInteger; var EcomSalesHeader: Record "NPR Ecom Sales Header") Found: Boolean
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if not TryFindHeaderForTags(EntryNo, EcomSalesHeader, Found) then
            Found := false;
        if not Found then
            Clear(EcomSalesHeader);
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR Ecom Sales Header", 'R')]
    local procedure TryFindHeaderForTags(EntryNo: BigInteger; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var Found: Boolean)
    begin
        Found := false;
        if EntryNo = 0 then
            exit;
        EcomSalesHeader.ReadIsolation := IsolationLevel::ReadUncommitted;
        EcomSalesHeader.SetLoadFields("External No.", "Document Source", "Ecommerce Store Code");
        Found := EcomSalesHeader.Get(EntryNo);
    end;

    local procedure AddHeaderTags(var Tags: Dictionary of [Text, Text]; EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        Tags.Set('e-com.entry_no', Format(EcomSalesHeader."Entry No.", 0, 9));
        Tags.Set('e-com.external_no', EcomSalesHeader."External No.");
        Tags.Set('e-com.document_type', GetEnumValueName(EcomSalesHeader."Document Type".Names(), EcomSalesHeader."Document Type".Ordinals(), EcomSalesHeader."Document Type".AsInteger()));
        Tags.Set('e-com.bucket_id', Format(EcomSalesHeader."Bucket Id", 0, 9));
        AddSourceTags(Tags, EcomSalesHeader);
    end;

    local procedure AddLineTags(var Tags: Dictionary of [Text, Text]; EcomSalesLine: Record "NPR Ecom Sales Line")
    begin
        Tags.Set('e-com.entry_no', Format(EcomSalesLine."Document Entry No.", 0, 9));
        Tags.Set('e-com.external_no', EcomSalesLine."External Document No.");
        Tags.Set('e-com.line_no', Format(EcomSalesLine."Line No.", 0, 9));
        AddSourceTagsByEntryNo(Tags, EcomSalesLine."Document Entry No.");
    end;

    local procedure GetEnumValueName(Names: List of [Text]; Ordinals: List of [Integer]; Ordinal: Integer): Text
    var
        Index: Integer;
    begin
        Index := Ordinals.IndexOf(Ordinal);
        if Index = 0 then
            exit(Format(Ordinal, 0, 9));
        exit(Names.Get(Index));
    end;
    #endregion

    #region Sending and dedupe
    local procedure SendWarning(Title: Text; Stage: Text; Reason: Text; Tags: Dictionary of [Text, Text]; ErrorCallStack: Text)
    var
        TransactionNameTok: Label 'E-com warning', Locked = true;
        OperationTok: Label 'bc.e-com.warning', Locked = true;
    begin
        SendWarning(Title, Stage, Reason, Tags, ErrorCallStack, TransactionNameTok, OperationTok, false);
    end;

    local procedure SendWarning(Title: Text; Stage: Text; Reason: Text; Tags: Dictionary of [Text, Text]; ErrorCallStack: Text; TransactionName: Text; Operation: Text; ForceNewTransaction: Boolean)
    var
        LastErrorText: Text;
        StartedHere: Boolean;
    begin
        LastErrorText := GetLastErrorText();
        if not TrySendWarning(Title, Stage, Reason, Tags, ErrorCallStack, TransactionName, Operation, ForceNewTransaction, StartedHere) then
            if StartedHere then
                if TryFlushLeftoverTransaction() then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TrySendWarning(Title: Text; Stage: Text; Reason: Text; Tags: Dictionary of [Text, Text]; ErrorCallStack: Text; TransactionName: Text; Operation: Text; ForceNewTransaction: Boolean; var StartedHere: Boolean)
    var
        Sentry: Codeunit "NPR Sentry";
        SentryTags: Dictionary of [Text, Text];
        WarningText: Text;
        CallStack: Text;
        TagKey: Text;
        Handled: Boolean;
    begin
        WarningText := BuildWarningText(Title, Stage, Reason, Tags);
        CallStack := BuildWarningCallStack(Stage, Reason, ErrorCallStack);
        BuildSentryTags(Stage, Reason, Tags, SentryTags);
        OnBeforeSendEcomSentryWarning(WarningText, CallStack, Stage, Reason, Handled);
        if Handled then
            exit;
        if not ForceNewTransaction then
            if Sentry.HasActiveTransaction() then begin
                Sentry.AddError(WarningText, CallStack, SentryTags);
                exit;
            end;
        StartedHere := true;
        Sentry.InitScopeAndTransaction(TransactionName, Operation);
        Sentry.AddError(WarningText, CallStack, SentryTags);
        if ForceNewTransaction then
            foreach TagKey in Tags.Keys() do
                Sentry.AddTransactionTag(TagKey, Tags.Get(TagKey));
        Sentry.FinalizeScope();
    end;

    local procedure BuildWarningText(Title: Text; Stage: Text; Reason: Text; Tags: Dictionary of [Text, Text]) WarningText: Text
    var
        TagKey: Text;
    begin
        WarningText := Title + ' (stage=' + Stage + ', reason=' + Reason;
        foreach TagKey in Tags.Keys() do
            if not IsSentryTagKey(TagKey) then
                WarningText += ', ' + TagKey + '=' + CleanMessageValue(Tags.Get(TagKey));
        WarningText += ')';
    end;

    local procedure BuildSentryTags(Stage: Text; Reason: Text; Tags: Dictionary of [Text, Text]; var SentryTags: Dictionary of [Text, Text])
    var
        TagKey: Text;
    begin
        SentryTags.Set(StageTagTok(), CleanMessageValue(Stage));
        SentryTags.Set(ReasonTagTok(), CleanMessageValue(Reason));
        foreach TagKey in Tags.Keys() do
            if IsSentryTagKey(TagKey) then
                SentryTags.Set(TagKey, CleanMessageValue(Tags.Get(TagKey)));
    end;

    local procedure CleanMessageValue(Value: Text): Text
    var
        Cr: Char;
        Lf: Char;
        Tab: Char;
    begin
        Cr := 13;
        Lf := 10;
        Tab := 9;
        exit(CopyStr(DelChr(Value, '=', Format(Cr) + Format(Lf) + Format(Tab)), 1, 199));
    end;

    local procedure BuildWarningCallStack(Stage: Text; Reason: Text; ErrorCallStack: Text) CallStack: Text
    var
        Frame: Text;
    begin
        CallStack := 'NPR Ecom Sentry Warning(' + Stage + ' ' + Reason + ')';
        if ErrorCallStack = '' then
            exit;
        foreach Frame in ErrorCallStack.Split('\') do
            if Frame <> '' then
                CallStack += '\' + StableFrame(Frame);
    end;

    local procedure StableFrame(Frame: Text): Text
    var
        LinePos: Integer;
        LineNo: Text;
    begin
        Frame := CleanErrorFrame(Frame);
        LinePos := Frame.LastIndexOf(' line ');
        if LinePos = 0 then
            exit(Frame);
        LineNo := CopyStr(Frame, LinePos + StrLen(' line '));
        if (LineNo = '') or (DelChr(LineNo, '=', '0123456789') <> '') then
            exit(Frame);
        exit(CopyStr(Frame, 1, LinePos - 1));
    end;

    local procedure CleanErrorFrame(Frame: Text): Text
    var
        SuffixPos: Integer;
    begin
        SuffixPos := Frame.LastIndexOf(' - ');
        if SuffixPos > 0 then
            if CopyStr(Frame, SuffixPos).Contains(' version ') then
                Frame := CopyStr(Frame, 1, SuffixPos - 1);
        exit(CopyStr(Frame, 1, 199));
    end;

    local procedure ClaimOnce(DedupeKey: Text): Boolean
    var
        MaxKeys: Integer;
    begin
        MaxKeys := 5000;
        if _ClaimedKeys.ContainsKey(DedupeKey) then
            exit(false);
        if _ClaimedKeys.Count() < MaxKeys then begin
            _ClaimedKeys.Add(DedupeKey, true);
            exit(true);
        end;
        if not _DedupeFullWarningSent then begin
            _DedupeFullWarningSent := true;
            SendDedupeStoreFull(MaxKeys);
        end;
        exit(false);
    end;

    local procedure SendDedupeStoreFull(MaxKeys: Integer)
    var
        Tags: Dictionary of [Text, Text];
        DedupeFullTitleTok: Label 'E-com warning dedupe store is full', Locked = true;
    begin
        Tags.Add('e-com.dedupe_max_keys', Format(MaxKeys, 0, 9));
        SendWarning(DedupeFullTitleTok, DedupeStage(), 'store_full', Tags, '');
    end;

    local procedure BuildDedupeKey(Stage: Text; Reason: Text; EntryNo: BigInteger; ErrorCode: Text): Text
    begin
        exit(StrSubstNo('%1|%2|%3|%4', Stage, Reason, Format(EntryNo, 0, 9), ErrorCode));
    end;

    [InternalEvent(false, false)]
    local procedure OnBeforeSendEcomSentryWarning(WarningText: Text; CallStack: Text; Stage: Text; Reason: Text; var Handled: Boolean)
    begin
    end;
    #endregion

    #region Scope and last error
    internal procedure FlushLeftoverTransaction()
    var
        LastErrorText: Text;
    begin
        LastErrorText := GetLastErrorText();
        if TryFlushLeftoverTransaction() then;
        RestoreLastError(LastErrorText);
    end;

    [TryFunction]
    [CommitBehavior(CommitBehavior::Error)]
    local procedure TryFlushLeftoverTransaction()
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        if Sentry.HasActiveTransaction() then
            Sentry.FinalizeScope();
    end;

    internal procedure RestoreLastError(LastErrorText: Text)
    begin
        if GetLastErrorText() = LastErrorText then
            exit;
        ClearLastError();
        if LastErrorText <> '' then
            if TryRestoreLastError(LastErrorText) then;
    end;

    [TryFunction]
    local procedure TryRestoreLastError(LastErrorText: Text)
    begin
        Error('%1', LastErrorText);
    end;
    #endregion
}
