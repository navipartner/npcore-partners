codeunit 85637 "NPR Ecom Post Retry Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _LibPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _TestIntegration: Codeunit "NPR PG CI Test Integration";
        _EcomSentrySubs: Codeunit "NPR Library Ecom Sentry Subs";

    [Test]
    procedure RetryPostsOnlyTheVoucherLine()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        ItemNo: Code[20];
    begin
        Initialize();

        // [GIVEN] an order with a voucher and a physical item whose automatic post failed on a closed posting period, and the period is open again
        CreateFailedVoucherAndItemOrder(EcomSalesHeader, ItemNo);
        Subs.AddTarget(EcomSalesHeader.SystemId);
        BindSubscription(Subs);

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] the voucher is invoiced once, the physical item is neither shipped nor invoiced, and the attempt is counted
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, Subs.GetPostCalls(), 'Post attempts');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(0, CountInvoicedItemLines(EcomSalesHeader, ItemNo), 'Invoiced lines of the physical item');
        AssertPhysicalLineNotPosted(EcomSalesHeader, ItemNo);
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::"Partially Invoiced", EcomSalesHeader."Posting Status", 'Posting Status');
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'Last Posting Error Message');
        _Assert.AreEqual(1, EcomSalesHeader."Posting Retry Count", 'Posting Retry Count');
        _Assert.AreNotEqual(0DT, EcomSalesHeader."Last Posting Retry At", 'Last Posting Retry At');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure OrderWithPostedInvoiceIsNotPostedAgain()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        ItemNo: Code[20];
        PostCallsBefore: Integer;
    begin
        Initialize();

        // [GIVEN] an order with a voucher and a physical item whose invoice is posted, while its Posting Status is still Pending
        InsertVoucherAndItemOrder(EcomSalesHeader, ItemNo);
        Subs.FailStatusRefresh(EcomSalesHeader.SystemId);
        BindSubscription(Subs);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomCreateVoucherJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Pending, EcomSalesHeader."Posting Status", 'Fixture: Posting Status');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Fixture: posted invoices');
        _Assert.IsTrue(SalesOrderExists(EcomSalesHeader), 'Fixture: the sales order should still exist');
        PostCallsBefore := Subs.GetPostCalls();

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] the order is not posted again and no attempt is counted
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(PostCallsBefore, Subs.GetPostCalls(), 'Post attempts');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(0, EcomSalesHeader."Posting Retry Count", 'Posting Retry Count');
        AssertPhysicalLineNotPosted(EcomSalesHeader, ItemNo);

        // [WHEN] the automatic post runs again for the order
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        EcomSalesDocImplV2.PostEcomSalesDoc(EcomSalesHeader, SalesHeader);

        // [THEN] the posting routine does not post the order again
        _Assert.AreEqual(PostCallsBefore, Subs.GetPostCalls(), 'Post attempts of the automatic post');
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices after the automatic post');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure RetrySkipsOrdersItMustNotTouch()
    var
        QueuedOrder: Record "NPR Ecom Sales Header";
        OnHoldOrder: Record "NPR Ecom Sales Header";
        WaitingOrder: Record "NPR Ecom Sales Header";
        RunningOrder: Record "NPR Ecom Sales Header";
        LegacyOrder: Record "NPR Ecom Sales Header";
        DueOrder: Record "NPR Ecom Sales Header";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        Initialize();

        // [GIVEN] failed orders the job must leave alone: queued for posting, on hold, retried 4 times with the last try 25 minutes ago while the 5th try waits 30 minutes, first post still running, old API version
        CreateFailedVoucherOrder(QueuedOrder);
        SetSalesOrderQueuedForPosting(QueuedOrder);
        CreateFailedVoucherOrder(OnHoldOrder);
        SetSalesOrderOnHold(OnHoldOrder);
        CreateFailedVoucherOrder(WaitingOrder);
        SetRetryState(WaitingOrder, 4, 25);
        CreateFailedVoucherOrder(RunningOrder);
        ClearCreatedDate(RunningOrder);
        CreateFailedVoucherOrder(LegacyOrder);
        SetLegacyApiVersion(LegacyOrder);

        // [GIVEN] a failed order retried 4 times with the last try 35 minutes ago
        CreateFailedVoucherOrder(DueOrder);
        SetRetryState(DueOrder, 4, 35);
        Subs.AddTarget(QueuedOrder.SystemId);
        Subs.AddTarget(OnHoldOrder.SystemId);
        Subs.AddTarget(WaitingOrder.SystemId);
        Subs.AddTarget(RunningOrder.SystemId);
        Subs.AddTarget(LegacyOrder.SystemId);
        Subs.AddTarget(DueOrder.SystemId);
        BindSubscription(Subs);

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] only the order last retried 35 minutes ago is posted, and no attempt is counted on the others
        _Assert.AreEqual(1, Subs.GetPostCalls(), 'Post attempts');
        AssertNotRetried(QueuedOrder, 0, 'Order queued for posting');
        AssertNotRetried(OnHoldOrder, 0, 'Order on hold');
        AssertNotRetried(WaitingOrder, 4, 'Order last retried 25 minutes ago');
        AssertNotRetried(RunningOrder, 0, 'Order whose first post is still running');
        AssertNotRetried(LegacyOrder, 0, 'Order of the old API version');
        DueOrder.Get(DueOrder."Entry No.");
        _Assert.AreEqual(1, CountInvoices(DueOrder), 'Order last retried 35 minutes ago: posted invoices');
        _Assert.AreEqual(5, DueOrder."Posting Retry Count", 'Order last retried 35 minutes ago: Posting Retry Count');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure RetryWarnsOnceWhenExhausted()
    var
        FailingOrder: Record "NPR Ecom Sales Header";
        RecoveredOrder: Record "NPR Ecom Sales Header";
        EcomPostRetry: Codeunit "NPR Ecom Post Retry";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
        PostCallsBefore: Integer;
        PostingStillFailsTok: Label 'MARKER-RETRY posting still fails', Locked = true;
    begin
        Initialize();

        // [GIVEN] two failed orders with one retry left, last retried a day ago, and the post of one of them still fails
        CreateFailedVoucherOrder(FailingOrder);
        SetRetryState(FailingOrder, EcomPostRetry.MaxPostingRetries() - 1, 24 * 60);
        CreateFailedVoucherOrder(RecoveredOrder);
        SetRetryState(RecoveredOrder, EcomPostRetry.MaxPostingRetries() - 1, 24 * 60);
        Subs.FailBeforePost(FailingOrder.SystemId, PostingStillFailsTok);
        Subs.AddTarget(RecoveredOrder.SystemId);
        BindSubscription(Subs);
        _EcomSentrySubs.Start();

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] both orders used their last retry, and only the one that still fails is reported as exhausted
        FailingOrder.Get(FailingOrder."Entry No.");
        RecoveredOrder.Get(RecoveredOrder."Entry No.");
        _Assert.AreEqual(EcomPostRetry.MaxPostingRetries(), FailingOrder."Posting Retry Count", 'Failing order: Posting Retry Count');
        _Assert.AreEqual(0, CountInvoices(FailingOrder), 'Failing order: posted invoices');
        _Assert.IsTrue(FailingOrder."Last Posting Error Message".Contains(PostingStillFailsTok), StrSubstNo('Failing order should keep its last error, got: %1', FailingOrder."Last Posting Error Message"));
        _Assert.AreEqual(EcomPostRetry.MaxPostingRetries(), RecoveredOrder."Posting Retry Count", 'Recovered order: Posting Retry Count');
        _Assert.AreEqual(1, CountInvoices(RecoveredOrder), 'Recovered order: posted invoices');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('retries_exhausted'), 'Retries exhausted warnings');
        _Assert.AreEqual(1, _EcomSentrySubs.ExhaustedWarningsForOrder(FailingOrder."Entry No."), 'Retries exhausted warnings for the failing order');

        // [WHEN] the retry job runs again a day later
        SetRetryState(FailingOrder, EcomPostRetry.MaxPostingRetries(), 24 * 60);
        PostCallsBefore := Subs.GetPostCalls();
        RunRetryJob();

        // [THEN] the exhausted order is neither posted nor reported again
        _Assert.AreEqual(PostCallsBefore, Subs.GetPostCalls(), 'Post attempts after the limit');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('retries_exhausted'), 'Retries exhausted warnings after the limit');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure RetryWarnsWhenTheLastRetryFailsBeforePosting()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FailedToPostOrder: Record "NPR Ecom Sales Header";
        EcomPostRetry: Codeunit "NPR Ecom Post Retry";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        RetryTestSubs: Codeunit "NPR Ecom Post Retry Test Subs";
    begin
        Initialize();

        // [GIVEN] a failed order with one retry left, last retried a day ago, with no saved posting error, and its last retry fails after it is counted and before the post starts
        CreateFailedVoucherOrder(EcomSalesHeader);
        SetRetryState(EcomSalesHeader, EcomPostRetry.MaxPostingRetries() - 1, 24 * 60);
        ClearPostingError(EcomSalesHeader);
        RetryTestSubs.FailWhenEcomPostStarts(EcomSalesHeader.SystemId);
        BindSubscription(RetryTestSubs);
        _EcomSentrySubs.Start();

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] the last retry is counted, nothing is posted, the order is reported as exhausted, and it shows among the orders that failed to post with the error of its last retry
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomPostRetry.MaxPostingRetries(), EcomSalesHeader."Posting Retry Count", 'Posting Retry Count');
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('run_failed'), 'Run failed warnings');
        _Assert.AreEqual(1, _EcomSentrySubs.Attempts('retries_exhausted'), 'Retries exhausted warnings');
        _Assert.AreEqual(1, _EcomSentrySubs.ExhaustedWarningsForOrder(EcomSalesHeader."Entry No."), 'The warning should name the order');
        _Assert.IsTrue(
            EcomSalesHeader."Last Posting Error Message".Contains(RetryTestSubs.EcomPostFailedMessage()),
            StrSubstNo('The order should show the error of its last retry, got: %1', EcomSalesHeader."Last Posting Error Message"));
        EcomPostingResult.SetOrdersFailedToPostFilter(FailedToPostOrder);
        FailedToPostOrder.SetRange("Entry No.", EcomSalesHeader."Entry No.");
        _Assert.IsFalse(FailedToPostOrder.IsEmpty(), 'The order should show among the orders that failed to post');
        UnbindSubscription(RetryTestSubs);
    end;

    [Test]
    procedure RetryContinuesAfterAFailingOrder()
    var
        FirstFailingOrder: Record "NPR Ecom Sales Header";
        GoodOrder: Record "NPR Ecom Sales Header";
        LastFailingOrder: Record "NPR Ecom Sales Header";
        FirstSubs: Codeunit "NPR Ecom Posting Test Subs";
        LastSubs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        Initialize();

        // [GIVEN] three failed orders, and the retry of the first and of the last one raises an error
        CreateFailedVoucherOrder(FirstFailingOrder);
        CreateFailedVoucherOrder(GoodOrder);
        CreateFailedVoucherOrder(LastFailingOrder);
        FirstSubs.RejectPostingErrorWrite(FirstFailingOrder.SystemId);
        BindSubscription(FirstSubs);
        LastSubs.RejectPostingErrorWrite(LastFailingOrder.SystemId);
        BindSubscription(LastSubs);
        _EcomSentrySubs.Start();

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] the order between them is posted, the other two are untouched, and both failed runs are reported
        GoodOrder.Get(GoodOrder."Entry No.");
        _Assert.AreEqual(1, CountInvoices(GoodOrder), 'Good order: posted invoices');
        _Assert.AreEqual(1, GoodOrder."Posting Retry Count", 'Good order: Posting Retry Count');
        AssertNotRetried(FirstFailingOrder, 0, 'First failing order');
        AssertNotRetried(LastFailingOrder, 0, 'Last failing order');
        _Assert.AreEqual(2, _EcomSentrySubs.Attempts('run_failed'), 'Run failed warnings');
        UnbindSubscription(FirstSubs);
        UnbindSubscription(LastSubs);
    end;

    [Test]
    procedure RetryLeavesOrderToShopifyWhileShopifyRetries()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        Subs: Codeunit "NPR Ecom Posting Test Subs";
    begin
        Initialize();

        // [GIVEN] a failed order with a Shopify event log entry that the Shopify job can still retry
        CreateFailedVoucherOrder(EcomSalesHeader);
        InsertFailedShopifyLogEntry(SpfyEventLogEntry, EcomSalesHeader);
        Subs.AddTarget(EcomSalesHeader.SystemId);
        BindSubscription(Subs);

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] the order is left to Shopify
        _Assert.AreEqual(0, Subs.GetPostCalls(), 'Post attempts while Shopify retries');
        AssertNotRetried(EcomSalesHeader, 0, 'Order with an open Shopify entry');

        // [WHEN] Shopify has used all its retries and the retry job runs again
        SpfyEventLogEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount() + 1;
        SpfyEventLogEntry.Modify();
        Commit();
        RunRetryJob();

        // [THEN] the order is posted
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, CountInvoices(EcomSalesHeader), 'Posted invoices after Shopify gave up');
        _Assert.AreEqual(1, EcomSalesHeader."Posting Retry Count", 'Posting Retry Count after Shopify gave up');
        UnbindSubscription(Subs);
    end;

    [Test]
    procedure RetryPostsNothingWhenPreparedQuantitiesChange()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesLine: Record "Sales Line";
        RetryTestSubs: Codeunit "NPR Ecom Post Retry Test Subs";
        ItemNo: Code[20];
    begin
        Initialize();

        // [GIVEN] a failed order with a voucher and a physical item, and someone sets the physical item to ship right after the retry prepared the quantities
        CreateFailedVoucherAndItemOrder(EcomSalesHeader, ItemNo);
        FindItemLine(EcomSalesHeader, ItemNo, SalesLine);
        RetryTestSubs.ChangeLineWhenPostingStarts(SalesLine."Document No.", SalesLine."Line No.", SalesLine."Outstanding Quantity", SalesLine."Outstanding Quantity");
        BindSubscription(RetryTestSubs);

        // [WHEN] the retry job runs
        RunRetryJob();

        // [THEN] nothing is posted, the attempt is counted, and the saved error names the changed line
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        AssertPhysicalLineNotPosted(EcomSalesHeader, ItemNo);
        _Assert.AreEqual(1, EcomSalesHeader."Posting Retry Count", 'Posting Retry Count');
        AssertErrorNamesChangedLine(EcomSalesHeader, SalesLine);
        UnbindSubscription(RetryTestSubs);
    end;

    [Test]
    procedure ShopifyPostsNothingWhenPreparedQuantitiesChange()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        RetryTestSubs: Codeunit "NPR Ecom Post Retry Test Subs";
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
    begin
        Initialize();

        // [GIVEN] an order with a voucher that was never posted, and a closed Shopify log entry for it
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        CreateFailedVoucherOrder(EcomSalesHeader);
        InsertClosedShopifyLogEntry(LogEntry, StoreCode, EcomSalesHeader."External No.");

        // [GIVEN] someone takes the voucher line out of the invoice right after Shopify prepared the quantities
        FindLineWithQuantity(EcomSalesHeader, SalesLine);
        RetryTestSubs.ChangeLineWhenPostingStarts(SalesLine."Document No.", SalesLine."Line No.", SalesLine."Outstanding Quantity", 0);
        BindSubscription(RetryTestSubs);
        Commit();

        // [WHEN] the Shopify import processes the log entry
        asserterror Codeunit.Run(Codeunit::"NPR Spfy Ecom Sales Doc Import", LogEntry);

        // [THEN] nothing is shipped or invoiced, the sales order is not deleted, and the saved error names the changed line
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Posted invoices');
        _Assert.IsTrue(SalesOrderExists(EcomSalesHeader), 'The sales order should still exist');
        SalesLine.Get(SalesLine."Document Type", SalesLine."Document No.", SalesLine."Line No.");
        _Assert.AreEqual(0, SalesLine."Quantity Shipped", 'Quantity Shipped on the voucher line');
        AssertErrorNamesChangedLine(EcomSalesHeader, SalesLine);
        UnbindSubscription(RetryTestSubs);
    end;

    [Test]
    procedure GuardIgnoresLineDeletedWhilePosting()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        DeletedLine: Record "Sales Line";
        SalesInvoiceLine: Record "Sales Invoice Line";
        LibrarySales: Codeunit "Library - Sales";
        SalesPost: Codeunit "Sales-Post";
        SalesPostLineGuard: Codeunit "NPR Sales Post Line Guard";
        RetryTestSubs: Codeunit "NPR Ecom Post Retry Test Subs";
    begin
        Initialize();

        // [GIVEN] a sales order with two lines to ship and invoice, prepared for posting with the line check on
        LibrarySales.CreateSalesOrder(SalesHeader);
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.FindFirst();
        LibrarySales.CreateSalesLine(DeletedLine, SalesHeader, SalesLine.Type, SalesLine."No.", 1);
        if SalesLine.FindSet() then
            repeat
                SalesLine.Validate("Qty. to Ship", SalesLine.Quantity);
                SalesLine.Modify(true);
            until SalesLine.Next() = 0;
        SalesPostLineGuard.RememberPreparedLines(SalesHeader);
        BindSubscription(SalesPostLineGuard);

        // [GIVEN] the second line is deleted when posting starts
        RetryTestSubs.DeleteLineWhenPostingStarts(SalesHeader."No.", DeletedLine."Line No.");
        BindSubscription(RetryTestSubs);
        Commit();

        // [WHEN] the order is shipped and invoiced
        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        SalesPost.Run(SalesHeader);

        // [THEN] the first line is invoiced and the deleted line does not stop the post
        SalesInvoiceLine.SetRange("Document No.", SalesHeader."Last Posting No.");
        SalesInvoiceLine.SetFilter(Quantity, '<>%1', 0);
        _Assert.AreEqual(1, SalesInvoiceLine.Count(), 'Invoiced lines');
        UnbindSubscription(RetryTestSubs);
        UnbindSubscription(SalesPostLineGuard);
    end;

    [Test]
    procedure GuardLetsAPostInsideThePostThrough()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        LibrarySales: Codeunit "Library - Sales";
        SalesPost: Codeunit "Sales-Post";
        SalesPostLineGuard: Codeunit "NPR Sales Post Line Guard";
        RetryTestSubs: Codeunit "NPR Ecom Post Retry Test Subs";
    begin
        Initialize();

        // [GIVEN] a sales order prepared for shipping with the line check on, and an extension that invoices the order right after it is shipped
        LibrarySales.CreateSalesOrder(SalesHeader);
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.FindFirst();
        SalesLine.Validate("Qty. to Ship", SalesLine.Quantity);
        SalesLine.Modify(true);
        SalesPostLineGuard.RememberPreparedLines(SalesHeader);
        BindSubscription(SalesPostLineGuard);
        RetryTestSubs.InvoiceWhenShipped(SalesHeader."No.");
        BindSubscription(RetryTestSubs);
        Commit();

        // [WHEN] the order is shipped
        SalesHeader.Ship := true;
        SalesHeader.Invoice := false;
        SalesPost.Run(SalesHeader);

        // [THEN] the invoice posted inside the shipment post is not stopped by the line check
        _Assert.IsTrue(RetryTestSubs.InvoicePosted(), 'The invoice posted right after the shipment should not be stopped');
        SalesInvoiceHeader.SetRange("Order No.", SalesHeader."No.");
        _Assert.IsFalse(SalesInvoiceHeader.IsEmpty(), 'Posted invoice');
        UnbindSubscription(RetryTestSubs);
        UnbindSubscription(SalesPostLineGuard);
    end;

    local procedure Initialize()
    var
        EcomAppSetWatch: Codeunit "NPR Ecom App Set Watch";
    begin
        _LibEcom.ResetEcomSetupToDefaults();
        _TestIntegration.Reset();
        EcomAppSetWatch.ResetForTest();
        SetPostingPeriod(0D, 0D);
        ParkLeftoverFailedOrders();
        _EcomSentrySubs.Start();
    end;

    local procedure ParkLeftoverFailedOrders()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomPostRetry: Codeunit "NPR Ecom Post Retry";
    begin
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetRange("Creation Status", EcomSalesHeader."Creation Status"::Created);
        EcomSalesHeader.SetRange("Posting Status", EcomSalesHeader."Posting Status"::Pending);
        EcomSalesHeader.ModifyAll("Posting Retry Count", EcomPostRetry.MaxPostingRetries());
        Commit();
    end;

    local procedure RunRetryJob()
    begin
        _LibEcom.RunEcomJobQueueOnceUnscoped(Codeunit::"NPR Ecom Post Retry JQ");
    end;

    local procedure CreateFailedVoucherOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
    begin
        _LibEcom.EnableEcomOrderConfirmation(false);
        _LibEcom.SetMaxDocProcessRetryCount(3);
        _LibPOSMasterData.CreatePartialVoucherType(VoucherType, false);
        _LibEcom.InsertEcomDocumentWithVoucherLineAndPayment(_LibEcom.NextExternalNo('EPR'), VoucherType.Code, _LibEcom.CreateCustomer(), _LibEcom.CreateGatewayCapturedPaymentMapping(), 100, EcomSalesHeader);
        FailAutomaticPost(EcomSalesHeader);
    end;

    local procedure CreateFailedVoucherAndItemOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var ItemNo: Code[20])
    begin
        InsertVoucherAndItemOrder(EcomSalesHeader, ItemNo);
        FailAutomaticPost(EcomSalesHeader);
    end;

    local procedure FailAutomaticPost(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSaleCaptureJQ", EcomSalesHeader);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomCreateVoucherJQ", EcomSalesHeader);
        SetPostingPeriod(20000101D, 20000131D);
        _LibEcom.RunEcomJobQueueOnce(Codeunit::"NPR EcomSalesOrderProcJQ", EcomSalesHeader);
        SetPostingPeriod(0D, 0D);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'Fixture: Creation Status');
        _Assert.AreEqual(EcomSalesHeader."Posting Status"::Pending, EcomSalesHeader."Posting Status", 'Fixture: Posting Status');
        _Assert.AreNotEqual('', EcomSalesHeader."Last Posting Error Message", 'Fixture: Last Posting Error Message');
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), 'Fixture: posted invoices');
    end;

    local procedure InsertVoucherAndItemOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var ItemNo: Code[20])
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        Body: JsonObject;
        Lines: JsonArray;
        VoucherLine: JsonObject;
        ItemLine: JsonObject;
        Payments: JsonArray;
        Payment: JsonObject;
        ExternalNo: Code[20];
    begin
        _LibEcom.EnableEcomOrderConfirmation(false);
        _LibEcom.SetMaxDocProcessRetryCount(3);
        _LibPOSMasterData.CreatePartialVoucherType(VoucherType, false);
        ExternalNo := _LibEcom.NextExternalNo('EPR');
        ItemNo := _LibEcom.CreateItem();
        Body := _LibEcom.BuildEcomDocumentBody(ExternalNo, 'order', _LibEcom.CreateCustomer());
        VoucherLine.Add('type', 'voucher');
        VoucherLine.Add('voucherType', VoucherType.Code);
        VoucherLine.Add('description', 'Test gift voucher');
        VoucherLine.Add('quantity', 1);
        VoucherLine.Add('unitPrice', 100);
        VoucherLine.Add('vatPercent', 0);
        VoucherLine.Add('lineAmount', 100);
        Lines.Add(VoucherLine);
        ItemLine.Add('type', 'item');
        ItemLine.Add('no', ItemNo);
        ItemLine.Add('quantity', 1);
        ItemLine.Add('unitPrice', 50);
        ItemLine.Add('vatPercent', 0);
        ItemLine.Add('lineAmount', 50);
        Lines.Add(ItemLine);
        Body.Add('salesDocumentLines', Lines);
        Payment.Add('paymentMethodType', 'paymentGateway');
        Payment.Add('paymentReference', ExternalNo);
        Payment.Add('paymentAmount', 150);
        Payment.Add('externalPaymentMethodCode', _LibEcom.CreateGatewayCapturedPaymentMapping());
        Payments.Add(Payment);
        Body.Add('payments', Payments);
        _LibEcom.SubmitEcomDocumentBody(Body, ExternalNo, EcomSalesHeader);
    end;

    local procedure SetRetryState(var EcomSalesHeader: Record "NPR Ecom Sales Header"; RetryCount: Integer; MinutesSinceLastRetry: Integer)
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Posting Retry Count" := RetryCount;
        EcomSalesHeader."Last Posting Retry At" := CurrentDateTime() - MinutesSinceLastRetry * 60000;
        EcomSalesHeader.Modify();
        Commit();
    end;

    local procedure ClearPostingError(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Last Posting Error Message" := '';
        EcomSalesHeader.Modify();
        Commit();
    end;

    local procedure ClearCreatedDate(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Created Date" := 0D;
        EcomSalesHeader.Modify();
        Commit();
    end;

    local procedure SetLegacyApiVersion(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."API Version Date" := 20250713D;
        EcomSalesHeader.Modify();
        Commit();
    end;

    local procedure SetSalesOrderQueuedForPosting(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader."Job Queue Status" := SalesHeader."Job Queue Status"::"Scheduled for Posting";
        SalesHeader.Modify();
        Commit();
    end;

    local procedure SetSalesOrderOnHold(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader."On Hold" := 'X';
        SalesHeader.Modify();
        Commit();
    end;

    local procedure InsertFailedShopifyLogEntry(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        SpfyEventLogEntry.Init();
        SpfyEventLogEntry.Type := SpfyEventLogEntry.Type::"Incoming Sales Order";
        SpfyEventLogEntry."Shopify ID" := EcomSalesHeader."External No.";
        SpfyEventLogEntry."Document Type" := SpfyEventLogEntry."Document Type"::Order;
        SpfyEventLogEntry."Processing Status" := SpfyEventLogEntry."Processing Status"::Error;
        SpfyEventLogEntry.Insert();
        Commit();
    end;

    local procedure SetPostingPeriod(AllowFrom: Date; AllowTo: Date)
    var
        GLSetup: Record "General Ledger Setup";
    begin
        GLSetup.Get();
        GLSetup."Allow Posting From" := AllowFrom;
        GLSetup."Allow Posting To" := AllowTo;
        GLSetup.Modify();
        Commit();
    end;

    local procedure AssertNotRetried(var EcomSalesHeader: Record "NPR Ecom Sales Header"; ExpectedRetryCount: Integer; OrderDescription: Text)
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, CountInvoices(EcomSalesHeader), OrderDescription + ': posted invoices');
        _Assert.AreEqual(ExpectedRetryCount, EcomSalesHeader."Posting Retry Count", OrderDescription + ': Posting Retry Count');
    end;

    local procedure AssertPhysicalLineNotPosted(EcomSalesHeader: Record "NPR Ecom Sales Header"; ItemNo: Code[20])
    var
        SalesLine: Record "Sales Line";
    begin
        FindItemLine(EcomSalesHeader, ItemNo, SalesLine);
        _Assert.AreEqual(0, SalesLine."Quantity Shipped", 'Quantity Shipped on the physical item line');
        _Assert.AreEqual(0, SalesLine."Quantity Invoiced", 'Quantity Invoiced on the physical item line');
    end;

    local procedure AssertErrorNamesChangedLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesLine: Record "Sales Line")
    var
        PostingError: Text;
    begin
        PostingError := EcomSalesHeader."Last Posting Error Message";
        _Assert.IsTrue(
            PostingError.Contains('were changed while the document was being posted') and PostingError.Contains(SalesLine."Document No.") and PostingError.Contains(Format(SalesLine."Line No.")),
            StrSubstNo('The posting error should say that line %2 of sales order %1 was changed, got: %3', SalesLine."Document No.", SalesLine."Line No.", PostingError));
    end;

    local procedure FindItemLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; ItemNo: Code[20]; var SalesLine: Record "Sales Line")
    begin
        SalesLine.Reset();
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.SetRange("No.", ItemNo);
        SalesLine.FindFirst();
    end;

    local procedure FindLineWithQuantity(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesLine: Record "Sales Line")
    begin
        SalesLine.Reset();
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        SalesLine.SetFilter(Quantity, '<>%1', 0);
        SalesLine.FindFirst();
    end;

    local procedure InsertClosedShopifyLogEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; ShopifyId: Text[30])
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
    begin
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LogEntry."Closed Date-Time" := CreateDateTime(WorkDate(), 120000T);
        LogEntry.Modify();
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, ShopifyOrderJson(ShopifyId));
    end;

    local procedure ShopifyOrderJson(ShopifyId: Text) Result: JsonToken
    var
        Builder: TextBuilder;
    begin
        Builder.Append('{"data":{"order":{');
        Builder.Append('"id":"gid://shopify/Order/' + ShopifyId + '","name":"#' + ShopifyId + '","number":1001,"taxesIncluded":false,"created_at":"2026-11-01T10:00:00Z","createdAt":"2026-11-01T10:00:00Z","closedAt":"2026-11-01T11:00:00Z",');
        Builder.Append('"customer":{"firstName":"Test","lastName":"Buyer","defaultAddress":{"phone":null}},');
        Builder.Append('"lineItems":[],"fulfillments":[],"shippingLines":[],');
        Builder.Append('"transactions":[{"id":"gid://shopify/OrderTransaction/1","kind":"AUTHORIZATION","status":"SUCCESS",');
        Builder.Append('"amountSet":{"presentmentMoney":{"amount":"100","currencyCode":"USD"},"shopMoney":{"amount":"100","currencyCode":"USD"}}}]');
        Builder.Append('}}}');
        Result.ReadFrom(Builder.ToText());
    end;

    local procedure CountInvoices(EcomSalesHeader: Record "NPR Ecom Sales Header"): Integer
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        exit(SalesInvoiceHeader.Count());
    end;

    local procedure CountInvoicedItemLines(EcomSalesHeader: Record "NPR Ecom Sales Header"; ItemNo: Code[20]): Integer
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesInvoiceLine: Record "Sales Invoice Line";
    begin
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        SalesInvoiceHeader.FindFirst();
        SalesInvoiceLine.SetRange("Document No.", SalesInvoiceHeader."No.");
        SalesInvoiceLine.SetRange(Type, SalesInvoiceLine.Type::Item);
        SalesInvoiceLine.SetRange("No.", ItemNo);
        SalesInvoiceLine.SetFilter(Quantity, '<>%1', 0);
        exit(SalesInvoiceLine.Count());
    end;

    local procedure SalesOrderExists(EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        exit(not SalesHeader.IsEmpty());
    end;
}
