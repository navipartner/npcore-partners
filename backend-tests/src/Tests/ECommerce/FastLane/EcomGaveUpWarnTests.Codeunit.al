codeunit 85625 "NPR Ecom Gave Up Warn Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _SentrySubs: Codeunit "NPR Library Ecom Sentry Subs";
        _TestIntegration: Codeunit "NPR PG CI Test Integration";

    #region Order processing
    [Test]
    procedure OrderSweepContinuesWhenGaveUpWarningFails()
    var
        FirstFailing: Record "NPR Ecom Sales Header";
        SecondFailing: Record "NPR Ecom Sales Header";
        Converting: Record "NPR Ecom Sales Header";
        HeaderDims: JsonArray;
        LineDims: JsonArray;
        FirstItemNo: Code[20];
        SecondItemNo: Code[20];
    begin
        // [Scenario] A failure to send a gave-up warning must not stop the order sweep or replace its business errors.

        // [Given] Two blocked-item orders with one attempt each, one healthy order, and a warning subscriber that raises.
        Initialize();
        _LibEcom.SetMaxDocProcessRetryCount(1);
        FirstItemNo := InsertDocumentThatFailsConversion('order', FirstFailing);
        SecondItemNo := InsertDocumentThatFailsConversion('order', SecondFailing);
        _LibEcom.InsertEcomDocumentWithDimensions(_LibEcom.NextExternalNo('GAVEUP'), 'order', _LibEcom.CreateItem(), _LibEcom.CreateCustomer(), HeaderDims, LineDims, Converting);
        Commit();
        _SentrySubs.Start();
        _SentrySubs.UseDefaultReadIsolationAfterFailure(FirstFailing.SystemId);
        _SentrySubs.UseDefaultReadIsolationAfterFailure(SecondFailing.SystemId);
        _SentrySubs.SetFailBeforeSend(true);

        // Two failures prove continuation regardless of the order in which SQL visits the documents.
        // [When] One order-job sweep processes the eligible documents.
        _LibEcom.RunEcomJobQueueOnceUnscoped(Codeunit::"NPR EcomSalesOrderProcJQ");
        _SentrySubs.Stop();

        // [Then] Both failures retain their retries and item errors, the healthy order converts, and both warnings were attempted.
        FirstFailing.Get(FirstFailing."Entry No.");
        SecondFailing.Get(SecondFailing."Entry No.");
        Converting.Get(Converting."Entry No.");
        _Assert.AreEqual(FirstFailing."Creation Status"::Error, FirstFailing."Creation Status", 'The first order must reach its normal failed state');
        _Assert.AreEqual(SecondFailing."Creation Status"::Error, SecondFailing."Creation Status", 'The next failed order must also be processed');
        _Assert.AreEqual(1, FirstFailing."Process Retry Count", 'The first order must retain its retry');
        _Assert.AreEqual(1, SecondFailing."Process Retry Count", 'The second order must retain its retry');
        _Assert.IsTrue(FirstFailing."Last Error Message".Contains(FirstItemNo), 'The original item error must remain stored');
        _Assert.IsTrue(SecondFailing."Last Error Message".Contains(SecondItemNo), 'The next original item error must remain stored');
        _Assert.AreEqual(Converting."Creation Status"::Created, Converting."Creation Status", 'The healthy order must still convert');
        _Assert.AreNotEqual('', Converting."Created Doc No.", 'The healthy order must have a sales document');
        _Assert.AreEqual(1, _SentrySubs.ExhaustedWarningsForOrder(FirstFailing."Entry No."), 'The first order must reach the failing warning subscriber');
        _Assert.AreEqual(1, _SentrySubs.ExhaustedWarningsForOrder(SecondFailing."Entry No."), 'The second order must reach the failing warning subscriber');
        _Assert.AreEqual(0, _SentrySubs.Attempts('run_failed'), 'The order processing codeunit must handle each gave-up warning error before returning to the sweep');
    end;

    [Test]
    procedure ReturnSweepContinuesWhenGaveUpWarningFails()
    var
        FirstFailing: Record "NPR Ecom Sales Header";
        SecondFailing: Record "NPR Ecom Sales Header";
    begin
        // [Scenario] The return order job runs the processing codeunit without trapping its errors. A gave-up warning
        //            that fails must not stop the sweep.

        // [Given] two return orders that cannot convert, one attempt each, and a warning subscriber that raises
        Initialize();
        _LibEcom.SetMaxDocProcessRetryCount(1);
        InsertDocumentThatFailsConversion('returnOrder', FirstFailing);
        InsertDocumentThatFailsConversion('returnOrder', SecondFailing);
        Commit();
        _SentrySubs.Start();
        _SentrySubs.SetFailBeforeSend(true);

        // [When] one return order sweep runs
        _LibEcom.RunEcomJobQueueOnceUnscoped(Codeunit::"NPR EcomSalesRetOrderProcJQ");
        _SentrySubs.Stop();

        // [Then] the job did not fail, both return orders reached Error, and each one's failing warning was attempted once
        FirstFailing.Get(FirstFailing."Entry No.");
        SecondFailing.Get(SecondFailing."Entry No.");
        _Assert.AreEqual(FirstFailing."Creation Status"::Error, FirstFailing."Creation Status", 'The first return order must reach Error');
        _Assert.AreEqual(SecondFailing."Creation Status"::Error, SecondFailing."Creation Status", 'The second return order must also be processed');
        _Assert.AreEqual(1, _SentrySubs.ExhaustedWarningsForOrder(FirstFailing."Entry No."), 'The first return order must reach the failing warning subscriber');
        _Assert.AreEqual(1, _SentrySubs.ExhaustedWarningsForOrder(SecondFailing."Entry No."), 'The second return order must reach the failing warning subscriber');
    end;

    #endregion

    #region Helpers
    local procedure Initialize()
    var
        EcomAppSetWatch: Codeunit "NPR Ecom App Set Watch";
    begin
        _LibEcom.ResetEcomSetupToDefaults();
        _TestIntegration.Reset();
        EcomAppSetWatch.ResetForTest();
        _SentrySubs.Start();
    end;

    local procedure InsertDocumentThatFailsConversion(DocumentTypeText: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header") ItemNo: Code[20]
    var
        Item: Record Item;
        HeaderDims: JsonArray;
        LineDims: JsonArray;
    begin
        ItemNo := _LibEcom.CreateItem();
        _LibEcom.InsertEcomDocumentWithDimensions(_LibEcom.NextExternalNo('GAVEUP'), DocumentTypeText, ItemNo, _LibEcom.CreateCustomer(), HeaderDims, LineDims, EcomSalesHeader);
        Item.Get(ItemNo);
        Item.Blocked := true;
        Item.Modify();
    end;

    #endregion
}
