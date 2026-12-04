codeunit 85623 "NPR Ecom After Post Warn Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _LibPaymentGateway: Codeunit "NPR Library - Payment Gateway";
        _LibSales: Codeunit "Library - Sales";
        _SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        _TestIntegration: Codeunit "NPR PG CI Test Integration";

    [Test]
    [HandlerFunctions('PaymentErrorMessageHandler')]
    procedure DeclinedPaymentCaptureWarnsOnce()
    var
        SalesHeader: Record "Sales Header";
        GatewayCode: Code[10];
    begin
        // [Scenario] A declined payment capture sends one warning.

        // [Given] A sales order with two payments, where the capture of the first is declined.
        Initialize();
        GatewayCode := _LibPaymentGateway.CreatePaymentGateway(Enum::"NPR PG Integrations"::"CI Test Integration");
        CreateOrderWithOneDeclinedCapture(SalesHeader, GatewayCode);

        // [When] The order is posted.
        PostOrder(SalesHeader);

        // [Then] The invoice exists, the second payment is captured, the first is not, and the warning was sent once.
        AssertInvoicedWithOnePaymentCaptured(SalesHeader);
        AssertOneInvoicePaymentLineNotCaptured(SalesHeader);
        _Assert.AreEqual(1, _SentrySubs.Attempts('psp_operation_failed'), 'The declined capture must be warned about once');
        _SentrySubs.Stop();
    end;

    [Test]
    [HandlerFunctions('PaymentErrorMessageHandler')]
    procedure FailedCaptureWarningDoesNotStopNextPaymentCapture()
    var
        OtherSalesHeader: Record "Sales Header";
        SalesHeader: Record "Sales Header";
        GatewayCode: Code[10];
    begin
        // [Scenario] Failure to log a declined payment capture must not prevent the next payment from being captured.

        // [Given] Another invoice on the same gateway has already reported a declined capture.
        Initialize();
        GatewayCode := _LibPaymentGateway.CreatePaymentGateway(Enum::"NPR PG Integrations"::"CI Test Integration");
        CreateOrderWithOneDeclinedCapture(OtherSalesHeader, GatewayCode);
        PostOrder(OtherSalesHeader);
        _Assert.AreEqual(1, _SentrySubs.Attempts('psp_operation_failed'), 'Fixture: the declined capture of the other order must be warned about');

        // [Given] A sales order with two payments, where the capture of the first is declined, and a warning subscriber that raises.
        _TestIntegration.Reset();
        CreateOrderWithOneDeclinedCapture(SalesHeader, GatewayCode);
        _SentrySubs.Start();
        _SentrySubs.SetFailBeforeSend(true);

        // [When] The order is posted.
        PostOrder(SalesHeader);

        // [Then] Its invoice survives, the second payment is captured, the first is not, and the warning was attempted once.
        AssertInvoicedWithOnePaymentCaptured(SalesHeader);
        AssertOneInvoicePaymentLineNotCaptured(SalesHeader);
        _Assert.AreEqual(1, _SentrySubs.Attempts('psp_operation_failed'), 'The warning failure must be exercised');
        _SentrySubs.Stop();
    end;

    local procedure CreateOrderWithOneDeclinedCapture(var SalesHeader: Record "Sales Header"; GatewayCode: Code[10])
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentLine2: Record "NPR Magento Payment Line";
    begin
        _LibSales.CreateSalesOrder(SalesHeader);
        CreateEcomPaymentLine(SalesHeader, GatewayCode, DeclinedPaymentLineNo(), PaymentLine);
        CreateEcomPaymentLine(SalesHeader, GatewayCode, NextPaymentLineNo(), PaymentLine2);
        SplitAmount(PaymentLine, PaymentLine2);
        _TestIntegration.SetShouldErrorOnce();
        Commit();
    end;

    local procedure PostOrder(var SalesHeader: Record "Sales Header")
    var
        SalesPost: Codeunit "Sales-Post";
    begin
        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        SalesPost.Run(SalesHeader);
    end;

    local procedure AssertInvoicedWithOnePaymentCaptured(SalesHeader: Record "Sales Header")
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        CapturedPaymentLine: Record "NPR Magento Payment Line";
    begin
        _Assert.IsTrue(_TestIntegration.GetDidCapture(), 'Posting must attempt the payment capture');
        _Assert.IsTrue(SalesInvoiceHeader.Get(SalesHeader."Last Posting No."), 'The posted invoice must exist after the declined capture');
        CapturedPaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        CapturedPaymentLine.SetRange("Document No.", SalesHeader."Last Posting No.");
        CapturedPaymentLine.SetFilter("Date Captured", '<>%1', 0D);
        _Assert.AreEqual(1, CapturedPaymentLine.Count(), 'The payment after the declined capture must still be captured');
        CapturedPaymentLine.Get(Database::"Sales Invoice Header", CapturedPaymentLine."Document Type"::Quote, SalesHeader."Last Posting No.", NextPaymentLineNo());
        _Assert.AreEqual(CapturedPaymentLine."No.", UpperCase(_TestIntegration.GetLastTransactionId()), 'The gateway must capture the second payment reference');
        _Assert.AreNotEqual(0D, CapturedPaymentLine."Date Captured", 'The captured payment must be the one after the declined capture');
    end;

    [Test]
    procedure NotificationSweepContinuesWhenExhaustedWarningFails()
    var
        DigitalNotifSetup: Record "NPR Digital Notification Setup";
        EmailTemplate: Record "NPR NPEmailTemplate";
        MissingTemplateId: Code[20];
        FirstNotifEntry: Record "NPR Digital Notification Entry";
        SecondNotifEntry: Record "NPR Digital Notification Entry";
        FirstHeader: Record "NPR Ecom Sales Header";
        SecondHeader: Record "NPR Ecom Sales Header";
        HeaderDims: JsonArray;
        LineDims: JsonArray;
    begin
        // [Scenario] A failed warning about exhausted notification attempts must not stop the notification sweep.

        // [Given] Two queued confirmations with unresolved templates, one attempt each, and a warning subscriber that raises.
        Initialize();
        _LibEcom.EnableEcomOrderConfirmation(true);
        DigitalNotifSetup.Get();
        repeat
            MissingTemplateId := _LibEcom.NextExternalNo('MISSING');
        until not EmailTemplate.Get(MissingTemplateId);
        _Assert.AreNotEqual('', MissingTemplateId, 'The fixture needs a nonempty missing template ID');
        DigitalNotifSetup."Ecom Order Confirm Template Id" := MissingTemplateId;
        DigitalNotifSetup."Max Attempts" := 1;
        DigitalNotifSetup.Modify();
        _LibEcom.InsertEcomDocumentWithDimensions(_LibEcom.NextExternalNo('NOTIF'), 'order', _LibEcom.CreateItem(), _LibEcom.CreateCustomer(), HeaderDims, LineDims, FirstHeader);
        _LibEcom.InsertEcomDocumentWithDimensions(_LibEcom.NextExternalNo('NOTIF'), 'order', _LibEcom.CreateItem(), _LibEcom.CreateCustomer(), HeaderDims, LineDims, SecondHeader);
        Commit();
        _SentrySubs.Start();
        _SentrySubs.SetFailBeforeSend(true);

        // [When] One notification-job sweep processes the queued entries.
        _LibEcom.RunEcomJobQueueOnceUnscoped(Codeunit::"NPR EcomDigitalNotifJQ");

        // [Then] Both entries retain one failed attempt and their template errors, and each one's warning was attempted once.
        AssertOneFailedNotificationAttempt(FirstHeader, FirstNotifEntry);
        AssertOneFailedNotificationAttempt(SecondHeader, SecondNotifEntry);
        _Assert.AreEqual(MissingTemplateId, FirstNotifEntry."Email Template Id", 'The first notification must reference the configured missing template');
        _Assert.IsTrue(FirstNotifEntry."Error Message".Contains(MissingTemplateId), 'The first notification must retain the original template failure');
        _Assert.AreEqual(MissingTemplateId, SecondNotifEntry."Email Template Id", 'The second notification must reference the configured missing template');
        _Assert.IsTrue(SecondNotifEntry."Error Message".Contains(MissingTemplateId), 'The second notification must retain the original template failure');
        _Assert.AreEqual(1, _SentrySubs.ExhaustedWarningsForNotification(FirstNotifEntry."Entry No."), 'The first notification must reach the failing warning subscriber');
        _Assert.AreEqual(1, _SentrySubs.ExhaustedWarningsForNotification(SecondNotifEntry."Entry No."), 'The second notification must reach the failing warning subscriber');
        _SentrySubs.Stop();
    end;

    local procedure Initialize()
    var
        EcomAppSetWatch: Codeunit "NPR Ecom App Set Watch";
    begin
        _LibEcom.ResetEcomSetupToDefaults();
        _TestIntegration.Reset();
        EcomAppSetWatch.ResetForTest();
        _SentrySubs.Start();
    end;

    local procedure AssertOneInvoicePaymentLineNotCaptured(SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", SalesHeader."Last Posting No.");
        PaymentLine.SetRange("Date Captured", 0D);
        _Assert.AreEqual(1, PaymentLine.Count(), 'Exactly one of the invoice''s payment lines must remain uncaptured');
        _Assert.AreEqual(0D, InvoicePaymentCaptureDate(SalesHeader, DeclinedPaymentLineNo()), 'The payment that remains uncaptured must be the declined one');
    end;

    local procedure InvoicePaymentCaptureDate(SalesHeader: Record "Sales Header"; LineNo: Integer): Date
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Get(Database::"Sales Invoice Header", PaymentLine."Document Type"::Quote, SalesHeader."Last Posting No.", LineNo);
        exit(PaymentLine."Date Captured");
    end;

    local procedure DeclinedPaymentLineNo(): Integer
    begin
        exit(10000);
    end;

    local procedure NextPaymentLineNo(): Integer
    begin
        exit(20000);
    end;

    local procedure AssertOneFailedNotificationAttempt(EcomSalesHeader: Record "NPR Ecom Sales Header"; var DigitalNotifEntry: Record "NPR Digital Notification Entry")
    begin
        DigitalNotifEntry.SetRange("Source Document Id", EcomSalesHeader.SystemId);
        DigitalNotifEntry.FindFirst();
        _Assert.IsFalse(DigitalNotifEntry.Sent, 'The send must have failed');
        _Assert.AreEqual(1, DigitalNotifEntry."Attempt Count", 'The job run must attempt the send once');
    end;

    local procedure CreateEcomPaymentLine(SalesHeader: Record "Sales Header"; GatewayCode: Code[10]; LineNo: Integer; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        _LibPaymentGateway.CreatePaymentLineForSalesHeader(SalesHeader, GatewayCode, PaymentLine);
        PaymentLine."NPR Inc Ecom Sale Id" := CreateGuid();
        PaymentLine.Modify();
        PaymentLine.Rename(PaymentLine."Document Table No.", PaymentLine."Document Type", PaymentLine."Document No.", LineNo);
    end;

    local procedure SplitAmount(var PaymentLine: Record "NPR Magento Payment Line"; var PaymentLine2: Record "NPR Magento Payment Line")
    begin
        PaymentLine.Amount := Round(PaymentLine2.Amount / 2, 0.01);
        PaymentLine.Modify();
        PaymentLine2.Amount := PaymentLine2.Amount - PaymentLine.Amount;
        PaymentLine2.Modify();
    end;

    [MessageHandler]
    procedure PaymentErrorMessageHandler(Message: Text[1024])
    begin
    end;
}
