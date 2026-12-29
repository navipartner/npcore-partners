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
        _EntryOnlyStoreTok: Label 'SPFYENTRYONLY', Locked = true;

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
        // [GIVEN] A store, and Business Central invoiced the units the return sends back
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93203', '32035', 2);

        // [GIVEN] A Return Order entry refunded 500 by a pending transaction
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

        // [THEN] The return entry is Postponed with a note naming the order's entry and the return that waits
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", Format(OrderEntry."Entry No.")) > 0, 'The note must name the order''s entry: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'Shopify return #93204-R1 is imported then') > 0, 'The note must name the waiting return: ' + LogEntry."Outcome Note");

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

        // [THEN] The return entry is in Error, not postponed, with an error naming the return and the order's entry and one retry spent
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'The return must fail instead of waiting: ' + LogEntry."Outcome Note");
        _Assert.IsFalse(LogEntry.Postponed, 'A failed run must not keep the entry postponed.');
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", Format(OrderEntry."Entry No.")) > 0, 'The error must name the order''s entry: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'Shopify return #93230-R1 is imported only after its order') > 0, 'The error must name the return: ' + LogEntry."Last Error Message");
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
        // [SCENARIO] Processing a selection with a Processed return entry whose credit memo is posted leaves the entry Processed, unopened, and does not ask Shopify.
        // [GIVEN] A store, a posted credit memo stamped with return 3208 and a Processed Return Order entry of it with a retry count of 2, which a reopening would reset
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoWithReturnIds('SCM-ER3208', StoreCode, '3208');
        InsertReturnEntry(StoreCode, '3208', '93208', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Process Retry Count" := 2;
        LogEntry.Modify();
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The selection is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry is still Processed, was not reopened, and Shopify was not asked
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must stay Processed.');
        _Assert.AreEqual(2, LogEntry."Process Retry Count", 'A reopening resets the retry count, so the entry must not have been reopened.');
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
    procedure EcomRefund_BlankOrderId_DerivedFromRefundBeforeWaitCheck()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund entry logged without its order id takes the id from Shopify's refund detail before the wait check, so it still waits for its order's unprocessed entry rather than building.
        // [GIVEN] A store and a Ready Order entry for order 93219
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93219', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Refund entry of that order with a blank order id and no stored data, and Shopify answering the refund
        InsertRefundEntry(StoreCode, '5719', '', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.RefundDetailResponse('5719', '93219', '#93219', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('57190', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('57198', 'shopify_payments', 100, _ReturnLib.Lcy(), '')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry carries the order id and waits for the order's entry
        _Assert.AreEqual('93219', LogEntry."Shopify Order Id", 'The order id must be taken from the refund detail.');
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The refund must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", Format(OrderEntry."Entry No.")) > 0, 'The note must name the order''s entry: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order was built
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_OrderHasAnOpenReturn_WaitsForTheReturn()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund Shopify has not linked to any return, on an order with a return that is still open, waits for that return, because Shopify may still link the refund to it.
        // [GIVEN] A store and order 93541, invoiced in Business Central
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93541', '35410', 1);

        // [GIVEN] A Refund entry of refund 5541 of that order, and Shopify answering the refund with no return link while the order has open return #93541-R1
        InsertRefundEntry(StoreCode, '5541', '93541', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.WithOrderReturns(
            _RefundLib.RefundDetailResponse('5541', '93541', '#93541', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('35410', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('55418', 'shopify_payments', 100, _ReturnLib.Lcy(), '')),
            _RefundLib.OrderReturnJson('3541', '#93541-R1', 'OPEN', '')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Postponed with a note naming the open return, and has spent no retry
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The refund must wait for the open return: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", '#93541-R1') > 0, 'The note must name the open return: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'Waiting is no failure, so it must not cost a retry.');

        // [THEN] No Return Order was built
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_ListedByAClosedReturnOfTheOrder_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund whose own return link is still empty, but which a closed return of the order lists among its refunds, belongs to that return and has nothing to credit on its own.
        // [GIVEN] A store and order 93542, invoiced in Business Central
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93542', '35420', 1);

        // [GIVEN] A Refund entry of refund 5542 of that order, and Shopify answering the refund with no return link while closed return #93542-R1 lists it
        InsertRefundEntry(StoreCode, '5542', '93542', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.WithOrderReturns(
            _RefundLib.RefundDetailResponse('5542', '93542', '#93542', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('35420', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('55428', 'shopify_payments', 100, _ReturnLib.Lcy(), '')),
            _RefundLib.OrderReturnJson('3542', '#93542-R1', 'CLOSED', '5542')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit with a note naming the return
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund the return lists must not be credited on its own: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", '#93542-R1') > 0, 'The note must name the return: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order was built
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_RefundAlreadyCreditedOnItsOwn_FailsNamingTheCreditMemo()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return that includes a refund Business Central already credited on its own, before Shopify linked the refund to the return, is not credited a second time: it fails asking for manual handling and names that credit memo.
        // [GIVEN] A store and order 93543, invoiced in Business Central
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93543', '35435', 2);

        // [GIVEN] A posted credit memo stamped with refund 35439 of that order
        _ReturnLib.InsertPostedCrMemoStamped('SCM-ER3543', StoreCode, "NPR Spfy ID Type"::"Refund ID", '35439');

        // [GIVEN] A Return Order entry of return 3543, whose refund in Shopify is 35439
        InsertReturnEntry(StoreCode, '3543', '93543', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3543', '93543', Sku, 500).Replace('"gid://shopify/Refund/1"', '"gid://shopify/Refund/35439"'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry fails naming the credit memo
        _Assert.AreNotEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The return must not be credited again.');
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'SCM-ER3543') > 0, 'The error must name the credit memo: ' + LogEntry."Last Error Message");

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
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Shopify Ecommerce Return Order document is never turned into a Return Order by the generic Ecommerce engine, and the error sends the user to the event log entry the return is processed from.
        // [GIVEN] A Shopify Ecommerce Return Order document built by the removed path, and the event log entry of its return
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3971', EcomSalesHeader);
        InsertReturnEntry(StoreCode, '3971', '93971', LogEntry);

        // [WHEN] The generic Ecommerce engine processes it
        asserterror EcomSalesDocImplV2.Process(EcomSalesHeader);

        // [THEN] It is refused with the instruction to check the event log entry of the return
        _Assert.ExpectedError('Check the entry with Shopify ID 3971');

        // [THEN] No sales document was created from it
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        _Assert.IsTrue(SalesHeader.IsEmpty(), 'No Sales Header may be created from a Shopify Ecommerce return.');
    end;

    [Test]
    procedure EcomReturn_ShopifyEcomReturnHeaderWithoutLogEntry_ErrorAsksToLogTheReturnAgain()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The error for a Shopify Ecommerce Return Order document whose return has no event log entry asks the user to let the import log the return again, because a return credited by hand without an entry is credited a second time when the import logs it.
        // [GIVEN] A Shopify Ecommerce Return Order document without an event log entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3961', EcomSalesHeader);

        // [WHEN] The generic Ecommerce engine processes it
        asserterror EcomSalesDocImplV2.Process(EcomSalesHeader);

        // [THEN] The error says there is no entry, how to have the return logged again and what the import needs for it, and that only a return the import skips is credited by hand
        _Assert.ExpectedError('has no entry with Shopify ID 3961');
        _Assert.ExpectedError('set Last Returns Imported At on the Shopify Store to before it was closed');
        _Assert.ExpectedError('Credit it by hand only if it was closed before Get Returns Starting From');
        _Assert.ExpectedError('The import needs Shopify Ecommerce Order Experience and Sales Return Order Integration to be on');
    end;

    [Test]
    procedure Upgrade_CloseShopifyEcomReturnDocs_ClosesPendingDocumentWithNote()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade closes a Pending Shopify Ecommerce Return Order document as Canceled, with a note that sends the user to the event log entry of the return.
        // [GIVEN] A Pending Shopify Ecommerce Return Order document and the event log entry of its return
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3962', EcomSalesHeader);
        InsertReturnEntry(StoreCode, '3962', '93962', LogEntry);

        // [WHEN] The upgrade step runs
        SpfyAppUpgrade.CloseShopifyEcomReturnDocs();

        // [THEN] The document is Canceled and its note names the entry
        AssertEcomReturnDocClosed(EcomSalesHeader."Entry No.", '3962');
    end;

    [Test]
    procedure Upgrade_CloseShopifyEcomReturnDocs_ClosesDocumentTheJobGaveUpOn()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade closes a Shopify Ecommerce Return Order document the job gave up on, and replaces its old error with the note.
        // [GIVEN] A Shopify Ecommerce Return Order document in Error with its retries spent, and the event log entry of its return
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3963', EcomSalesHeader);
        SetEcomReturnDocGivenUp(EcomSalesHeader);
        InsertReturnEntry(StoreCode, '3963', '93963', LogEntry);

        // [WHEN] The upgrade step runs
        SpfyAppUpgrade.CloseShopifyEcomReturnDocs();

        // [THEN] The document is Canceled, its note names the entry and no retry or error date is left
        AssertEcomReturnDocClosed(EcomSalesHeader."Entry No.", '3963');
    end;

    [Test]
    procedure Upgrade_CloseShopifyEcomReturnDocs_LeavesTheEventLogEntryAlone()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Closing a Shopify Ecommerce Return Order document keeps the event log entry of its return held for review, because the return may still have to be credited.
        // [GIVEN] A Pending Shopify Ecommerce Return Order document whose event log entry the upgrade holds for review
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3964', EcomSalesHeader);
        InsertReturnEntry(StoreCode, '3964', '93964', LogEntry);
        SpfyAppUpgrade.HoldReturnOrderEntries();

        // [WHEN] The upgrade step runs
        SpfyAppUpgrade.CloseShopifyEcomReturnDocs();

        // [THEN] The document is closed and the entry is still held
        AssertEcomReturnDocClosed(EcomSalesHeader."Entry No.", '3964');
        AssertHeld(LogEntry."Entry No.");
    end;

    [Test]
    procedure Upgrade_CloseShopifyEcomReturnDocs_LeavesOtherDocumentsAlone()
    var
        NoEntryDoc: Record "NPR Ecom Sales Header";
        OtherSourceDoc: Record "NPR Ecom Sales Header";
        OrderDoc: Record "NPR Ecom Sales Header";
        CreatedDoc: Record "NPR Ecom Sales Header";
        BuiltDocInError: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade closes only Shopify return documents that have an event log entry and never got a sales document.
        // [GIVEN] A Shopify return document without an event log entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3965', NoEntryDoc);

        // [GIVEN] A return document from another source with the same number as a Shopify return
        InsertShopifyEcomReturnHeader('3966', OtherSourceDoc);
        OtherSourceDoc."Document Source" := OtherSourceDoc."Document Source"::API;
        OtherSourceDoc.Modify();
        InsertReturnEntry(StoreCode, '3966', '93966', LogEntry);

        // [GIVEN] A Shopify order document with its event log entry
        InsertShopifyEcomReturnHeader('3967', OrderDoc);
        OrderDoc."Document Type" := OrderDoc."Document Type"::Order;
        OrderDoc.Modify();
        _ImportLib.InsertOrderLogEntry(LogEntry, StoreCode, '3967', LogEntry."Document Type"::Order, LogEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Shopify return document that created its Return Order
        InsertShopifyEcomReturnHeader('3968', CreatedDoc);
        CreatedDoc."Creation Status" := CreatedDoc."Creation Status"::Created;
        CreatedDoc."Created Doc No." := 'SRO3968';
        CreatedDoc.Modify();
        InsertReturnEntry(StoreCode, '3968', '93968', LogEntry);

        // [GIVEN] A Shopify return document that created its Return Order and went to Error when it was processed again
        InsertShopifyEcomReturnHeader('3969', BuiltDocInError);
        SetEcomReturnDocGivenUp(BuiltDocInError);
        BuiltDocInError."Created Doc No." := 'SRO3969';
        BuiltDocInError.Modify();
        InsertReturnEntry(StoreCode, '3969', '93969', LogEntry);

        // [WHEN] The upgrade step runs
        SpfyAppUpgrade.CloseShopifyEcomReturnDocs();

        // [THEN] Every document keeps its status
        AssertEcomDocStatus(NoEntryDoc, NoEntryDoc."Creation Status"::Pending);
        AssertEcomDocStatus(OtherSourceDoc, OtherSourceDoc."Creation Status"::Pending);
        AssertEcomDocStatus(OrderDoc, OrderDoc."Creation Status"::Pending);
        AssertEcomDocStatus(CreatedDoc, CreatedDoc."Creation Status"::Created);
        AssertEcomDocStatus(BuiltDocInError, BuiltDocInError."Creation Status"::Error);
    end;

    [Test]
    procedure Upgrade_CloseShopifyEcomReturnDocs_ProcessingAClosedDocumentKeepsItClosed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Running Process on a document the upgrade closed shows the error and leaves the document Canceled, even though its retries were spent before.
        // [GIVEN] A Shopify Ecommerce Return Order document the job gave up on and the upgrade closed
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3970', EcomSalesHeader);
        EcomSalesHeader."API Version Date" := EcomSalesDocImplV2.GetApiVersion();
        SetEcomReturnDocGivenUp(EcomSalesHeader);
        InsertReturnEntry(StoreCode, '3970', '93970', LogEntry);
        SpfyAppUpgrade.CloseShopifyEcomReturnDocs();
        Commit();
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");

        // [WHEN] The user runs Process on it
        EcomSalesDocProcess.SetShowError(true);
        EcomSalesDocProcess.SetUpdateRetryCount(false);
        asserterror EcomSalesDocProcess.Run(EcomSalesHeader);

        // [THEN] The error names the entry and the document is still Canceled
        _Assert.ExpectedError('Check the entry with Shopify ID 3970');
        AssertEcomDocStatus(EcomSalesHeader, EcomSalesHeader."Creation Status"::Canceled);
    end;

    [Test]
    procedure EcomReturn_ProcessingACanceledReturnDocWithoutRetries_KeepsItCanceled()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        OldMaxRetryCount: Integer;
        Processed: Boolean;
    begin
        // [SCENARIO] A Canceled Shopify Ecommerce Return Order document stays Canceled when a user runs Process on it in a company that allows no retries, because it can never be processed.
        // [GIVEN] A Canceled Shopify Ecommerce Return Order document with the event log entry of its return
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3973', EcomSalesHeader);
        EcomSalesHeader."API Version Date" := EcomSalesDocImplV2.GetApiVersion();
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Canceled;
        EcomSalesHeader.Modify();
        InsertReturnEntry(StoreCode, '3973', '93973', LogEntry);

        // [GIVEN] A maximum retry count of 0
        OldMaxRetryCount := SetMaxDocProcessRetryCount(0);
        Commit();

        // [WHEN] The user runs Process on it
        EcomSalesDocProcess.SetShowError(true);
        EcomSalesDocProcess.SetUpdateRetryCount(false);
        Processed := EcomSalesDocProcess.Run(EcomSalesHeader);
        // Restored and committed before any assert, so the tests after this one never run with a maximum of 0.
        SetMaxDocProcessRetryCount(OldMaxRetryCount);
        Commit();

        // [THEN] Processing fails, the error names the entry and the document is still Canceled
        _Assert.IsFalse(Processed, 'A canceled return document must not be processed.');
        _Assert.ExpectedError('Check the entry with Shopify ID 3973');
        AssertEcomDocStatus(EcomSalesHeader, EcomSalesHeader."Creation Status"::Canceled);
    end;

    local procedure SetMaxDocProcessRetryCount(NewCount: Integer) OldCount: Integer
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
    begin
        if not IncEcomSalesDocSetup.Get() then begin
            IncEcomSalesDocSetup.Init();
            IncEcomSalesDocSetup.Insert();
        end;
        OldCount := IncEcomSalesDocSetup."Max Doc Process Retry Count";
        IncEcomSalesDocSetup."Max Doc Process Retry Count" := NewCount;
        IncEcomSalesDocSetup.Modify();
    end;

    local procedure SetEcomReturnDocGivenUp(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Error;
        EcomSalesHeader."Process Retry Count" := 99;
        EcomSalesHeader."Last Error Message" := 'An old error';
        EcomSalesHeader."Last Error Date" := Today();
        EcomSalesHeader.Modify();
    end;

    local procedure AssertEcomReturnDocClosed(EntryNo: BigInteger; ReturnId: Text)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader.Get(EntryNo);
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Canceled, EcomSalesHeader."Creation Status", 'The document must be closed.');
        _Assert.IsSubstring(EcomSalesHeader."Last Error Message", 'Check the entry with Shopify ID ' + ReturnId);
        _Assert.AreEqual(0D, EcomSalesHeader."Last Error Date", 'The note is not an error, so no error date may be left.');
        _Assert.AreEqual(0, EcomSalesHeader."Process Retry Count", 'A closed document must not keep spent retries.');
    end;

    local procedure AssertEcomDocStatus(EcomSalesHeader: Record "NPR Ecom Sales Header"; ExpectedStatus: Enum "NPR EcomSalesDocCrtStatus")
    begin
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(ExpectedStatus, EcomSalesHeader."Creation Status", 'Unexpected status of document ' + EcomSalesHeader."External No.");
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
    procedure EventLogDetails_ReturnEntryOfAClosedEcomDocument_ShowsNoEcomDocumentError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        Details: JsonObject;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The details of a Return Order entry don't show the note of its old Ecommerce document as an error, because the return is processed from the entry and the note only sends the user to it.
        // [GIVEN] A Return Order entry whose old Shopify Ecommerce Return Order document the upgrade closed with a note
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertShopifyEcomReturnHeader('3972', EcomSalesHeader);
        InsertReturnEntry(StoreCode, '3972', '93972', LogEntry);
        SpfyAppUpgrade.CloseShopifyEcomReturnDocs();
        AssertEcomReturnDocClosed(EcomSalesHeader."Entry No.", '3972');

        // [WHEN] The details are built
        Details := SpfyEventLogDetails.BuildDetails(LogEntry);

        // [THEN] They carry no Ecommerce document error
        _Assert.AreEqual('', DetailText(Details, 'ecomError'), 'The note of a closed Ecommerce document is not an error of the return entry.');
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

    [Test]
    procedure EventLogDetails_ProcessedRefundEntry_ShowsReturnOrderAndReturnPipeline()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        Details: JsonObject;
    begin
        // [SCENARIO] The details of a Processed Refund entry name its Return Order and show the return pipeline, without looking for an Ecommerce document a refund never has.
        // [GIVEN] A Processed Refund entry naming a Return Order
        _ImportLib.CreateStore(_EntryOnlyStoreTok);
        InsertRefundEntry(_EntryOnlyStoreTok, '5790', '93690', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Return Order No." := 'SR-5790';
        LogEntry.Modify();

        // [WHEN] The details are built
        Details := SpfyEventLogDetails.BuildDetails(LogEntry);

        // [THEN] The Return Order is named, the return order step is done and there is no ecommerce document step
        _Assert.AreEqual('SR-5790', DetailText(Details, 'returnOrderNo'), 'The details must name the Return Order.');
        _Assert.IsFalse(HasStep(Details, 'ecomDoc'), 'A refund has no ecommerce document step.');
        _Assert.AreEqual('done', StepState(Details, 'returnOrder'), 'The return order step must be done.');
        _Assert.AreEqual('completed', LastStepKey(Details), 'The last step must be the completed step.');
    end;

    [Test]
    procedure EventLogDetails_ReadyRefundEntry_ShowsPendingReturnOrder()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDetails: Codeunit "NPR Spfy Event Log Details";
        Details: JsonObject;
    begin
        // [SCENARIO] The details of a Ready Refund entry without a document show a pending return order step, without looking for an Ecommerce document a refund never has.
        // [GIVEN] A Ready Refund entry that names no Return Order
        _ImportLib.CreateStore(_EntryOnlyStoreTok);
        InsertRefundEntry(_EntryOnlyStoreTok, '5791', '93691', LogEntry);

        // [WHEN] The details are built
        Details := SpfyEventLogDetails.BuildDetails(LogEntry);

        // [THEN] No Return Order is named, the return order step is pending and there is no ecommerce document step
        _Assert.AreEqual('', DetailText(Details, 'returnOrderNo'), 'No Return Order was named.');
        _Assert.IsFalse(HasStep(Details, 'ecomDoc'), 'A refund has no ecommerce document step.');
        _Assert.AreEqual('pending', StepState(Details, 'returnOrder'), 'The return order step must be pending.');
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
    procedure EcomRefund_Upgrade_MovesRefundStartForwardWhenFeatureOn()
    var
        OldStore: Record "NPR Spfy Store";
        LaterStore: Record "NPR Spfy Store";
        BlankStore: Record "NPR Spfy Store";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        UpgradeTime: DateTime;
    begin
        // [SCENARIO] With the Ecommerce order feature on, the upgrade moves a blank or earlier refund start date forward to the upgrade time and keeps a later one.
        // [GIVEN] The Ecommerce order feature is on, stores with a refund start date of 2026-10-08, 2026-12-01 and blank
        _JQLib.SetFeatureEnabled(true);
        UpgradeTime := CreateDateTime(20261029D, 120000T);
        InsertStoreWithRefundStart('SPFYUPG2320A', CreateDateTime(20261008D, 0T), OldStore);
        InsertStoreWithRefundStart('SPFYUPG2320B', CreateDateTime(20261201D, 0T), LaterStore);
        InsertStoreWithRefundStart('SPFYUPG2320C', 0DT, BlankStore);

        // [WHEN] The upgrade moves the refund start dates forward
        SpfyAppUpgrade.MoveRefundsStartingFromForwardIfEcom(UpgradeTime);

        // [THEN] The earlier and the blank date are the upgrade time and the later date is untouched
        OldStore.Get('SPFYUPG2320A');
        _Assert.AreEqual(UpgradeTime, OldStore."Get Refunds Starting From", 'An earlier refund start date must move to the upgrade time.');
        BlankStore.Get('SPFYUPG2320C');
        _Assert.AreEqual(UpgradeTime, BlankStore."Get Refunds Starting From", 'A blank refund start date must move to the upgrade time.');
        LaterStore.Get('SPFYUPG2320B');
        _Assert.AreEqual(CreateDateTime(20261201D, 0T), LaterStore."Get Refunds Starting From", 'A later refund start date must be kept.');
    end;

    [Test]
    procedure EcomRefund_Upgrade_LeavesRefundStartWhenFeatureOff()
    var
        OldStore: Record "NPR Spfy Store";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
    begin
        // [SCENARIO] With the Ecommerce order feature off, the upgrade leaves every refund start date as it is, as the legacy poll has been importing refunds.
        // [GIVEN] The Ecommerce order feature is off and a store with a refund start date of 2026-10-08
        _JQLib.SetFeatureEnabled(false);
        InsertStoreWithRefundStart('SPFYUPG2320A', CreateDateTime(20261008D, 0T), OldStore);

        // [WHEN] The upgrade moves the refund start dates forward
        SpfyAppUpgrade.MoveRefundsStartingFromForwardIfEcom(CreateDateTime(20261029D, 120000T));

        // [THEN] The refund start date is unchanged
        OldStore.Get('SPFYUPG2320A');
        _Assert.AreEqual(CreateDateTime(20261008D, 0T), OldStore."Get Refunds Starting From", 'The refund start date must stay when the feature is off.');
    end;

    local procedure InsertStoreWithRefundStart(StoreCode: Code[20]; RefundsStartingFrom: DateTime; var ShopifyStore: Record "NPR Spfy Store")
    begin
        if ShopifyStore.Get(StoreCode) then
            ShopifyStore.Delete();
        ShopifyStore.Init();
        ShopifyStore.Code := StoreCode;
        ShopifyStore."Get Refunds Starting From" := RefundsStartingFrom;
        ShopifyStore.Insert();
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
    procedure MarkCreditedByHand_OrderEntrySelected_RefusalNamesTheOrderEntry()
    var
        OrderEntry: Record "NPR Spfy Event Log Entry";
        RefundEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        NotReturnOrRefundErr: Label '%1 %2 is not a return or refund entry: its %3 is %4.', Locked = true;
    begin
        // [SCENARIO] Marking a selection as credited by hand is refused when the selection holds an Order entry, and the error names that entry and its document type.
        // [GIVEN] A store, a Ready Refund entry of refund 5905 and, after it, a Ready Order entry of its order 93905
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5905', '93905', RefundEntry);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93905', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [WHEN] The user marks both entries as credited by hand
        Selection.SetFilter("Entry No.", '%1|%2', RefundEntry."Entry No.", OrderEntry."Entry No.");
        asserterror SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The marking is refused, naming the Order entry and its document type
        _Assert.ExpectedError(StrSubstNo(NotReturnOrRefundErr, OrderEntry.TableCaption(), OrderEntry."Entry No.", OrderEntry.FieldCaption("Document Type"), Format(OrderEntry."Document Type"::Order)));
    end;

    [Test]
    procedure MarkCreditedByHand_PostedCreditMemoAfterAReadyEntry_OnlyThatEntryChanges()
    var
        ReadyEntry: Record "NPR Spfy Event Log Entry";
        CreditedEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        AlreadyCreditedErr: Label 'Shopify %1 is already credited by credit memo %2', Locked = true;
    begin
        // [SCENARIO] When a later entry of the selection has a posted credit memo, only that entry is committed as Processed: an earlier entry of the selection is not marked, since every entry is checked before any is marked.
        // [GIVEN] A store and a Ready Refund entry of refund 5912
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5912', '93912', ReadyEntry);

        // [GIVEN] After it, a Ready Refund entry of refund 5913, whose credit memo is posted with its stamps
        _ReturnLib.InsertPostedCrMemoStamped('SCM-ER5913', StoreCode, "NPR Spfy ID Type"::"Refund ID", '5913');
        InsertRefundEntry(StoreCode, '5913', '93913', CreditedEntry);
        // asserterror rolls back everything not committed.
        Commit();

        // [WHEN] The user marks both entries as credited by hand
        Selection.SetFilter("Entry No.", '%1|%2', ReadyEntry."Entry No.", CreditedEntry."Entry No.");
        asserterror SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The marking is refused, naming the second refund's credit memo
        _Assert.ExpectedError(StrSubstNo(AlreadyCreditedErr, 'refund 5913 of order #93913', 'SCM-ER5913'));

        // [THEN] The second entry is Processed
        CreditedEntry.Get(CreditedEntry."Entry No.");
        _Assert.AreEqual(CreditedEntry."Processing Status"::Processed, CreditedEntry."Processing Status", 'The entry with the posted credit memo must be Processed.');

        // [THEN] The first entry is still Ready, without a review status or a note
        ReadyEntry.Get(ReadyEntry."Entry No.");
        _Assert.AreEqual(ReadyEntry."Processing Status"::Ready, ReadyEntry."Processing Status", 'The earlier entry must stay Ready.');
        _Assert.AreEqual(ReadyEntry."Review Status"::" ", ReadyEntry."Review Status", 'The earlier entry must not be marked.');
        _Assert.AreEqual('', ReadyEntry."Outcome Note", 'The earlier entry must carry no note.');
    end;

    [Test]
    procedure MarkCreditedByHand_ErrorRefundEntry_ClosedAsCreditedByHand()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry in Error that was never held for review can be marked as credited by hand, and is closed as Nothing to Credit without its error.
        // [GIVEN] A store and a Refund entry of refund 5901 that failed
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5901', '93901', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Error;
        LogEntry."Last Error Message" := 'The refund could not be imported.';
        LogEntry."Last Error Date" := Today();
        LogEntry.Modify();

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The entry is Nothing to Credit, Credited by Hand, carries no error and its note names the user
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The marked entry must be Nothing to Credit.');
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The marked entry must be Credited by Hand.');
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", UserId()) > 0, 'The note must name the user who marked the entry: ' + LogEntry."Outcome Note");
        _Assert.AreEqual('', LogEntry."Last Error Message", 'The marked entry must carry no error.');
        _Assert.AreEqual(0D, LogEntry."Last Error Date", 'The marked entry must carry no error date.');
    end;

    [Test]
    procedure MarkCreditedByHand_PostponedReturnEntry_ClosedAndNoLongerPostponed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A postponed Return Order entry can be marked as credited by hand, and is no longer postponed or waiting for a retry time.
        // [GIVEN] A store and a Return Order entry of return 3902 that waits for a retry in an hour
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertReturnEntry(StoreCode, '3902', '93902', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Postponed;
        LogEntry.Postponed := true;
        LogEntry."Not Before Date-Time" := CurrentDateTime() + 3600000;
        LogEntry.Modify();

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The entry is Nothing to Credit, Credited by Hand, not postponed and has no retry time
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The marked entry must be Nothing to Credit.');
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The marked entry must be Credited by Hand.');
        _Assert.IsFalse(LogEntry.Postponed, 'The marked entry must not be postponed.');
        _Assert.AreEqual(0DT, LogEntry."Not Before Date-Time", 'The marked entry must not wait for a retry time.');
    end;

    [Test]
    procedure MarkCreditedByHand_NothingToCreditRefundEntry_ClosedAsCreditedByHand()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry that ended Nothing to Credit can be marked as credited by hand, so Process Document can no longer run it again.
        // [GIVEN] A store and a Refund entry of refund 5903 that ended Nothing to Credit
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5903', '93903', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::"Nothing to Credit";
        LogEntry."Outcome Note" := 'Nothing was left to credit.';
        LogEntry.Modify();

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The entry is Nothing to Credit and Credited by Hand, with the note of the marking
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The marked entry must be Nothing to Credit.');
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The marked entry must be Credited by Hand.');
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", UserId()) > 0, 'The note must name the user who marked the entry: ' + LogEntry."Outcome Note");
    end;

    [Test]
    procedure MarkCreditedByHand_RefundEntry_StaysOutOfProcessDocument()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
        PostedDocNo: Code[20];
        MarkedNote: Text;
    begin
        // [SCENARIO] Process Document does not credit a Refund entry marked as credited by hand, so the customer is not credited twice.
        // [GIVEN] A store and order 93904 of one unit at 100, invoiced and paid
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93904', '58904', 1, 100, ShipmentNo);

        // [GIVEN] A Ready Refund entry of refund 5904 of that order, marked as credited by hand, with Shopify answering a card refund of 100
        InsertRefundEntry(StoreCode, '5904', '93904', LogEntry);
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);
        LogEntry.Get(LogEntry."Entry No.");
        MarkedNote := LogEntry."Outcome Note";
        AddCardRefundResponses(MockClient, '5904', '93904', Sku, '58904');
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The user processes the entry from the event log
        SpfyEventLogDocProcessr.ProcessLogEntries(Selection);

        // [THEN] No Return Order and no posted document carry the refund id
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5904', SalesHeader), 'A refund credited by hand must not get a Return Order.');
        _Assert.IsFalse(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5904', PostedDocNo), 'A refund credited by hand must not be posted.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);

        // [THEN] The entry is unchanged: Nothing to Credit, Credited by Hand, with the note of the marking
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The entry must stay Nothing to Credit: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The entry must stay Credited by Hand.');
        _Assert.AreEqual(MarkedNote, LogEntry."Outcome Note", 'The entry must keep the note of the marking.');
    end;

    [Test]
    procedure MarkCreditedByHand_RefundEntry_DeleteIsRefused()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ReviewedEntryDeleteErr: Label 'You cannot delete %1 %2 because its %3 is %4.', Locked = true;
    begin
        // [SCENARIO] A Refund entry that was never held, once marked as credited by hand, cannot be deleted, because its row is what stops discovery from logging the refund again.
        // [GIVEN] A store and a Ready Refund entry of refund 5914 that the user marks as credited by hand
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5914', '93914', LogEntry);
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);
        LogEntry.Get(LogEntry."Entry No.");
        // asserterror rolls back everything not committed.
        Commit();

        // [WHEN] The user deletes the entry
        asserterror LogEntry.Delete(true);

        // [THEN] The delete is refused, naming the review status
        _Assert.ExpectedError(StrSubstNo(ReviewedEntryDeleteErr, LogEntry.TableCaption(), LogEntry."Entry No.", LogEntry.FieldCaption("Review Status"), Format(LogEntry."Review Status"::"Credited by Hand")));

        // [THEN] The entry is kept
        _Assert.IsTrue(LogEntry.Get(LogEntry."Entry No."), 'The entry marked as credited by hand must be kept.');
    end;

    [Test]
    procedure MarkCreditedByHand_ProcessedEntryWithItsDraftDeleted_ClosedAsCreditedByHand()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        Draft: Record "Sales Header";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Processed Refund entry that only built a Return Order can be marked as credited by hand once the user has deleted that Return Order.
        // [GIVEN] A store and a Return Order stamped with refund 5906, which its Processed Refund entry names
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertReturnOrderStamped('SRO-ER5906', StoreCode, "NPR Spfy ID Type"::"Refund ID", '5906', Draft);
        InsertRefundEntry(StoreCode, '5906', '93906', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Return Order No." := Draft."No.";
        LogEntry.Modify();

        // [GIVEN] The user deletes the Return Order
        Draft.Delete(true);

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The entry is Nothing to Credit and Credited by Hand, and no longer names the deleted Return Order
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The marked entry must be Nothing to Credit.');
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The marked entry must be Credited by Hand.');
        _Assert.AreEqual('', LogEntry."Return Order No.", 'The marked entry must not name the deleted Return Order.');
    end;

    [Test]
    procedure MarkCreditedByHand_PostedCreditMemo_MarksProcessedAndErrors()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        AlreadyCreditedErr: Label 'Shopify %1 is already credited by credit memo %2', Locked = true;
    begin
        // [SCENARIO] Marking a Refund entry as credited by hand is refused when a credit memo of the refund is posted, and the entry is marked Processed instead, which stays after the error.
        // [GIVEN] A store and a posted credit memo stamped with refund 5907 and the store
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoStamped('SCM-ER5907', StoreCode, "NPR Spfy ID Type"::"Refund ID", '5907');

        // [GIVEN] A Refund entry of the refund that failed
        InsertRefundEntry(StoreCode, '5907', '93907', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Error;
        LogEntry."Last Error Message" := 'The refund could not be imported.';
        LogEntry."Last Error Date" := Today();
        LogEntry.Modify();
        // asserterror rolls back everything not committed.
        Commit();

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        asserterror SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The marking is refused, naming the refund and its credit memo
        _Assert.ExpectedError(StrSubstNo(AlreadyCreditedErr, 'refund 5907 of order #93907', 'SCM-ER5907'));

        // [THEN] The entry is Processed without a review status or an error
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'A credited refund''s entry must be Processed.');
        _Assert.AreEqual(LogEntry."Review Status"::" ", LogEntry."Review Status", 'A credited refund''s entry must get no review status.');
        _Assert.AreEqual('', LogEntry."Last Error Message", 'A credited refund''s entry must carry no error.');
    end;

    [Test]
    procedure MarkCreditedByHand_DraftReturnOrder_ErrorsNamingIt()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        Draft: Record "Sales Header";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        OpenReturnOrderErr: Label 'Shopify %1 still has %2 %3.', Locked = true;
    begin
        // [SCENARIO] Marking a Refund entry as credited by hand is refused while a Return Order stamped with the refund exists, naming it as a Return Order.
        // [GIVEN] A store and a Return Order stamped with refund 5908
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertReturnOrderStamped('SRO-ER5908', StoreCode, "NPR Spfy ID Type"::"Refund ID", '5908', Draft);

        // [GIVEN] A Ready Refund entry of the refund
        InsertRefundEntry(StoreCode, '5908', '93908', LogEntry);
        // asserterror rolls back everything not committed.
        Commit();

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        asserterror SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The marking is refused, naming the refund and the Return Order
        _Assert.ExpectedError(StrSubstNo(OpenReturnOrderErr, 'refund 5908 of order #93908', Format(Draft."Document Type"::"Return Order"), 'SRO-ER5908'));
    end;

    [Test]
    procedure MarkCreditedByHand_SettlementRow_IsDeleted()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        Settlement: Record "NPR Spfy Refund Settlement";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Marking a Refund entry as credited by hand deletes the refund's settlement row when no Return Order is left, since nothing is settled through it any more.
        // [GIVEN] A store and a settlement row of refund 5909 without a Return Order
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        Settlement.Init();
        Settlement."Shopify Store Code" := StoreCode;
        Settlement."Source Doc. Type" := Settlement."Source Doc. Type"::Refund;
        Settlement."Shopify Id" := '5909';
        Settlement."Order Id" := '93909';
        Settlement.Insert();

        // [GIVEN] A Ready Refund entry of the refund
        InsertRefundEntry(StoreCode, '5909', '93909', LogEntry);

        // [WHEN] The user marks the entry as credited by hand
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The settlement row is gone and the entry is Credited by Hand
        _Assert.IsFalse(Settlement.Get(StoreCode, Settlement."Source Doc. Type"::Refund, '5909'), 'The settlement row must be deleted.');
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The marked entry must be Credited by Hand.');
    end;

    [Test]
    procedure MarkCreditedByHand_AlreadyCreditedByHand_IsLeftAlone()
    var
        MarkedEntry: Record "NPR Spfy Event Log Entry";
        ReadyEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        EarlierNoteTxt: Label 'Credited by hand in an earlier review.', Locked = true;
    begin
        // [SCENARIO] A selection that holds an entry already marked as credited by hand is marked without an error, and the earlier marking is left as it was.
        // [GIVEN] A store and a Refund entry of refund 5910 marked as credited by hand earlier, with the note of that marking
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5910', '93910', MarkedEntry);
        Selection.SetRange("Entry No.", MarkedEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);
        MarkedEntry.Get(MarkedEntry."Entry No.");
        MarkedEntry."Outcome Note" := EarlierNoteTxt;
        MarkedEntry.Modify();

        // [GIVEN] A Ready Refund entry of refund 5911
        InsertRefundEntry(StoreCode, '5911', '93911', ReadyEntry);

        // [WHEN] The user marks both entries as credited by hand
        Selection.SetFilter("Entry No.", '%1|%2', MarkedEntry."Entry No.", ReadyEntry."Entry No.");
        SpfyEventLogDocProcessr.MarkCreditedByHand(Selection);

        // [THEN] The earlier marked entry keeps its note
        MarkedEntry.Get(MarkedEntry."Entry No.");
        _Assert.AreEqual(MarkedEntry."Review Status"::"Credited by Hand", MarkedEntry."Review Status", 'The earlier marked entry must stay Credited by Hand.');
        _Assert.AreEqual(EarlierNoteTxt, MarkedEntry."Outcome Note", 'The earlier marked entry must keep its note.');

        // [THEN] The Ready entry is Nothing to Credit and Credited by Hand
        ReadyEntry.Get(ReadyEntry."Entry No.");
        _Assert.AreEqual(ReadyEntry."Processing Status"::"Nothing to Credit", ReadyEntry."Processing Status", 'The Ready entry must be Nothing to Credit.');
        _Assert.AreEqual(ReadyEntry."Review Status"::"Credited by Hand", ReadyEntry."Review Status", 'The Ready entry must be Credited by Hand.');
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

    [Test]
    procedure Footprint_GiftCardPaymentRefund_SameOnBothPaths()
    var
        LegacyQueueRow: Record "NPR Spfy NC Return Queue";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LegacyVoucher: Record "NPR NpRv Voucher";
        EcomVoucher: Record "NPR NpRv Voucher";
        LegacyClient: Codeunit "NPR Spfy Mock GraphQL Client";
        EcomClient: Codeunit "NPR Spfy Mock GraphQL Client";
        LegacyVouchers: List of [Code[20]];
        EcomVouchers: List of [Code[20]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The same return refunded partly to the gift card that paid for the order leaves the same credit memo, G/L, customer ledger and voucher footprint whether it is imported by the legacy queue or by the Ecommerce entry.
        // [GIVEN] A store that posts returns automatically
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Two orders, each paid 200 by its own gift card voucher
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYERV11', StoreCode, '3311', LegacyVoucher);
        _ReturnLib.InsertPostedInvoiceWithVoucherPayment('SI-FP3311', StoreCode, '93311', LegacyVoucher."No.", 200);
        LegacyVouchers.Add(LegacyVoucher."No.");
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYERV12', StoreCode, '3312', EcomVoucher);
        _ReturnLib.InsertPostedInvoiceWithVoucherPayment('SI-FP3312', StoreCode, '93312', EcomVoucher."No.", 200);
        EcomVouchers.Add(EcomVoucher."No.");

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93311', '33115', 2);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93312', '33125', 2);

        // [GIVEN] A legacy queue row for return 3311 and an Ecommerce entry for return 3312, each refunded 300 by card and 200 back to its gift card
        _ReturnLib.InsertQueueRow(StoreCode, '3311', '93311', LegacyQueueRow);
        LegacyClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3311', '93311', '#93311', Sku, '33115', 2, 400, 100, 25, '71001',
            _ReturnLib.RefundTxnJson('33111', 'shopify_payments', 300, _ReturnLib.Lcy(), '') + ',' + _ReturnLib.RefundTxnJson('33112', 'gift_card', 200, _ReturnLib.Lcy(), '3311'), _ReturnLib.Lcy()));
        InsertReturnEntry(StoreCode, '3312', '93312', LogEntry);
        EcomClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3312', '93312', '#93312', Sku, '33125', 2, 400, 100, 25, '71001',
            _ReturnLib.RefundTxnJson('33121', 'shopify_payments', 300, _ReturnLib.Lcy(), '') + ',' + _ReturnLib.RefundTxnJson('33122', 'gift_card', 200, _ReturnLib.Lcy(), '3312'), _ReturnLib.Lcy()));

        // [WHEN] The legacy path imports its row with the feature off and the Ecommerce path processes its entry with the feature on
        _JQLib.SetFeatureEnabled(false);
        _Assert.IsTrue(_ReturnLib.RunImport(LegacyQueueRow, LegacyClient), 'The legacy import must succeed: ' + GetLastErrorText());
        _JQLib.SetFeatureEnabled(true);
        ProcessEntry(LogEntry, EcomClient);

        // [THEN] Both credit memos exist and carry the same footprint, voucher entries included
        AssertBothPathsPostedSameFootprint(LegacyQueueRow, LogEntry, LegacyVouchers, EcomVouchers);
    end;

    [Test]
    procedure Footprint_StoreCreditRefund_SameOnBothPaths()
    var
        LegacyVoucherAmountBefore: Decimal;
        EcomVoucherAmountBefore: Decimal;
        LegacyQueueRow: Record "NPR Spfy NC Return Queue";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LegacyVoucher: Record "NPR NpRv Voucher";
        EcomVoucher: Record "NPR NpRv Voucher";
        LegacyClient: Codeunit "NPR Spfy Mock GraphQL Client";
        EcomClient: Codeunit "NPR Spfy Mock GraphQL Client";
        LegacyVouchers: List of [Code[20]];
        EcomVouchers: List of [Code[20]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The same return refunded partly to Shopify store credit leaves the same credit memo, G/L, customer ledger and voucher footprint on both paths, and neither credits the voucher that paid the order.
        // [GIVEN] A store that posts returns automatically
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Two orders, each paid 200 by its own gift card voucher
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYERV13', StoreCode, '3313', LegacyVoucher);
        _ReturnLib.InsertPostedInvoiceWithVoucherPayment('SI-FP3313', StoreCode, '93313', LegacyVoucher."No.", 200);
        LegacyVouchers.Add(LegacyVoucher."No.");
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYERV14', StoreCode, '3314', EcomVoucher);
        _ReturnLib.InsertPostedInvoiceWithVoucherPayment('SI-FP3314', StoreCode, '93314', EcomVoucher."No.", 200);
        EcomVouchers.Add(EcomVoucher."No.");
        LegacyVoucher.CalcFields(Amount);
        LegacyVoucherAmountBefore := LegacyVoucher.Amount;
        EcomVoucher.CalcFields(Amount);
        EcomVoucherAmountBefore := EcomVoucher.Amount;

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93313', '33135', 2);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93314', '33145', 2);

        // [GIVEN] A legacy queue row for return 3313 and an Ecommerce entry for return 3314, each refunded 300 by card and 200 to store credit
        _ReturnLib.InsertQueueRow(StoreCode, '3313', '93313', LegacyQueueRow);
        LegacyClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3313', '93313', '#93313', Sku, '33135', 2, 400, 100, 25, '71001',
            _ReturnLib.RefundTxnJson('33131', 'shopify_payments', 300, _ReturnLib.Lcy(), '') + ',' + _ReturnLib.RefundTxnJson('33132', 'shopify_store_credit', 200, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        InsertReturnEntry(StoreCode, '3314', '93314', LogEntry);
        EcomClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3314', '93314', '#93314', Sku, '33145', 2, 400, 100, 25, '71001',
            _ReturnLib.RefundTxnJson('33141', 'shopify_payments', 300, _ReturnLib.Lcy(), '') + ',' + _ReturnLib.RefundTxnJson('33142', 'shopify_store_credit', 200, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));

        // [WHEN] The legacy path imports its row with the feature off and the Ecommerce path processes its entry with the feature on
        _JQLib.SetFeatureEnabled(false);
        _Assert.IsTrue(_ReturnLib.RunImport(LegacyQueueRow, LegacyClient), 'The legacy import must succeed: ' + GetLastErrorText());
        _JQLib.SetFeatureEnabled(true);
        ProcessEntry(LogEntry, EcomClient);

        // [THEN] Both credit memos exist and carry the same footprint, voucher entries included
        AssertBothPathsPostedSameFootprint(LegacyQueueRow, LogEntry, LegacyVouchers, EcomVouchers);

        // [THEN] Neither path credited the voucher that paid the order
        LegacyVoucher.CalcFields(Amount);
        _Assert.AreEqual(LegacyVoucherAmountBefore, LegacyVoucher.Amount, 'The legacy path must not credit the paying voucher.');
        EcomVoucher.CalcFields(Amount);
        _Assert.AreEqual(EcomVoucherAmountBefore, EcomVoucher.Amount, 'The Ecommerce path must not credit the paying voucher.');
    end;

    [Test]
    procedure Footprint_ForeignCurrencyReturn_SameOnBothPaths()
    var
        LegacyQueueRow: Record "NPR Spfy NC Return Queue";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Currency: Record Currency;
        CurrencyExchangeRate: Record "Currency Exchange Rate";
        LegacyClient: Codeunit "NPR Spfy Mock GraphQL Client";
        EcomClient: Codeunit "NPR Spfy Mock GraphQL Client";
        LibraryERM: Codeunit "Library - ERM";
        NoVouchers: List of [Code[20]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The same return refunded in a foreign currency leaves the same credit memo, G/L and customer ledger footprint whether it is imported by the legacy queue or by the Ecommerce entry.
        // [GIVEN] A store that posts returns automatically
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A currency worth 7.5 LCY per unit
        LibraryERM.CreateCurrency(Currency);
        LibraryERM.CreateExchangeRate(Currency.Code, 20260101D, 1, 1);
        CurrencyExchangeRate.Get(Currency.Code, 20260101D);
        CurrencyExchangeRate.Validate("Relational Exch. Rate Amount", 7.5);
        CurrencyExchangeRate.Validate("Relational Adjmt Exch Rate Amt", 7.5);
        CurrencyExchangeRate.Modify(true);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93315', '33155', 1);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93316', '33165', 1);

        // [GIVEN] A legacy queue row for return 3315 and an Ecommerce entry for return 3316, each one line of 100 in that currency refunded by card
        _ReturnLib.InsertQueueRow(StoreCode, '3315', '93315', LegacyQueueRow);
        LegacyClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3315', '93315', '#93315', Sku, '33155', 1, 80, 20, 25, '71001', _ReturnLib.RefundTxnJson('33151', 'shopify_payments', 100, Currency.Code, ''), Currency.Code));
        InsertReturnEntry(StoreCode, '3316', '93316', LogEntry);
        EcomClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3316', '93316', '#93316', Sku, '33165', 1, 80, 20, 25, '71001', _ReturnLib.RefundTxnJson('33161', 'shopify_payments', 100, Currency.Code, ''), Currency.Code));

        // [WHEN] The legacy path imports its row with the feature off and the Ecommerce path processes its entry with the feature on
        _JQLib.SetFeatureEnabled(false);
        _Assert.IsTrue(_ReturnLib.RunImport(LegacyQueueRow, LegacyClient), 'The legacy import must succeed: ' + GetLastErrorText());
        _JQLib.SetFeatureEnabled(true);
        ProcessEntry(LogEntry, EcomClient);

        // [THEN] Both credit memos exist and carry the same footprint
        AssertBothPathsPostedSameFootprint(LegacyQueueRow, LogEntry, NoVouchers, NoVouchers);

        // [THEN] Both credit memos are in the foreign currency
        AssertCreditMemoCurrency(LegacyQueueRow."Sales Header Doc. No.", Currency.Code);
        AssertCreditMemoCurrency(LogEntry."Return Order No.", Currency.Code);
    end;

    [Test]
    procedure Footprint_InvoiceRoundingReturn_SameOnBothPaths()
    var
        ShopifyStore: Record "NPR Spfy Store";
        LegacyQueueRow: Record "NPR Spfy NC Return Queue";
        LogEntry: Record "NPR Spfy Event Log Entry";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        Customer: Record Customer;
        CustomerPostingGroup: Record "Customer Posting Group";
        SalesReceivablesSetup: Record "Sales & Receivables Setup";
        GeneralLedgerSetup: Record "General Ledger Setup";
        LegacyClient: Codeunit "NPR Spfy Mock GraphQL Client";
        EcomClient: Codeunit "NPR Spfy Mock GraphQL Client";
        NoVouchers: List of [Code[20]];
        MappingCode: Text[50];
        LegacyErrorText: Text;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        OriginalRoundingAccount: Code[20];
        OriginalInvoiceRounding: Boolean;
        OriginalAllowAdjust: Boolean;
        MappingExisted: Boolean;
        LegacyImported: Boolean;
        OriginalPrecision: Decimal;
        OriginalRoundingType: Option Nearest,Up,Down;
    begin
        // [SCENARIO] On a company with invoice rounding, the same return whose gross misses the rounding unit leaves the same rounded credit memo, G/L and customer ledger footprint on both paths.
        // [GIVEN] A store that posts returns automatically, and a payment mapping for its gateway that allows adjusting the payment amount
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        MappingCode := CopyStr(LowerCase(StoreCode + '_shopify_payments'), 1, MaxStrLen(MappingCode));
        MappingExisted := PaymentMapping.Get('Shopify', MappingCode);
        if not MappingExisted then begin
            PaymentMapping.Init();
            PaymentMapping."External Payment Method Code" := 'Shopify';
            PaymentMapping."External Payment Type" := MappingCode;
            PaymentMapping.Insert();
        end;
        OriginalAllowAdjust := PaymentMapping."Allow Adjust Payment Amount";
        PaymentMapping."Allow Adjust Payment Amount" := true;
        PaymentMapping.Modify();

        // [GIVEN] Invoice rounding to whole units, with a rounding account on the customer's posting group
        SalesReceivablesSetup.Get();
        OriginalInvoiceRounding := SalesReceivablesSetup."Invoice Rounding";
        SalesReceivablesSetup."Invoice Rounding" := true;
        SalesReceivablesSetup.Modify();
        GeneralLedgerSetup.Get();
        OriginalPrecision := GeneralLedgerSetup."Inv. Rounding Precision (LCY)";
        OriginalRoundingType := GeneralLedgerSetup."Inv. Rounding Type (LCY)";
        GeneralLedgerSetup."Inv. Rounding Precision (LCY)" := 1;
        GeneralLedgerSetup."Inv. Rounding Type (LCY)" := GeneralLedgerSetup."Inv. Rounding Type (LCY)"::Nearest;
        GeneralLedgerSetup.Modify();
        Customer.Get(CustomerNo);
        CustomerPostingGroup.Get(Customer."Customer Posting Group");
        OriginalRoundingAccount := CustomerPostingGroup."Invoice Rounding Account";
        if CustomerPostingGroup."Invoice Rounding Account" = '' then begin
            CustomerPostingGroup."Invoice Rounding Account" := ShopifyStore."Ret. Shipping Refund G/L Acc.";
            CustomerPostingGroup.Modify();
        end;

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93317', '33175', 1);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93318', '33185', 1);

        // [GIVEN] A legacy queue row for return 3317 and an Ecommerce entry for return 3318, each one unit refunded 124.50 by card, a gross that misses the whole unit
        _ReturnLib.InsertQueueRow(StoreCode, '3317', '93317', LegacyQueueRow);
        LegacyClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3317', '93317', '#93317', Sku, '33175', 1, 99.6, 24.9, 25, '71001', _ReturnLib.RefundTxnJson('33171', 'shopify_payments', 124.5, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        InsertReturnEntry(StoreCode, '3318', '93318', LogEntry);
        EcomClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('3318', '93318', '#93318', Sku, '33185', 1, 99.6, 24.9, 25, '71001', _ReturnLib.RefundTxnJson('33181', 'shopify_payments', 124.5, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        Commit();

        // [WHEN] The legacy path imports its row with the feature off and the Ecommerce path processes its entry with the feature on
        _JQLib.SetFeatureEnabled(false);
        LegacyImported := _ReturnLib.RunImport(LegacyQueueRow, LegacyClient);
        LegacyErrorText := GetLastErrorText();
        _JQLib.SetFeatureEnabled(true);
        ProcessEntry(LogEntry, EcomClient);

        // Cleanup: restore the company setup before asserting, since the posting committed it.
        SalesReceivablesSetup.Get();
        SalesReceivablesSetup."Invoice Rounding" := OriginalInvoiceRounding;
        SalesReceivablesSetup.Modify();
        GeneralLedgerSetup.Get();
        GeneralLedgerSetup."Inv. Rounding Precision (LCY)" := OriginalPrecision;
        GeneralLedgerSetup."Inv. Rounding Type (LCY)" := OriginalRoundingType;
        GeneralLedgerSetup.Modify();
        CustomerPostingGroup.Get(Customer."Customer Posting Group");
        CustomerPostingGroup."Invoice Rounding Account" := OriginalRoundingAccount;
        CustomerPostingGroup.Modify();
        PaymentMapping.Get('Shopify', MappingCode);
        if MappingExisted then begin
            PaymentMapping."Allow Adjust Payment Amount" := OriginalAllowAdjust;
            PaymentMapping.Modify();
        end else
            PaymentMapping.Delete();
        Commit();

        // [THEN] Both paths posted, and the credit memos carry the same footprint
        _Assert.IsTrue(LegacyImported, 'The legacy import must succeed: ' + LegacyErrorText);
        AssertBothPathsPostedSameFootprint(LegacyQueueRow, LogEntry, NoVouchers, NoVouchers);

        // [THEN] Both credit memos are rounded to the whole unit
        AssertCreditMemoCustomerAmount(LegacyQueueRow."Sales Header Doc. No.", -125);
        AssertCreditMemoCustomerAmount(LogEntry."Return Order No.", -125);
    end;

    [Test]
    procedure EcomRefund_BelongsToAReturnClosedBeforeTheStartDate_LeftToManualHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
    begin
        // [SCENARIO] A Refund entry whose refund belongs to a return closed before the store's returns start date ends Nothing to Credit with a note saying the return and the refund are left to manual handling, since that return is never imported.
        // [GIVEN] A store whose returns start on 2026-01-01, and order 93629 invoiced before the refund
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93629', '57729', 1, 100, ShipmentNo);

        // [GIVEN] A Refund entry of refund 5729, whose detail belongs to return #93629-R1 closed on 2025-12-15
        InsertRefundEntry(StoreCode, '5729', '93629', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.BelongingToReturn(_RefundLib.RefundDetailResponse('5729', '93629', '#93629', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('57729', Sku, 1, 'RETURN', '71001', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('57829', 'shopify_payments', 100, _ReturnLib.Lcy(), '')), '39929', '#93629-R1', '2025-12-15T10:00:00Z'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, saying the return and the refund are left to manual handling
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The refund of a return left to manual handling has nothing to credit here: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'belongs to return #93629-R1') > 0, 'The note must name the return: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'left to manual handling') > 0, 'The note must say the refund is left to manual handling: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, StrPos(LogEntry."Outcome Note", 'is credited with it'), 'The note must not claim the return credits the refund: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure Sentry_SameEntryFailsInTwoPasses_ReportedOnce()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund entry that fails with a programming bug on its last two job attempts and once more when run by hand is reported to Sentry once, on the job's last attempt, not once per pass.
        // [GIVEN] A store and a Refund entry of refund 5866 of an order the import brought in, one retry short of the maximum
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5866', '93866', LogEntry);
        InsertProcessedOrderEntry(StoreCode, '93866', "NPR SpfyAPIDocumentStatus"::Open);
        SetOneRetryShortOfMaximum(LogEntry);

        // [GIVEN] Shopify answers three times with a refund line that refunds more units than were ordered, and one processor uses that answer
        AddOverRefundedLineResponses(MockClient, '5866', '93866', Sku);
        AddOverRefundedLineResponses(MockClient, '5866', '93866', Sku);
        AddOverRefundedLineResponses(MockClient, '5866', '93866', Sku);
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The processor processes the entry in three passes, while Sentry payloads are captured
        SentryCapture.Start();
        SpfyEventLogDocProcessr.StartPass();
        SpfyEventLogDocProcessr.ProcessLogEntry(LogEntry);
        LogEntry.Get(LogEntry."Entry No.");
        SpfyEventLogDocProcessr.StartPass();
        SpfyEventLogDocProcessr.ProcessLogEntry(LogEntry);
        LogEntry.Get(LogEntry."Entry No.");
        SpfyEventLogDocProcessr.StartPass();
        SpfyEventLogDocProcessr.ProcessLogEntry(LogEntry);
        SentryCapture.Stop();

        // [THEN] The entry failed in all three passes, past the maximum, and was reported once
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'The entry must have failed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(SpfyIntegrationMgt.GetMaxDocRetryCount() + 2, LogEntry."Process Retry Count", 'All three passes must have attempted the entry.');
        _Assert.AreEqual(1, SentryCapture.CountTag('shopify.return_id', '5866'), 'The refund must be reported once, on the job''s last attempt.');
    end;

    [Test]
    procedure ProcessDocument_NothingToCreditRefundEntry_IsImportedAgain()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
        PostedDocNo: Code[20];
    begin
        // [SCENARIO] Process Document runs a Nothing to Credit refund entry that nobody marked as credited by hand again, so a refund whose order Business Central has since invoiced is credited.
        // [GIVEN] A store and order 93915 of one unit at 100, invoiced and paid
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93915', '58915', 1, 100, ShipmentNo);

        // [GIVEN] A Refund entry of refund 5915 of that order that an earlier run left at Nothing to Credit, with Shopify answering a card refund of 100
        InsertRefundEntry(StoreCode, '5915', '93915', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::"Nothing to Credit";
        LogEntry."Outcome Note" := 'Business Central never invoiced Shopify order #93915.';
        LogEntry.Modify();
        Selection.SetRange("Entry No.", LogEntry."Entry No.");
        AddCardRefundResponses(MockClient, '5915', '93915', Sku, '58915');
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The user processes the entry from the event log
        SpfyEventLogDocProcessr.ProcessLogEntries(Selection);

        // [THEN] The entry is Processed and the refund is posted
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be imported again: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5915', PostedDocNo), 'The refund must be posted.');
    end;

    [Test]
    procedure ProcessDocument_NothingToCreditEntryMarkedCreditedByHandAfterTheSelection_IsNotReopened()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Selection: Record "NPR Spfy Event Log Entry";
        StaleEntries: Record "NPR Spfy Event Log Entry" temporary;
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
    begin
        // [SCENARIO] Process Document does not reopen a Nothing to Credit refund entry that another user marked as credited by hand after the selection was made, so the entry stays closed instead of waiting at Ready where nothing processes it.
        // [GIVEN] A store, order 93916 invoiced and paid, and a Refund entry of refund 5916 that an earlier run left at Nothing to Credit
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93916', '58916', 1, 100, ShipmentNo);
        InsertRefundEntry(StoreCode, '5916', '93916', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::"Nothing to Credit";
        LogEntry.Modify();
        AddCardRefundResponses(MockClient, '5916', '93916', Sku, '58916');

        // [GIVEN] The user's selection still shows the entry as Nothing to Credit with no review status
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

        // [THEN] The stored entry is still Nothing to Credit and Credited by Hand
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The stale selection must not reopen the entry.');
        _Assert.AreEqual(LogEntry."Review Status"::"Credited by Hand", LogEntry."Review Status", 'The entry must stay Credited by Hand.');

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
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

    /// <summary>
    /// Both paths posted: the entry is Processed, both name their Return Order, and the two credit memos leave the same footprint.
    /// </summary>
    local procedure AssertBothPathsPostedSameFootprint(var LegacyQueueRow: Record "NPR Spfy NC Return Queue"; LogEntry: Record "NPR Spfy Event Log Entry"; LegacyVouchers: List of [Code[20]]; EcomVouchers: List of [Code[20]])
    var
        LegacyCrMemo: Record "Sales Cr.Memo Header";
        EcomCrMemo: Record "Sales Cr.Memo Header";
    begin
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        LegacyQueueRow.Find();
        _Assert.AreNotEqual('', LegacyQueueRow."Sales Header Doc. No.", 'The legacy path must name its Return Order.');
        _Assert.AreNotEqual('', LogEntry."Return Order No.", 'The Ecommerce path must name its Return Order.');
        _ReturnLib.GetCreditMemoForReturnOrder(LegacyQueueRow."Sales Header Doc. No.", LegacyCrMemo);
        _ReturnLib.GetCreditMemoForReturnOrder(LogEntry."Return Order No.", EcomCrMemo);
        AssertSameFootprint(LegacyCrMemo."No.", EcomCrMemo."No.", LegacyVouchers, EcomVouchers);
    end;

    local procedure AssertCreditMemoCustomerAmount(ReturnOrderNo: Code[20]; ExpectedAmount: Decimal)
    var
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        CustLedgerEntry: Record "Cust. Ledger Entry";
    begin
        _ReturnLib.GetCreditMemoForReturnOrder(ReturnOrderNo, SalesCrMemoHeader);
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::"Credit Memo");
        CustLedgerEntry.SetRange("Document No.", SalesCrMemoHeader."No.");
        CustLedgerEntry.FindFirst();
        CustLedgerEntry.CalcFields(Amount);
        _Assert.AreEqual(ExpectedAmount, CustLedgerEntry.Amount, 'The credit memo of Return Order ' + ReturnOrderNo + ' must be rounded to the whole unit.');
    end;

    local procedure AssertCreditMemoCurrency(ReturnOrderNo: Code[20]; CurrencyCode: Code[10])
    var
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
    begin
        _ReturnLib.GetCreditMemoForReturnOrder(ReturnOrderNo, SalesCrMemoHeader);
        _Assert.AreEqual(CurrencyCode, SalesCrMemoHeader."Currency Code", 'The credit memo of Return Order ' + ReturnOrderNo + ' must be in the order currency.');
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

    [Test]
    procedure EcomRefund_SourceDocType_MapsEachEngineEntry()
    var
        ReturnEntry: Record "NPR Spfy Event Log Entry";
        RefundEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        ReturnSourceType: Enum "NPR Spfy Legacy Return Source";
        RefundSourceType: Enum "NPR Spfy Legacy Return Source";
        ReturnIsEngineEntry: Boolean;
        RefundIsEngineEntry: Boolean;
        OrderIsEngineEntry: Boolean;
    begin
        // [SCENARIO] A Return Order entry maps to the Return source type, a Refund entry to Refund, and an Order entry is not a refund engine entry.
        // [GIVEN] A store, a Return Order entry, a Refund entry and an Order entry
        _ImportLib.CreateStore(_EntryOnlyStoreTok);
        _ImportLib.InsertOrderLogEntry(ReturnEntry, _EntryOnlyStoreTok, '3240', ReturnEntry."Document Type"::"Return Order", ReturnEntry."Document Status"::Closed, CurrentDateTime());
        _ImportLib.InsertOrderLogEntry(RefundEntry, _EntryOnlyStoreTok, '3241', RefundEntry."Document Type"::Refund, RefundEntry."Document Status"::Closed, CurrentDateTime());
        _ImportLib.InsertOrderLogEntry(OrderEntry, _EntryOnlyStoreTok, '3242', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [WHEN] Each entry is asked whether the refund engine processes it, and the engine's entries for their source type
        ReturnIsEngineEntry := ReturnEntry.IsRefundEngineEntry();
        RefundIsEngineEntry := RefundEntry.IsRefundEngineEntry();
        OrderIsEngineEntry := OrderEntry.IsRefundEngineEntry();
        ReturnSourceType := ReturnEntry.RefundSourceDocType();
        RefundSourceType := RefundEntry.RefundSourceDocType();

        // [THEN] The Return Order and Refund entries are refund engine entries, of source type Return and Refund
        _Assert.IsTrue(ReturnIsEngineEntry, 'A Return Order entry is processed by the refund engine.');
        _Assert.IsTrue(RefundIsEngineEntry, 'A Refund entry is processed by the refund engine.');
        _Assert.AreEqual("NPR Spfy Legacy Return Source"::Return, ReturnSourceType, 'A Return Order entry is a return.');
        _Assert.AreEqual("NPR Spfy Legacy Return Source"::Refund, RefundSourceType, 'A Refund entry is a refund.');

        // [THEN] An Order entry is not a refund engine entry
        _Assert.IsFalse(OrderIsEngineEntry, 'An Order entry is not processed by the refund engine.');
    end;

    [Test]
    procedure EcomRefund_SourceDocType_OrderEntryIsAProgrammingBug()
    var
        OrderEntry: Record "NPR Spfy Event Log Entry";
    begin
        // [SCENARIO] Asking an Order entry for its refund source type fails as a programming bug, because the refund engine never processes an order.
        // [GIVEN] A store and an Order entry
        _ImportLib.CreateStore(_EntryOnlyStoreTok);
        _ImportLib.InsertOrderLogEntry(OrderEntry, _EntryOnlyStoreTok, '3246', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [WHEN] The Order entry is asked for its source type
        asserterror OrderEntry.RefundSourceDocType();

        // [THEN] It fails as a programming bug
        _Assert.ExpectedError('This is a programming bug');
    end;

    [Test]
    procedure EcomRefund_OrderDetailsFetch_RefusesRefundEntry()
    var
        RefundEntry: Record "NPR Spfy Event Log Entry";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Response: JsonToken;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The order details fetch refuses a Refund entry with a programming-bug error.
        // [GIVEN] A store and a Refund entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(RefundEntry, StoreCode, '3243', RefundEntry."Document Type"::Refund, RefundEntry."Document Status"::Closed, CurrentDateTime());

        // [WHEN] The order details are requested for it
        asserterror SpfyOrderApiHelper.GetOrderDetails(RefundEntry, Response);

        // [THEN] It fails as a programming bug
        _Assert.ExpectedError('This is a programming bug');
    end;

    [Test]
    procedure EcomRefund_ReopenForProcessing_RefundWithDraftStaysProcessed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Draft: Record "Sales Header";
        EmptyMock: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Processing a selection with a Processed Refund entry whose refund has an unposted draft leaves the entry as it is.
        // [GIVEN] A store
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93245', '32455', 2);

        // [GIVEN] A Return Order draft stamped with refund 3244
        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, CardReturnDetail('3245', '93245', Sku, 500), '3245', Draft), 'The draft must build.');
        SpfyAssignedIDMgt.AssignShopifyID(Draft.RecordId(), "NPR Spfy ID Type"::"Refund ID", '3244', false);

        // [GIVEN] A Processed Refund entry of that refund that has spent 2 retries
        _ImportLib.InsertOrderLogEntry(LogEntry, StoreCode, '3244', LogEntry."Document Type"::Refund, LogEntry."Document Status"::Closed, CurrentDateTime());
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Process Retry Count" := 2;
        LogEntry.Modify();
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(EmptyMock);
        Commit();

        // [WHEN] The selection is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry is still Processed with its retry count
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must stay Processed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(2, LogEntry."Process Retry Count", 'A reopen would reset the retry count.');
    end;

    [Test]
    procedure EcomRefund_Discovery_LogsRefundWithoutReturn()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        RefundCreatedAt: DateTime;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The Ecommerce discovery logs a refund made without a return as a Closed Refund entry of its order, dated by the refund.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        Evaluate(RefundCreatedAt, '2026-09-20T10:00:00Z', 9);

        // [GIVEN] Order #93501 with refund 5501 that belongs to no return and was created after both start dates
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93501', '#93501', '', _RefundLib.RefundListItemJson('5501', '2026-09-20T10:00:00Z', '')));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] One Ready Refund entry carries the refund, the order, the order name and the refund's date
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5501');
        _Assert.AreEqual(1, LogEntry.Count(), 'The refund must be logged once.');
        LogEntry.FindFirst();
        _Assert.AreEqual('93501', LogEntry."Shopify Order Id", 'The entry must carry the numeric order id.');
        _Assert.AreEqual('#93501', LogEntry."Document Name", 'The entry must carry the order name.');
        _Assert.AreEqual(LogEntry."Document Status"::Closed, LogEntry."Document Status", 'The entry must be Closed.');
        _Assert.AreEqual(RefundCreatedAt, LogEntry."Event Date-Time", 'The event date must be the refund date.');
        _Assert.AreEqual(RefundCreatedAt, LogEntry."Closed Date-Time", 'The closed date must be the refund date.');
        _Assert.AreEqual(LogEntry."Processing Status"::Ready, LogEntry."Processing Status", 'The entry must be Ready.');
    end;

    [Test]
    procedure EcomRefund_Discovery_RefundOfAReturnIsNotLogged()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The Ecommerce discovery leaves a refund that belongs to a return to the return path.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Order #93502 with refund 5502 that belongs to return 5512
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93502', '#93502', '', _RefundLib.RefundListItemJson('5502', '2026-09-20T10:00:00Z', 'gid://shopify/Return/5512')));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] No Refund entry exists
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5502');
        _Assert.IsTrue(LogEntry.IsEmpty(), 'A refund of a return must not be logged as a refund.');
    end;

    [Test]
    procedure EcomRefund_Discovery_SkipsRefundBeforeStartDates()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The Ecommerce discovery logs a refund created at or after the later of the two start dates and skips an earlier one.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A store that starts returns on 2026-01-01 and refunds on 2026-03-01
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Get Returns Starting From" := CreateDateTime(20260101D, 0T);
        ShopifyStore."Get Refunds Starting From" := CreateDateTime(20260301D, 0T);
        ShopifyStore.Modify();

        // [GIVEN] Order #93503 with refund 5503 created 2026-02-15 and refund 5513 created exactly 2026-03-01
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93503', '#93503', '', _RefundLib.RefundListItemJson('5503', '2026-02-15T10:00:00Z', '') + ',' + _RefundLib.RefundListItemJson('5513', '2026-03-01T00:00:00Z', '')));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] Only the refund created at the later start date is logged
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5503');
        _Assert.IsTrue(LogEntry.IsEmpty(), 'A refund before the later start date must not be logged.');
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5513');
        _Assert.IsFalse(LogEntry.IsEmpty(), 'A refund at the later start date must be logged.');
    end;

    [Test]
    procedure EcomRefund_Discovery_SkipsRefundBeforeReturnsStartDate()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The Ecommerce discovery uses the returns start date when it is the later of the two, logging a refund created at or after it and skipping an earlier one.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A store that starts returns on 2026-03-01 and refunds on 2026-01-01
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Get Returns Starting From" := CreateDateTime(20260301D, 0T);
        ShopifyStore."Get Refunds Starting From" := CreateDateTime(20260101D, 0T);
        ShopifyStore.Modify();

        // [GIVEN] Order #93523 with refund 5523 created 2026-02-15 and refund 5524 created exactly 2026-03-01
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93523', '#93523', '', _RefundLib.RefundListItemJson('5523', '2026-02-15T10:00:00Z', '') + ',' + _RefundLib.RefundListItemJson('5524', '2026-03-01T00:00:00Z', '')));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] Only the refund created at the returns start date is logged
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5523');
        _Assert.IsTrue(LogEntry.IsEmpty(), 'A refund before the returns start date must not be logged.');
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5524');
        _Assert.IsFalse(LogEntry.IsEmpty(), 'A refund at the returns start date must be logged.');
    end;

    [Test]
    procedure EcomRefund_Discovery_SkipsPosOrder()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfySendBCTransaction: Codeunit "NPR Spfy Send BC Transaction";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The Ecommerce discovery logs neither the returns nor the refunds of an order the POS sync created.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] POS order #93504 with a closed return 5514 and a refund 5504 without a return
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93504', '#93504', SpfySendBCTransaction.NpRetailPOS_SourceName(), _RefundLib.ClosedReturnEdgeJson('gid://shopify/Return/5514', '#93504-R1'), _RefundLib.RefundListItemJson('5504', '2026-09-20T10:00:00Z', '')));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] Neither the return nor the refund is logged
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::"Return Order", '5514');
        _Assert.IsTrue(LogEntry.IsEmpty(), 'The return of a POS order must not be logged.');
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5504');
        _Assert.IsTrue(LogEntry.IsEmpty(), 'The refund of a POS order must not be logged.');
    end;

    [Test]
    procedure EcomRefund_Discovery_SameDigitsAsReturnLogsBoth()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return and a refund with the same digits are both logged once, and a second cycle logs nothing new.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Order #93505 with closed return 5505 and refund 5505 without a return
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93505', '#93505', _RefundLib.ClosedReturnEdgeJson('gid://shopify/Return/5505', '#93505-R1'), _RefundLib.RefundListItemJson('5505', '2026-09-20T10:00:00Z', '')));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs twice
        SpfyOrderImportJQ.Process(StoresDict);
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] One Return Order entry and one Refund entry exist
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::"Return Order", '5505');
        _Assert.AreEqual(1, LogEntry.Count(), 'The return must be logged once.');
        FilterEntries(LogEntry, StoreCode, LogEntry."Document Type"::Refund, '5505');
        _Assert.AreEqual(1, LogEntry.Count(), 'The refund must be logged once.');
    end;

    [Test]
    procedure EcomRefund_Discovery_FailedRefundHoldsReturnsMarker()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        Marker: DateTime;
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund that cannot be logged keeps the returns marker where it is, so the refund is read again next cycle.
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A returns marker before the order's update time
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        Marker := CreateDateTime(20260901D, 0T);
        ShopifyStore.SetLastReturnsImportedAt(Marker);

        // [GIVEN] Order #93506 with a refund that has no id
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93506', '#93506', '', '{"createdAt":"2026-09-20T10:00:00Z","return":null}'));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] No Refund entry exists and the returns marker did not move
        LogEntry.SetRange("Store Code", StoreCode);
        LogEntry.SetRange("Document Type", LogEntry."Document Type"::Refund);
        LogEntry.SetRange("Shopify Order Id", '93506');
        _Assert.IsTrue(LogEntry.IsEmpty(), 'A refund without an id must not be logged.');
        ShopifyStore.CalcFields("Last Returns Imported At (FF)");
        _Assert.AreEqual(Marker, ShopifyStore."Last Returns Imported At (FF)", 'The returns marker must stay put.');
    end;

    [Test]
    procedure EcomRefund_Discovery_FullRefundPageStillMovesReturnsMarker()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        Marker: DateTime;
        RefundsJson: Text;
        i: Integer;
        StoreCode: Code[20];
    begin
        // [SCENARIO] An order with a full page of 50 refunds has its refunds logged and the returns marker moves on, because no re-read can reach a refund past the page.
        // [GIVEN] A store with the Ecommerce feature on and a returns marker before the order's update time
        _ReturnLib.SetupReturnStore(StoreCode);
        _JQLib.SetFeatureEnabled(true);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        Marker := CreateDateTime(20260901D, 0T);
        ShopifyStore.SetLastReturnsImportedAt(Marker);

        // [GIVEN] Order #93507 with 50 refunds without a return, 5601 to 5650
        for i := 1 to 50 do begin
            if RefundsJson <> '' then
                RefundsJson += ',';
            RefundsJson += _RefundLib.RefundListItemJson(Format(5600 + i), '2026-09-20T10:00:00Z', '');
        end;
        MockClient.AddResponse('sortKey:UPDATED_AT', _RefundLib.RefundListResponse('gid://shopify/Order/93507', '#93507', '', RefundsJson));
        SpfyOrderImportJQ.SetGraphQLClient(MockClient);
        DiscoveryStores(StoreCode, StoresDict);

        // [WHEN] The import cycle runs
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] All 50 refunds are logged
        LogEntry.SetRange("Store Code", StoreCode);
        LogEntry.SetRange("Document Type", LogEntry."Document Type"::Refund);
        LogEntry.SetRange("Shopify Order Id", '93507');
        _Assert.AreEqual(50, LogEntry.Count(), 'The refunds on the page must be logged.');

        // [THEN] The returns marker moved past its old value
        ShopifyStore.CalcFields("Last Returns Imported At (FF)");
        _Assert.IsTrue(ShopifyStore."Last Returns Imported At (FF)" > Marker, 'A full refund page must not stop the returns marker.');
    end;

    [Test]
    procedure EcomRefund_CardRefund_PostedAndProcessed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
        CrMemoNo: Code[20];
        IsCreditMemo: Boolean;
        EcomHeaderCount: Integer;
    begin
        // [SCENARIO] A card refund made without a return and logged by the Ecommerce import is posted as a settled credit memo stamped with the refund id and the order's store, the entry is Processed naming its Return Order, and no Ecommerce document is created for it.
        // [GIVEN] A store that posts returns automatically, with the Ecommerce feature on
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Order 93611 of one unit at 100, invoiced and paid
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93611', '57711', 1, 100, ShipmentNo);

        // [GIVEN] A Refund entry of refund 5711 of that order, which restocks the unit and refunds 100 by card
        InsertRefundEntry(StoreCode, '5711', '93611', LogEntry);
        AddCardRefundResponses(MockClient, '5711', '93611', Sku, '57711');

        // [GIVEN] The number of Ecommerce documents before the import
        EcomHeaderCount := EcomSalesHeader.Count();

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed and names its Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.AreNotEqual('', LogEntry."Return Order No.", 'The entry must name its Return Order.');

        // [THEN] A credit memo for 100 posted from that Return Order carries the refund id and the order's store
        _Assert.IsTrue(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, SourceDocType::Refund, '5711', CrMemoNo, IsCreditMemo), 'A posted document must carry the refund id.');
        _Assert.IsTrue(IsCreditMemo, 'The posted document must be a credit memo.');
        SalesCrMemoHeader.Get(CrMemoNo);
        _Assert.AreEqual(LogEntry."Return Order No.", SalesCrMemoHeader."Return Order No.", 'The credit memo must be posted from the Return Order the entry names.');
        _Assert.AreEqual('5711', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesCrMemoHeader.RecordId(), "NPR Spfy ID Type"::"Refund ID"), 'The credit memo must carry the refund id.');
        _Assert.AreEqual(StoreCode, SpfyAssignedIDMgt.GetAssignedShopifyID(SalesCrMemoHeader.RecordId(), "NPR Spfy ID Type"::"Store Code"), 'The credit memo must carry the order''s store.');
        SalesCrMemoHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(100, SalesCrMemoHeader."Amount Including VAT", 'The credit memo must credit the refund.');

        // [THEN] The customer ledger entries of the credit memo are closed
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::"Credit Memo");
        CustLedgerEntry.SetRange("Document No.", CrMemoNo);
        _Assert.IsFalse(CustLedgerEntry.IsEmpty(), 'The credit memo must have a customer ledger entry.');
        CustLedgerEntry.SetRange(Open, true);
        _Assert.IsTrue(CustLedgerEntry.IsEmpty(), 'The credit memo must be settled.');

        // [THEN] No Ecommerce document was created
        _Assert.AreEqual(EcomHeaderCount, EcomSalesHeader.Count(), 'A refund must not go through the Ecommerce document flow.');
    end;

    [Test]
    procedure EcomRefund_DraftOnly_EntryNamesReturnOrder()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
    begin
        // [SCENARIO] With automatic posting off, a Refund entry is Processed and names the Return Order built for the refund.
        // [GIVEN] A store that does not post returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostReturnsAutomatically(StoreCode, false);

        // [GIVEN] Order 93612 of one unit at 100, invoiced and paid, and a Refund entry of refund 5712 of it refunded 100 by card
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93612', '57712', 1, 100, ShipmentNo);
        InsertRefundEntry(StoreCode, '5712', '93612', LogEntry);
        AddCardRefundResponses(MockClient, '5712', '93612', Sku, '57712');

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed and names a Return Order stamped with the refund id
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::"Return Order", LogEntry."Return Order No."), 'The entry must name the Return Order.');
        _Assert.AreEqual('5712', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Refund ID"), 'The Return Order must carry the refund id.');
    end;

    [Test]
    procedure EcomRefund_OpenSalesOrder_WaitsWithoutRequest()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry whose order is still an open Sales Order waits, naming the order, without spending a retry and without asking Shopify for the refund.
        // [GIVEN] A store and an open Sales Order of order 93613
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.CreateOpenShopifyOrder(StoreCode, CustomerNo, Sku, '93613', SalesHeader);

        // [GIVEN] A Refund entry of refund 5713 of that order and a mock with no responses
        InsertRefundEntry(StoreCode, '5713', '93613', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Postponed with a note naming the order, and no retry is spent
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The refund must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", '#93613') > 0, 'The note must name the order: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'Waiting is no failure, so it must not cost a retry.');

        // [THEN] Shopify was not asked for the refund and no Return Order exists
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('GetRefund'), 'A waiting refund must not fetch the refund.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A waiting refund costs no Shopify request.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_OrderEntryUnprocessed_Waits()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry whose order's own entry is not processed yet waits for it, naming that entry, without asking Shopify or building a Return Order.
        // [GIVEN] A store and a Ready Order entry for order 93614
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93614', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] A Refund entry of refund 5714 of that order and a mock with no responses
        InsertRefundEntry(StoreCode, '5714', '93614', LogEntry);

        // [WHEN] The refund entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The refund entry is Postponed with a waiting note naming the order's entry and saying the refund is imported then
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The refund must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'Waiting until') = 1, 'The note must say what the entry waits for: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", Format(OrderEntry."Entry No.")) > 0, 'The note must name the order''s entry: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'Shopify refund 5714 of order #93614 is imported then') > 0, 'The note must name the refund: ' + LogEntry."Outcome Note");

        // [THEN] Shopify was not asked and no Return Order exists
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A refund waiting for its order costs no Shopify request.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_NothingToCredit_ClosesEntry()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
    begin
        // [SCENARIO] A Refund entry whose refund cancels a unit Business Central never invoiced ends Nothing to Credit with the builder's message naming the order, and builds nothing.
        // [GIVEN] A store and order 93615 with a line ordered twice in Shopify, one unit shipped and invoiced
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93615', '57715', 1, 10, ShipmentNo);

        // [GIVEN] A Refund entry of refund 5715 cancelling the other unit
        InsertRefundEntry(StoreCode, '5715', '93615', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.RefundDetailResponse('5715', '93615', '#93615', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJsonOrdered('57715', Sku, 1, 2, 'CANCEL', '71001', 10, 0, 0), '', '', _ReturnLib.RefundTxnJson('57815', 'bogus', 10, _ReturnLib.Lcy(), '')));
        MockClient.AddResponse('GetOrderRefunds', _RefundLib.OrderRefundsResponse('93615', _RefundLib.RefundListItemJson('5715', '2026-09-20T10:00:00Z', '')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, not failed, and its note is the builder's message naming the order
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'Nothing is owed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual('', LogEntry."Last Error Message", 'Nothing to credit is not an error.');
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'left off the invoices of order #93615') > 0, 'The note must be the builder''s message naming the order: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_ShippedOrderLeftWithNothingToInvoiceAfterItsImport_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesOrder: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of a shipped order that was refunded in full before Business Central invoiced it ends Nothing to Credit once the Ecommerce import has closed the order, because the import invoices only what is left and left nothing.
        // [GIVEN] A store and a Sales Order of order 93626 with nothing to post and no invoice
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.CreateShopifyOrderWithNothingToPost(StoreCode, CustomerNo, Sku, '93626', SalesOrder);
        // [GIVEN] The order's Closed entry, processed by the Ecommerce import
        InsertProcessedOrderEntry(StoreCode, '93626', "NPR SpfyAPIDocumentStatus"::Closed);

        // [GIVEN] A Refund entry of refund 5726 refunding the order's line in full, on an order Shopify has shipped
        InsertRefundEntry(StoreCode, '5726', '93626', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.OfFulfilledOrder(_RefundLib.RefundDetailResponse('5726', '93626', '#93626', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('57726', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('57826', 'shopify_payments', 100, _ReturnLib.Lcy(), ''))));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, saying Business Central never invoiced the order
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'Business Central never invoiced the order, so nothing is owed: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'never invoiced Shopify order #93626') > 0, 'The note must say the order was never invoiced: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_ShippedOrderWithNothingToInvoiceBeforeItsImportCloses_Waits()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesOrder: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of a shipped order whose Sales Order shows nothing to invoice still waits while the Ecommerce import has not closed the order, because the order's closing still posts it.
        // [GIVEN] A store and a Sales Order of order 93627 with nothing to post and no invoice
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.CreateShopifyOrderWithNothingToPost(StoreCode, CustomerNo, Sku, '93627', SalesOrder);
        // [GIVEN] Only the order's Open entry, processed by the Ecommerce import
        InsertProcessedOrderEntry(StoreCode, '93627', "NPR SpfyAPIDocumentStatus"::Open);

        // [GIVEN] A Refund entry of refund 5727 refunding the order's line in full, on an order Shopify has shipped
        InsertRefundEntry(StoreCode, '5727', '93627', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.OfFulfilledOrder(_RefundLib.RefundDetailResponse('5727', '93627', '#93627', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('57727', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('57827', 'shopify_payments', 100, _ReturnLib.Lcy(), ''))));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Postponed with a note naming the Sales Order
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The order is still to be closed by the import, so its refund must wait: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", SalesOrder."No.") > 0, 'The note must name the Sales Order: ' + LogEntry."Outcome Note");

        // [THEN] The note points at the Ecommerce action for closing it by hand, not at the legacy queue
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'Mark as Credited by Hand') > 0, 'The note must name the Ecommerce action: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, StrPos(LogEntry."Outcome Note", 'dismiss'), 'The note must not ask to dismiss a queue row: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_BelongsToAReturn_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
    begin
        // [SCENARIO] A Refund entry whose refund turns out to belong to a return, because Shopify listed it before linking it, ends Nothing to Credit with a note naming the return, since the return credits it.
        // [GIVEN] A store and order 93628 invoiced before the refund, its Closed entry processed by the Ecommerce import
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93628', '57728', 1, 100, ShipmentNo);
        InsertProcessedOrderEntry(StoreCode, '93628', "NPR SpfyAPIDocumentStatus"::Closed);

        // [GIVEN] A Refund entry of refund 5728, whose detail belongs to return #93628-R1
        InsertRefundEntry(StoreCode, '5728', '93628', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.BelongingToReturn(_RefundLib.RefundDetailResponse('5728', '93628', '#93628', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('57728', Sku, 1, 'RETURN', '71001', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('57828', 'shopify_payments', 100, _ReturnLib.Lcy(), '')), '39928', '#93628-R1'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, naming the return
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The return credits the refund, so its own entry has nothing to credit: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'belongs to return #93628-R1') > 0, 'The note must name the return: ' + LogEntry."Outcome Note");

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_CreatedBeforeRefundStartDate_LeftToManualHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        RefundBeforeStartDateMsg: Label 'The refund was made before %1 of %2 %3, so it is left to manual handling and not imported.', Locked = true;
    begin
        // [SCENARIO] A Refund entry whose refund was made before the later of the store's two start dates ends Nothing to Credit with a note naming that start date, without a Return Order and without asking Shopify.
        // [GIVEN] A store that starts returns on 2026-01-01 and a Ready Refund entry of refund 5716
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5716', '93616', LogEntry);

        // [GIVEN] The store's Get Refunds Starting From is moved one minute after the refund was made
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Get Refunds Starting From" := LogEntry."Event Date-Time" + 60000;
        ShopifyStore.Modify();

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the note names Get Refunds Starting From and manual handling
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The entry must be Nothing to Credit: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(StrSubstNo(RefundBeforeStartDateMsg, ShopifyStore.FieldCaption("Get Refunds Starting From"), ShopifyStore.TableCaption(), ShopifyStore.Code), LogEntry."Outcome Note", 'The note must name the later start date and manual handling.');

        // [THEN] No Return Order exists and Shopify was not asked
        _RefundLib.AssertNoReturnOrder(CustomerNo);
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked.');
    end;

    [Test]
    procedure EcomRefund_CreatedBeforeReturnsStartDate_LeftToManualHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        RefundBeforeStartDateMsg: Label 'The refund was made before %1 of %2 %3, so it is left to manual handling and not imported.', Locked = true;
    begin
        // [SCENARIO] A Refund entry whose refund was made before the store's returns start date, the later of its two start dates, ends Nothing to Credit with a note naming Get Returns Starting From, without a Return Order and without asking Shopify.
        // [GIVEN] A store and a Ready Refund entry of refund 5725
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5725', '93625', LogEntry);

        // [GIVEN] The store's Get Returns Starting From is one minute after the refund was made and Get Refunds Starting From is a day before it
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Get Returns Starting From" := LogEntry."Event Date-Time" + 60000;
        ShopifyStore."Get Refunds Starting From" := LogEntry."Event Date-Time" - 86400000;
        ShopifyStore.Modify();

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the note names Get Returns Starting From and manual handling
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The entry must be Nothing to Credit: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(StrSubstNo(RefundBeforeStartDateMsg, ShopifyStore.FieldCaption("Get Returns Starting From"), ShopifyStore.TableCaption(), ShopifyStore.Code), LogEntry."Outcome Note", 'The note must name the later start date and manual handling.');

        // [THEN] No Return Order exists and Shopify was not asked
        _RefundLib.AssertNoReturnOrder(CustomerNo);
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked.');
    end;

    [Test]
    procedure EcomRefund_LegacyCreditMemoExists_NoSecondDocument()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        CrMemoNo: Code[20];
        CrMemoCount: Integer;
        IsCreditMemo: Boolean;
    begin
        // [SCENARIO] A Refund entry whose refund the legacy path already credited is marked Processed without asking Shopify or posting a second credit memo.
        // [GIVEN] A store and a posted credit memo stamped with refund 5717 and the store, as the legacy path posts it
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoStamped('SCM-ER5717', StoreCode, "NPR Spfy ID Type"::"Refund ID", '5717');
        CrMemoCount := SalesCrMemoHeader.Count();

        // [GIVEN] A Refund entry of that refund and a mock with no responses
        InsertRefundEntry(StoreCode, '5717', '93617', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed and Shopify was not asked
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'A credited refund is done: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A credited refund costs no Shopify request.');

        // [THEN] The legacy credit memo is still the only one for the refund and no Return Order exists
        _Assert.AreEqual(CrMemoCount, SalesCrMemoHeader.Count(), 'No second credit memo may be posted.');
        _Assert.IsTrue(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, SourceDocType::Refund, '5717', CrMemoNo, IsCreditMemo), 'The refund must still have its credit memo.');
        _Assert.AreEqual('SCM-ER5717', CrMemoNo, 'The refund''s credit memo must be the legacy one.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomRefund_JobFilter_PicksRefundEntries()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The processing job selects a Ready Refund entry.
        // [GIVEN] A store and a Ready Refund entry of refund 5718
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5718', '93618', LogEntry);

        // [WHEN] The job's filter is applied
        SpfyEventDocProcessorJQ.ApplyProcessableEventLogFilters(JobEntries, '');

        // [THEN] The Refund entry is selected
        JobEntries.SetRange("Entry No.", LogEntry."Entry No.");
        _Assert.IsFalse(JobEntries.IsEmpty(), 'The job must pick a Ready Refund entry up.');
    end;

    [Test]
    procedure EcomRefund_RewindReturnsMarker_ResetsFailedRefundEntry()
    var
        HeldEntry: Record "NPR Spfy Event Log Entry";
        FailedRefund: Record "NPR Spfy Event Log Entry";
        SpfyStore: Record "NPR Spfy Store";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        RewindStoreCode: Code[20];
        NowDT: DateTime;
        DiscardedCount: Integer;
    begin
        // [SCENARIO] Rewinding a store's returns marker gives a failed Refund entry a fresh start and counts it, and leaves a held Return Order entry alone.
        // [GIVEN] A store of its own whose returns marker is now
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        RewindStoreCode := 'SPFYRFDRW';
        _ImportLib.CreateStore(RewindStoreCode);
        SpfyStore.Get(RewindStoreCode);
        NowDT := RoundDateTime(CurrentDateTime(), 1000);
        SpfyStore.SetLastReturnsImportedAt(NowDT);

        // [GIVEN] A Return Order entry of the store that is held for review and also failed with retries spent and stored order data
        InsertReturnEntry(RewindStoreCode, '3611', '93611', HeldEntry);
        HeldEntry."Review Status" := HeldEntry."Review Status"::"Held for Review";
        HeldEntry.Modify();
        _ImportLib.SetFailedWithOrderData(HeldEntry, 99);

        // [GIVEN] A Refund entry of the store that failed and ran out of retries
        _ImportLib.InsertOrderLogEntry(FailedRefund, RewindStoreCode, '5612', FailedRefund."Document Type"::Refund, FailedRefund."Document Status"::Closed, NowDT);
        _ImportLib.SetFailedWithOrderData(FailedRefund, 99);

        // [WHEN] The operator moves the store's returns marker back two hours
        DiscardedCount := SpfyEventLogMgt.RewindImportMarker(RewindStoreCode, "NPR SpfyEventLogDocType"::"Return Order", NowDT - 7200000);

        // [THEN] The failed Refund entry has a fresh start and is the only one counted
        FailedRefund.Get(FailedRefund."Entry No.");
        FailedRefund.CalcFields("Order Data");
        _Assert.AreEqual(0, FailedRefund."Process Retry Count", 'The failed refund entry must get a fresh start.');
        _Assert.IsFalse(FailedRefund."Order Data".HasValue(), 'The refund entry stored order data must be dropped.');
        _Assert.AreEqual(1, DiscardedCount, 'The rewind must count the refund entry only.');

        // [THEN] The held entry stays held
        HeldEntry.Get(HeldEntry."Entry No.");
        _Assert.AreEqual(HeldEntry."Review Status"::"Held for Review", HeldEntry."Review Status", 'The held entry must stay held.');
        HeldEntry.CalcFields("Order Data");
        _Assert.AreEqual(99, HeldEntry."Process Retry Count", 'The held entry must keep its retries.');
        _Assert.IsTrue(HeldEntry."Order Data".HasValue(), 'The held entry must keep its stored order data.');
    end;

    [Test]
    procedure EcomRefund_Footprint_SameAsLegacy()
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
        ShipmentNo: Code[20];
    begin
        // [SCENARIO] The same card refund without a return, on a NO_RESTOCK line credited by item charge, leaves the same credit memo, G/L and customer ledger footprint whether it is imported by the legacy queue or by the Ecommerce Refund entry.
        // [GIVEN] A store that posts returns automatically with a refund item charge, and two orders of one unit at 125 each, invoiced and paid
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.EnsureRefundItemCharge(StoreCode, Sku);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93621', '57621', 1, 125, ShipmentNo);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93622', '57622', 1, 125, ShipmentNo);

        // [GIVEN] A legacy queue row for refund 5621 and an Ecommerce Refund entry for refund 5622, both refunding 100 by card on the unrestocked line
        _RefundLib.InsertRefundQueueRow(StoreCode, '5621', '93621', '#93621', LegacyQueueRow);
        AddNoRestockRefundResponses(LegacyClient, '5621', '93621', Sku, '57621');
        InsertRefundEntry(StoreCode, '5622', '93622', LogEntry);
        AddNoRestockRefundResponses(EcomClient, '5622', '93622', Sku, '57622');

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
    procedure EcomReturn_HeldReturnOfPosOrder_ProcessDocument_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        PageEntries: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
    begin
        // [SCENARIO] A held Return Order entry of an order the POS created in Shopify ends Nothing to Credit with a note when the user processes it, and no Return Order is built next to the POS return.
        // [GIVEN] A store and a Return Order entry of POS order 93801, refunded 500 by card, that the upgrade holds
        _ReturnLib.SetupReturnStore(StoreCode);
        _JQLib.SetFeatureEnabled(true);
        InsertReturnEntry(StoreCode, '3801', '93801', LogEntry);
        MockClient.AddResponse('GetReturn', CreatedByPOS(CardReturnDetail('3801', '93801', 'SPFYPOSSKU', 500)));
        SpfyAppUpgrade.HoldReturnOrderEntries();
        PageEntries.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The user processes the entry from the event log
        SpfyEventLogDocProcessr.ProcessLogEntries(PageEntries);

        // [THEN] The entry is Nothing to Credit with the POS note and names no Return Order
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The return of a POS order must not be credited: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'created in Shopify by the POS') > 0, 'The note must say the POS credits it: ' + LogEntry."Outcome Note");
        _Assert.AreEqual('', LogEntry."Return Order No.", 'No Return Order may be named.');

        // [THEN] No Return Order carries the return id
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3801', SalesHeader), 'No Return Order may be built for the return of a POS order.');
    end;

    [Test]
    procedure EcomReturn_LeftoverDraftOfPosOrder_NothingToCreditNamesTheDraft()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LeftoverDraft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order made earlier for the return of an order the POS created is left unposted, and the entry ends Nothing to Credit with a note naming it, so nobody posts it by hand.
        // [GIVEN] A store that posts returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93802', '38025', 2);

        // [GIVEN] A Return Order made earlier for return 3802, refunded 500 by card
        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, CardReturnDetail('3802', '93802', Sku, 500), '3802', LeftoverDraft), 'The leftover draft must build.');

        // [GIVEN] A Return Order entry of the return that names no draft, and Shopify answering that the POS created the order
        InsertReturnEntry(StoreCode, '3802', '93802', LogEntry);
        MockClient.AddResponse('GetReturn', CreatedByPOS(CardReturnDetail('3802', '93802', Sku, 500)));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and its note names the leftover Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The return of a POS order must not be credited: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'created in Shopify by the POS') > 0, 'The note must say the POS credits it: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", LeftoverDraft."No.") > 0, 'The note must name the leftover Return Order: ' + LogEntry."Outcome Note");

        // [THEN] The leftover Return Order still exists unposted
        _Assert.IsTrue(LeftoverDraft.Get(LeftoverDraft."Document Type", LeftoverDraft."No."), 'The leftover Return Order must not be posted.');
    end;

    [Test]
    procedure EcomRefund_RefundOfPosOrder_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
    begin
        // [SCENARIO] A Refund entry of an order the POS created in Shopify ends Nothing to Credit with a note, and no Return Order is built next to the POS return.
        // [GIVEN] A store and a Refund entry of refund 5801 of POS order 93802, which restocks one unit and refunds 100 by card
        _ReturnLib.SetupReturnStore(StoreCode);
        _JQLib.SetFeatureEnabled(true);
        // [GIVEN] An Order entry of the order, so that the rule for orders never imported does not decide first
        InsertProcessedOrderEntry(StoreCode, '93802', "NPR SpfyAPIDocumentStatus"::Open);
        InsertRefundEntry(StoreCode, '5801', '93802', LogEntry);
        MockClient.AddResponse('GetRefund', CreatedByPOS(_RefundLib.RefundDetailResponse('5801', '93802', '#93802', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('58801', 'SPFYPOSSKU', 1, 'RETURN', '71001', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('58018', 'shopify_payments', 100, _ReturnLib.Lcy(), ''))));
        MockClient.AddResponse('GetOrderRefunds', _RefundLib.OrderRefundsResponse('93802', _RefundLib.RefundListItemJson('5801', '2026-09-20T10:00:00Z', '')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit with the POS note and names no Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The refund of a POS order must not be credited: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'created in Shopify by the POS') > 0, 'The note must say the POS credits it: ' + LogEntry."Outcome Note");
        _Assert.AreEqual('', LogEntry."Return Order No.", 'No Return Order may be named.');

        // [THEN] No Return Order carries the refund id
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5801', SalesHeader), 'No Return Order may be built for the refund of a POS order.');
    end;

    [Test]
    procedure EcomRefund_DismissedInLegacyQueue_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        QueueRow: Record "NPR Spfy NC Return Queue";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
        PostedDocNo: Code[20];
    begin
        // [SCENARIO] A Refund entry of a refund the user dismissed in the legacy return queue ends Nothing to Credit with a note naming the queue, and nothing is built or posted, so the customer is not credited twice.
        // [GIVEN] A store that posts returns automatically, with the Ecommerce feature on
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Order 93821 of one unit at 100, invoiced and paid
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93821', '58821', 1, 100, ShipmentNo);

        // [GIVEN] Refund 5821 of that order, dismissed in the legacy return queue after it was credited by hand
        _RefundLib.InsertRefundQueueRow(StoreCode, '5821', '93821', '#93821', QueueRow);
        QueueRow.Status := QueueRow.Status::Dismissed;
        QueueRow.Modify();

        // [GIVEN] A Refund entry of the refund, with Shopify answering a card refund of 100
        InsertRefundEntry(StoreCode, '5821', '93821', LogEntry);
        AddCardRefundResponses(MockClient, '5821', '93821', Sku, '58821');

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, its note names the refund and the legacy queue, and it names no Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund dismissed in the legacy queue must not be credited: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'refund 5821 of order #93821 was dismissed') > 0, 'The note must name the refund and say it was dismissed: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", QueueRow.TableCaption()) > 0, 'The note must name the legacy queue: ' + LogEntry."Outcome Note");
        _Assert.AreEqual('', LogEntry."Return Order No.", 'No Return Order may be named.');

        // [THEN] No Return Order and no posted document carry the refund id
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5821', SalesHeader), 'No Return Order may be built for a dismissed refund.');
        _Assert.IsFalse(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5821', PostedDocNo), 'Nothing may be posted for a dismissed refund.');
    end;

    [Test]
    procedure EcomReturn_DismissedInLegacyQueue_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        QueueRow: Record "NPR Spfy NC Return Queue";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        PostedDocNo: Code[20];
    begin
        // [SCENARIO] A Return Order entry of a return the user dismissed in the legacy return queue ends Nothing to Credit with a note naming the queue, and nothing is built or posted, so the customer is not credited twice.
        // [GIVEN] A store that posts returns automatically, with the Ecommerce feature on
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] Return 3822 of order 93822, dismissed in the legacy return queue after it was credited by hand
        _ReturnLib.InsertQueueRow(StoreCode, '3822', '93822', QueueRow);
        QueueRow.Status := QueueRow.Status::Dismissed;
        QueueRow.Modify();

        // [GIVEN] A Return Order entry of the return, with Shopify answering a card refund of 500
        InsertReturnEntry(StoreCode, '3822', '93822', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3822', '93822', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, its note names the return and the legacy queue, and it names no Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A return dismissed in the legacy queue must not be credited: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'return #93822-R1 was dismissed') > 0, 'The note must name the return and say it was dismissed: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", QueueRow.TableCaption()) > 0, 'The note must name the legacy queue: ' + LogEntry."Outcome Note");
        _Assert.AreEqual('', LogEntry."Return Order No.", 'No Return Order may be named.');

        // [THEN] No Return Order and no posted document carry the return id
        _Assert.IsFalse(SpfyRefundMgt.FindDraftForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3822', SalesHeader), 'No Return Order may be built for a dismissed return.');
        _Assert.IsFalse(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Return, '3822', PostedDocNo), 'Nothing may be posted for a dismissed return.');
    end;

    [Test]
    procedure EcomRefund_DismissedInLegacyQueueButCreditMemoPosted_AlreadyPostedWins()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        QueueRow: Record "NPR Spfy NC Return Queue";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry of a refund whose credit memo the engine posted is Processed as already credited, even when its legacy queue row was dismissed: the posted credit memo is checked first.
        // [GIVEN] A store and a posted credit memo stamped with refund 5823 and the store, as the engine posts it
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoStamped('SCM-ER5823', StoreCode, "NPR Spfy ID Type"::"Refund ID", '5823');

        // [GIVEN] The refund's legacy queue row at Dismissed
        _RefundLib.InsertRefundQueueRow(StoreCode, '5823', '93823', '#93823', QueueRow);
        QueueRow.Status := QueueRow.Status::Dismissed;
        QueueRow.Modify();

        // [GIVEN] A Refund entry of the refund and a mock with no responses
        InsertRefundEntry(StoreCode, '5823', '93823', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Processed without a note, and Shopify was not asked
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'A refund with a posted credit memo is done: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.AreEqual('', LogEntry."Outcome Note", 'A credited refund carries no note.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A credited refund costs no Shopify request.');
    end;

    [Test]
    procedure EcomRefund_DismissedInLegacyQueue_OrderEntryUnprocessed_ClosesAtOnce()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        QueueRow: Record "NPR Spfy NC Return Queue";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry of a refund the user dismissed in the legacy return queue ends Nothing to Credit at once, even while its order's own entry is unprocessed, and Shopify is not asked.
        // [GIVEN] A store and a Ready Order entry for order 93824
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93824', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());

        // [GIVEN] Refund 5824 of that order, dismissed in the legacy return queue
        _RefundLib.InsertRefundQueueRow(StoreCode, '5824', '93824', '#93824', QueueRow);
        QueueRow.Status := QueueRow.Status::Dismissed;
        QueueRow.Modify();

        // [GIVEN] A Refund entry of the refund and a mock with no responses
        InsertRefundEntry(StoreCode, '5824', '93824', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit with the dismissed note, not Postponed
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A dismissed refund must not wait for its order: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'refund 5824 of order #93824 was dismissed') > 0, 'The note must say the refund was dismissed: ' + LogEntry."Outcome Note");

        // [THEN] Shopify was not asked
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A closed refund costs no Shopify request.');
    end;

    [Test]
    procedure EcomRefund_DismissedInLegacyQueue_LeftoverDraft_NamedAndKeptUnposted()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        QueueRow: Record "NPR Spfy NC Return Queue";
        LeftoverDraft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        PostedDocNo: Code[20];
    begin
        // [SCENARIO] A Refund entry of a refund closed by hand that still has a Return Order draft ends Nothing to Credit with a note naming the draft, the draft stays unposted and no credit memo is posted.
        // [GIVEN] A store, with refund 5825 dismissed in the legacy return queue (inserting a queue row removes drafts of its refund, so the draft comes next)
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.InsertRefundQueueRow(StoreCode, '5825', '93825', '#93825', QueueRow);
        QueueRow.Status := QueueRow.Status::Dismissed;
        QueueRow.Modify();

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93825', '38255', 2);

        // [GIVEN] A Return Order draft stamped with refund 5825
        _Assert.AreEqual("NPR Spfy Refund Build Outcome"::Built, _RefundLib.BuildReturnOrderWithoutQueue(StoreCode, CardReturnDetail('3825', '93825', Sku, 500), '3825', LeftoverDraft), 'The draft must build.');
        SpfyAssignedIDMgt.AssignShopifyID(LeftoverDraft.RecordId(), "NPR Spfy ID Type"::"Refund ID", '5825', false);

        // [GIVEN] A Refund entry of the refund and a mock with no responses
        InsertRefundEntry(StoreCode, '5825', '93825', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and its note names the leftover Return Order
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A dismissed refund must not be credited: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", LeftoverDraft."No.") > 0, 'The note must name the leftover Return Order: ' + LogEntry."Outcome Note");

        // [THEN] The draft still exists unposted and no credit memo carries the refund id
        _Assert.IsTrue(LeftoverDraft.Get(LeftoverDraft."Document Type", LeftoverDraft."No."), 'The leftover Return Order must not be posted.');
        _Assert.IsFalse(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5825', PostedDocNo), 'Nothing may be posted for a dismissed refund.');
    end;

    [Test]
    procedure Sentry_RefundEntryFailsWithAProgrammingBugAtMaxRetry_ReportedWithItsShopifyId()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry that fails on its last retry with a programming bug is reported to Sentry tagged with its refund id.
        // [GIVEN] A store and a Refund entry of refund 5861 of order 93861, which the import brought in, at the maximum, the job's last attempt
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5861', '93861', LogEntry);
        InsertProcessedOrderEntry(StoreCode, '93861', "NPR SpfyAPIDocumentStatus"::Open);
        SetAtTheJobsLastAttempt(LogEntry);

        // [GIVEN] Shopify answers with a refund line that refunds more units than were ordered, which the import raises as a programming bug
        AddOverRefundedLineResponses(MockClient, '5861', '93861', Sku);

        // [WHEN] The entry is processed while Sentry payloads are captured
        SentryCapture.Start();
        ProcessEntry(LogEntry, MockClient);
        SentryCapture.Stop();

        // [THEN] The entry failed on the programming bug and has no retries left
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'The entry must fail.');
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'than were ordered. This is a programming bug.') > 0, 'The entry must fail on the programming bug: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(SpfyEventLogMgt.MaxRetryLimitReached(LogEntry), 'The failure must use the last retry.');

        // [THEN] One Sentry payload carries the return id tag with the refund id
        _Assert.AreEqual(1, SentryCapture.CountTag('shopify.return_id', '5861'), 'The failure must be reported once, tagged with the refund id.');

        // [THEN] The payload also carries the store tag
        _Assert.AreEqual(1, SentryCapture.CountTag('shopify.store_code', StoreCode), 'The failure must be tagged with the store.');
    end;

    [Test]
    procedure Sentry_TwoReturnEntriesFailAtTheSameSite_ReportedOncePerRun()
    var
        FirstEntry: Record "NPR Spfy Event Log Entry";
        SecondEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Two Refund entries of one store that fail on their last retry on the same programming bug in one run produce one Sentry report, keyed on the error site rather than on the error text, which names the refund.
        // [GIVEN] A store and Refund entries of refunds 5862 and 5863 of orders the import brought in, each at the maximum, the job's last attempt
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5862', '93862', FirstEntry);
        InsertProcessedOrderEntry(StoreCode, '93862', "NPR SpfyAPIDocumentStatus"::Open);
        SetAtTheJobsLastAttempt(FirstEntry);
        InsertRefundEntry(StoreCode, '5863', '93863', SecondEntry);
        InsertProcessedOrderEntry(StoreCode, '93863', "NPR SpfyAPIDocumentStatus"::Open);
        SetAtTheJobsLastAttempt(SecondEntry);

        // [GIVEN] Shopify answers both with a refund line that refunds more units than were ordered, and one processor uses that answer
        AddOverRefundedLineResponses(MockClient, '5862', '93862', Sku);
        AddOverRefundedLineResponses(MockClient, '5863', '93863', Sku);
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The processor processes both entries in one run while Sentry payloads are captured
        SentryCapture.Start();
        SpfyEventLogDocProcessr.ProcessLogEntry(FirstEntry);
        SpfyEventLogDocProcessr.ProcessLogEntry(SecondEntry);
        SentryCapture.Stop();

        // [THEN] Both entries failed on the programming bug
        FirstEntry.Get(FirstEntry."Entry No.");
        SecondEntry.Get(SecondEntry."Entry No.");
        _Assert.IsTrue(StrPos(FirstEntry."Last Error Message", 'than were ordered. This is a programming bug.') > 0, 'The first entry must fail on the programming bug: ' + FirstEntry."Last Error Message");
        _Assert.IsTrue(StrPos(SecondEntry."Last Error Message", 'than were ordered. This is a programming bug.') > 0, 'The second entry must fail on the programming bug: ' + SecondEntry."Last Error Message");

        // [THEN] The first refund was reported and the second, failing at the same site, was folded into it
        _Assert.AreEqual(1, SentryCapture.CountTag('shopify.return_id', '5862'), 'The first refund must be reported once.');
        _Assert.AreEqual(0, SentryCapture.CountTag('shopify.return_id', '5863'), 'The second refund fails on the same bug at the same site, so it must not be reported again.');
    end;

    [Test]
    procedure Sentry_SameSiteFailsInTheNextPass_ReportedAgain()
    var
        FirstEntry: Record "NPR Spfy Event Log Entry";
        SecondEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The processing job keeps one processor for hours, so a refund failing at an already reported error site in a later pass of the job is reported again.
        // [GIVEN] A store and Refund entries of refunds 5864 and 5865 of orders the import brought in, each at the maximum, the job's last attempt
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5864', '93864', FirstEntry);
        InsertProcessedOrderEntry(StoreCode, '93864', "NPR SpfyAPIDocumentStatus"::Open);
        SetAtTheJobsLastAttempt(FirstEntry);
        InsertRefundEntry(StoreCode, '5865', '93865', SecondEntry);
        InsertProcessedOrderEntry(StoreCode, '93865', "NPR SpfyAPIDocumentStatus"::Open);
        SetAtTheJobsLastAttempt(SecondEntry);

        // [GIVEN] Shopify answers both with a refund line that refunds more units than were ordered, and one processor uses that answer
        AddOverRefundedLineResponses(MockClient, '5864', '93864', Sku);
        AddOverRefundedLineResponses(MockClient, '5865', '93865', Sku);
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] The processor processes the first entry in one pass and the second in the next, while Sentry payloads are captured
        SentryCapture.Start();
        SpfyEventLogDocProcessr.StartPass();
        SpfyEventLogDocProcessr.ProcessLogEntry(FirstEntry);
        SpfyEventLogDocProcessr.StartPass();
        SpfyEventLogDocProcessr.ProcessLogEntry(SecondEntry);
        SentryCapture.Stop();

        // [THEN] Each refund was reported once
        _Assert.AreEqual(1, SentryCapture.CountTag('shopify.return_id', '5864'), 'The first refund must be reported once.');
        _Assert.AreEqual(1, SentryCapture.CountTag('shopify.return_id', '5865'), 'A new pass must report the same error site again.');
    end;

    [Test]
    procedure Sentry_RefundEntryFailsWithAUserError_NotReported()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Refund entry that fails on its last retry with a user error sends nothing to Sentry.
        // [GIVEN] A store and an Order entry for order 93867 in Error past the retry maximum, which the job no longer picks up
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93867', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());
        OrderEntry."Processing Status" := OrderEntry."Processing Status"::Error;
        OrderEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount() + 1;
        OrderEntry.Modify();

        // [GIVEN] A Refund entry of refund 5867 of that order, at the maximum, the job's last attempt, and a mock with no responses
        InsertRefundEntry(StoreCode, '5867', '93867', LogEntry);
        SetAtTheJobsLastAttempt(LogEntry);

        // [WHEN] The entry is processed while Sentry payloads are captured
        SentryCapture.Start();
        ProcessEntry(LogEntry, MockClient);
        SentryCapture.Stop();

        // [THEN] The entry failed on the user error naming its order and has no retries left
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'The entry must fail.');
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'is imported only after its order') > 0, 'The entry must fail on the user error: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(SpfyEventLogMgt.MaxRetryLimitReached(LogEntry), 'The failure must use the last retry.');

        // [THEN] Nothing was sent to Sentry for the failure
        _Assert.IsFalse(SentryCapture.Contains('shopify.store_code'), 'A user error must not be sent to Sentry.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderWithCapturedGiftCardPayment_PutsTheGiftCardShareBack()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of an order Shopify cancelled before Business Central invoiced it puts the gift card share back on the voucher when Business Central had already charged the card for the order, and keeps the card share at nothing to credit.
        // [GIVEN] A store and gift card voucher SPFYV5921 of 100, which the Ecommerce capture charged 60 for order 93921
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5921', StoreCode, '5921777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5921', '93921', 60);

        // [GIVEN] The order's Cancelled entry is processed, which deleted its Sales Order
        InsertProcessedOrderEntry(StoreCode, '93921', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5921 of the cancelled order, refunding 60 to the gift card and 40 to the card
        InsertRefundEntry(StoreCode, '5921', '93921', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5921', '93921', 60, 40, '5921777', 60, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, and its note says the gift card share was put back on the voucher
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'SPFYV5921') > 0, 'The note must name the voucher the share went back on: ' + LogEntry."Outcome Note");

        // [THEN] The voucher is back at 100, through one reversal of 60
        Voucher.Get('SPFYV5921');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'The gift card share must be put back on the voucher.');
        _Assert.AreEqual(1, CountVoucherReversals('SPFYV5921', '93921'), 'The share must be put back once.');

        // [THEN] The reversal is marked with the refund id rather than a translated caption, so a rerun in any language finds it
        VoucherEntry.SetRange("Voucher No.", 'SPFYV5921');
        VoucherEntry.SetRange("Document Type", VoucherEntry."Document Type"::"Credit Memo");
        VoucherEntry.SetRange("Document No.", '93921');
        VoucherEntry.FindFirst();
        _Assert.AreEqual('SHOPIFY REFUND 5921', VoucherEntry."External Document No.", 'The reversal must carry the language-independent refund marker.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderRefundProcessedAgain_PutsTheGiftCardShareBackOnlyOnce()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        RefundRequests: Integer;
    begin
        // [SCENARIO] Process Document runs a Nothing to Credit refund again; a gift card share already put back on the voucher for that refund is not put back a second time.
        // [GIVEN] A store and gift card voucher SPFYV5922 of 100, which the Ecommerce capture charged 60 for order 93922, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5922', StoreCode, '5922777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5922', '93922', 60);
        InsertProcessedOrderEntry(StoreCode, '93922', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5922 of the cancelled order, refunding 30 to the gift card, already imported once, which put the 30 back
        InsertRefundEntry(StoreCode, '5922', '93922', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5922', '93922', 30, 0, '5922777', 60, 0);
        AddCancelledOrderRefundResponses(MockClient, '5922', '93922', 30, 0, '5922777', 60, 0);
        ProcessEntry(LogEntry, MockClient);
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The first import must end Nothing to Credit: ' + LogEntry."Last Error Message");
        RefundRequests := MockClient.CountRequestsContaining('GetRefund');

        // [WHEN] Process Document runs on the entry again
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry was imported again: Shopify was asked for the refund once more
        _Assert.IsTrue(MockClient.CountRequestsContaining('GetRefund') > RefundRequests, 'Process Document must run the Nothing to Credit entry again.');

        // [THEN] The entry is still Nothing to Credit and its note still names the voucher
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The rerun must stay Nothing to Credit: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'SPFYV5922') > 0, 'The rerun note must still name the voucher: ' + LogEntry."Outcome Note");

        // [THEN] The voucher is at 70, with the 30 put back once
        Voucher.Get('SPFYV5922');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(70, Voucher.Amount, 'The share must be put back once only.');
        _Assert.AreEqual(1, CountVoucherReversals('SPFYV5922', '93922'), 'A second run must not put the share back again.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderGiftCardRefundBeyondTheCapture_PutsBackOnlyWhatWasCaptured()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Business Central charged the gift card only for the order's virtual items, so a gift card refund larger than that puts back only what Business Central charged; the rest was never charged in Business Central.
        // [GIVEN] A store and gift card voucher SPFYV5923 of 100, which the Ecommerce capture charged 30 for order 93923, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5923', StoreCode, '5923777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5923', '93923', 30);
        InsertProcessedOrderEntry(StoreCode, '93923', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5923 of the cancelled order, refunding 80 to the gift card
        InsertRefundEntry(StoreCode, '5923', '93923', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5923', '93923', 80, 0, '5923777', 80, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the voucher is back at 100: 30 put back, not 80
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5923');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'Only what Business Central charged may be put back.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderPartlyRefundedToTheGiftCard_PutsBackOnlyWhatShopifyGaveBackBeyondWhatItKeeps()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A partial refund of a cancelled order to the gift card that paid for it puts back only what leaves the card where Shopify has it: the charge less what Shopify keeps of the card's payment, not the whole charge.
        // [GIVEN] A store and gift card voucher SPFYV5946 of 100, which paid all of order 93946's 100, of which the Ecommerce capture charged 10 for a virtual item, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5946', StoreCode, '5946777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5946', '93946', 10);
        InsertProcessedOrderEntry(StoreCode, '93946', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5946 of the cancelled order, refunding 97 to the gift card, so Shopify keeps 3 of the card's payment
        InsertRefundEntry(StoreCode, '5946', '93946', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5946', '93946', 97, 0, '5946777', 100, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, and its note names the voucher
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'SPFYV5946') > 0, 'The note must name the voucher the share went back on: ' + LogEntry."Outcome Note");

        // [THEN] The voucher is at 97, as Shopify has the card: 7 put back once, not the whole 10 charged
        Voucher.Get('SPFYV5946');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(97, Voucher.Amount, 'Only the charge less what Shopify keeps of the card''s payment may go back.');
        _Assert.AreEqual(1, CountVoucherReversals('SPFYV5946', '93946'), 'The share must be put back once.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderShopifyKeepsMoreOfTheGiftCardThanBCCharged_FailsForHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] When Shopify keeps more of a gift card's payment for a cancelled order than Business Central charged the card, nothing put back makes the card match Shopify, so the refund fails for handling by hand and leaves the voucher as it is.
        // [GIVEN] A store and gift card voucher SPFYV5947 of 100, which paid all of order 93947's 100, of which the Ecommerce capture charged 10, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5947', StoreCode, '5947777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5947', '93947', 10);
        InsertProcessedOrderEntry(StoreCode, '93947', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5947 of the cancelled order, refunding 80 to the gift card, so Shopify keeps 20 of the card's payment
        InsertRefundEntry(StoreCode, '5947', '93947', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5947', '93947', 80, 0, '5947777', 100, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Error, naming the voucher and what Shopify keeps
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'Shopify keeps more than Business Central charged: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'SPFYV5947') > 0, 'The error must name the voucher: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'keeps 20') > 0, 'The error must say what Shopify keeps: ' + LogEntry."Last Error Message");

        // [THEN] The voucher stays charged
        Voucher.Get('SPFYV5947');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(90, Voucher.Amount, 'Nothing may go back on the voucher.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderWhoseGiftCardPaymentNamesNoCard_FailsForHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] When the order's gift card payment names no card, Business Central cannot tell what Shopify keeps of the charged card's payment, so the refund fails for handling by hand rather than guess.
        // [GIVEN] A store and gift card voucher SPFYV5948 of 100, which the Ecommerce capture charged 10 for order 93948, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5948', StoreCode, '5948777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5948', '93948', 10);
        InsertProcessedOrderEntry(StoreCode, '93948', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5948 refunding 100 to that gift card, while the order's gift card payment of 100 names no card
        InsertRefundEntry(StoreCode, '5948', '93948', LogEntry);
        AddCancelledOrderRefundResponse(MockClient, '5948', '93948', 100, _ReturnLib.RefundTxnJson('59482', 'gift_card', 100, _ReturnLib.Lcy(), '5948777'), '',
            _RefundLib.OrderGiftCardTxnJson('SALE', 100, _ReturnLib.Lcy(), 100, _ReturnLib.Lcy(), '') + ',' + _RefundLib.OrderGiftCardTxnJson('REFUND', 100, _ReturnLib.Lcy(), 100, _ReturnLib.Lcy(), '5948777'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Error, naming the voucher, and the voucher stays charged
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'Business Central cannot tell what Shopify keeps: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'SPFYV5948') > 0, 'The error must name the voucher: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5948');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(90, Voucher.Amount, 'Nothing may go back on the voucher.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderWhoseCaptureSpentTheCardToZero_RestoresTheArchivedVoucher()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The capture archives a gift card it spends to zero, so a refund of the cancelled order brings the voucher back and puts the gift card share on it.
        // [GIVEN] A store and gift card voucher SPFYV5925 of 100, which the Ecommerce capture charged in full for order 93925 and which was archived at zero
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5925', StoreCode, '5925777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5925', '93925', 100);
        CloseVoucherEntries('SPFYV5925');
        Voucher.Get('SPFYV5925');
        NpRvVoucherMgt.ArchiveRevokedVoucher(Voucher);
        _Assert.IsFalse(Voucher.Get('SPFYV5925'), 'The spent voucher must be archived for this test.');
        InsertProcessedOrderEntry(StoreCode, '93925', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5925 of the cancelled order, refunding 100 to the gift card
        InsertRefundEntry(StoreCode, '5925', '93925', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5925', '93925', 100, 0, '5925777', 100, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, and the voucher is back from the archive at 100
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(Voucher.Get('SPFYV5925'), 'The archived voucher must be restored.');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'The gift card share must be put back on the restored voucher.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderWithoutCapturedGiftCardPayment_LeavesTheVoucherAlone()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A gift card that only had a reservation on the cancelled order was never charged in Business Central, so a gift card refund of that order leaves the voucher as it is.
        // [GIVEN] A store, gift card voucher SPFYV5924 of 100 with no captured payment for order 93924, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5924', StoreCode, '5924777', Voucher);
        InsertProcessedOrderEntry(StoreCode, '93924', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5924 of the cancelled order, refunding 60 to the gift card
        InsertRefundEntry(StoreCode, '5924', '93924', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5924', '93924', 60, 0, '5924777', 60, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the voucher stays at 100
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5924');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'A voucher the order never charged must not be raised.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderRefundRunAgainAfterTheCardWasSpentAndArchived_LeavesTheCardArchived()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        RefundRequests: Integer;
    begin
        // [SCENARIO] A refund whose gift card share is already back on the voucher, run again after the card was spent to zero and archived, finds its own reversal in the archive, leaves the card there and puts nothing back, although part of the order's charge was never put back.
        // [GIVEN] A store and gift card voucher SPFYV5926 of 100, which the Ecommerce capture charged 60 for order 93926, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5926', StoreCode, '5926777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5926', '93926', 60);
        InsertProcessedOrderEntry(StoreCode, '93926', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5926 refunding 30 to the gift card, already imported once, which put the 30 back and left 30 of the charge
        InsertRefundEntry(StoreCode, '5926', '93926', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5926', '93926', 30, 0, '5926777', 60, 0);
        AddCancelledOrderRefundResponses(MockClient, '5926', '93926', 30, 0, '5926777', 60, 0);
        ProcessEntry(LogEntry, MockClient);
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The first import must end Nothing to Credit: ' + LogEntry."Last Error Message");
        RefundRequests := MockClient.CountRequestsContaining('GetRefund');

        // [GIVEN] The card's remaining 70 spent on another order since, and the card archived
        InsertCapturedEcomVoucherPayment('SPFYV5926', '93936', 70);
        CloseVoucherEntries('SPFYV5926');
        Voucher.Get('SPFYV5926');
        NpRvVoucherMgt.ArchiveRevokedVoucher(Voucher);
        _Assert.IsFalse(Voucher.Get('SPFYV5926'), 'The spent voucher must be archived for this test.');

        // [WHEN] Process Document runs on the refund's entry again
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry was imported again and is still Nothing to Credit
        _Assert.IsTrue(MockClient.CountRequestsContaining('GetRefund') > RefundRequests, 'Process Document must run the Nothing to Credit entry again.');
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The rerun must stay Nothing to Credit: ' + LogEntry."Last Error Message");

        // [THEN] The card stays archived, with no second reversal for the order
        _Assert.IsFalse(Voucher.Get('SPFYV5926'), 'A card with nothing left to put back must stay archived.');
        _Assert.AreEqual(1, CountArchivedVoucherReversals('SPFYV5926', '93926'), 'The share must not be put back a second time.');
    end;

    [Test]
    procedure EcomRefund_TwoRefundsOfACancelledOrderBeyondTheCapture_TogetherPutBackNoMoreThanTheCharge()
    var
        FirstLogEntry: Record "NPR Spfy Event Log Entry";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        FirstMockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Two refunds of a cancelled order together put back on the gift card no more than the capture charged it, though Shopify gives the card back more than that.
        // [GIVEN] A store and gift card voucher SPFYV5927 of 100, which paid 100 for order 93927, of which the Ecommerce capture charged 30, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5927', StoreCode, '5927777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5927', '93927', 30);
        InsertProcessedOrderEntry(StoreCode, '93927', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] Refund 5927 of the order, refunding 80 to the gift card, already imported, which put 10 back, as Shopify still kept 20 of the card's payment
        InsertRefundEntry(StoreCode, '5927', '93927', FirstLogEntry);
        AddCancelledOrderRefundResponses(FirstMockClient, '5927', '93927', 80, 0, '5927777', 100, 0);
        ProcessEntry(FirstLogEntry, FirstMockClient);
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(80, Voucher.Amount, 'The first refund must put back only what Shopify gave back beyond the 20 it kept: ' + FirstLogEntry."Last Error Message");

        // [GIVEN] Refund 5937 of the same order, refunding the other 20 to the gift card
        InsertRefundEntry(StoreCode, '5937', '93927', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5937', '93927', 20, 0, '5927777', 100, 80);

        // [WHEN] The second refund's entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, and the voucher is back at 100: the two refunds put back the 30 charged, and no more
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5927');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'The refunds together may put back only what the capture charged.');
        _Assert.AreEqual(2, CountVoucherReversals('SPFYV5927', '93927'), 'Each refund must put back its own part once.');
    end;

    [Test]
    procedure EcomRefund_SecondRefundOfACancelledOrderWithChargeLeft_PutsItsOwnShareBack()
    var
        FirstLogEntry: Record "NPR Spfy Event Log Entry";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        FirstMockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A second refund of a cancelled order puts its own gift card share back from the charge the first refund left, rather than taking the first refund's reversal for its own.
        // [GIVEN] A store and gift card voucher SPFYV5935 of 100, which the Ecommerce capture charged 60 for order 93935, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5935', StoreCode, '5935777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5935', '93935', 60);
        InsertProcessedOrderEntry(StoreCode, '93935', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] Refund 5935 of the order, refunding 30 to the gift card, already imported, which put the 30 back and left 30 of the charge
        InsertRefundEntry(StoreCode, '5935', '93935', FirstLogEntry);
        AddCancelledOrderRefundResponses(FirstMockClient, '5935', '93935', 30, 0, '5935777', 60, 0);
        ProcessEntry(FirstLogEntry, FirstMockClient);
        _Assert.AreEqual(1, CountVoucherReversals('SPFYV5935', '93935'), 'The first refund must put its share back.');

        // [GIVEN] Refund 5945 of the same order, refunding 20 to the gift card
        InsertRefundEntry(StoreCode, '5945', '93935', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5945', '93935', 20, 0, '5935777', 60, 30);

        // [WHEN] The second refund's entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the voucher is at 90, with both shares put back once each
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5935');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(90, Voucher.Amount, 'The second refund must put its own 20 back.');
        _Assert.AreEqual(2, CountVoucherReversals('SPFYV5935', '93935'), 'Each refund must put its share back once.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderRefundOnlyToTheCard_LeavesTheChargedVoucherAlone()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of a cancelled order that goes only to the card ends Nothing to Credit and leaves the voucher the capture charged as it is, without asking for hand handling.
        // [GIVEN] A store and gift card voucher SPFYV5936 of 100, which the Ecommerce capture charged 60 for order 93937, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5936', StoreCode, '5936777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5936', '93937', 60);
        InsertProcessedOrderEntry(StoreCode, '93937', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5936 refunding 40 to the card only
        InsertRefundEntry(StoreCode, '5936', '93937', LogEntry);
        AddCancelledOrderRefundResponse(MockClient, '5936', '93937', 40, _ReturnLib.RefundTxnJson('59361', 'shopify_payments', 40, _ReturnLib.Lcy(), ''));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the voucher stays at 40
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A card refund needs no hand handling: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5936');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(40, Voucher.Amount, 'A card refund must not touch the voucher.');
    end;

    [Test]
    procedure EcomRefund_OrderWithNothingLeftToPostAndCapturedGiftCardPayment_PutsTheGiftCardShareBack()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesOrder: Record "Sales Header";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of an order whose Sales Order has nothing left to post and was never invoiced puts the gift card share back on the voucher the Ecommerce capture had charged.
        // [GIVEN] A store and a Sales Order of order 93928 with nothing to post and no invoice, and the order's Closed entry processed by the Ecommerce import
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.CreateShopifyOrderWithNothingToPost(StoreCode, CustomerNo, Sku, '93928', SalesOrder);
        InsertProcessedOrderEntry(StoreCode, '93928', "NPR SpfyAPIDocumentStatus"::Closed);

        // [GIVEN] Gift card voucher SPFYV5928 of 100, which the Ecommerce capture charged 40 for the order
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5928', StoreCode, '5928777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5928', '93928', 40);

        // [GIVEN] A Refund entry of refund 5928 refunding the order's line in full, 40 to the gift card and 60 to the card
        InsertRefundEntry(StoreCode, '5928', '93928', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.WithOrderTransactions(_RefundLib.OfFulfilledOrder(_RefundLib.RefundDetailResponse('5928', '93928', '#93928', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('57928', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '',
            _ReturnLib.RefundTxnJson('59282', 'gift_card', 40, _ReturnLib.Lcy(), '5928777') + ',' + _ReturnLib.RefundTxnJson('59281', 'shopify_payments', 60, _ReturnLib.Lcy(), ''))), OrderGiftCardTxns('5928777', 40, 40)));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, saying Business Central never invoiced the order and naming the voucher
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'Business Central never invoiced the order: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'never invoiced Shopify order #93928') > 0, 'The note must say the order was never invoiced: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'SPFYV5928') > 0, 'The note must name the voucher the share went back on: ' + LogEntry."Outcome Note");

        // [THEN] The voucher is back at 100
        Voucher.Get('SPFYV5928');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'The gift card share must be put back on the voucher.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderRefundToTwoGiftCardsWithACapturedCharge_FailsForHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of a cancelled order back to two gift cards fails for handling by hand when Business Central had charged a gift card for the order, because it cannot tell which card gets which share.
        // [GIVEN] A store and gift card voucher SPFYV5929 of 100, which the Ecommerce capture charged 30 for order 93929, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5929', StoreCode, '5929777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5929', '93929', 30);
        InsertProcessedOrderEntry(StoreCode, '93929', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5929 refunding 20 to that gift card and 10 to another one
        InsertRefundEntry(StoreCode, '5929', '93929', LogEntry);
        AddCancelledOrderRefundResponse(MockClient, '5929', '93929', 30,
            _ReturnLib.RefundTxnJson('59292', 'gift_card', 20, _ReturnLib.Lcy(), '5929777') + ',' + _ReturnLib.RefundTxnJson('59293', 'gift_card', 10, _ReturnLib.Lcy(), '5929888'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Error, asking to put the gift card share back by hand
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'Two gift cards with a charge on the order must be handled by hand: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'cannot match') > 0, 'The error must say the gift cards cannot be matched: ' + LogEntry."Last Error Message");

        // [THEN] The voucher stays charged
        Voucher.Get('SPFYV5929');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(70, Voucher.Amount, 'Nothing may be put back while the cards cannot be told apart.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderRefundToTwoGiftCardsWithAnArchivedChargedCard_FailsForHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        NpRvVoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A card the capture spent to zero is archived, and a refund of the cancelled order back to two gift cards still fails for handling by hand, because Business Central had charged a gift card for the order.
        // [GIVEN] A store and gift card voucher SPFYV5930 of 100, which the Ecommerce capture charged in full for order 93930 and which was archived at zero, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5930', StoreCode, '5930777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5930', '93930', 100);
        CloseVoucherEntries('SPFYV5930');
        Voucher.Get('SPFYV5930');
        NpRvVoucherMgt.ArchiveRevokedVoucher(Voucher);
        _Assert.IsFalse(Voucher.Get('SPFYV5930'), 'The spent voucher must be archived for this test.');
        InsertProcessedOrderEntry(StoreCode, '93930', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5930 refunding 60 to that gift card and 40 to another one
        InsertRefundEntry(StoreCode, '5930', '93930', LogEntry);
        AddCancelledOrderRefundResponse(MockClient, '5930', '93930', 100,
            _ReturnLib.RefundTxnJson('59302', 'gift_card', 60, _ReturnLib.Lcy(), '5930777') + ',' + _ReturnLib.RefundTxnJson('59303', 'gift_card', 40, _ReturnLib.Lcy(), '5930888'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Error, asking to put the gift card share back by hand, and the card stays archived
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'An archived card charged for the order counts as a charge: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'cannot match') > 0, 'The error must say the gift cards cannot be matched: ' + LogEntry."Last Error Message");
        _Assert.IsFalse(Voucher.Get('SPFYV5930'), 'Nothing may be restored while the cards cannot be told apart.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderRefundToAGiftCardWithoutId_FailsForHandling()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of a cancelled order back to a gift card whose receipt names no card fails for handling by hand when Business Central had charged a gift card for the order, instead of leaving the card charged without a word.
        // [GIVEN] A store and gift card voucher SPFYV5931 of 100, which the Ecommerce capture charged 60 for order 93931, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5931', StoreCode, '5931777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5931', '93931', 60);
        InsertProcessedOrderEntry(StoreCode, '93931', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5931 refunding 60 to a gift card without naming the card
        InsertRefundEntry(StoreCode, '5931', '93931', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5931', '93931', 60, 0, '', 60, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Error, asking to put the gift card share back by hand, and the voucher stays charged
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", 'A charged card that cannot be matched must be handled by hand: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'cannot match') > 0, 'The error must say the gift card cannot be matched: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5931');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(40, Voucher.Amount, 'Nothing may be put back while the card cannot be matched.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderRefundToAGiftCardBCDoesNotKnow_LeavesTheChargedVoucherAlone()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of a cancelled order back to a gift card Business Central does not know goes to another card than the one Business Central charged, so it ends Nothing to Credit and the charged voucher keeps its charge.
        // [GIVEN] A store and gift card voucher SPFYV5933 of 100, which the Ecommerce capture charged 60 for order 93933, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5933', StoreCode, '5933777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5933', '93933', 60);
        InsertProcessedOrderEntry(StoreCode, '93933', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5933 refunding 40 to gift card 5933999, which no voucher carries
        InsertRefundEntry(StoreCode, '5933', '93933', LogEntry);
        AddCancelledOrderRefundResponses(MockClient, '5933', '93933', 40, 0, '5933999', 40, 0);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the charged voucher stays at 40
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund to another card needs no hand handling: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5933');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(40, Voucher.Amount, 'The charged voucher must keep its charge.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderGiftCardRefundInForeignCurrency_PutsBackTheShopAmount()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        Currency: Record Currency;
        CurrencyExchangeRate: Record "Currency Exchange Rate";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        LibraryERM: Codeunit "Library - ERM";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A gift card refund of an order in a foreign currency puts back the amount Shopify booked in the shop currency, the LCY, not the order currency amount.
        // [GIVEN] A store and a currency worth 7.5 LCY per unit
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        LibraryERM.CreateCurrency(Currency);
        LibraryERM.CreateExchangeRate(Currency.Code, 20260101D, 1, 1);
        CurrencyExchangeRate.Get(Currency.Code, 20260101D);
        CurrencyExchangeRate.Validate("Relational Exch. Rate Amount", 7.5);
        CurrencyExchangeRate.Validate("Relational Adjmt Exch Rate Amt", 7.5);
        CurrencyExchangeRate.Modify(true);

        // [GIVEN] Gift card voucher SPFYV5934 of 100, which the Ecommerce capture charged 75 for order 93934, and the order's processed Cancelled entry
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5934', StoreCode, '5934777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5934', '93934', 75);
        InsertProcessedOrderEntry(StoreCode, '93934', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5934 refunding 10 in that currency to the gift card, booked by Shopify as 75 in the shop currency
        InsertRefundEntry(StoreCode, '5934', '93934', LogEntry);
        AddCancelledOrderRefundResponse(MockClient, '5934', '93934', 10, GiftCardRefundTxnJson('59342', 10, Currency.Code, 75, _ReturnLib.Lcy(), '5934777'), '',
            _RefundLib.OrderGiftCardTxnJson('SALE', 10, Currency.Code, 75, _ReturnLib.Lcy(), '5934777') + ',' + _RefundLib.OrderGiftCardTxnJson('REFUND', 10, Currency.Code, 75, _ReturnLib.Lcy(), '5934777'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the voucher is back at 100: 75 put back, not 10
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5934');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'The shop currency amount must go back on the voucher.');
    end;

    [Test]
    procedure EcomRefund_CancelledOrderGiftCardRefundWithForeignShopMoney_ConvertsTheShareThroughTheMappedCurrency()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        Currency: Record Currency;
        CurrencyExchangeRate: Record "Currency Exchange Rate";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        LibraryERM: Codeunit "Library - ERM";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] When Shopify books a gift card refund in a shop currency that is not the LCY, the share is converted from the order's currency, found through the currency's ISO code, and put back on the voucher in LCY.
        // [GIVEN] A store and a currency with ISO code QAX worth 7.0 LCY per unit
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        LibraryERM.CreateCurrency(Currency);
        Currency.Validate("ISO Code", 'QAX');
        Currency.Modify(true);
        LibraryERM.CreateExchangeRate(Currency.Code, 20260101D, 1, 1);
        CurrencyExchangeRate.Get(Currency.Code, 20260101D);
        CurrencyExchangeRate.Validate("Relational Exch. Rate Amount", 7);
        CurrencyExchangeRate.Validate("Relational Adjmt Exch Rate Amt", 7);
        CurrencyExchangeRate.Modify(true);

        // [GIVEN] Gift card voucher SPFYV5937 of 100, which the Ecommerce capture charged 80 for order 93938, and the order's processed Cancelled entry
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5937', StoreCode, '5937777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5937', '93938', 80);
        InsertProcessedOrderEntry(StoreCode, '93938', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] A Refund entry of refund 5938 of the order presented in QAX, refunding 10 QAX to the gift card, booked by Shopify as 10 QAX in its shop money too
        InsertRefundEntry(StoreCode, '5938', '93938', LogEntry);
        AddCancelledOrderRefundResponse(MockClient, '5938', '93938', 10, GiftCardRefundTxnJson('59382', 10, 'QAX', 10, 'QAX', '5937777'), 'QAX',
            _RefundLib.OrderGiftCardTxnJson('SALE', 10, 'QAX', 10, 'QAX', '5937777') + ',' + _RefundLib.OrderGiftCardTxnJson('REFUND', 10, 'QAX', 10, 'QAX', '5937777'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and 70 LCY went back on the voucher, which is at 90
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A refund of a cancelled order builds no document: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5937');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(90, Voucher.Amount, 'The 10 QAX share must go back as 70 LCY.');
    end;

    [Test]
    procedure EcomRefund_RefundToTwoGiftCardsAfterTheChargeWasPutBack_NothingToCredit()
    var
        FirstLogEntry: Record "NPR Spfy Event Log Entry";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        FirstMockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Once the order's whole gift card charge is back on the voucher, a later refund of the cancelled order to two gift cards has nothing to put back and ends Nothing to Credit rather than failing for handling by hand.
        // [GIVEN] A store and gift card voucher SPFYV5932 of 100, which the Ecommerce capture charged 30 for order 93932, and the order's processed Cancelled entry
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.CreateVoucherWithGiftCardId('SPFYV5932', StoreCode, '5932777', Voucher);
        InsertCapturedEcomVoucherPayment('SPFYV5932', '93932', 30);
        InsertProcessedOrderEntry(StoreCode, '93932', "NPR SpfyAPIDocumentStatus"::Cancelled);

        // [GIVEN] Refund 5932 of the order, refunding 30 to that gift card, already imported, which put the 30 back
        InsertRefundEntry(StoreCode, '5932', '93932', FirstLogEntry);
        AddCancelledOrderRefundResponses(FirstMockClient, '5932', '93932', 30, 0, '5932777', 30, 0);
        ProcessEntry(FirstLogEntry, FirstMockClient);
        _Assert.AreEqual(1, CountVoucherReversals('SPFYV5932', '93932'), 'The first refund must put the charge back.');

        // [GIVEN] Refund 5942 of the same order, refunding 20 to that gift card and 10 to another one
        InsertRefundEntry(StoreCode, '5942', '93932', LogEntry);
        AddCancelledOrderRefundResponse(MockClient, '5942', '93932', 30,
            _ReturnLib.RefundTxnJson('59422', 'gift_card', 20, _ReturnLib.Lcy(), '5932777') + ',' + _ReturnLib.RefundTxnJson('59423', 'gift_card', 10, _ReturnLib.Lcy(), '5932888'));

        // [WHEN] The second refund's entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and the voucher stays at 100
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'Nothing is left to put back, so nothing needs handling by hand: ' + LogEntry."Last Error Message");
        Voucher.Get('SPFYV5932');
        Voucher.CalcFields(Amount);
        _Assert.AreEqual(100, Voucher.Amount, 'Nothing more may go back on the voucher.');
    end;

    [Test]
    procedure ProcessDocument_RefusedProcessedEntryBeforeAReadyEntry_ImportsTheReadyEntry()
    var
        Selection: Record "NPR Spfy Event Log Entry";
        DoneEntry: Record "NPR Spfy Event Log Entry";
        ReadyEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Process Document on a selection whose first entry is a finished return, which it leaves alone, still imports the Ready return selected after it.
        // [GIVEN] A store, a posted credit memo stamped with return 3226 and a Processed Return Order entry of it
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoWithReturnIds('SCM-ER3226', StoreCode, '3226');
        InsertReturnEntry(StoreCode, '3226', '93226', DoneEntry);
        DoneEntry."Processing Status" := DoneEntry."Processing Status"::Processed;
        DoneEntry.Modify();

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93227', '32275', 2);

        // [GIVEN] After it, a Ready Return Order entry of return 3227, refunded 500 by card
        InsertReturnEntry(StoreCode, '3227', '93227', ReadyEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3227', '93227', Sku, 500));
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] Process Document runs on both entries
        Selection.SetFilter("Entry No.", '%1|%2', DoneEntry."Entry No.", ReadyEntry."Entry No.");
        SpfyEventLogDocProcessr.ProcessLogEntries(Selection);

        // [THEN] The finished return stays Processed and the Ready return is imported
        DoneEntry.Get(DoneEntry."Entry No.");
        ReadyEntry.Get(ReadyEntry."Entry No.");
        _Assert.AreEqual(DoneEntry."Processing Status"::Processed, DoneEntry."Processing Status", 'The finished return must stay Processed.');
        _Assert.AreEqual(ReadyEntry."Processing Status"::Processed, ReadyEntry."Processing Status", 'The Ready return must be imported: ' + ReadyEntry."Last Error Message");
    end;

    [Test]
    procedure ProcessDocument_FailedEntryPastTheMaximumThatNowWaits_IsPickedUpByTheJobAgain()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        JobEntries: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund entry whose retries ran out and that now has to wait when the user runs Process Document is left where the processing job picks it up again.
        // [GIVEN] A store and a Refund entry of refund 5917 of order 93917 in Error, past the retry maximum
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5917', '93917', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Error;
        LogEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount() + 1;
        LogEntry.Modify();

        // [GIVEN] A Ready Order entry of order 93917, which the refund waits for
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, '93917', OrderEntry."Document Type"::Order, OrderEntry."Document Status"::Closed, CurrentDateTime());
        Commit();

        // [WHEN] Process Document runs on the refund entry
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry waits with its retry count back at the maximum
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The refund must wait for its order: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(SpfyIntegrationMgt.GetMaxDocRetryCount(), LogEntry."Process Retry Count", 'A wait must bring the retry count back to the maximum.');

        // [THEN] The processing job's retry rule still selects it
        SpfyEventDocProcessorJQ.SetStillRetriedFilter(JobEntries);
        JobEntries.SetRange("Entry No.", LogEntry."Entry No.");
        _Assert.IsFalse(JobEntries.IsEmpty(), 'The job must pick the waiting entry up again.');
    end;

    [Test]
    procedure ProcessDocument_ProcessedReturnWithoutAnyDocument_IsReopenedAndRebuilt()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Process Document on a Processed return entry whose Return Order was deleted and never posted reopens it and builds the Return Order again.
        // [GIVEN] A store that does not post returns automatically
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostReturnsAutomatically(StoreCode, false);

        // [GIVEN] A Processed Return Order entry of return 3228 with a retry count of 2, and no draft or posted document of it
        InsertReturnEntry(StoreCode, '3228', '93228', LogEntry);
        LogEntry."Processing Status" := LogEntry."Processing Status"::Processed;
        LogEntry."Process Retry Count" := 2;
        LogEntry.Modify();

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '93228', '32285', 2);

        // [GIVEN] Shopify answering a card refund of 500
        MockClient.AddResponse('GetReturn', CardReturnDetail('3228', '93228', Sku, 500));
        SpfyEventLogDocProcessr.SetGraphQLClient(MockClient);
        Commit();

        // [WHEN] Process Document runs on the entry
        LogEntry.SetRange("Entry No.", LogEntry."Entry No.");
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] The entry was reopened and is Processed again, naming a new Return Order
        LogEntry.Get(LogEntry."Entry No.");
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must be Processed: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'A reopening resets the retry count.');
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::"Return Order", LogEntry."Return Order No."), 'The entry must name the rebuilt Return Order.');
        _Assert.IsTrue(MockClient.RequestCount() > 0, 'The rebuild must read the return from Shopify.');
    end;

    [Test]
    procedure EcomRefund_OrderNeverImportedWithoutPostOnCompletion_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund of an order the Ecommerce import never brought in, on a store that does not import orders on completion, ends Nothing to Credit for manual handling instead of waiting forever, because nothing will bring the order in.
        // [GIVEN] A store that does not import orders on completion
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostOnCompletion(StoreCode, false);

        // [GIVEN] A Refund entry of refund 5918 of order 93918, which has no Order entry, Sales Order or invoice, and Shopify answering the refund
        InsertRefundEntry(StoreCode, '5918', '93918', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.RefundDetailResponse('5918', '93918', '#93918', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('59180', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('59188', 'shopify_payments', 100, _ReturnLib.Lcy(), '')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and its note says the order was never imported and the refund is left to manual handling
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The refund must not wait for an order that never comes: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'was never imported into Business Central') > 0, 'The note must say the order was never imported: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'left to manual handling') > 0, 'The note must leave the refund to manual handling: ' + LogEntry."Outcome Note");
    end;

    [Test]
    procedure EcomRefund_OrderNotLoggedYetWithPostOnCompletion_WaitsForTheOrder()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund made while its order is still open and not logged, because a partly refunded order is never an allowed payment status, waits for the order on a store that imports orders on completion, since the order is imported and invoiced in full when it closes.
        // [GIVEN] A store that imports orders on completion
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostOnCompletion(StoreCode, true);

        // [GIVEN] A Refund entry of refund 5551 of open order 93551, which has no Order entry, Sales Order or invoice, and Shopify answering the refund
        InsertRefundEntry(StoreCode, '5551', '93551', LogEntry);
        MockClient.AddResponse('GetRefund', _RefundLib.RefundDetailResponse('5551', '93551', '#93551', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('55510', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('55518', 'shopify_payments', 100, _ReturnLib.Lcy(), '')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Postponed, not closed as never imported, and has spent no retry
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The refund must wait for an order that is imported when it closes: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.AreEqual(0, StrPos(LogEntry."Outcome Note", 'was never imported'), 'The note must not say the order was never imported: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, LogEntry."Process Retry Count", 'Waiting is no failure, so it must not cost a retry.');
    end;

    [Test]
    procedure EcomRefund_OrderClosedBeforeGetOrdersStartingFrom_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Even on a store that imports orders on completion, a refund of an order that closed before Get Orders Starting From ends Nothing to Credit for manual handling, because the import skips that order for good.
        // [GIVEN] A store that imports orders on completion, starting from today
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostOnCompletion(StoreCode, true);
        ShopifyStore.Get(StoreCode);
        ShopifyStore."Get Orders Starting From" := CreateDateTime(Today(), 0T);
        ShopifyStore.Modify();

        // [GIVEN] A Refund entry of refund 5552 of order 93552, closed in 2020, which has no Order entry, Sales Order or invoice, and Shopify answering the refund
        InsertRefundEntry(StoreCode, '5552', '93552', LogEntry);
        MockClient.AddResponse('GetRefund', WithOrderClosedAt(_RefundLib.RefundDetailResponse('5552', '93552', '#93552', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('55520', Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('55528', 'shopify_payments', 100, _ReturnLib.Lcy(), '')), '2020-01-01T00:00:00Z'));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and its note says the order was never imported
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The refund of an order the import skips for good must not wait: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'was never imported into Business Central') > 0, 'The note must say the order was never imported: ' + LogEntry."Outcome Note");
    end;

    [Test]
    procedure EcomReturn_OrderNeverImportedWithoutPostOnCompletion_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return of an order the Ecommerce import never brought in, on a store that does not import orders on completion, ends Nothing to Credit for manual handling, as a refund of such an order does, instead of waiting forever.
        // [GIVEN] A store that does not import orders on completion
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostOnCompletion(StoreCode, false);

        // [GIVEN] A Return Order entry of return 3531 of order 93531, refunded 500 by card, whose order has no Order entry, Sales Order, invoice or shipment
        InsertReturnEntry(StoreCode, '3531', '93531', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3531', '93531', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit, its note names the order and says it was never imported, and no Return Order is built
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The return must not wait for an order that never comes: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'order 93531 was never imported into Business Central') > 0, 'The note must name the order and say it was never imported: ' + LogEntry."Outcome Note");
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_OrderNotLoggedYetWithPostOnCompletion_WaitsForTheOrder()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return of an open order that was never logged waits for the order on a store that imports orders on completion, since the order is imported and invoiced when it closes, and only then can the return be credited.
        // [GIVEN] A store that imports orders on completion
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        SetPostOnCompletion(StoreCode, true);

        // [GIVEN] A Return Order entry of return 3553 of open order 93553, refunded 500 by card, whose order has no Order entry, Sales Order, invoice or shipment
        InsertReturnEntry(StoreCode, '3553', '93553', LogEntry);
        MockClient.AddResponse('GetReturn', CardReturnDetail('3553', '93553', Sku, 500));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Postponed, not closed as never imported, and no Return Order is built
        _Assert.AreEqual(LogEntry."Processing Status"::Postponed, LogEntry."Processing Status", 'The return must wait for an order that is imported when it closes: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.AreEqual(0, StrPos(LogEntry."Outcome Note", 'was never imported'), 'The note must not say the order was never imported: ' + LogEntry."Outcome Note");
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure EcomReturn_DismissedInLegacyQueueAfterItsReceiptWasInvoicedElsewhere_NothingToCredit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        QueueRow: Record "NPR Spfy NC Return Queue";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose legacy Return Order was received, invoiced outside the import and then dismissed in the legacy queue, as the legacy error tells the user to do, ends Nothing to Credit on the Ecommerce path instead of failing on the receipt.
        // [GIVEN] A store, a posted return receipt stamped with return 3229 whose Return Order no longer exists
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedReceiptWithReturnIds('SRR-ER3229', StoreCode, '3229', 'RO-ER3229GONE');

        // [GIVEN] The return dismissed in the legacy return queue
        _ReturnLib.InsertQueueRow(StoreCode, '3229', '93229', QueueRow);
        QueueRow.Status := QueueRow.Status::Dismissed;
        QueueRow.Modify();

        // [GIVEN] A Return Order entry of the return
        InsertReturnEntry(StoreCode, '3229', '93229', LogEntry);

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit with the note that the return was dismissed, and Shopify was not asked
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'A return dismissed in the legacy queue must not fail on its receipt: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", 'was dismissed') > 0, 'The note must say the return was dismissed: ' + LogEntry."Outcome Note");
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A return closed by hand needs no Shopify request.');
    end;

    [Test]
    procedure EcomRefund_StampedDraftOfARefundShopifyLinkedToAReturn_NothingToCreditNamesTheDraft()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LeftoverDraft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
    begin
        // [SCENARIO] A draft stamped with a refund that Shopify has since linked to a return is not adopted or posted: the entry ends Nothing to Credit naming the draft, so the return does not credit the same money a second time.
        // [GIVEN] A store and order 93919 of one unit at 100, invoiced and paid
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93919', '58919', 1, 100, ShipmentNo);

        // [GIVEN] A Return Order stamped with refund 5919, and a Refund entry of the refund that names no draft
        _ReturnLib.InsertReturnOrderStamped('SRO-ER5919', StoreCode, "NPR Spfy ID Type"::"Refund ID", '5919', LeftoverDraft);
        InsertRefundEntry(StoreCode, '5919', '93919', LogEntry);

        // [GIVEN] Shopify answering that the refund belongs to return #93919-R1
        MockClient.AddResponse('GetRefund', _RefundLib.BelongingToReturn(_RefundLib.RefundDetailResponse('5919', '93919', '#93919', _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson('58919', Sku, 1, 'RETURN', '71001', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson('59198', 'shopify_payments', 100, _ReturnLib.Lcy(), '')), '3233', '#93919-R1'));
        MockClient.AddResponse('GetOrderRefunds', _RefundLib.OrderRefundsResponse('93919', _RefundLib.RefundListItemJson('5919', '2026-09-20T10:00:00Z', '')));

        // [WHEN] The entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The entry is Nothing to Credit and its note names the return and the leftover draft
        _Assert.AreEqual(LogEntry."Processing Status"::"Nothing to Credit", LogEntry."Processing Status", 'The refund of a return must not be credited on its own: ' + LogEntry."Last Error Message");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", '#93919-R1') > 0, 'The note must name the return: ' + LogEntry."Outcome Note");
        _Assert.IsTrue(StrPos(LogEntry."Outcome Note", LeftoverDraft."No.") > 0, 'The note must name the leftover draft: ' + LogEntry."Outcome Note");

        // [THEN] The draft still exists unposted
        _Assert.IsTrue(LeftoverDraft.Get(LeftoverDraft."Document Type", LeftoverDraft."No."), 'The leftover draft must not be posted.');
    end;

    [Test]
    procedure EcomRefund_ReturnWithTheSameIdCreditedByHand_RefundIsStillImported()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        ReturnEntry: Record "NPR Spfy Event Log Entry";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ShipmentNo: Code[20];
        PostedDocNo: Code[20];
    begin
        // [SCENARIO] Shopify numbers returns and refunds separately, so a return credited by hand does not close a refund that happens to have the same id.
        // [GIVEN] A store and order 93920 of one unit at 100, invoiced and paid
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.PostShopifyOrder(StoreCode, CustomerNo, Sku, LocationCode, '93920', '58920', 1, 100, ShipmentNo);

        // [GIVEN] A Return Order entry of return 5920 marked as credited by hand
        InsertReturnEntry(StoreCode, '5920', '95920', ReturnEntry);
        ReturnEntry."Processing Status" := ReturnEntry."Processing Status"::"Nothing to Credit";
        ReturnEntry."Review Status" := ReturnEntry."Review Status"::"Credited by Hand";
        ReturnEntry.Modify();

        // [GIVEN] A Refund entry of refund 5920 of order 93920, with Shopify answering a card refund of 100
        InsertRefundEntry(StoreCode, '5920', '93920', LogEntry);
        AddCardRefundResponses(MockClient, '5920', '93920', Sku, '58920');

        // [WHEN] The refund entry is processed
        ProcessEntry(LogEntry, MockClient);

        // [THEN] The refund is imported and posted
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'A return credited by hand must not close a refund with the same id: ' + LogEntry."Last Error Message" + LogEntry."Outcome Note");
        _Assert.IsTrue(SpfyRefundMgt.FindPostedDocumentForReturn(StoreCode, "NPR Spfy Legacy Return Source"::Refund, '5920', PostedDocNo), 'The refund must be posted.');
    end;

    [Test]
    procedure Sentry_MaximumRetryCountOfZero_TheOneFailureIsReported()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyIntegrationSetup: Record "NPR Spfy Integration Setup";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        OriginalMaxRetryCount: Integer;
        ReportCount: Integer;
    begin
        // [SCENARIO] With a maximum retry count of 0 the job attempts an entry once, so a refund failing on a programming bug in that one attempt is reported to Sentry.
        // [GIVEN] A store and a new Refund entry of refund 5868 of order 93868, which the import brought in
        Initialize(StoreCode, Sku, CustomerNo, LocationCode);
        InsertRefundEntry(StoreCode, '5868', '93868', LogEntry);
        InsertProcessedOrderEntry(StoreCode, '93868', "NPR SpfyAPIDocumentStatus"::Open);

        // [GIVEN] Shopify answering with a refund line that refunds more units than were ordered, which the import raises as a programming bug
        AddOverRefundedLineResponses(MockClient, '5868', '93868', Sku);

        // [GIVEN] A maximum retry count of 0, read anew as the job does
        SpfyIntegrationSetup.Get();
        OriginalMaxRetryCount := SpfyIntegrationSetup."Max Doc Process Retry Count";
        SpfyIntegrationSetup."Max Doc Process Retry Count" := 0;
        SpfyIntegrationSetup.Modify();
        SpfyIntegrationMgt.SetRereadSetup();

        // [WHEN] The entry is processed while Sentry payloads are captured
        SentryCapture.Start();
        ProcessEntry(LogEntry, MockClient);
        SentryCapture.Stop();
        ReportCount := SentryCapture.CountTag('shopify.return_id', '5868');

        // The setting is restored before asserting, so a failure does not leak into later tests.
        SpfyIntegrationSetup.Get();
        SpfyIntegrationSetup."Max Doc Process Retry Count" := OriginalMaxRetryCount;
        SpfyIntegrationSetup.Modify();
        SpfyIntegrationMgt.SetRereadSetup();
        Commit();

        // [THEN] The entry failed on the programming bug and was reported once
        _Assert.IsTrue(StrPos(LogEntry."Last Error Message", 'than were ordered. This is a programming bug.') > 0, 'The entry must fail on the programming bug: ' + LogEntry."Last Error Message");
        _Assert.AreEqual(1, ReportCount, 'The only attempt must be reported.');
    end;

    /// <summary>
    /// The voucher entry the Ecommerce capture of an order's virtual items writes when it charges a gift card: a payment on the Shopify order id, before any invoice.
    /// </summary>
    local procedure InsertCapturedEcomVoucherPayment(VoucherNo: Code[20]; OrderId: Code[20]; Amount: Decimal)
    var
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
    begin
        Voucher.Get(VoucherNo);
        VoucherEntry.Init();
        VoucherEntry."Entry No." := 0;
        VoucherEntry."Voucher No." := VoucherNo;
        VoucherEntry."Voucher Type" := Voucher."Voucher Type";
        VoucherEntry."Entry Type" := VoucherEntry."Entry Type"::Payment;
        VoucherEntry."Document Type" := VoucherEntry."Document Type"::Invoice;
        VoucherEntry."Document No." := OrderId;
        VoucherEntry.Amount := -Amount;
        VoucherEntry."Remaining Amount" := -Amount;
        VoucherEntry.Positive := false;
        VoucherEntry.Open := true;
        VoucherEntry."Posting Date" := WorkDate();
        VoucherEntry.Insert();
    end;

    /// <summary>
    /// A refund of a cancelled order without refund lines: GiftCardAmount back to gift card GiftCardId and CardAmount back to the card.
    /// The order paid GiftCardPaid with the gift card, and its earlier refunds gave GiftCardRefundedBefore back to it.
    /// </summary>
    local procedure AddCancelledOrderRefundResponses(var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; RefundId: Text; OrderId: Text; GiftCardAmount: Decimal; CardAmount: Decimal; GiftCardId: Text; GiftCardPaid: Decimal; GiftCardRefundedBefore: Decimal)
    var
        Transactions: Text;
    begin
        Transactions := _ReturnLib.RefundTxnJson(RefundId + '2', 'gift_card', GiftCardAmount, _ReturnLib.Lcy(), GiftCardId);
        if CardAmount <> 0 then
            Transactions += ',' + _ReturnLib.RefundTxnJson(RefundId + '1', 'shopify_payments', CardAmount, _ReturnLib.Lcy(), '');
        AddCancelledOrderRefundResponse(MockClient, RefundId, OrderId, GiftCardAmount + CardAmount, Transactions, '', OrderGiftCardTxns(GiftCardId, GiftCardPaid, GiftCardRefundedBefore + GiftCardAmount));
    end;

    /// <summary>
    /// The order's transactions on gift card GiftCardId in the LCY: a payment of Paid and, unless it is 0, the refunds that gave Refunded back to it.
    /// </summary>
    local procedure OrderGiftCardTxns(GiftCardId: Text; Paid: Decimal; Refunded: Decimal) Transactions: Text
    begin
        Transactions := _RefundLib.OrderGiftCardTxnJson('SALE', Paid, _ReturnLib.Lcy(), Paid, _ReturnLib.Lcy(), GiftCardId);
        if Refunded <> 0 then
            Transactions += ',' + _RefundLib.OrderGiftCardTxnJson('REFUND', Refunded, _ReturnLib.Lcy(), Refunded, _ReturnLib.Lcy(), GiftCardId);
    end;

    /// <summary>
    /// A gift card refund transaction in Currency whose shop money is ShopAmount in ShopCurrency, naming its card in the receipt.
    /// </summary>
    local procedure GiftCardRefundTxnJson(TxnId: Text; Amount: Decimal; Currency: Text; ShopAmount: Decimal; ShopCurrency: Text; GiftCardId: Text): Text
    var
        GiftCardRefundTxnTok: Label '{"node":{"id":"gid://shopify/OrderTransaction/%1","kind":"REFUND","status":"SUCCESS","gateway":"gift_card","processedAt":"2026-09-20T10:00:00Z","createdAt":"2026-09-20T10:00:00Z","paymentId":"pay_%1","receiptJson":"{\"gift_card_id\":%6}","paymentDetails":null,"amountSet":{"presentmentMoney":{"amount":"%2","currencyCode":"%3"},"shopMoney":{"amount":"%4","currencyCode":"%5"}}}}', Locked = true;
    begin
        exit(StrSubstNo(GiftCardRefundTxnTok, TxnId, Format(Amount, 0, 9), Currency, Format(ShopAmount, 0, 9), ShopCurrency, GiftCardId));
    end;

    /// <summary>
    /// A refund of a cancelled order without refund lines, paying RefundTotal back through the given refund transactions.
    /// </summary>
    local procedure AddCancelledOrderRefundResponse(var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; RefundId: Text; OrderId: Text; RefundTotal: Decimal; TransactionsJson: Text)
    begin
        AddCancelledOrderRefundResponse(MockClient, RefundId, OrderId, RefundTotal, TransactionsJson, '', '');
    end;

    /// <summary>
    /// The same, for an order Shopify presents in PresentmentCurrency, blank for the LCY, whose transactions are OrderTransactionsJson, blank for none.
    /// </summary>
    local procedure AddCancelledOrderRefundResponse(var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; RefundId: Text; OrderId: Text; RefundTotal: Decimal; TransactionsJson: Text; PresentmentCurrency: Text; OrderTransactionsJson: Text)
    var
        RefundDetail: Text;
    begin
        RefundDetail := _RefundLib.RefundDetailResponse(RefundId, OrderId, '#' + OrderId, _RefundLib.RefundTimeAfterNow(), true, '', '', _ReturnLib.OrderAdjustmentJson(-RefundTotal, 0, 'REFUND_DISCREPANCY'), TransactionsJson);
        if PresentmentCurrency <> '' then
            RefundDetail := RefundDetail.Replace('"presentmentCurrencyCode":"' + _ReturnLib.Lcy() + '"', '"presentmentCurrencyCode":"' + PresentmentCurrency + '"');
        if OrderTransactionsJson <> '' then
            RefundDetail := _RefundLib.WithOrderTransactions(RefundDetail, OrderTransactionsJson);
        MockClient.AddResponse('GetRefund', _RefundLib.OfCancelledOrder(RefundDetail));
        MockClient.AddResponse('GetOrderRefunds', _RefundLib.OrderRefundsResponse(OrderId, _RefundLib.RefundListItemJson(RefundId, '2026-09-20T10:00:00Z', '')));
    end;

    /// <summary>
    /// Closes a spent voucher's entries against each other, as the capture's application does, so the voucher can be archived.
    /// </summary>
    local procedure CloseVoucherEntries(VoucherNo: Code[20])
    var
        VoucherEntry: Record "NPR NpRv Voucher Entry";
    begin
        VoucherEntry.SetRange("Voucher No.", VoucherNo);
        VoucherEntry.ModifyAll("Remaining Amount", 0);
        VoucherEntry.ModifyAll(Open, false);
    end;

    local procedure CountVoucherReversals(VoucherNo: Code[20]; OrderId: Code[20]): Integer
    var
        VoucherEntry: Record "NPR NpRv Voucher Entry";
    begin
        VoucherEntry.SetRange("Voucher No.", VoucherNo);
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::Payment);
        VoucherEntry.SetRange("Document Type", VoucherEntry."Document Type"::"Credit Memo");
        VoucherEntry.SetRange("Document No.", OrderId);
        VoucherEntry.SetFilter(Amount, '>0');
        exit(VoucherEntry.Count());
    end;

    local procedure CountArchivedVoucherReversals(VoucherNo: Code[20]; OrderId: Code[20]): Integer
    var
        ArchVoucher: Record "NPR NpRv Arch. Voucher";
        ArchVoucherEntry: Record "NPR NpRv Arch. Voucher Entry";
        SpfyRefundPosting: Codeunit "NPR Spfy Refund Posting";
    begin
        if not SpfyRefundPosting.FindArchivedVoucher(VoucherNo, ArchVoucher) then
            exit(0);
        ArchVoucherEntry.SetRange("Arch. Voucher No.", ArchVoucher."No.");
        ArchVoucherEntry.SetRange("Entry Type", ArchVoucherEntry."Entry Type"::Payment);
        ArchVoucherEntry.SetRange("Document Type", ArchVoucherEntry."Document Type"::"Credit Memo");
        ArchVoucherEntry.SetRange("Document No.", OrderId);
        ArchVoucherEntry.SetFilter(Amount, '>0');
        exit(ArchVoucherEntry.Count());
    end;

    local procedure SetOneRetryShortOfMaximum(var LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        LogEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount() - 1;
        LogEntry.Modify();
    end;

    /// <summary>
    /// The job picks an entry up while its retry count is at most the maximum, so an entry at the maximum gets its last attempt.
    /// </summary>
    local procedure SetAtTheJobsLastAttempt(var LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        LogEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount();
        LogEntry.Modify();
    end;

    /// <summary>
    /// A refund whose line refunds two units of an order line Shopify says was ordered once, which the refund import raises as a programming bug.
    /// </summary>
    local procedure AddOverRefundedLineResponses(var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; RefundId: Text; OrderId: Text; Sku: Code[20])
    begin
        MockClient.AddResponse('GetRefund', 'Refund/' + RefundId, _RefundLib.RefundDetailResponse(RefundId, OrderId, '#' + OrderId, _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJsonOrdered(RefundId + '7', Sku, 2, 1, 'RETURN', '71001', 200, 40, 25), '', '', _ReturnLib.RefundTxnJson(RefundId + '8', 'shopify_payments', 200, _ReturnLib.Lcy(), '')));
        MockClient.AddResponse('GetOrderRefunds', 'Order/' + OrderId, _RefundLib.OrderRefundsResponse(OrderId, _RefundLib.RefundListItemJson(RefundId, '2026-09-20T10:00:00Z', '')));
    end;

    /// <summary>
    /// The same Shopify detail for an order the POS created in Shopify.
    /// </summary>
    local procedure CreatedByPOS(DetailResponse: Text): Text
    var
        SpfySendBCTransaction: Codeunit "NPR Spfy Send BC Transaction";
    begin
        exit(DetailResponse.Replace('"sourceName":"web"', '"sourceName":"' + SpfySendBCTransaction.NpRetailPOS_SourceName() + '"'));
    end;

    local procedure AddNoRestockRefundResponses(var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; RefundId: Text; OrderId: Text; Sku: Code[20]; LineItemId: Text)
    begin
        MockClient.AddResponse('GetRefund', _RefundLib.RefundDetailResponse(RefundId, OrderId, '#' + OrderId, _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson(LineItemId, Sku, 1, 'NO_RESTOCK', '', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson(RefundId + '8', 'shopify_payments', 100, _ReturnLib.Lcy(), '')));
        MockClient.AddResponse('GetOrderRefunds', _RefundLib.OrderRefundsResponse(OrderId, _RefundLib.RefundListItemJson(RefundId, '2026-09-20T10:00:00Z', '')));
    end;

    local procedure DiscoveryStores(StoreCode: Code[20]; var StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]])
    var
        AreaEnabled: Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean];
    begin
        AreaEnabled.Set("NPR SpfyEventLogDocType"::"Return Order", true);
        StoresDict.Add(StoreCode, AreaEnabled);
    end;

    local procedure FilterEntries(var LogEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; DocType: Enum "NPR SpfyEventLogDocType"; ShopifyId: Text[30])
    begin
        LogEntry.Reset();
        LogEntry.SetRange("Store Code", StoreCode);
        LogEntry.SetRange("Document Type", DocType);
        LogEntry.SetRange("Shopify ID", ShopifyId);
    end;

    local procedure Initialize(var StoreCode: Code[20]; var Sku: Code[20]; var CustomerNo: Code[20]; var LocationCode: Code[10])
    begin
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _JQLib.SetFeatureEnabled(true);
    end;

    local procedure SetPostOnCompletion(StoreCode: Code[20]; PostOnCompletion: Boolean)
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Post on Completion" := PostOnCompletion;
        ShopifyStore.Modify();
    end;

    local procedure WithOrderClosedAt(DetailJson: Text; ClosedAt: Text): Text
    begin
        exit(DetailJson.Replace('"order":{"id":', '"order":{"closedAt":"' + ClosedAt + '","id":'));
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

    /// <summary>
    /// A Closed Refund entry as the Ecommerce discovery logs a refund made without a return: named after its order and dated by the refund.
    /// </summary>
    local procedure InsertProcessedOrderEntry(StoreCode: Code[20]; OrderId: Text[30]; DocumentStatus: Enum "NPR SpfyAPIDocumentStatus")
    var
        OrderEntry: Record "NPR Spfy Event Log Entry";
    begin
        _ImportLib.InsertOrderLogEntry(OrderEntry, StoreCode, OrderId, OrderEntry."Document Type"::Order, DocumentStatus, CurrentDateTime());
        OrderEntry."Processing Status" := OrderEntry."Processing Status"::Processed;
        OrderEntry.Modify();
    end;

    local procedure InsertRefundEntry(StoreCode: Code[20]; RefundId: Text[30]; OrderId: Text[30]; var LogEntry: Record "NPR Spfy Event Log Entry")
    var
        RefundCreatedAt: DateTime;
    begin
        RefundCreatedAt := CurrentDateTime();
        _ImportLib.InsertOrderLogEntry(LogEntry, StoreCode, RefundId, LogEntry."Document Type"::Refund, LogEntry."Document Status"::Closed, RefundCreatedAt);
        LogEntry."Shopify Order Id" := OrderId;
        LogEntry."Document Name" := CopyStr('#' + OrderId, 1, MaxStrLen(LogEntry."Document Name"));
        LogEntry."Closed Date-Time" := RefundCreatedAt;
        LogEntry.Modify();
    end;

    /// <summary>
    /// A refund without a return that restocks one unit of the order line at the linked location and refunds 100 by card, and the order's refunds list.
    /// </summary>
    local procedure AddCardRefundResponses(var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; RefundId: Text; OrderId: Text; Sku: Code[20]; LineItemId: Text)
    begin
        MockClient.AddResponse('GetRefund', _RefundLib.RefundDetailResponse(RefundId, OrderId, '#' + OrderId, _RefundLib.RefundTimeAfterNow(), true, _RefundLib.RefundLineJson(LineItemId, Sku, 1, 'RETURN', '71001', 100, 20, 25), '', '', _ReturnLib.RefundTxnJson(RefundId + '8', 'shopify_payments', 100, _ReturnLib.Lcy(), '')));
        MockClient.AddResponse('GetOrderRefunds', _RefundLib.OrderRefundsResponse(OrderId, _RefundLib.RefundListItemJson(RefundId, '2026-09-20T10:00:00Z', '')));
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
