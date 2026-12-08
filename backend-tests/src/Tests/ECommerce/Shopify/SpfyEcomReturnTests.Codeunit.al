codeunit 85593 "NPR Spfy Ecom Return Tests"
{
    // [FEATURE] Shopify returns on the Ecommerce order import path
    Subtype = Test;
    TestPermissions = Disabled;
    Access = Internal;

    // Processing runs through Codeunit.Run, so the tests commit. Isolation rolls back per codeunit, so every test uses return and order ids of its own.

    var
        _Assert: Codeunit Assert;
        _ReturnLib: Codeunit "NPR Library Spfy Legacy Return";
        _RefundLib: Codeunit "NPR Library Spfy Legacy Refund";
        _ImportLib: Codeunit "NPR Library Spfy Import";
        _JQLib: Codeunit "NPR Library - Spfy JQ";

    [Test]
    procedure EcomReturn_CardRefund_PostsCreditMemoAndProcessesEntry()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        CrMemoNo: Code[20];
        IsCreditMemo: Boolean;
    begin
        // [SCENARIO] A card-refunded return logged by the Ecommerce import is posted as a settled credit memo stamped with the return id, the entry is Processed and no Ecommerce document is created for it.
        // [GIVEN] A store that posts returns automatically, with the Ecommerce feature on
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93201', '32015', 2);

        // [GIVEN] A Closed Return Order entry of order 93201, refunded 500 by card
        InsertReturnEntry(StoreCode, '3201', '93201', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3201', '93201', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");

        // [THEN] A credit memo stamped with the return id exists for 500
        _Assert.IsTrue(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, SourceDocType::Return, '3201', CrMemoNo, IsCreditMemo), 'A posted document must carry the return id.');
        _Assert.IsTrue(IsCreditMemo, 'The posted document must be a credit memo.');
        SalesCrMemoHeader.Get(CrMemoNo);
        SalesCrMemoHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(500, SalesCrMemoHeader."Amount Including VAT", 'The credit memo must credit the refund.');

        // [THEN] The customer ledger entries of the credit memo are closed
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::"Credit Memo");
        CustLedgerEntry.SetRange("Document No.", CrMemoNo);
        _Assert.IsFalse(CustLedgerEntry.IsEmpty(), 'The credit memo must have a customer ledger entry.');
        CustLedgerEntry.SetRange(Open, true);
        _Assert.IsTrue(CustLedgerEntry.IsEmpty(), 'The credit memo must be settled.');

        // [THEN] No Ecommerce document exists for the return
        EcomSalesHeader.SetRange("External No.", '3201');
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::"Return Order");
        _Assert.IsTrue(EcomSalesHeader.IsEmpty(), 'A return must not go through the Ecommerce document flow.');
    end;

    [Test]
    procedure EcomReturn_DraftOnly_RecordsReturnOrderNo()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] With automatic posting off, the entry is Processed and names the Return Order built for the return.
        // [GIVEN] A store that does not post returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostReturnsAutomatically(StoreCode, false);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93202', '32025', 2);

        // [GIVEN] A Return Order entry refunded 500 by card
        InsertReturnEntry(StoreCode, '3202', '93202', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3202', '93202', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed and names a Return Order stamped with the return id
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::"Return Order", LogEntry."Return Order No."), 'The entry must name the Return Order.');
        _Assert.AreEqual('3202', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Return ID"), 'The Return Order must carry the return id.');
    end;

    [Test]
    procedure EcomReturn_PendingRefund_PostponedWithoutRetry()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        StartedAt: DateTime;
    begin
        // [SCENARIO] A return whose refund Shopify has not completed is Postponed with a note and a later retry time, without spending a retry and without a Return Order.
        // [GIVEN] A store and a Return Order entry refunded 500 by a pending transaction
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3203', '93203', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3203', '93203', Sku, 500).Replace('"status":"SUCCESS"', '"status":"PENDING"'));
        StartedAt := CurrentDateTime();

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Postponed, has spent no retry, says why and waits
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'A pending refund must postpone the entry: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'Waiting is no failure, so it must not cost a retry.');
        _Assert.AreNotEqual('', LogEntry."Outcome Note", 'The entry must say why it waits.');
        _Assert.IsTrue(LogEntry."Not Before Date-Time" > StartedAt, 'The entry must not be picked up again at once.');

        // [THEN] No Return Order was built
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_OrderEntryNotProcessed_Postponed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose order's own entry is not processed yet waits for it, naming that entry, without asking Shopify or building a Return Order.
        // [GIVEN] A store and a Ready Order entry for order 93204
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93204', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Return Order entry of that order and a mock with no responses
        InsertReturnEntry(StoreCode, '3204', '93204', LogEntry);

        // [WHEN] The return entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The return entry is Postponed with a note naming the order's entry
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", Format(OrderEntry."Entry No.")) > 0, 'The note must name the order''s entry: ' + LogEntry."Outcome Note");

        // [THEN] Shopify was not asked and no Return Order exists
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A return waiting for its order costs no Shopify request.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_OrderEntryAtRetryMaximum_StillWaits()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose order's own entry failed exactly the maximum number of times still waits for it, because the job picks that entry up once more.
        // [GIVEN] A store and an Order entry for order 93231 in Error with its retry count at the maximum
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93231', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());
        OrderEntry."Processing Status" := OrderEntry."Processing Status"::Error;
        OrderEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount();
        OrderEntry.Modify();

        // [GIVEN] A Return Order entry of that order and a mock with no responses
        InsertReturnEntry(StoreCode, '3231', '93231', LogEntry);

        // [WHEN] The return entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The return entry is Postponed with a note naming the order's entry, and no retry is spent
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for an order entry the job still retries: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", Format(OrderEntry."Entry No.")) > 0, 'The note must name the order''s entry: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'Waiting is no failure, so it must not cost a retry.');

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_OrderEntryPastRetryMaximum_FailsNamingTheOrderEntry()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose order's own entry is past the retry maximum and not processed fails with an error naming that entry instead of waiting for a run that never comes, and builds no Return Order.
        // [GIVEN] A store and an Order entry for order 93230 in Error past the retry maximum, which the job no longer picks up
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93230', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());
        OrderEntry."Processing Status" := OrderEntry."Processing Status"::Error;
        OrderEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount() + 1;
        OrderEntry.Modify();

        // [GIVEN] A Return Order entry of that order and a mock with no responses
        InsertReturnEntry(StoreCode, '3230', '93230', LogEntry);

        // [WHEN] The return entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The return entry is in Error, not postponed, with an error naming the order's entry and one retry spent
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'The return must fail instead of waiting: ' + LogEntry."Outcome Note");
        _Assert.IsFalse(LogEntry.Postponed, 'A failed run must not keep the entry postponed.');
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", Format(OrderEntry."Entry No.")) > 0, 'The error must name the order''s entry: ' + LogEntry."Last Error Message");
        _Assert.AreEqual('', LogEntry."Outcome Note", 'A failure carries no waiting note.');
        _Assert.AreEqual(1, LogEntry."Process Retry Count", 'A failure costs one retry.');

        // [THEN] Shopify was not asked and no Return Order exists
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A return blocked by its order costs no Shopify request.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_OrderEntryPastRetryMaximumWithProcessedSibling_IsImported()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        StaleOrderEntry: Record "NPR Spfy Event Log Entry";
        ProcessedOrderEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose order has a Processed entry is imported although another entry of that order is past the retry maximum and not processed, as the order path itself ignores that entry.
        // [GIVEN] A store that does not post returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostReturnsAutomatically(StoreCode, false);

        // [GIVEN] An Open Order entry for order 93232 in Error past the retry maximum, and a Closed Order entry of the same order that is Processed
        _ImportLib.InsertOrderLogEntry(StaleOrderEntry, StoreCode, '93232', StaleOrderEntry."Document Type"::Order, StaleOrderEntry."Document Status"::Open, CurrentDateTime());
        StaleOrderEntry."Processing Status" := StaleOrderEntry."Processing Status"::Error;
        StaleOrderEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount() + 1;
        StaleOrderEntry.Modify();
        _ImportLib.InsertOrderLogEntry(ProcessedOrderEntry, StoreCode, '93232', ProcessedOrderEntry."Document Type"::Order, ProcessedOrderEntry."Document Status"::Closed, CurrentDateTime());
        ProcessedOrderEntry."Processing Status" := ProcessedOrderEntry."Processing Status"::Processed;
        ProcessedOrderEntry.Modify();

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93232', '32325', 2);

        // [GIVEN] A Return Order entry of that order refunded 500 by card
        InsertReturnEntry(StoreCode, '3232', '93232', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3232', '93232', Sku, 500));

        // [WHEN] The return entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The return entry is Processed, neither failed nor waiting, and names its Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The return must be imported: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.AreEqual('', LogEntry."Last Error Message", 'The return must not fail on an order entry the order path ignores.');
        _Assert.AreEqual(0, StrPos(LogEntry."Outcome Note", Format(StaleOrderEntry."Entry No.")), 'The return must not wait for the stale order entry: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::"Return Order", LogEntry."Return Order No."), 'The entry must name the Return Order.');
    end;

    [Test]
    procedure EcomReturn_OrderEntryProcessedButSalesOrderNeverCreated_Postponed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        CrMemoNo: Code[20];
        IsCreditMemo: Boolean;
    begin
        // [SCENARIO] A return whose order entry is Processed but whose Ecommerce document failed to create the Sales Order waits for the order, so nothing is credited for a sale Business Central never invoiced.
        // [GIVEN] A store that posts returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A Processed Open Order entry for order 93530 whose Ecommerce document is in Error, so no Sales Order or invoice exists
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93530', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Open, CurrentDateTime());
        OrderEntry."Processing Status" := OrderEntry."Processing Status"::Processed;
        OrderEntry.Modify();
        EcomSalesHeader.Init();
        EcomSalesHeader."Entry No." := 0;
        EcomSalesHeader."External No." := '93530';
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Shopify;
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Error;
        EcomSalesHeader."Last Error Message" := 'Sales Blocked must be equal to No';
        EcomSalesHeader.Insert(true);

        // [GIVEN] A Return Order entry of that order refunded 500 by card
        InsertReturnEntry(StoreCode, '3530', '93530', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3530', '93530', Sku, 500));

        // [WHEN] The return entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The return entry is Postponed with a note naming the order, and has spent no retry
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", '93530') > 0, 'The note must name the order: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'Waiting is no failure, so it must not cost a retry.');

        // [THEN] No Return Order or credit memo exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
        _Assert.AreEqual('', LogEntry."Return Order No.", 'The entry must name no Return Order.');
        _Assert.IsFalse(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, SourceDocType::Return, '3530', CrMemoNo, IsCreditMemo), 'Nothing may be posted for the return.');
    end;

    [Test]
    procedure EcomReturn_PostingFailsThenRetries_ReusesItsDraft()
    var
        ShopifyStore: Record "NPR Spfy Store";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Settlement: Record "NPR Spfy Refund Settlement";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
        InvoiceNo: Code[20];
        DraftNo: Code[20];
        AppliedAmount: Decimal;
        RequestsAfterFirstRun: Integer;
    begin
        // [SCENARIO] When posting fails, the entry keeps the draft it built, and the next run posts that draft as it is, without asking Shopify, building another or changing what it settles on the open invoice.
        // [GIVEN] A store that posts returns automatically, and order 93205 of one unit at 100 invoiced with 40 of it still unpaid
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InvoiceNo := _RefundLib.PostShopifyOrderUnpaid(StoreCode, CustomerNo, Sku, LocationCode, '93205', '3255', 1, 100, ShipmentNo);
        _RefundLib.PayInvoicePart(StoreCode, InvoiceNo, 60);

        // [GIVEN] The store has no refund account
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Return Refund G/L Account No." := '';
        ShopifyStore.Modify();

        // [GIVEN] A Return Order entry of that unit refunded 100 by card, whose first run built the draft, applied it to the open 40 and failed at posting the 60 paid out
        InsertReturnEntry(StoreCode, '3205', '93205', LogEntry);
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3205', '93205', '#93205', Sku, '3255', 1, 80, 20, 25, '71001', _ReturnLib.RefundTxnJson('3205', 'shopify_payments', 100, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        ProcessEntry(LogEntry, MockClient);
        _Assert.AreNotEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The first run must fail without a refund account.');
        _Assert.AreNotEqual('', LogEntry."Last Error Message", 'The failure must be recorded.');
        DraftNo := LogEntry."Return Order No.";
        _Assert.AreNotEqual('', DraftNo, 'The entry must keep the draft committed before posting.');
        Settlement.Get(StoreCode, Settlement."Source Doc. Type"::Return, '3205');
        AppliedAmount := Settlement."Applied Amount";
        _Assert.AreEqual(40, AppliedAmount, 'The draft must settle the open 40 of the invoice.');
        RequestsAfterFirstRun := MockClient.RequestCount();

        // [GIVEN] The refund account is then set on the store
        ShopifyStore.Find();
        ShopifyStore."Return Refund G/L Account No." := _ReturnLib.CreateDirectPostingGLAccount();
        ShopifyStore.Modify();

        // [WHEN] The entry is processed again
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The settlement row's applied amount is unchanged
        Settlement.Get(StoreCode, Settlement."Source Doc. Type"::Return, '3205');
        _Assert.AreEqual(AppliedAmount, Settlement."Applied Amount", 'Reusing the draft must not change what it settles.');

        // [THEN] The entry is Processed and still names the same draft
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The retry must post the kept draft: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(DraftNo, LogEntry."Return Order No.", 'The retry must reuse the draft.');

        // [THEN] Exactly one credit memo was posted from that draft, no Return Order is left, and Shopify was not asked again
        SalesCrMemoHeader.SetRange("Return Order No.", DraftNo);
        _Assert.AreEqual(1, SalesCrMemoHeader.Count(), 'Exactly one credit memo from the kept draft.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);
        _Assert.AreEqual(RequestsAfterFirstRun, MockClient.RequestCount(), 'The retry must not fetch from Shopify.');
    end;

    [Test]
    procedure EcomReturn_LegacyCreditMemo_MarkedProcessedWithoutRebuild()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose credit memo is already posted, as the legacy import posts it, is marked Processed without asking Shopify or building anything.
        // [GIVEN] A store and a posted credit memo stamped with the return id
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoWithReturnIds('SCM-ER3206', StoreCode, '3206');

        // [GIVEN] A Return Order entry of the return and a mock with no responses
        InsertReturnEntry(StoreCode, '3206', '93206', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed, Shopify was not asked and no Return Order exists
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'A posted return is done: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A posted return costs no Shopify request.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_LegacyDraft_Adopted()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LegacyDraft: Record "Sales Header";
        ReturnOrder: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order the builder already made for the return, which the entry does not name, is adopted rather than built again.
        // [GIVEN] A store that does not post returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostReturnsAutomatically(StoreCode, false);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93207', '32075', 2);

        // [GIVEN] A Return Order the builder made for return 3207, refunded 500 by card
        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, CardReturnDetail('3207', '93207', Sku, 500), '3207', LegacyDraft), 'The legacy draft must build.');

        // [GIVEN] A Return Order entry of the return that names no draft, and the return answered by the mock
        InsertReturnEntry(StoreCode, '3207', '93207', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3207', '93207', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed and names the adopted draft
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(LegacyDraft."No.", LogEntry."Return Order No.", 'The entry must name the adopted draft.');

        // [THEN] No second Return Order exists
        ReturnOrder.SetRange("Document Type", ReturnOrder."Document Type"::"Return Order");
        ReturnOrder.SetRange("Sell-to Customer No.", CustomerNo);
        _Assert.AreEqual(1, ReturnOrder.Count(), 'Exactly one Return Order must exist.');
    end;

    [Test]
    procedure ProcessDocument_ProcessedReturnWithCreditMemo_IsNotReopened()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Processing a selection with a Processed return entry whose credit memo is posted leaves the entry Processed and does not ask Shopify.
        // [GIVEN] A store, a posted credit memo stamped with return 3208 and a Processed Return Order entry of it
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoWithReturnIds('SCM-ER3208', StoreCode, '3208');
        InsertReturnEntry(StoreCode, '3208', '93208', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry.Modify();
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The selection is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry is still Processed and Shopify was not asked
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must stay Processed.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A finished return must not be imported again.');
    end;

    [Test]
    procedure EcomReturn_GiftCardRefund_ReversesVoucherPayment()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return refunded partly to a gift card gives the gift card share back to the voucher behind it as a reversed payment referencing the credit memo, and no Ecommerce document is created.
        // [GIVEN] A store that posts returns automatically and a voucher behind gift card 3291 that paid 200 of order 93209
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYERV09', StoreCode, '3291', Voucher);
        _ReturnLib.InsertPostedInvoiceWithVoucherPayment('SI-ER3209', StoreCode, '93209', Voucher."No.", 200);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93209', '3259', 2);

        // [GIVEN] A Return Order entry refunded 300 by card and 200 to gift card 3291
        InsertReturnEntry(StoreCode, '3209', '93209', LogEntry);
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3209', '93209', '#93209', Sku, '3259', 2, 400, 100, 25, '71001',
            _ReturnLib.RefundTxnJson('32091', 'shopify_payments', 300, _ReturnLib.Lcy(), '') + ',' + _ReturnLib.RefundTxnJson('32092', 'gift_card', 200, _ReturnLib.Lcy(), '3291'), _ReturnLib.Lcy()));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");

        // [THEN] The voucher has a reversed payment of 200 referencing the credit memo
        _ReturnLib.GetCreditMemoForReturnOrder(LogEntry."Return Order No.", SalesCrMemoHeader);
        VoucherEntry.SetRange("Voucher No.", Voucher."No.");
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::Payment);
        VoucherEntry.SetRange(Correction, true);
        VoucherEntry.SetRange("Document No.", SalesCrMemoHeader."No.");
        _Assert.IsTrue(VoucherEntry.FindFirst(), 'A reversed payment entry must reference the credit memo.');
        _Assert.AreEqual(200, VoucherEntry.Amount, 'The reversal gives back the gift card share.');

        // [THEN] No Ecommerce document exists for the return
        EcomSalesHeader.SetRange("External No.", '3209');
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::"Return Order");
        _Assert.IsTrue(EcomSalesHeader.IsEmpty(), 'A return must not go through the Ecommerce document flow.');
    end;

    [Test]
    procedure EcomReturn_BlankOrderId_DerivedBeforeWaitCheck()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return entry logged without its order id takes the id from Shopify's return detail before the wait check, so it still waits for its order's unprocessed entry rather than building.
        // [GIVEN] A store and a Ready Order entry for order 93210
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93210', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Return Order entry of that order with a blank order id and no stored data, and Shopify answering the return
        InsertReturnEntry(StoreCode, '3210', '', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3210', '93210', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry carries the order id and waits for the order's entry
        _Assert.AreEqual('93210', LogEntry."Shopify Order Id", 'The order id must be taken from the return detail.');
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", Format(OrderEntry."Entry No.")) > 0, 'The note must name the order''s entry: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order was built
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_BlankOrderId_TakenFromStoredOrderData()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return entry logged without its order id but holding the return detail an earlier run stored takes the order id from it without asking Shopify.
        // [GIVEN] A store and a Ready Order entry for order 93211
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93211', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Return Order entry of that order with a blank order id, storing the return detail of an earlier run, and a mock with no responses
        InsertReturnEntry(StoreCode, '3211', '', LogEntry);
        _ImportLib.WriteOrderDataText(LogEntry, '{"data":{"order":{"id":"gid://shopify/Order/93211","name":"#93211"}}}');

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry carries the order id, waits for the order's entry, and Shopify was not asked
        _Assert.AreEqual('93211', LogEntry."Shopify Order Id", 'The order id must be taken from the stored data.');
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Stored data costs no Shopify request.');
    end;

    [Test]
    procedure EcomReturn_BlankOrderId_TakenFromSettlement()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        LegacyDraft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return entry logged without its order id, whose return already has a draft, takes the order id from the draft's settlement row without asking Shopify.
        // [GIVEN] A store and a Return Order the builder made for return 3212 of order 93212
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93212', '32125', 2);

        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, CardReturnDetail('3212', '93212', Sku, 500), '3212', LegacyDraft), 'The legacy draft must build.');

        // [GIVEN] A Ready Order entry for order 93212
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93212', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Return Order entry of the return with a blank order id and a mock with no responses
        InsertReturnEntry(StoreCode, '3212', '', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry carries the order id, waits for the order's entry, and Shopify was not asked
        _Assert.AreEqual('93212', LogEntry."Shopify Order Id", 'The order id must be taken from the settlement row.');
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A stored order id costs no Shopify request.');
    end;

    [Test]
    procedure EcomReturn_FailureAfterWait_IsAnErrorWithoutTheWaitingNote()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        EmptyMock: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return entry that waited and then fails on its next run is recorded as a failure with its error, costs one retry and no longer carries the waiting note.
        // [GIVEN] A store and a Ready Order entry for order 93213
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93213', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Return Order entry of that order, Postponed by a first run because the order's entry is not processed
        InsertReturnEntry(StoreCode, '3213', '93213', LogEntry);
        ProcessEntry(LogEntry, MockClient);
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The first run must wait for the order: ' + LogEntry."Last Error Message");

        // [GIVEN] The order's entry is then Processed
        OrderEntry.Find();
        OrderEntry."Processing Status" := OrderEntry."Processing Status"::Processed;
        OrderEntry.Modify();

        // [WHEN] The return entry is processed again and Shopify does not answer
        ProcessEntry(LogEntry, EmptyMock);

        // [THEN] The entry is not Postponed and carries the error
        _Assert.AreNotEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'A failed run must not count as another wait.');
        _Assert.IsFalse(LogEntry.Postponed, 'A failed run must not keep the entry postponed.');
        _Assert.AreNotEqual('', LogEntry."Last Error Message", 'The failure must be recorded.');

        // [THEN] The waiting note is gone and one retry is spent
        _Assert.AreEqual('', LogEntry."Outcome Note", 'The note of the earlier wait no longer applies.');
        _Assert.AreEqual(1, LogEntry."Process Retry Count", 'A failure costs one retry.');
    end;

    [Test]
    procedure ProcessDocument_ProcessedReturnWithDraft_IsNotReopened()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Draft: Record "Sales Header";
        EmptyMock: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Processing a selection with a Processed return entry whose return has an unposted draft leaves the entry as it is: not reopened, Shopify not asked, retry count kept.
        // [GIVEN] A store and a Return Order the builder made for return 3214
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93214', '32145', 2);

        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, CardReturnDetail('3214', '93214', Sku, 500), '3214', Draft), 'The draft must build.');

        // [GIVEN] A Processed Return Order entry of the return that names no draft and has spent 2 retries
        InsertReturnEntry(StoreCode, '3214', '93214', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Process Retry Count" := 2;
        LogEntry.Modify();
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(EmptyMock);
        Commit();

        // [WHEN] The selection is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry is still Processed with its retry count, and Shopify was not asked
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must stay Processed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(2, LogEntry."Process Retry Count", 'A reopen would reset the retry count.');
        _Assert.AreEqual(0, EmptyMock.RequestCount(), 'A return with a draft must not be imported again.');
    end;

    [Test]
    procedure EcomReturn_ShopifyEcomReturnHeader_GenericEngineRefusesToBuildADocument()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Shopify Ecommerce Return Order document is never turned into a Return Order by the generic Ecommerce engine, because Shopify returns are processed by the refund engine.
        // [GIVEN] A Shopify Ecommerce Return Order document built by the removed path
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3211', EcomSalesHeader);

        // [WHEN] The generic Ecommerce engine processes it
        asserterror EcomSalesDocImplV2.Process(EcomSalesHeader);

        // [THEN] It is refused with the instruction to cancel the document
        _Assert.ExpectedError('Cancel the Ecommerce document');

        // [THEN] No sales document was created from it
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        _Assert.IsTrue(SalesHeader.IsEmpty(), 'No Sales Header may be created from a Shopify Ecommerce return.');
    end;

    [Test]
    procedure EcomReturn_ShopifyEcomReturnHeader_StampingASalesHeaderIsAProgrammingBug()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Stamping a Sales Header from a Shopify Ecommerce Return Order document is a programming bug, because no such header can be built legitimately any more.
        // [GIVEN] A Shopify Ecommerce Return Order document
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3212', EcomSalesHeader);

        // [WHEN] The Shopify stamp is assigned for it
        asserterror SpfyEventLogDocProcessr.AssignShopifyIDAndRefreshShopifySalesHeaderDimensions(SalesHeader, EcomSalesHeader);

        // [THEN] The error is a programming bug
        _Assert.ExpectedError('This is a programming bug');
    end;

    [Test]
    procedure EcomReturn_OldEcomReturnOrder_RetypedThenAdoptedWithoutASecondOne()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OldReturnOrder: Record "Sales Header";
        ReturnOrder: Record "Sales Header";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        Settlement: Record "NPR Spfy Refund Settlement";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order the removed Ecommerce path built, stamped Entry ID and backed by an Ecommerce return document, is re-typed by the upgrade and then adopted, so no second Return Order is built.
        // [GIVEN] A store that does not post returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostReturnsAutomatically(StoreCode, false);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93225', '32255', 2);

        // [GIVEN] A Return Order for return 3225 in the old shape: stamped Entry ID, an Ecommerce return document as its only evidence
        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, CardReturnDetail('3225', '93225', Sku, 500), '3225', OldReturnOrder), 'The draft must build.');
        ShopifyAssignedID.SetRange("BC Record ID", OldReturnOrder.RecordId());
        ShopifyAssignedID.SetRange("Shopify ID Type", "NPR Spfy ID Type"::"Return ID");
        ShopifyAssignedID.FindFirst();
        ShopifyAssignedID."Shopify ID Type" := "NPR Spfy ID Type"::"Entry ID";
        ShopifyAssignedID.Modify();
        Settlement.SetRange("Shopify Store Code", StoreCode);
        Settlement.SetRange("Shopify Id", '3225');
        Settlement.DeleteAll();
        InsertShopifyEcomReturnHeader('3225', EcomSalesHeader);

        // [GIVEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [GIVEN] A Return Order entry of the return, answered by the mock
        InsertReturnEntry(StoreCode, '3225', '93225', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3225', '93225', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed and names the old Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(OldReturnOrder."No.", LogEntry."Return Order No.", 'The entry must name the old Return Order.');

        // [THEN] No second Return Order exists
        ReturnOrder.SetRange("Document Type", ReturnOrder."Document Type"::"Return Order");
        ReturnOrder.SetRange("Sell-to Customer No.", CustomerNo);
        _Assert.AreEqual(1, ReturnOrder.Count(), 'Exactly one Return Order must exist.');
    end;

    [Test]
    procedure EventLogDetails_ProcessedReturnEntry_ShowsReturnOrderAndReturnPipeline()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        Details: JsonObject;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The details of a Processed Return Order entry name its Return Order and show the return pipeline, with none of the order steps.
        // [GIVEN] A Processed Return Order entry naming a Return Order
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3220', '93220', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Return Order No." := 'SR-3220';
        LogEntry.Modify();

        // [WHEN] The details are built
        Details := SpfyEventLogDetails.BuildDetails(LogEntry);

        // [THEN] The Return Order is present and there is no outcome note
        _Assert.AreEqual('SR-3220', DetailText(Details, 'returnOrderNo'), 'The details must name the Return Order.');
        _Assert.AreEqual('', DetailText(Details, 'outcomeNote'), 'A return without a note must not show one.');

        // [THEN] None of the order steps are present, the return order step is done and the last step is a done completed step
        _Assert.IsFalse(HasStep(Details, 'ecomDoc'), 'A return has no ecommerce document step.');
        _Assert.IsFalse(HasStep(Details, 'salesDoc'), 'A return has no sales document step.');
        _Assert.AreEqual('done', StepState(Details, 'returnOrder'), 'The return order step must be done.');
        _Assert.AreEqual('completed', LastStepKey(Details), 'The last step must be the completed step.');
        _Assert.AreEqual('done', StepState(Details, 'completed'), 'The completed step must be done.');
    end;

    [Test]
    procedure EventLogDetails_NothingToCreditReturnEntry_ShowsOutcomeNoteAndFinishes()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        Details: JsonObject;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The details of a Nothing to Credit return entry show the outcome note and a finished pipeline.
        // [GIVEN] A Nothing to Credit Return Order entry with an outcome note
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3221', '93221', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::"Nothing to Credit";
        LogEntry."Outcome Note" := 'The return was not refunded.';
        LogEntry.Modify();

        // [WHEN] The details are built
        Details := SpfyEventLogDetails.BuildDetails(LogEntry);

        // [THEN] The note is present and there is no Return Order
        _Assert.AreEqual('The return was not refunded.', DetailText(Details, 'outcomeNote'), 'The details must show the outcome note.');
        _Assert.AreEqual('', DetailText(Details, 'returnOrderNo'), 'No Return Order was named.');

        // [THEN] The order steps are absent, the nothing to credit step is done and the completed step is done
        _Assert.IsFalse(HasStep(Details, 'ecomDoc'), 'A return has no ecommerce document step.');
        _Assert.IsFalse(HasStep(Details, 'salesDoc'), 'A return has no sales document step.');
        _Assert.AreEqual('done', StepState(Details, 'nothingToCredit'), 'The nothing to credit step must be done.');
        _Assert.AreEqual('completed', LastStepKey(Details), 'The last step must be the completed step.');
        _Assert.AreEqual('done', StepState(Details, 'completed'), 'The completed step must be done.');
    end;

    [Test]
    procedure EventLogDetails_ProcessedReturnWithoutReturnOrder_ShowsAlreadyCreditedAsDone()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        Details: JsonObject;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Processed return entry that names no Return Order was already credited, and the details show that as a done step, not a pending one.
        // [GIVEN] A Processed Return Order entry with a blank Return Order No.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3223', '93223', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Return Order No." := '';
        LogEntry.Modify();

        // [WHEN] The details are built
        Details := SpfyEventLogDetails.BuildDetails(LogEntry);

        // [THEN] No return order step is pending, the already credited step is done and the completed step is done
        _Assert.IsFalse(HasStep(Details, 'returnOrder'), 'There must be no return order step.');
        _Assert.AreEqual('done', StepState(Details, 'alreadyCredited'), 'The already credited step must be done.');
        _Assert.AreEqual('completed', LastStepKey(Details), 'The last step must be the completed step.');
        _Assert.AreEqual('done', StepState(Details, 'completed'), 'The completed step must be done.');
    end;

    [Test]
    procedure EventLogDetails_OrderEntry_KeepsOrderStepsAndShowsNoReturnRows()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        Details: JsonObject;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The details of an order entry still have the ecommerce document step and show no outcome or return order rows.
        // [GIVEN] An order entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(LogEntry, StoreCode, '93222', LogEntry."Document Type"::Order, LogEntry."Document Status"::Open, CurrentDateTime());

        // [WHEN] The details are built
        Details := SpfyEventLogDetails.BuildDetails(LogEntry);

        // [THEN] The ecommerce document step is there and there is no outcome note or Return Order
        _Assert.IsTrue(HasStep(Details, 'ecomDoc'), 'An order entry must keep the ecommerce document step.');
        _Assert.IsFalse(HasStep(Details, 'returnOrder'), 'An order entry has no return order step.');
        _Assert.AreEqual('', DetailText(Details, 'outcomeNote'), 'An order entry shows no outcome note.');
        _Assert.AreEqual('', DetailText(Details, 'returnOrderNo'), 'An order entry shows no Return Order.');
    end;

    local procedure DetailText(Details: JsonObject; PropertyKey: Text): Text
    var
        ValueToken: JsonToken;
    begin
        if Details.Get(PropertyKey, ValueToken) then
            exit(ValueToken.AsValue().AsText());
    end;

    local procedure FindStep(Details: JsonObject; StepKey: Text; var Step: JsonObject): Boolean
    var
        StepsToken: JsonToken;
        StepToken: JsonToken;
        KeyToken: JsonToken;
    begin
        Details.Get('steps', StepsToken);
        foreach StepToken in StepsToken.AsArray() do begin
            StepToken.AsObject().Get('key', KeyToken);
            if KeyToken.AsValue().AsText() = StepKey then begin
                Step := StepToken.AsObject();
                exit(true);
            end;
        end;
    end;

    local procedure HasStep(Details: JsonObject; StepKey: Text): Boolean
    var
        Step: JsonObject;
    begin
        exit(FindStep(Details, StepKey, Step));
    end;

    local procedure StepState(Details: JsonObject; StepKey: Text): Text
    var
        Step: JsonObject;
        StateToken: JsonToken;
    begin
        _Assert.IsTrue(FindStep(Details, StepKey, Step), StrSubstNo('Step %1 is missing.', StepKey));
        Step.Get('state', StateToken);
        exit(StateToken.AsValue().AsText());
    end;

    local procedure LastStepKey(Details: JsonObject): Text
    var
        StepsToken: JsonToken;
        StepToken: JsonToken;
        KeyToken: JsonToken;
    begin
        Details.Get('steps', StepsToken);
        StepsToken.AsArray().Get(StepsToken.AsArray().Count() - 1, StepToken);
        StepToken.AsObject().Get('key', KeyToken);
        exit(KeyToken.AsValue().AsText());
    end;

    [Test]
    procedure EcomReturn_ClosedBeforeStartDate_LeftToManualHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        ReturnOrder: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order entry whose return closed before the store's Get Returns Starting From ends Nothing to Credit with a note that it is left to manual handling, without a Return Order and without asking Shopify.
        // [GIVEN] A store that starts returns on 2026-01-01
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);

        // [GIVEN] A Ready Return Order entry of return 3401 that closed on 2025-12-01
        InsertReturnEntry(StoreCode, '3401', '93401', LogEntry);
        LogEntry."Closed Date-Time" := CreateDateTime(20251201D, 100000T);
        LogEntry.Modify();

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the note names the store field and manual handling
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The entry must be Nothing to Credit: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", ShopifyStore.FieldCaption("Get Returns Starting From")) > 0, 'The note must name the store field: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'manual') > 0, 'The note must say the return is left to manual handling: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order exists and Shopify was not asked
        ReturnOrder.SetRange("Document Type", ReturnOrder."Document Type"::"Return Order");
        ReturnOrder.SetRange("Sell-to Customer No.", CustomerNo);
        _Assert.IsTrue(ReturnOrder.IsEmpty(), 'No Return Order may be built.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked.');
    end;

    [Test]
    procedure EcomReturn_Discovery_SkipsReturnClosedBeforeStartDate()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        OldReturn: JsonToken;
        NewReturn: JsonToken;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The Ecommerce discovery does not log a closed return that closed before the store's Get Returns Starting From, but logs one that closed after it.
        // [GIVEN] A store that starts returns on 2026-01-01
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);

        // [GIVEN] A closed return 3402 that closed on 2025-12-01 and a closed return 3403 that closed on 2026-02-01
        OldReturn.ReadFrom('{"id":"gid://shopify/Return/3402","name":"#93402-R1","status":"CLOSED","createdAt":"2025-11-30T10:00:00Z","closedAt":"2025-12-01T10:00:00Z"}');
        NewReturn.ReadFrom('{"id":"gid://shopify/Return/3403","name":"#93403-R1","status":"CLOSED","createdAt":"2026-01-30T10:00:00Z","closedAt":"2026-02-01T10:00:00Z"}');

        // [WHEN] The discovery handles both returns
        SpfyOrderImportJQ.ProcessReturn(ShopifyStore, 'gid://shopify/Order/93402', OldReturn);
        SpfyOrderImportJQ.ProcessReturn(ShopifyStore, 'gid://shopify/Order/93403', NewReturn);

        // [THEN] Only the return that closed after the start date is logged
        LogEntry.SetRange("Store Code", StoreCode);
        LogEntry.SetRange("Document Type", LogEntry."Document Type"::"Return Order");
        LogEntry.SetRange("Shopify ID", '3402');
        _Assert.IsTrue(LogEntry.IsEmpty(), 'A return closed before the start date must not be logged.');
        LogEntry.SetRange("Shopify ID", '3403');
        _Assert.IsFalse(LogEntry.IsEmpty(), 'A return closed after the start date must be logged.');
    end;

    [Test]
    procedure EcomReturn_ClosedExactlyAtStartDate_IsImported()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order entry whose return closed exactly at the store's Get Returns Starting From is imported, as the legacy poll keeps a return closed at or after the start date.
        // [GIVEN] A store that starts returns on 2026-01-01
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93404', '34045', 2);

        // [GIVEN] A Ready Return Order entry of return 3404, refunded 500 by card, that closed exactly at the start date
        InsertReturnEntry(StoreCode, '3404', '93404', LogEntry);
        LogEntry."Closed Date-Time" := ShopifyStore."Get Returns Starting From";
        LogEntry.Modify();
        MockClient.AddResponse('GetReturn', CardReturnDetail('3404', '93404', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed and names its Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'A return closed at the start date must be imported: ' + LogEntry."Outcome Note" + LogEntry."Last Error Message");
        _Assert.AreNotEqual('', LogEntry."Return Order No.", 'The entry must name the Return Order.');
    end;

    [Test]
    procedure EcomReturn_Discovery_LogsReturnClosedExactlyAtStartDate()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        ReturnNode: JsonToken;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        StartText: Text;
    begin
        // [SCENARIO] The Ecommerce discovery logs a closed return that closed exactly at the store's Get Returns Starting From, as the legacy poll keeps a return closed at or after the start date.
        // [GIVEN] A store that starts returns on 2026-01-01
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);

        // [GIVEN] A closed return 3405 that closed exactly at the start date
        StartText := Format(ShopifyStore."Get Returns Starting From", 0, 9);
        ReturnNode.ReadFrom('{"id":"gid://shopify/Return/3405","name":"#93405-R1","status":"CLOSED","createdAt":"' + StartText + '","closedAt":"' + StartText + '"}');

        // [WHEN] The discovery handles the return
        SpfyOrderImportJQ.ProcessReturn(ShopifyStore, 'gid://shopify/Order/93405', ReturnNode);

        // [THEN] The return is logged
        LogEntry.SetRange("Store Code", StoreCode);
        LogEntry.SetRange("Document Type", LogEntry."Document Type"::"Return Order");
        LogEntry.SetRange("Shopify ID", '3405');
        _Assert.IsFalse(LogEntry.IsEmpty(), 'A return closed at the start date must be logged.');
    end;

    [Test]
    procedure Upgrade_HoldReturnOrderEntries_HoldsUnfinishedReturnEntriesOnly()
    var
        ReadyEntry: Record "NPR Spfy Event Log Entry";
        ErrorEntry: Record "NPR Spfy Event Log Entry";
        PostponedEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        ProcessedEntry: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade holds Ready, Error and Postponed Return Order entries for review in Error with a note and no spent retries, and leaves Order entries and Processed Return Order entries alone.
        // [GIVEN] A store and Return Order entries that are Ready, in Error and Postponed, an Order entry that is Ready and a Processed Return Order entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3501', '93501', ReadyEntry);
        InsertReturnEntry(StoreCode, '3502', '93502', ErrorEntry);
        ErrorEntry."Processing Status" := ErrorEntry."Processing Status"::Error;
        ErrorEntry."Last Error Message" := 'An old error';
        ErrorEntry."Process Retry Count" := 1;
        ErrorEntry.Modify();
        InsertReturnEntry(StoreCode, '3503', '93503', PostponedEntry);
        PostponedEntry."Processing Status" := PostponedEntry."Processing Status"::Postponed;
        PostponedEntry.Postponed := true;
        PostponedEntry."Not Before Date-Time" := CurrentDateTime() + 3600000;
        PostponedEntry.Modify();
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93504', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());
        InsertReturnEntry(StoreCode, '3505', '93505', ProcessedEntry);
        ProcessedEntry."Processing Status" := ProcessedEntry."Processing Status"::Processed;
        ProcessedEntry.Modify();

        // [WHEN] The upgrade step runs
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [THEN] The three unfinished Return Order entries are held for review in Error with the note, today's date, no retries spent and no postponement
        AssertHeld(ReadyEntry."Entry No.");
        AssertHeld(ErrorEntry."Entry No.");
        AssertHeld(PostponedEntry."Entry No.");

        // [THEN] The Order entry and the Processed Return Order entry are untouched
        OrderEntry.Get(OrderEntry."Entry No.");
        _Assert.AreEqual(OrderEntry."Processing Status"::Ready, OrderEntry."Processing Status", 'An Order entry must stay Ready.');
        _Assert.AreEqual('', OrderEntry."Last Error Message", 'An Order entry must carry no note.');
        _Assert.AreEqual(OrderEntry."Review Status"::" ", OrderEntry."Review Status", 'An Order entry must not be held.');
        ProcessedEntry.Get(ProcessedEntry."Entry No.");
        _Assert.AreEqual(ProcessedEntry."Processing Status"::Processed, ProcessedEntry."Processing Status", 'A Processed entry must stay Processed.');
        _Assert.AreEqual('', ProcessedEntry."Last Error Message", 'A Processed entry must carry no note.');
        _Assert.AreEqual(ProcessedEntry."Review Status"::" ", ProcessedEntry."Review Status", 'A Processed entry must not be held.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_SkippedByJob()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order entry held by the upgrade is not selected by the processing job.
        // [GIVEN] A store and a Ready Return Order entry that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3506', '93506', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [WHEN] The job's filter is applied
        SpfyEventDocProcessorJQ.ApplyProcessableEventLogFilters(JobEntries, '');
        JobEntries.SetRange("Entry No.", LogEntry."Entry No.");

        // [THEN] The held entry is not selected
        _Assert.IsTrue(JobEntries.IsEmpty(), 'The job must skip a held entry.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_ProcessedExplicitly_IsReleasedAndProcessed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        PageEntries: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        NoErrors: Boolean;
    begin
        // [SCENARIO] A Return Order entry held by the upgrade is released and processed normally when the user processes it from the event log.
        // [GIVEN] A store and a Ready Return Order entry refunded 500 by card that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3507', '93507', LogEntry);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93507', '35075', 2);

        MockClient.AddResponse('GetReturn', CardReturnDetail('3507', '93507', Sku, 500));
        SpfyAppUpgrade.HoldReturnOrderEntries();
        PageEntries.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The user processes the entry from the event log
        NoErrors := SpfyEventLogDocProcessr.ProcessLogEntries(PageEntries);

        // [THEN] The entry is no longer held
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Review Status"::" ", LogEntry."Review Status", 'Process must release the held entry.');

        // [THEN] The entry is Processed and names its Return Order
        _Assert.IsTrue(NoErrors, 'Processing the held entry must succeed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.AreNotEqual('', LogEntry."Return Order No.", 'The entry must name the Return Order.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_ReturnsMarkerRewound_StaysOutOfTheJobAndTheCount()
    var
        HeldEntry: Record "NPR Spfy Event Log Entry";
        FailedEntry: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        SpfyStore: Record "NPR Spfy Store";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        RewindStoreCode: Code[20];
        NowDT: DateTime;
        DiscardedCount: Integer;
    begin
        // [SCENARIO] Rewinding a store's returns marker leaves a held Return Order entry out of the job and out of the count of entries it gives a fresh start.
        // [GIVEN] A store of its own whose returns marker is now
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        RewindStoreCode := 'SPFYHELDRW';
        _ImportLib.CreateStore(RewindStoreCode);
        SpfyStore.Get(RewindStoreCode);
        NowDT := RoundDateTime(CurrentDateTime(), 1000);
        SpfyStore.SetLastReturnsImportedAt(NowDT);

        // [GIVEN] A Ready Return Order entry of the store that the upgrade holds
        InsertReturnEntry(RewindStoreCode, '3508', '93508', HeldEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [GIVEN] A Return Order entry of the store logged after the upgrade that failed and ran out of retries
        _ImportLib.InsertOrderLogEntry(FailedEntry, RewindStoreCode, '3509', FailedEntry."Document Type"::"Return Order", FailedEntry."Document Status"::Closed, NowDT);
        _ImportLib.SetFailedWithOrderData(FailedEntry, 99);

        // [WHEN] The operator moves the store's returns marker back two hours
        DiscardedCount := SpfyEventLogMgt.RewindImportMarker(RewindStoreCode, "NPR SpfyEventLogDocType"::"Return Order", NowDT - 7200000);

        // [THEN] The held entry is not selected by the job
        SpfyEventDocProcessorJQ.ApplyProcessableEventLogFilters(JobEntries, '');
        JobEntries.SetRange("Entry No.", HeldEntry."Entry No.");
        _Assert.IsTrue(JobEntries.IsEmpty(), 'The job must skip a held entry after the returns marker is rewound.');

        // [THEN] Only the failed entry is given a fresh start and counted, and the held entry stays held
        _Assert.AreEqual(1, DiscardedCount, 'The rewind must count the failed entry only, not the held one.');
        FailedEntry.Get(FailedEntry."Entry No.");
        _Assert.AreEqual(0, FailedEntry."Process Retry Count", 'The failed entry must get a fresh start.');
        HeldEntry.Get(HeldEntry."Entry No.");
        _Assert.AreEqual(HeldEntry."Review Status"::"Held for Review", HeldEntry."Review Status", 'The entry must stay held.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_MaxRetryCountRaised_StaysOutOfTheJob()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        SpfyIntegrationSetup: Record "NPR Spfy Integration Setup";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        OriginalMaxRetryCount: Integer;
        Selected: Boolean;
    begin
        // [SCENARIO] Raising the maximum retry count does not release a held Return Order entry to the processing job.
        // [GIVEN] A store and a Ready Return Order entry that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3510', '93510', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [GIVEN] The maximum retry count is raised by ten, and the setup is read anew as the job does on every cycle
        SpfyIntegrationSetup.Get();
        OriginalMaxRetryCount := SpfyIntegrationSetup."Max Doc Process Retry Count";
        SpfyIntegrationSetup."Max Doc Process Retry Count" := OriginalMaxRetryCount + 10;
        SpfyIntegrationSetup.Modify();
        SpfyIntegrationMgt.SetRereadSetup();

        // [WHEN] The job's filter is applied
        SpfyEventDocProcessorJQ.ApplyProcessableEventLogFilters(JobEntries, '');
        JobEntries.SetRange("Entry No.", LogEntry."Entry No.");
        Selected := not JobEntries.IsEmpty();

        // The setting is restored before asserting, so a failure does not leak into later tests.
        SpfyIntegrationSetup.Get();
        SpfyIntegrationSetup."Max Doc Process Retry Count" := OriginalMaxRetryCount;
        SpfyIntegrationSetup.Modify();
        SpfyIntegrationMgt.SetRereadSetup();

        // [THEN] The held entry is not selected
        _Assert.IsFalse(Selected, 'The job must skip a held entry after the maximum retry count is raised.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_GetOrderFromShopify_StaysOutOfTheJob()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        DiscardedCount: Integer;
    begin
        // [SCENARIO] Get Order from Shopify on a held Return Order entry drops its stored data and retry count, but the entry stays held and out of the processing job.
        // [GIVEN] A store and a Ready Return Order entry that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3511', '93511', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [WHEN] The user runs Get Order from Shopify on the entry
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        DiscardedCount := SpfyEventLogMgt.DiscardStoredOrderData(Selection);

        // [THEN] The held entry is not selected by the job
        SpfyEventDocProcessorJQ.ApplyProcessableEventLogFilters(JobEntries, '');
        JobEntries.SetRange("Entry No.", LogEntry."Entry No.");
        _Assert.IsTrue(JobEntries.IsEmpty(), 'The job must skip a held entry after Get Order from Shopify.');

        // [THEN] The entry was counted and is still held
        _Assert.AreEqual(1, DiscardedCount, 'The selected entry must be counted.');
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Review Status"::"Held for Review", LogEntry."Review Status", 'The entry must stay held.');
    end;

    [Test]
    procedure EcomReturn_AdoptedDraftWithSettlementRow_KeepsItsAppliedAmount()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Settlement: Record "NPR Spfy Refund Settlement";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        Draft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
        InvoiceNo: Code[20];
        Detail: Text;
    begin
        // [SCENARIO] A draft that the other path built with a settlement row applied to an open invoice keeps that applied amount when the entry adopts it, and posts.
        // [GIVEN] A store that posts returns automatically, and order 93217 of one unit at 100 invoiced with 40 of it still unpaid
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InvoiceNo := _RefundLib.PostShopifyOrderUnpaid(StoreCode, CustomerNo, Sku, LocationCode, '93217', '3267', 1, 100, ShipmentNo);
        _RefundLib.PayInvoicePart(StoreCode, InvoiceNo, 60);

        // [GIVEN] A Return Order the builder made for return 3217 refunded 100 by card, applied to the open 40
        Detail := _ReturnLib.ReturnDetailResponse('3217', '93217', '#93217', Sku, '3267', 1, 80, 20, 25, '71001', _ReturnLib.RefundTxnJson('3217', 'shopify_payments', 100, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy());
        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, Detail, '3217', Draft), 'The draft must build.');
        Settlement.Get(StoreCode, Settlement."Source Doc. Type"::Return, '3217');
        _Assert.AreEqual(40, Settlement."Applied Amount", 'The draft must settle the open 40 of the invoice.');

        // [GIVEN] A Return Order entry of the return that names no draft
        InsertReturnEntry(StoreCode, '3217', '93217', LogEntry);
        MockClient.AddResponse('GetReturn', Detail);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry adopted the draft and is Processed
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(Draft."No.", LogEntry."Return Order No.", 'The entry must adopt the draft.');

        // [THEN] The settlement row still applies 40 and the credit memo was posted from the draft
        Settlement.Get(StoreCode, Settlement."Source Doc. Type"::Return, '3217');
        _Assert.AreEqual(40, Settlement."Applied Amount", 'Adopting the draft must keep what it settles.');
        SalesCrMemoHeader.SetRange("Return Order No.", Draft."No.");
        _Assert.AreEqual(1, SalesCrMemoHeader.Count(), 'Exactly one credit memo from the adopted draft.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_WaitingAfterExplicitProcess_IsPickedUpByJobAgain()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        PageEntries: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A held return entry that the user processes and that then has to wait for its order's entry is Postponed with no spent retries, so the job takes it up again once the wait is over.
        // [GIVEN] A store, a Ready Order entry for order 93218 and a Return Order entry of that order that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93218', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());
        InsertReturnEntry(StoreCode, '3218', '93218', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();
        PageEntries.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The user processes the held entry from the event log
        SpfyEventLogDocProcessr.ProcessLogEntries(PageEntries);

        // [THEN] The entry is released and Postponed with no retries spent
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Review Status"::" ", LogEntry."Review Status", 'Process must release the held entry.');
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'Waiting must spend no retries.');

        // [THEN] The job's filter selects it once its wait time has passed
        SpfyEventDocProcessorJQ.ApplyProcessableEventLogFilters(JobEntries, '');
        JobEntries.SetFilter("Not Before Date-Time", '<=%1', LogEntry."Not Before Date-Time");
        JobEntries.SetRange("Entry No.", LogEntry."Entry No.");
        _Assert.IsFalse(JobEntries.IsEmpty(), 'The job must pick the waiting entry up again.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_MarkedCreditedByHand_ClosedWithoutADocument()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        PostedDocNo: Code[20];
    begin
        // [SCENARIO] Marking a held Return Order entry as credited by hand closes it as Nothing to Credit with a note naming the user, keeps the row, creates no document and keeps it out of the processing job.
        // [GIVEN] A store and a Ready Return Order entry of return 3512 that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3512', '93512', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The entry is kept, Nothing to Credit, Credited by Hand, carries no error and its note names the user
        _Assert.IsTrue(LogEntry.Get(LogEntry."Entry No."), 'The marked entry must be kept as the record.');
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The marked entry must be Nothing to Credit.');
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The marked entry must be Credited by Hand.');
        _Assert.AreEqual('', LogEntry."Last Error Message", 'The marked entry must carry no error.');
        _Assert.AreEqual(0D, LogEntry."Last Error Date", 'The marked entry must carry no error date.');
        _Assert.IsFalse(LogEntry.Postponed, 'The marked entry must not be postponed.');
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", UserId()) > 0, 'The note must name the user who marked the entry: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order or posted document exists for the return
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3512', SalesHeader), 'Marking must not create a Return Order.');
        _Assert.IsFalse(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3512', PostedDocNo), 'Marking must not post a document.');

        // [THEN] The job does not select the entry
        SpfyEventDocProcessorJQ.ApplyProcessableEventLogFilters(JobEntries, '');
        JobEntries.SetRange("Entry No.", LogEntry."Entry No.");
        _Assert.IsTrue(JobEntries.IsEmpty(), 'The job must skip an entry marked as credited by hand.');
    end;

    [Test]
    procedure Upgrade_MarkCreditedByHand_SelectionWithEntryNotHeld_ErrorsAndChangesNothing()
    var
        HeldEntry: Record "NPR Spfy Event Log Entry";
        NotHeldEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        NotHeldErr: Label '%1 %2 is not %3', Locked = true;
    begin
        // [SCENARIO] Marking a selection as credited by hand is refused when the selection holds an entry that is not held for review, and no entry of the selection is changed.
        // [GIVEN] A store, a Return Order entry of return 3513 that the upgrade holds and a Ready Return Order entry of return 3514 logged after the upgrade
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3513', '93513', HeldEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();
        InsertReturnEntry(StoreCode, '3514', '93514', NotHeldEntry);
        // asserterror rolls back everything not committed.
        Commit();

        // [WHEN] The user marks both entries as credited by hand
        Selection.SetFilter("Entry No.", '%1|%2', HeldEntry."Entry No.", NotHeldEntry."Entry No.");
        asserterror SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The marking is refused, naming the entry that is not held
        _Assert.ExpectedError(StrSubstNo(NotHeldErr, NotHeldEntry.TableCaption(), NotHeldEntry."Entry No.", Format(NotHeldEntry."Review Status"::"Held for Review")));

        // [THEN] The held entry is still held in Error and the other entry is still Ready without a note
        _Assert.IsTrue(HeldEntry.Get(HeldEntry."Entry No."), 'The held entry must be kept.');
        _Assert.AreEqual(HeldEntry."Review Status"::"Held for Review", HeldEntry."Review Status", 'The held entry must stay held.');
        _Assert.AreEqual(HeldEntry."Processing Status"::Error, HeldEntry."Processing Status", 'The held entry must stay in Error.');
        _Assert.IsTrue(NotHeldEntry.Get(NotHeldEntry."Entry No."), 'The entry that is not held must be kept.');
        _Assert.AreEqual(NotHeldEntry."Processing Status"::Ready, NotHeldEntry."Processing Status", 'The entry that is not held must stay Ready.');
        _Assert.AreEqual('', NotHeldEntry."Outcome Note", 'The entry that is not held must carry no note.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntry_Delete_IsRefused()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ReviewedEntryDeleteErr: Label 'You cannot delete %1 %2 because its %3 is %4.', Locked = true;
    begin
        // [SCENARIO] A Return Order entry held for review cannot be deleted, because its row is what stops discovery from logging the return again.
        // [GIVEN] A store and a Ready Return Order entry of return 3515 that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3515', '93515', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();
        LogEntry.Get(LogEntry."Entry No.");
        // asserterror rolls back everything not committed.
        Commit();

        // [WHEN] The user deletes the entry
        asserterror LogEntry.Delete(true);

        // [THEN] The delete is refused and the entry is kept
        _Assert.ExpectedError(StrSubstNo(ReviewedEntryDeleteErr, LogEntry.TableCaption(), LogEntry."Entry No.", LogEntry.FieldCaption("Review Status"), Format(LogEntry."Review Status"::"Held for Review")));
        _Assert.IsTrue(LogEntry.Get(LogEntry."Entry No."), 'The held entry must be kept.');
    end;

    [Test]
    procedure EcomReturn_EntryNeverReviewed_Delete_IsAllowed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order entry that was never reviewed (blank Review Status) can still be deleted.
        // [GIVEN] A store and a Ready Return Order entry of return 3517 that was never reviewed
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3517', '93517', LogEntry);

        // [WHEN] The user deletes the entry
        LogEntry.Delete(true);

        // [THEN] The entry is gone
        _Assert.IsFalse(LogEntry.Get(LogEntry."Entry No."), 'An entry that was never reviewed must be deletable.');
    end;

    [Test]
    procedure Upgrade_ReturnEntryCreditedByHand_Delete_IsRefused()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ReviewedEntryDeleteErr: Label 'You cannot delete %1 %2 because its %3 is %4.', Locked = true;
    begin
        // [SCENARIO] A Return Order entry marked as credited by hand cannot be deleted, because its row is the only record that the return was credited and what stops discovery from logging it again.
        // [GIVEN] A store and a Ready Return Order entry of return 3518 that the upgrade holds and the user marks as credited by hand
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3518', '93518', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);
        LogEntry.Get(LogEntry."Entry No.");
        // asserterror rolls back everything not committed.
        Commit();

        // [WHEN] The user deletes the entry
        asserterror LogEntry.Delete(true);

        // [THEN] The delete is refused, naming the review status
        _Assert.ExpectedError(StrSubstNo(ReviewedEntryDeleteErr, LogEntry.TableCaption(), LogEntry."Entry No.", LogEntry.FieldCaption("Review Status"), Format(LogEntry."Review Status"::"Credited by Hand")));

        // [THEN] The entry is kept and still Credited by Hand
        _Assert.IsTrue(LogEntry.Get(LogEntry."Entry No."), 'The entry marked as credited by hand must be kept.');
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The entry must stay Credited by Hand.');
    end;

    [Test]
    procedure Upgrade_ReturnEntryCreditedByHand_ReopenedToError_ProcessDocument_IsNotProcessed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        PageEntries: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        PostedDocNo: Code[20];
        MarkedNote: Text;
    begin
        // [SCENARIO] Process Document does not credit a return whose entry is marked as credited by hand, even when something has put the entry back in Error, and the entry keeps its review status.
        // [GIVEN] A store and a Ready Return Order entry of return 3519 refunded 500 by card, that the upgrade holds and the user marks as credited by hand
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3519', '93519', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3519', '93519', Sku, 500));
        SpfyAppUpgrade.HoldReturnOrderEntries();
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [GIVEN] The entry is put back in Error, as any path that reopens an entry would
        LogEntry.Get(LogEntry."Entry No.");
        MarkedNote := LogEntry."Outcome Note";
        LogEntry."Processing Status" := LogEntry."Processing Status"::Error;
        LogEntry.Modify();
        PageEntries.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The user processes the entry from the event log
        SpfyEventLogDocProcessr.ProcessLogEntries(PageEntries);

        // [THEN] No Return Order or posted document exists for the return
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3519', SalesHeader), 'An entry credited by hand must not create a Return Order.');
        _Assert.IsFalse(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3519', PostedDocNo), 'An entry credited by hand must not post a document.');

        // [THEN] The entry is unchanged: still Credited by Hand, in Error, with no Return Order and the note of the marking
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The entry must stay Credited by Hand.');
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'The entry must not be processed.');
        _Assert.AreEqual('', LogEntry."Return Order No.", 'The entry must name no Return Order.');
        _Assert.AreEqual(MarkedNote, LogEntry."Outcome Note", 'The entry must keep the note of the marking.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntryMarkedCreditedByHand_StaleSelection_ProcessDocument_IsNotReleased()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        StaleEntries: Record "NPR Spfy Event Log Entry" temporary;
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Process Document does not release an entry that another user marked as credited by hand after the selection was made, so the entry keeps its review status and is not credited.
        // [GIVEN] A store and a Ready Return Order entry of return 3520 refunded 500 by card that the upgrade holds
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3520', '93520', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3520', '93520', Sku, 500));
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [GIVEN] The user's selection still shows the entry as Held for Review
        LogEntry.Get(LogEntry."Entry No.");
        StaleEntries := LogEntry;
        StaleEntries.Insert();

        // [GIVEN] Another user has meanwhile marked the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The user processes the stale selection from the event log
        SpfyEventLogDocProcessr.ProcessLogEntries(StaleEntries);

        // [THEN] The stored entry is still Credited by Hand and Nothing to Credit
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The stale selection must not release the entry.');
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The entry must stay Nothing to Credit.');

        // [THEN] No Return Order exists for the return
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3520', SalesHeader), 'An entry credited by hand must not create a Return Order.');
    end;

    [Test]
    procedure Upgrade_HeldReturnEntryMarkedCreditedByHand_Discovery_DoesNotLogTheReturnAgain()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ReturnEntries: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        ReturnNode: JsonToken;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Once a held return entry is marked as credited by hand, the discovery does not log the return again when its order comes back from Shopify, so it is never credited a second time.
        // [GIVEN] A store that starts returns on 2026-01-01
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);

        // [GIVEN] A Return Order entry of return 3516 that the upgrade holds and the user marks as credited by hand
        InsertReturnEntry(StoreCode, '3516', '93516', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [GIVEN] Return 3516 comes back from Shopify closed after the start date, as it does whenever its order is updated
        ReturnNode.ReadFrom('{"id":"gid://shopify/Return/3516","name":"#93516-R1","status":"CLOSED","createdAt":"2026-01-30T10:00:00Z","closedAt":"2026-02-01T10:00:00Z"}');

        // [WHEN] The discovery handles the return
        SpfyOrderImportJQ.ProcessReturn(ShopifyStore, 'gid://shopify/Order/93516', ReturnNode);

        // [THEN] The return still has exactly one entry, the marked one
        ReturnEntries.SetRange("Store Code", StoreCode);
        ReturnEntries.SetRange("Document Type", ReturnEntries."Document Type"::"Return Order");
        ReturnEntries.SetRange("Shopify ID", '3516');
        _Assert.AreEqual(1, ReturnEntries.Count(), 'The discovery must not log a return marked as credited by hand again.');
        ReturnEntries.FindFirst();
        _Assert.AreEqual(LogEntry."Entry No.", ReturnEntries."Entry No.", 'The only entry of the return must be the marked one.');
    end;

    [Test]
    procedure Footprint_CardReturnWithShippingAndFee_SameOnBothPaths()
    var
        LegacyQueueRow: Record "NPR Spfy NC Return Queue";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LegacyCrMemo: Record "Sales Cr.Memo Header";
        EcomCrMemo: Record "Sales Cr.Memo Header";
        LegacyClient: Codeunit "NPR Spfy Mock GraphQL Client";
        EcomClient: Codeunit "NPR Spfy Mock GraphQL Client";
        NoVouchers: List of [Code[20]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The same card return with a refunded shipping line and a return fee leaves the same credit memo, G/L, customer ledger and voucher footprint whether it is imported by the legacy queue or by the Ecommerce entry.
        // [GIVEN] A store that posts returns automatically
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Business Central invoiced the units both returns send back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93301', '33015', 1);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93302', '33025', 1);

        // [GIVEN] A legacy queue row for return 3301 and an Ecommerce entry for return 3302, both with the same detail: one line of 80 net, 20 tax, a refunded shipping line of 50 and a return fee of 15, refunded 135 by card
        _ReturnLib.InsertQueueRow(StoreCode, '3301', '93301', LegacyQueueRow);
        LegacyClient.AddResponse('GetReturn', FootprintCardDetail('3301', '93301', Sku));
        InsertReturnEntry(StoreCode, '3302', '93302', LogEntry);
        EcomClient.AddResponse('GetReturn', FootprintCardDetail('3302', '93302', Sku));

        // [WHEN] The legacy path imports its row with the feature off and the Ecommerce path processes its entry with the feature on
        _JQLib.SetFeatureEnabled(false);
        _Assert.IsTrue(_ReturnLib.RunImport(LegacyQueueRow, LegacyClient), 'The legacy import must succeed: ' + GetLastErrorText());
        _JQLib.SetFeatureEnabled(true);
        ProcessEntry(LogEntry, EcomClient);

        // [THEN] Both credit memos exist and carry the same footprint
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        LegacyQueueRow.Find();
        _Assert.AreNotEqual('', LegacyQueueRow."Sales Header Doc. No.", 'The legacy path must name its Return Order.');
        _Assert.AreNotEqual('', LogEntry."Return Order No.", 'The Ecommerce path must name its Return Order.');
        _ReturnLib.GetCreditMemoForReturnOrder(LegacyQueueRow."Sales Header Doc. No.", LegacyCrMemo);
        _ReturnLib.GetCreditMemoForReturnOrder(LogEntry."Return Order No.", EcomCrMemo);
        AssertSameFootprint(LegacyCrMemo."No.", EcomCrMemo."No.", NoVouchers, NoVouchers);
    end;

    [Test]
    procedure Footprint_GiftCardReturn_SameOnBothPaths()
    var
        LegacyQueueRow: Record "NPR Spfy NC Return Queue";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LegacyCrMemo: Record "Sales Cr.Memo Header";
        EcomCrMemo: Record "Sales Cr.Memo Header";
        LegacyClient: Codeunit "NPR Spfy Mock GraphQL Client";
        EcomClient: Codeunit "NPR Spfy Mock GraphQL Client";
        LegacyVouchers: List of [Code[20]];
        EcomVouchers: List of [Code[20]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        GLAccountNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The same return of two NP gift cards leaves the same credit memo, G/L, customer ledger and voucher footprint whether it is imported by the legacy queue or by the Ecommerce entry.
        // [GIVEN] A store that posts returns automatically
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        GLAccountNo := _ReturnLib.CreateSalesGLAccountNo(Sku);

        // [GIVEN] Two orders that each sold two 50 gift cards, with their vouchers
        _ReturnLib.InsertPostedGiftCardSale('SI-FPGC1', StoreCode, '93303', '7303', GLAccountNo, 2, 50, LegacyVouchers);
        _ReturnLib.InsertPostedGiftCardSale('SI-FPGC2', StoreCode, '93304', '7304', GLAccountNo, 2, 50, EcomVouchers);

        // [GIVEN] A legacy queue row for return 3303 and an Ecommerce entry for return 3304, both returning both cards refunded 100 by card
        _ReturnLib.InsertQueueRow(StoreCode, '3303', '93303', LegacyQueueRow);
        LegacyClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponseGiftCard('3303', '93303', '#93303', '7303', 2, 100, '71001', _ReturnLib.RefundTxnJson('33031', 'shopify_payments', 100, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        InsertReturnEntry(StoreCode, '3304', '93304', LogEntry);
        EcomClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponseGiftCard('3304', '93304', '#93304', '7304', 2, 100, '71001', _ReturnLib.RefundTxnJson('33041', 'shopify_payments', 100, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));

        // [WHEN] The legacy path imports its row with the feature off and the Ecommerce path processes its entry with the feature on
        _JQLib.SetFeatureEnabled(false);
        _Assert.IsTrue(_ReturnLib.RunImport(LegacyQueueRow, LegacyClient), 'The legacy import must succeed: ' + GetLastErrorText());
        _JQLib.SetFeatureEnabled(true);
        ProcessEntry(LogEntry, EcomClient);

        // [THEN] Both credit memos exist and carry the same footprint
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        LegacyQueueRow.Find();
        _Assert.AreNotEqual('', LegacyQueueRow."Sales Header Doc. No.", 'The legacy path must name its Return Order.');
        _Assert.AreNotEqual('', LogEntry."Return Order No.", 'The Ecommerce path must name its Return Order.');
        _ReturnLib.GetCreditMemoForReturnOrder(LegacyQueueRow."Sales Header Doc. No.", LegacyCrMemo);
        _ReturnLib.GetCreditMemoForReturnOrder(LogEntry."Return Order No.", EcomCrMemo);
        AssertSameFootprint(LegacyCrMemo."No.", EcomCrMemo."No.", LegacyVouchers, EcomVouchers);
    end;

    local procedure FootprintCardDetail(ReturnId: Text; OrderId: Text; Sku: Code[20]): Text
    begin
        exit(_ReturnLib.ReturnDetailResponse(ReturnId, OrderId, '#' + OrderId, Sku, ReturnId + '5', 1, 80, 20, 25, '71001', _ReturnLib.RefundTxnJson(ReturnId + '1', 'shopify_payments', 135, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy(), _ReturnLib.SingleRestockedDispositionJson('71001', 1), _ReturnLib.ReturnShippingFeeJson(15), _ReturnLib.RefundShippingLineJson(40, 10)));
    end;

    /// <summary>
    /// Compares G/L entries, customer ledger entries, voucher entries and credit memo lines of two credit memos field by field, ignoring order.
    /// </summary>
    local procedure AssertSameFootprint(LegacyCrMemoNo: Code[20]; EcomCrMemoNo: Code[20]; LegacyVouchers: List of [Code[20]]; EcomVouchers: List of [Code[20]])
    var
        LegacyLines: List of [Text];
        EcomLines: List of [Text];
        FootprintLine: Text;
    begin
        _Assert.AreNotEqual(LegacyCrMemoNo, EcomCrMemoNo, 'The two paths must post two different credit memos.');
        FootprintLines(LegacyCrMemoNo, LegacyVouchers, LegacyLines);
        FootprintLines(EcomCrMemoNo, EcomVouchers, EcomLines);
        _Assert.IsTrue(LegacyLines.Count() > 0, 'The footprint must not be empty.');
        // A voucher return must leave voucher rows on each path, or the comparison would be vacuous for them.
        if LegacyVouchers.Count() > 0 then begin
            _Assert.IsTrue(HasVoucherRow(LegacyLines), 'The legacy footprint must contain a voucher row.');
            _Assert.IsTrue(HasVoucherRow(EcomLines), 'The Ecommerce footprint must contain a voucher row.');
        end;
        _Assert.AreEqual(LegacyLines.Count(), EcomLines.Count(), 'Both paths must leave the same number of footprint rows.');
        foreach FootprintLine in LegacyLines do
            _Assert.IsTrue(EcomLines.Remove(FootprintLine), 'The Ecommerce path lacks the row: ' + FootprintLine);
        _Assert.AreEqual(0, EcomLines.Count(), 'The Ecommerce path left extra rows.');
    end;

    local procedure HasVoucherRow(Lines: List of [Text]): Boolean
    var
        FootprintLine: Text;
    begin
        foreach FootprintLine in Lines do
            if FootprintLine.StartsWith('VE|') then
                exit(true);
        exit(false);
    end;

    local procedure FootprintLines(CrMemoNo: Code[20]; Vouchers: List of [Code[20]]; var Lines: List of [Text])
    var
        GLEntry: Record "G/L Entry";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        ArchVoucherEntry: Record "NPR NpRv Arch. Voucher Entry";
        SalesCrMemoLine: Record "Sales Cr.Memo Line";
        VoucherNo: Code[20];
    begin
        GLEntry.SetRange("Document No.", CrMemoNo);
        if GLEntry.FindSet() then
            repeat
                Lines.Add(StrSubstNo('GL|%1|%2|%3|%4', GLEntry."G/L Account No.", FootprintNumber(GLEntry.Amount), FootprintNumber(GLEntry."VAT Amount"), Format(GLEntry."Gen. Posting Type")));
            until GLEntry.Next() = 0;

        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::"Credit Memo");
        CustLedgerEntry.SetRange("Document No.", CrMemoNo);
        if CustLedgerEntry.FindSet() then
            repeat
                CustLedgerEntry.CalcFields(Amount, "Remaining Amount");
                Lines.Add(StrSubstNo('CL|%1|%2|%3', FootprintNumber(CustLedgerEntry.Amount), FootprintNumber(CustLedgerEntry."Remaining Amount"), CustLedgerEntry.Open));
            until CustLedgerEntry.Next() = 0;

        foreach VoucherNo in Vouchers do begin
            VoucherEntry.SetRange("Voucher No.", VoucherNo);
            if VoucherEntry.FindSet() then
                repeat
                    Lines.Add(StrSubstNo('VE|%1|%2', Format(VoucherEntry."Entry Type"), FootprintNumber(VoucherEntry.Amount)));
                until VoucherEntry.Next() = 0;
            ArchVoucherEntry.SetRange("Arch. Voucher No.", VoucherNo);
            if ArchVoucherEntry.FindSet() then
                repeat
                    Lines.Add(StrSubstNo('VE|%1|%2', Format(ArchVoucherEntry."Entry Type"), FootprintNumber(ArchVoucherEntry.Amount)));
                until ArchVoucherEntry.Next() = 0;
        end;

        SalesCrMemoLine.SetRange("Document No.", CrMemoNo);
        if SalesCrMemoLine.FindSet() then
            repeat
                Lines.Add(StrSubstNo('LN|%1|%2|%3|%4', Format(SalesCrMemoLine.Type), SalesCrMemoLine."No.", FootprintNumber(SalesCrMemoLine.Quantity), FootprintNumber(SalesCrMemoLine."Amount Including VAT")));
            until SalesCrMemoLine.Next() = 0;
    end;

    /// <summary>
    /// A number in the invariant format. Taking a Decimal rather than the field leaves out the field's AutoFormat, which al-runner does not format.
    /// </summary>
    local procedure FootprintNumber(Value: Decimal): Text
    begin
        exit(Format(Value, 0, 9));
    end;

    local procedure AssertHeld(EntryNo: BigInteger)
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
    begin
        LogEntry.Get(EntryNo);
        _Assert.AreEqual(LogEntry."Review Status"::"Held for Review", LogEntry."Review Status", 'The entry must be held for review.');
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'The entry must be held in Error.');
        _Assert.AreNotEqual('', LogEntry."Last Error Message", 'The entry must carry the note.');
        _Assert.AreNotEqual('An old error', LogEntry."Last Error Message", 'The note must replace an old error.');
        _Assert.AreEqual(Today(), LogEntry."Last Error Date", 'The error date must be today.');
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'The hold must spend no retries.');
        _Assert.IsFalse(LogEntry.Postponed, 'The entry must not be postponed.');
        _Assert.AreEqual(0DT, LogEntry."Not Before Date-Time", 'The postponement time must be cleared.');
    end;

    local procedure InsertShopifyEcomReturnHeader(ExternalNo: Code[20]; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Init();
        EcomSalesHeader."Entry No." := 0;
        EcomSalesHeader."External No." := ExternalNo;
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::"Return Order";
        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Shopify;
        EcomSalesHeader.Insert(true);
    end;

    local procedure Initialize(var StoreCode: Code[20]; var Sku: Code[20]; var CustomerNo: Code[20]; var LocationCode: Code[10])
    begin
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _JQLib.SetFeatureEnabled(true);
    end;

    local procedure SetPostReturnsAutomatically(StoreCode: Code[20]; PostAutomatically: Boolean)
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Post Returns Automatically" := PostAutomatically;
        ShopifyStore.Modify();
    end;

    /// <summary>
    /// A Closed Return Order entry as the Ecommerce import logs it.
    /// </summary>
    local procedure InsertReturnEntry(StoreCode: Code[20]; ReturnId: Text[30]; OrderId: Text[30]; var LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        _ImportLib.InsertOrderLogEntry(LogEntry, StoreCode, ReturnId, LogEntry."Document Type"::"Return Order", LogEntry."Document Status"::Closed, CurrentDateTime());
        LogEntry."Shopify Order Id" := OrderId;
        LogEntry."Document Name" := CopyStr('#9' + ReturnId + '-R1', 1, MaxStrLen(LogEntry."Document Name"));
        LogEntry.Modify();
    end;

    local procedure ProcessEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; var MockClient: Codeunit "NPR Spfy Mock GraphQL Client")
    var
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
    begin
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();
        SpfyEventLogDocProcessr.ProcessLogEntry(LogEntry);
        LogEntry.Get(LogEntry."Entry No.");
    end;

    local procedure CardReturnDetail(ReturnId: Text; OrderId: Text; Sku: Code[20]; Amount: Decimal): Text
    begin
        exit(_ReturnLib.ReturnDetailResponse(ReturnId, OrderId, '#' + OrderId, Sku, ReturnId + '5', 2, Amount * 0.8, Amount * 0.2, 25, '71001', _ReturnLib.RefundTxnJson(ReturnId, 'shopify_payments', Amount, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
    end;
}
