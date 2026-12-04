codeunit 85622 "NPR Ecom Capture Stall Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _LibPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        _TestIntegration: Codeunit "NPR PG CI Test Integration";

    [Test]
    procedure PartialCaptureWarnsWhenRetriesAreSpent()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        // [Scenario] A capture that leaves a voucher uncovered with no retries left sends the stall warning once.

        // [Given] A voucher order paid in part and no capture retries.
        Initialize();
        _LibEcom.SetMaxCaptureRetryCount(0);
        InsertVoucherOrderPaidInPart(EcomSalesHeader);
        _SentrySubs.Start();

        // [When] The capture job runs for that order.
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);

        // [Then] The payment is captured, the voucher is left uncovered, and the stall warning was sent once.
        AssertPaymentCapturedAndVoucherLeftUncovered(EcomSalesHeader);
        _Assert.AreEqual(1, _SentrySubs.Attempts('retries_spent'), 'The capture must send the stall warning once');
        _SentrySubs.Stop();
    end;

    [Test]
    procedure CaptureStallWarningFailurePreservesSuccessfulCapture()
    var
        OtherHeader: Record "NPR Ecom Sales Header";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        // [Scenario] A failed stall warning must not undo or fail a successful partial capture.

        // [Given] No capture retries, and another voucher order paid in part whose capture already sent its stall warning.
        Initialize();
        _LibEcom.SetMaxCaptureRetryCount(0);
        InsertVoucherOrderPaidInPart(OtherHeader);
        _SentrySubs.Start();
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", OtherHeader);
        _Assert.AreEqual(1, _SentrySubs.Attempts('retries_spent'), 'Fixture: the capture of the other order must send its stall warning');

        // [Given] A voucher order paid in part, and a stall warning subscriber that raises.
        InsertVoucherOrderPaidInPart(EcomSalesHeader);
        _SentrySubs.Start();
        _SentrySubs.SetFailBeforeSend(true);

        // [When] The capture job runs for that order.
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);

        // [Then] The warning was attempted, the payment is captured, the voucher is left uncovered, and the run did not fail.
        AssertPaymentCapturedAndVoucherLeftUncovered(EcomSalesHeader);
        _Assert.AreEqual(1, _SentrySubs.Attempts('retries_spent'), 'The injected failure must be exercised');
        _Assert.AreEqual(0, _SentrySubs.Attempts('run_failed'), 'The capture codeunit must handle the stall warning error before returning to the job');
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

    local procedure AssertPaymentCapturedAndVoucherLeftUncovered(EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader.CalcFields("Captured Payment Amount");
        _Assert.AreEqual('', EcomSalesHeader."Last Capture Error Message", 'The capture must have succeeded');
        _Assert.AreEqual(50, EcomSalesHeader."Captured Payment Amount", 'The payment of 50 must be captured');
        _Assert.AreEqual(EcomSalesHeader."Capture Processing Status"::"Partially Processed", EcomSalesHeader."Capture Processing Status", 'The voucher must be left uncovered');
        _Assert.AreEqual(1, EcomSalesHeader."Capture Retry Count", 'The job run must count one retry');
    end;

    local procedure InsertVoucherOrderPaidInPart(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Body: JsonObject;
        Line: JsonObject;
        Lines: JsonArray;
        Payment: JsonObject;
        Payments: JsonArray;
        ExternalNo: Code[20];
    begin
        _LibEcom.EnableEcomOrderConfirmation(false);
        _LibPOSMasterData.CreatePartialVoucherType(VoucherType, false);
        ExternalNo := _LibEcom.NextExternalNo('STALL');
        Body := _LibEcom.BuildEcomDocumentBody(ExternalNo, 'order', _LibEcom.CreateCustomer());
        Line.Add('type', 'voucher');
        Line.Add('voucherType', VoucherType.Code);
        Line.Add('description', 'Test gift voucher');
        Line.Add('quantity', 1);
        Line.Add('unitPrice', 100);
        Line.Add('vatPercent', 0);
        Line.Add('lineAmount', 100);
        Lines.Add(Line);
        Body.Add('salesDocumentLines', Lines);
        Payment.Add('paymentMethodType', 'paymentGateway');
        Payment.Add('paymentReference', ExternalNo);
        Payment.Add('paymentAmount', 50);
        Payment.Add('externalPaymentMethodCode', _LibEcom.CreateGatewayCapturedPaymentMapping());
        Payments.Add(Payment);
        Body.Add('payments', Payments);
        _LibEcom.SubmitEcomDocumentBody(Body, ExternalNo, EcomSalesHeader);
        Commit();
    end;
}
