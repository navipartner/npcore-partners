codeunit 85617 "NPR Ecom Sentry Warning Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;
    EventSubscriberInstance = Manual;

    var
        _Assert: Codeunit "Assert";
        _EcomSentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        _ConfirmationOrderNo: Code[20];
        _NativeConfirmationBug: Boolean;
        _ConfirmationAttempts: Integer;
        _PrivateConfirmationText: Label 'ZZ-OC-PRIVATE-CONTENT', Locked = true;

    [Test]
    procedure StatusRefreshWarningHasSafePayload()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Sentry: Codeunit "NPR Sentry";
        ErrorText: Text;
    begin
        // [Scenario] Logging a failed Posting Status refresh, the first time and when it is repeated, leaves no Sentry
        //            transaction open and sends neither the raw error text nor the stored posting error.

        // [Given] an order with a stored posting error, a failed call with its own error, and payloads captured instead of sent
        _EcomSentrySubs.Stop();
        SentryCapture.Start();
        InsertOrderWithStoredPostingError('ZZ-MAINT-PAYLOAD', EcomSalesHeader);
        SalesHeader."No." := 'ZZ-MAINT-SALES';
        if FailForCallStack() then;
        ErrorText := GetLastErrorText();

        // [When] the same refresh failure is logged twice
        EcomSentry.LogPostingStatusRefreshFailure(EcomSalesHeader, SalesHeader);
        EcomSentry.LogPostingStatusRefreshFailure(EcomSalesHeader, SalesHeader);

        // [Then] no Sentry transaction is left open, the refresh warning was serialized, and no payload holds private text
        _Assert.IsFalse(Sentry.HasActiveTransaction(), 'Logging must leave no Sentry transaction open');
        _Assert.IsTrue(SentryCapture.HasExceptionFrames('salesdoc.post status_refresh_failed', 'FailForCallStack'), 'The status_refresh_failed exception must retain the throw site FailForCallStack');
        _Assert.IsFalse(SentryCapture.Contains(ErrorText), 'No raw error text in serialized payload');
        _Assert.IsFalse(SentryCapture.Contains(EcomSalesHeader."Last Posting Error Message"), 'No stored posting error in serialized payload');
        SentryCapture.Stop();
    end;

    [Test]
    procedure StatusRefreshWarningKeepsCallersLastError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        ErrorText: Text;
        ErrorCode: Text;
        ErrorCallStack: Text;
        WarningsAfterFirstCall: Integer;
    begin
        // [Scenario] Logging a failed Posting Status refresh leaves the caller's last error untouched, on the call that
        //            sends the warning and on the repeated call that sends nothing.

        // [Given] an order, a failed call with its own error text, code and call stack, and payloads captured instead of sent
        _EcomSentrySubs.Stop();
        SentryCapture.Start();
        InsertOrderWithStoredPostingError('ZZ-MAINT-LASTERR', EcomSalesHeader);
        SalesHeader."No." := 'ZZ-MAINT-SALES';
        if FailForCallStack() then;
        ErrorText := GetLastErrorText();
        ErrorCode := GetLastErrorCode();
        ErrorCallStack := GetLastErrorCallStack();

        // [When] the refresh failure is logged twice, so that the second call is the one that sends nothing
        EcomSentry.LogPostingStatusRefreshFailure(EcomSalesHeader, SalesHeader);
        WarningsAfterFirstCall := PayloadsHolding(SentryCapture, 'status_refresh_failed');
        EcomSentry.LogPostingStatusRefreshFailure(EcomSalesHeader, SalesHeader);

        // [Then] Only the first call sent the warning, and the caller retains its original error.
        _Assert.AreEqual(1, WarningsAfterFirstCall, 'The first refresh failure must send its warning');
        _Assert.AreEqual(1, PayloadsHolding(SentryCapture, 'status_refresh_failed'), 'Repeating the refresh failure must not send the warning again');
        _Assert.AreEqual(ErrorText, GetLastErrorText(), 'Successful logging preserves error text');
        _Assert.AreEqual(ErrorCode, GetLastErrorCode(), 'Successful logging preserves error code');
        _Assert.AreEqual(ErrorCallStack, GetLastErrorCallStack(), 'Successful logging preserves error stack');
        SentryCapture.Stop();
    end;

    [Test]
    procedure StandaloneWarningHoldsNoCustomerDataOrRawErrorText()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Sentry: Codeunit "NPR Sentry";
        ErrorText: Text;
    begin
        // [Scenario] A warning that opens its own Sentry transaction closes it again and sends no customer name, no
        //            customer email and no raw error text.

        // [Given] an order with customer data, a failed call, and payloads captured instead of sent
        _EcomSentrySubs.Stop();
        SentryCapture.Start();
        EcomSalesHeader."External No." := 'ZZ-SENTRY-ORDER';
        EcomSalesHeader."Sell-to Name" := 'ZZ-CUSTOMER-PRIVATE';
        EcomSalesHeader."Sell-to Email" := 'private@example.invalid';
        EcomSalesHeader.Insert();
        if FailForCallStack() then;
        ErrorText := GetLastErrorText();

        // [When] a header warning is serialized through the real Sentry serializer
        EcomSentry.LogRunFailure(EcomSentry.OrderProcessStage(), EcomSalesHeader);

        // [Then] no Sentry transaction is left open, the warning was serialized, and no payload holds customer data or
        //        the raw error text
        _Assert.IsFalse(Sentry.HasActiveTransaction(), 'The warning closes the transaction it opened');
        _Assert.IsTrue(SentryCapture.HasExceptionFrames('salesdoc.process run_failed', 'FailForCallStack'), 'The run_failed exception must retain the throw site FailForCallStack');
        _Assert.IsFalse(SentryCapture.Contains(EcomSalesHeader."Sell-to Name"), 'Customer name');
        _Assert.IsFalse(SentryCapture.Contains(EcomSalesHeader."Sell-to Email"), 'Customer email');
        _Assert.IsFalse(SentryCapture.Contains(ErrorText), 'Raw error text');
        SentryCapture.Stop();
    end;

    [Test]
    procedure FailedConfirmationKeepsOrderAndReportsOnce()
    begin
        // [Scenario] A rejected confirmation leaves the saved order available for processing and reports the rejection once.
        CheckFailedConfirmation(false, false);
    end;

    [Test]
    procedure ConfirmationBugKeepsOrderAndReportsOnce()
    begin
        // [Scenario] A native failure during confirmation creation preserves the order and reports its original throw site.
        CheckFailedConfirmation(true, false);
    end;

    [Test]
    procedure ThrowingConfirmationTelemetryKeepsOrder()
    begin
        // [Scenario] A failure in telemetry after a rejected confirmation still allows the API to return the saved order.
        CheckFailedConfirmation(false, true);
    end;

    local procedure CheckFailedConfirmation(NativeBug: Boolean; ThrowOnWarning: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Notification: Record "NPR Digital Notification Entry";
        LibraryEcom: Codeunit "NPR Library Ecommerce";
        Api: Codeunit "NPR EcomSalesDocApiAgentV2";
        Request: Codeunit "NPR API Request";
        Response: Codeunit "NPR API Response";
        Capture: Codeunit "NPR Library - Sentry Capture";
        Sentry: Codeunit "NPR Sentry";
        Body: JsonObject;
        Lines: JsonArray;
        Payments: JsonArray;
        Segments: List of [Text];
        Params: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        TraceId: Text;
        TraceIdAfterRequest: Text;
        ExpectedGroupingFrame: Text;
        ExpectedExceptionType: Text;
        PrivateErrorText: Text;
        Zero: Integer;
    begin
        // [Given] An eligible order confirmation whose queue insert will fail in an active API transaction.
        _EcomSentrySubs.Stop();
        if NativeBug then begin
            asserterror Zero := 1 div Zero;
            PrivateErrorText := GetLastErrorText();
            ClearLastError();
            ExpectedGroupingFrame := 'salesdoc.confirmation platform_bug';
            ExpectedExceptionType := 'DivideByZeroException';
        end else begin
            PrivateErrorText := _PrivateConfirmationText;
            ExpectedGroupingFrame := 'salesdoc.confirmation notification_failed';
            ExpectedExceptionType := 'BusinessCentralException';
        end;

        LibraryEcom.EnableEcomOrderConfirmation(true);
        _ConfirmationOrderNo := LibraryEcom.NextExternalNo('ZZ-OC-');
        _NativeConfirmationBug := NativeBug;
        Clear(_ConfirmationAttempts);
        Body := LibraryEcom.BuildEcomDocumentBody(_ConfirmationOrderNo, 'order', '');
        Body.Add('salesDocumentLines', Lines);
        Body.Add('payments', Payments);
        Segments.Add('ecommerce');
        Request.Init("Http Method"::POST, '/ecommerce/v2/sales-documents', Segments, Params, Headers, Body.AsToken());

        Capture.Start();
        if ThrowOnWarning then begin
            _EcomSentrySubs.Start();
            _EcomSentrySubs.SetFailBeforeSend(true);
        end;
        Sentry.InitScopeAndTransaction('API request', 'bc.api', 1);
        TraceId := Sentry.GetCurrentTraceId();
        BindSubscription(this);

        // [When] The API saves the order and tries to queue the confirmation.
        Response := Api.CreateIncomingEcomDocument(Request);
        TraceIdAfterRequest := Sentry.GetCurrentTraceId();
        UnbindSubscription(this);
        Sentry.FinalizeScope();
        Capture.Stop();
        _EcomSentrySubs.Stop();

        // [Then] The API returns the saved order, preserves the trace, and keeps private details out of the report.
        _Assert.AreEqual(TraceId, TraceIdAfterRequest, 'Reporting must preserve the API transaction.');
        _Assert.AreEqual(1, _ConfirmationAttempts, 'The configured confirmation must reach the queue insert.');
        _Assert.AreEqual(200, Response.GetStatusCode(), 'Order creation must succeed.');
        EcomSalesHeader.SetRange("External No.", _ConfirmationOrderNo);
        EcomSalesHeader.FindFirst();
        _Assert.AreEqual(Format(EcomSalesHeader.SystemId, 0, 4).ToLower(), Response.GetJson().GetText('id'), 'The API must identify the saved order.');
        _Assert.AreNotEqual(0, EcomSalesHeader."Bucket Id", 'The job queue must be able to pick up the order.');
        Notification.SetRange("Source Document Id", EcomSalesHeader.SystemId);
        _Assert.RecordIsEmpty(Notification);
        if ThrowOnWarning then begin
            _Assert.AreEqual(1, _EcomSentrySubs.Attempts(), 'The failing telemetry subscriber must have run.');
            exit;
        end;

        _Assert.AreEqual(1, Capture.ExceptionCount(), 'Each failed enqueue must produce one exception.');
        _Assert.AreEqual(ExpectedExceptionType, CapturedExceptionType(Capture), 'The serialized exception type must preserve confirmation failure grouping.');
        _Assert.IsTrue(Capture.HasExceptionFrames(ExpectedGroupingFrame, 'RejectConfirmationInsert'), 'Confirmation failures must retain their grouping frame and throw site.');
        _Assert.IsFalse(Capture.Contains(PrivateErrorText), 'Notification error text must stay out of telemetry.');
        _Assert.IsFalse(Capture.Contains(EcomSalesHeader."Sell-to Email"), 'Recipient email must stay out of telemetry.');
        _Assert.IsFalse(Capture.Contains(EcomSalesHeader."Sell-to Name"), 'Customer name must stay out of telemetry.');
        _Assert.IsFalse(Capture.Contains(_ConfirmationOrderNo), 'The external order number must stay out of confirmation failure telemetry.');
    end;

    local procedure CapturedExceptionType(var Capture: Codeunit "NPR Library - Sentry Capture"): Text
    var
        EventJson: JsonObject;
        ExceptionType: JsonToken;
        Index: Integer;
    begin
        for Index := 1 to Capture.PayloadCount() do begin
            EventJson.ReadFrom(Capture.GetPayload(Index));
            if EventJson.SelectToken('$.exception.values[0].type', ExceptionType) then
                exit(ExceptionType.AsValue().AsText());
        end;
        exit('');
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR Digital Notification Entry", 'OnBeforeInsertEvent', '', false, false)]
    local procedure RejectConfirmationInsert(var Rec: Record "NPR Digital Notification Entry")
    var
        Zero: Integer;
    begin
        if (Rec."External Order No." <> _ConfirmationOrderNo) or (Rec."Notification Type" <> Rec."Notification Type"::"Order Confirmation") then
            exit;
        _ConfirmationAttempts += 1;
        if _NativeConfirmationBug then
            Zero := 1 div Zero;
        Error('%1: divided by zero', _PrivateConfirmationText);
    end;

    local procedure PayloadsHolding(var SentryCapture: Codeunit "NPR Library - Sentry Capture"; Needle: Text) Payloads: Integer
    var
        Index: Integer;
    begin
        for Index := 1 to SentryCapture.PayloadCount() do
            if SentryCapture.GetPayload(Index).Contains(Needle) then
                Payloads += 1;
    end;

    local procedure InsertOrderWithStoredPostingError(ExternalNo: Code[20]; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader."External No." := ExternalNo;
        EcomSalesHeader."Last Posting Error Message" := 'ZZ-PRIVATE-STORED-ERROR';
        EcomSalesHeader.Insert();
    end;

    [TryFunction]
    local procedure FailForCallStack()
    var
        TestFailureErr: Label 'Test failure for a call stack', Locked = true;
    begin
        Error(TestFailureErr);
    end;
}
