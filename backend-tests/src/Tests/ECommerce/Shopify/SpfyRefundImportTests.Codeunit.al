codeunit 85589 "NPR Spfy Refund Import Tests"
{
    // [FEATURE] Shopify refund import without a queue row
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _ReturnLib: Codeunit "NPR Library Spfy Legacy Return";
        _RefundLib: Codeunit "NPR Library Spfy Legacy Refund";

    [Test]
    procedure Import_NoQueueRow_BuildsStampedDraft()
    var
        ShopifyStore: Record "NPR Spfy Store";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        QueueRow: Record "NPR Spfy NC Return Queue";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] Importing a card-refunded return from a buffer, with no queue row anywhere, builds a stamped Return Order and reports it as built with the fields read from Shopify.
        // [GIVEN] A store with a posting-capable customer, item and location, and automatic posting switched off
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Post Returns Automatically" := false;
        ShopifyStore.Modify();

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '92801', '601', 2);

        // [GIVEN] A return of 2 units at gross 500 refunded 500 by card, answered by the mock
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2801', '92801', '#92801', Sku, '601', 2, 400, 100, 13, '71001', _ReturnLib.RefundTxnJson('1', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);

        // [GIVEN] A buffer naming the return, with no queue row
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2801', '92801');

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The buffer reports a built draft with the fields read from the detail
        _Assert.AreEqual(TempImportBuffer.Outcome::"Draft Built", TempImportBuffer.Outcome, 'The draft must be reported as built.');
        _Assert.IsTrue(TempImportBuffer."Detail Derived", 'The fields read from Shopify must be marked as derived.');
        _Assert.AreEqual('#92801', TempImportBuffer."Order No.", 'The order name comes from the detail.');

        // [THEN] The Return Order the buffer names carries the return id and the store code
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::"Return Order", TempImportBuffer."Sales Header Doc. No."), 'The buffer must name the Return Order.');
        _Assert.AreEqual('2801', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Return ID"), 'Return ID must be the return id.');
        _Assert.AreEqual(StoreCode, SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Store Code"), 'Store Code must be stamped.');

        // [THEN] Its payment lines pay out the refund
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.CalcSums(Amount);
        _Assert.AreEqual(500, PaymentLine.Amount, 'The payment lines must total the refund.');

        // [THEN] No queue row was written for the store
        QueueRow.SetRange("Shopify Store Code", StoreCode);
        _Assert.IsTrue(QueueRow.IsEmpty(), 'The import must not need or write a queue row.');
    end;

    [Test]
    procedure Import_CreditMemoAlreadyPosted_ReportsItWithoutShopifyCall()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose credit memo is already posted is reported as posted, naming the credit memo, without asking Shopify.
        // [GIVEN] A store and a posted credit memo stamped with the return
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertPostedCrMemoWithReturnIds('SCM-RI1', StoreCode, '2802');

        // [GIVEN] A buffer naming the return and a mock with no responses
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2802', '92802');

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The credit memo is reported and Shopify was not asked
        _Assert.AreEqual(TempImportBuffer.Outcome::"Already Posted", TempImportBuffer.Outcome, 'A posted credit memo means the return is done.');
        _Assert.AreEqual('SCM-RI1', TempImportBuffer."Posted Doc. No.", 'The buffer must name the credit memo.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A posted return costs no Shopify request.');
    end;

    [Test]
    procedure Import_RefundWhileSalesOrderOpen_WaitsWithoutShopifyCall()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        OpenSalesOrder: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A refund on an order still open in Business Central waits, naming the Sales Order, without asking Shopify, building anything or refreshing the fields read from Shopify.
        // [GIVEN] A store and an open Sales Order of the Shopify order
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.CreateOpenShopifyOrder(StoreCode, CustomerNo, Sku, '2803023', OpenSalesOrder);

        // [GIVEN] A buffer naming a refund on that order and a mock with no responses
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Refund, '2803923', '2803023');
        TempImportBuffer."Order No." := '#2803023';
        TempImportBuffer.Modify();

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The refund waits with a message naming the Sales Order and nothing derived from Shopify
        _Assert.AreEqual(TempImportBuffer.Outcome::Waiting, TempImportBuffer.Outcome, 'The refund waits for the order.');
        _Assert.IsTrue(StrPos(TempImportBuffer."Outcome Message", OpenSalesOrder."No.") > 0, 'The message must name the Sales Order: ' + TempImportBuffer."Outcome Message");
        _Assert.IsFalse(TempImportBuffer."Detail Derived", 'Nothing was read from Shopify, so nothing is derived.');

        // [THEN] Shopify was not asked and no Return Order exists
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A waiting refund costs no Shopify request.');
        _RefundLib.AssertNoReturnOrder(CustomerNo);

        // Cleanup: the library commits the order.
        OpenSalesOrder.Find();
        OpenSalesOrder.Delete(true);
        Commit();
    end;

    [Test]
    procedure Import_ReturnOfOrderNotInBusinessCentral_Waits()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return of an order Business Central has no Sales Order, invoice or shipment of waits, naming the order, and builds no Return Order.
        // [GIVEN] A store, and no document of order 92830 in Business Central
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A return of 2 units of that order refunded by card, and a buffer naming it
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2830', '92830', '#92830', Sku, '2830', 2, 400, 100, 25, '71001', _ReturnLib.RefundTxnJson('2830', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2830', '92830');

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The return waits with a message naming the order
        _Assert.AreEqual(TempImportBuffer.Outcome::Waiting, TempImportBuffer.Outcome, 'The return waits until the order is in Business Central.');
        _Assert.IsTrue(StrPos(TempImportBuffer."Outcome Message", '#92830') > 0, 'The message must name the order: ' + TempImportBuffer."Outcome Message");

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure Import_ReturnWhileSalesOrderStillToInvoice_Waits()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        OpenSalesOrder: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return of units Business Central has not invoiced yet, while the order's Sales Order still has them to post, waits naming the Sales Order and builds no Return Order.
        // [GIVEN] A store and an open Sales Order of order 92831, nothing of it invoiced
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _RefundLib.CreateOpenShopifyOrder(StoreCode, CustomerNo, Sku, '92831', OpenSalesOrder);

        // [GIVEN] A return of 2 units of line item 2831 of that order, refunded by card
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2831', '92831', '#92831', Sku, '2831', 2, 400, 100, 25, '71001', _ReturnLib.RefundTxnJson('2831', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2831', '92831');

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The return waits with a message naming the Sales Order
        _Assert.AreEqual(TempImportBuffer.Outcome::Waiting, TempImportBuffer.Outcome, 'The return waits until the order is invoiced.');
        _Assert.IsTrue(StrPos(TempImportBuffer."Outcome Message", OpenSalesOrder."No.") > 0, 'The message must name the Sales Order: ' + TempImportBuffer."Outcome Message");

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);

        // Cleanup: the library commits the order.
        OpenSalesOrder.Find();
        OpenSalesOrder.Delete(true);
        Commit();
    end;

    [Test]
    procedure Import_ReturnBeyondInvoicedUnits_FailsForManualHandling()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return of more units than Business Central invoiced, when the order has nothing left to invoice, fails asking for manual handling and builds no Return Order.
        // [GIVEN] A store and an invoice of 1 unit of line item 2832 of order 92832, with no Sales Order left
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '92832', '2832', 1);

        // [GIVEN] A return of 2 units of that line item, refunded by card
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2832', '92832', '#92832', Sku, '2832', 2, 400, 100, 25, '71001', _ReturnLib.RefundTxnJson('2832', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2832', '92832');

        // [WHEN] The import runs
        asserterror RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The error names the returned and the invoiced quantity and asks for manual handling
        _Assert.ExpectedError('invoiced only 1');
        _Assert.IsTrue(StrPos(GetLastErrorText(), 'manually') > 0, 'The error must ask for manual handling: ' + GetLastErrorText());

        // [THEN] No Return Order exists
        _RefundLib.AssertNoReturnOrder(CustomerNo);
    end;

    [Test]
    procedure Import_ReturnOfUnitsInvoicedFromShipments_Builds()
    var
        ShopifyStore: Record "NPR Spfy Store";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return of units invoiced from the order's posted shipment, with no stamped invoice and no Sales Order left, is built.
        // [GIVEN] A store that does not post returns automatically
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Post Returns Automatically" := false;
        ShopifyStore.Modify();

        // [GIVEN] A posted shipment of order 92833 with 2 units of line item 2833 shipped and invoiced
        _ReturnLib.InsertShipmentInvoicedOrderLine(StoreCode, '92833', '2833', 2);

        // [GIVEN] A return of those 2 units, refunded by card
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2833', '92833', '#92833', Sku, '2833', 2, 400, 100, 25, '71001', _ReturnLib.RefundTxnJson('2833', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2833', '92833');

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] A Return Order is built
        _Assert.AreEqual(TempImportBuffer.Outcome::"Draft Built", TempImportBuffer.Outcome, 'Units invoiced from the shipment can be returned: ' + TempImportBuffer."Outcome Message");
    end;

    [Test]
    procedure Import_ReturnWhoseRefundHasItsOwnDraft_FailsNamingTheDraft()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        RefundDraft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return whose refund already has a Return Order of its own, built when the refund was imported before Shopify linked it to the return, fails asking for manual handling and names that Return Order, instead of crediting the money a second time.
        // [GIVEN] A store and order 92844, invoiced in Business Central
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '92844', '2844', 2);

        // [GIVEN] An unposted Return Order stamped with refund 28449
        _ReturnLib.InsertReturnOrderStamped('RO-RI2844', StoreCode, "NPR Spfy ID Type"::"Refund ID", '28449', RefundDraft);

        // [GIVEN] Return 2844 of that order, whose refund in Shopify is 28449, and a buffer naming the return
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2844', '92844', '#92844', Sku, '2844', 2, 400, 100, 25, '71001', _ReturnLib.RefundTxnJson('2844', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()).Replace('"gid://shopify/Refund/1"', '"gid://shopify/Refund/28449"'));
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2844', '92844');

        // [WHEN] The import runs
        asserterror RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The error names the refund's own Return Order
        _Assert.ExpectedError('RO-RI2844');
    end;

    [Test]
    procedure Import_OwnDraftGiven_ReusesItWithoutRebuilding()
    var
        ShopifyStore: Record "NPR Spfy Store";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        ReturnOrder: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        DraftNo: Code[20];
        RequestsAfterBuild: Integer;
    begin
        // [SCENARIO] Importing again with the number of the draft an earlier import built reuses that draft without asking Shopify or building a second one.
        // [GIVEN] A store with automatic posting switched off and a return answered by the mock
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Post Returns Automatically" := false;
        ShopifyStore.Modify();
        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '92804', '601', 2);

        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2804', '92804', '#92804', Sku, '601', 2, 400, 100, 13, '71001', _ReturnLib.RefundTxnJson('1', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);

        // [GIVEN] A draft an earlier import built
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2804', '92804');
        RefundImport.Import(TempImportBuffer, SalesHeader);
        DraftNo := TempImportBuffer."Sales Header Doc. No.";
        RequestsAfterBuild := MockClient.RequestCount();

        // [GIVEN] A fresh buffer naming that draft
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2804', '92804');
        TempImportBuffer."Sales Header Doc. No." := DraftNo;
        TempImportBuffer.Modify();

        // [WHEN] The import runs again
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The draft is reused as it is
        _Assert.AreEqual(TempImportBuffer.Outcome::"Draft Reused", TempImportBuffer.Outcome, 'The given draft must be reused.');
        _Assert.AreEqual(DraftNo, TempImportBuffer."Sales Header Doc. No.", 'The buffer must keep naming the same draft.');

        // [THEN] No second Return Order exists and Shopify was not asked again
        ReturnOrder.SetRange("Document Type", ReturnOrder."Document Type"::"Return Order");
        ReturnOrder.SetRange("Sell-to Customer No.", CustomerNo);
        _Assert.AreEqual(1, ReturnOrder.Count(), 'Exactly one Return Order must exist.');
        _Assert.AreEqual(RequestsAfterBuild, MockClient.RequestCount(), 'Reusing the draft costs no Shopify request.');
    end;

    [Test]
    procedure Import_StampedDraftWithPendingRefund_WaitsWithoutRefreshingFields()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        StampedDraft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A stamped draft whose refund is still pending at Shopify makes the return wait without adopting the draft or refreshing the fields read from Shopify, although the detail was read.
        // [GIVEN] A store and a Return Order stamped with the return, built outside this import
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertReturnOrderWithReturnIds('RO-RI5', StoreCode, '2805', StampedDraft);

        // [GIVEN] A return refunded 100 by a transaction Shopify has not completed, answered by the mock
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2805', '92805', '#92805', Sku, '601', 1, 80, 20, 25, '71001', _ReturnLib.RefundTxnJson('1', 'shopify_payments', 100, _ReturnLib.Lcy(), '').Replace('"status":"SUCCESS"', '"status":"PENDING"'), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);

        // [GIVEN] A buffer naming the return with the name and order number the caller already holds
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2805', '92805');
        TempImportBuffer."Source Doc. Name" := 'NAME BEFORE';
        TempImportBuffer."Order No." := 'ORDER BEFORE';
        TempImportBuffer.Modify();

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The return waits after reading the detail
        _Assert.AreEqual(TempImportBuffer.Outcome::Waiting, TempImportBuffer.Outcome, 'A pending refund makes the return wait.');
        _Assert.IsTrue(MockClient.RequestCount() > 0, 'The stamped draft is checked against the detail, so Shopify is asked.');

        // [THEN] Nothing read from Shopify is handed back and the draft is not adopted
        _Assert.IsFalse(TempImportBuffer."Detail Derived", 'A waiting adoption refreshes no fields.');
        _Assert.AreEqual('NAME BEFORE', TempImportBuffer."Source Doc. Name", 'The name must stay as the caller had it.');
        _Assert.AreEqual('ORDER BEFORE', TempImportBuffer."Order No.", 'The order number must stay as the caller had it.');
        _Assert.AreEqual('', TempImportBuffer."Sales Header Doc. No.", 'A waiting return adopts no draft.');
    end;

    [Test]
    procedure Import_UnknownStore_LeavesNoStaleOutcome()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        RefundImport: Codeunit "NPR Spfy Refund Import";
    begin
        // [SCENARIO] An import that fails for an unknown store leaves the buffer with a blank outcome, not the one the caller set before.
        // [GIVEN] A buffer naming a store that does not exist, with Outcome left at Waiting by the caller
        InitBuffer(TempImportBuffer, 'NOSTORE', TempImportBuffer."Source Doc. Type"::Return, '2899', '92899');
        TempImportBuffer.Outcome := TempImportBuffer.Outcome::Waiting;

        // [WHEN] The import runs
        asserterror RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The outcome is blank
        _Assert.AreEqual(TempImportBuffer.Outcome::" ", TempImportBuffer.Outcome, 'A failed import must not leave a stale outcome.');
    end;

    [Test]
    procedure Import_Return_StampsReturnId()
    var
        ShopifyStore: Record "NPR Spfy Store";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The Return Order built for a Shopify return carries the return id under its own Return ID type, not as the Entry ID an order's id uses.
        // [GIVEN] A store with automatic posting switched off
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Post Returns Automatically" := false;
        ShopifyStore.Modify();

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '92806', '601', 2);

        // [GIVEN] A return of 2 units refunded 500 by card, answered by the mock, and a buffer naming it
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2806', '92806', '#92806', Sku, '601', 2, 400, 100, 13, '71001', _ReturnLib.RefundTxnJson('1', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2806', '92806');

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The Return Order carries the return id as its Return ID and no Entry ID
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::"Return Order", TempImportBuffer."Sales Header Doc. No."), 'The buffer must name the Return Order.');
        _Assert.AreEqual('2806', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Return ID"), 'Return ID must be the return id.');
        _Assert.AreEqual(0, CountStamps(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'A return must not carry an Entry ID.');
    end;

    [Test]
    procedure Upgrade_RetypeReturnStamps_RetypesLegacyAndEcomReturns()
    var
        SalesHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        ReturnReceiptHeader: Record "Return Receipt Header";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade re-types the Entry ID stamps of Shopify returns to Return ID and keeps their store: a Return Order and a return receipt whose return has a settlement row, and a credit memo posted from a Return Order whose return has an Ecommerce return document.
        // [GIVEN] A store
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A Return Order stamped Entry ID 2811, with a settlement row for return 2811
        RemoveReturnEvidence(StoreCode, '2811');
        _ReturnLib.InsertReturnOrderStamped('RO-RI2811', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2811', SalesHeader);
        InsertReturnSettlement(StoreCode, '2811', 'RO-RI2811');

        // [GIVEN] A credit memo posted from Return Order RO-RI2812, stamped Entry ID 2812, with an Ecommerce return document 2812
        RemoveReturnEvidence(StoreCode, '2812');
        _ReturnLib.InsertPostedCrMemoStamped('SCM-RI2812', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2812');
        SetCrMemoReturnOrderNo('SCM-RI2812', 'RO-RI2812');
        InsertEcomReturnHeader('2812');

        // [GIVEN] A return receipt stamped Entry ID 2813, with a settlement row for return 2813
        RemoveReturnEvidence(StoreCode, '2813');
        _ReturnLib.InsertPostedReceiptStamped('RR-RI2813', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2813', 'RO-RI2813');
        InsertReturnSettlement(StoreCode, '2813', 'RO-RI2813');

        // [WHEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [THEN] The Return Order carries Return ID 2811, no Entry ID and its store
        AssertRetyped(SalesHeader.RecordId(), '2811', StoreCode);
        // [THEN] The credit memo carries Return ID 2812, no Entry ID and its store
        SalesCrMemoHeader.Get('SCM-RI2812');
        AssertRetyped(SalesCrMemoHeader.RecordId(), '2812', StoreCode);
        // [THEN] The return receipt carries Return ID 2813, no Entry ID and its store
        ReturnReceiptHeader.Get('RR-RI2813');
        AssertRetyped(ReturnReceiptHeader.RecordId(), '2813', StoreCode);
    end;

    [Test]
    procedure Upgrade_RetypeReturnStamps_LeavesOrderStampsAlone()
    var
        SalesHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade keeps the Entry ID of a document it cannot tell is a Shopify return: a credit memo not posted from a Return Order, even when a return has the same id, and a Return Order whose id no settlement row or Ecommerce return document names.
        // [GIVEN] A store
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A credit memo with no Return Order No., stamped Entry ID 2814, while a settlement row names a return 2814
        RemoveReturnEvidence(StoreCode, '2814');
        _ReturnLib.InsertPostedCrMemoStamped('SCM-RI2814', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2814');
        SetCrMemoReturnOrderNo('SCM-RI2814', '');
        InsertReturnSettlement(StoreCode, '2814', 'RO-RI2814');

        // [GIVEN] A Return Order stamped Entry ID 2815, with neither a settlement row nor an Ecommerce return document for 2815
        RemoveReturnEvidence(StoreCode, '2815');
        _ReturnLib.InsertReturnOrderStamped('RO-RI2815', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2815', SalesHeader);

        // [WHEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [THEN] The credit memo keeps its Entry ID and gets no Return ID
        SalesCrMemoHeader.Get('SCM-RI2814');
        _Assert.AreEqual('2814', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesCrMemoHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'A credit memo not posted from a Return Order must keep its Entry ID.');
        _Assert.AreEqual('', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesCrMemoHeader.RecordId(), "NPR Spfy ID Type"::"Return ID"), 'A credit memo not posted from a Return Order must not get a Return ID.');
        // [THEN] The Return Order keeps its Entry ID and gets no Return ID
        _Assert.AreEqual('2815', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'A Return Order not known as a Shopify return must keep its Entry ID.');
        _Assert.AreEqual('', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Return ID"), 'A Return Order not known as a Shopify return must not get a Return ID.');
    end;

    [Test]
    procedure Upgrade_RetypeReturnStamps_AcceptsLegacyReturnQueueRowAsEvidence()
    var
        SalesHeader: Record "Sales Header";
        QueueRow: Record "NPR Spfy NC Return Queue";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade re-types the Entry ID stamp of a Return Order whose only evidence is a legacy return queue row for that id and store, with no settlement row and no Ecommerce return document.
        // [GIVEN] A store
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A Return Order stamped Entry ID 2818, and a queue row of source Return for 2818 as its only evidence
        RemoveReturnEvidence(StoreCode, '2818');
        _ReturnLib.InsertReturnOrderStamped('RO-RI2818', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2818', SalesHeader);
        _ReturnLib.InsertQueueRow(StoreCode, '2818', '92818', QueueRow);

        // [WHEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [THEN] The Return Order carries Return ID 2818, no Entry ID and its store
        AssertRetyped(SalesHeader.RecordId(), '2818', StoreCode);

        // Cleanup
        RemoveReturnEvidence(StoreCode, '2818');
    end;

    [Test]
    procedure Upgrade_RetypeReturnStamps_AcceptsReturnEventLogEntryAsEvidence()
    var
        SalesHeader: Record "Sales Header";
        ReturnEntry: Record "NPR Spfy Event Log Entry";
        ImportLib: Codeunit "NPR Library Spfy Import";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade re-types the Entry ID stamp of a Return Order the Ecommerce path built whose Ecommerce document was deleted since, because its Return Order event log entry is still there.
        // [GIVEN] A store
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A Return Order stamped Entry ID 2823, and a Processed Return Order event log entry of return 2823 as its only evidence
        RemoveReturnEvidence(StoreCode, '2823');
        _ReturnLib.InsertReturnOrderStamped('RO-RI2823', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2823', SalesHeader);
        ImportLib.InsertOrderLogEntry(ReturnEntry, StoreCode, '2823', ReturnEntry."Document Type"::"Return Order", ReturnEntry."Document Status"::Closed, CurrentDateTime());
        ReturnEntry."Processing Status" := ReturnEntry."Processing Status"::Processed;
        ReturnEntry.Modify();

        // [WHEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [THEN] The Return Order carries Return ID 2823, no Entry ID and its store
        AssertRetyped(SalesHeader.RecordId(), '2823', StoreCode);

        // Cleanup
        RemoveReturnEvidence(StoreCode, '2823');
    end;

    [Test]
    procedure Upgrade_RetypeReturnStamps_DropsEntryIdRepeatingTheReturnId()
    var
        SalesHeader: Record "Sales Header";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade keeps the single Return ID of a Return Order that already carries one and drops its Entry ID when that repeats the same id.
        // [GIVEN] A store
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A Return Order carrying Return ID 2819 and a duplicate Entry ID 2819, with a settlement row for return 2819
        RemoveReturnEvidence(StoreCode, '2819');
        _ReturnLib.InsertReturnOrderStamped('RO-RI2819', StoreCode, "NPR Spfy ID Type"::"Return ID", '2819', SalesHeader);
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", '2819', false);
        InsertReturnSettlement(StoreCode, '2819', 'RO-RI2819');

        // [WHEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [THEN] The Return Order carries Return ID 2819, no Entry ID and its store
        AssertRetyped(SalesHeader.RecordId(), '2819', StoreCode);
        // [THEN] Exactly one Return ID stamp remains
        _Assert.AreEqual(1, CountStamps(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Return ID"), 'The Return Order must carry exactly one Return ID stamp.');
    end;

    [Test]
    procedure Upgrade_RetypeReturnStamps_KeepsEntryIdDifferingFromTheReturnId()
    var
        SalesHeader: Record "Sales Header";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] The upgrade leaves both stamps of a Return Order whose existing Return ID differs from its Entry ID: it neither overwrites the Return ID nor deletes the Entry ID.
        // [GIVEN] A store
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);

        // [GIVEN] A Return Order carrying Return ID 2820 and Entry ID 2821, with a settlement row for return 2821
        RemoveReturnEvidence(StoreCode, '2820');
        RemoveReturnEvidence(StoreCode, '2821');
        _ReturnLib.InsertReturnOrderStamped('RO-RI2820', StoreCode, "NPR Spfy ID Type"::"Return ID", '2820', SalesHeader);
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", '2821', false);
        InsertReturnSettlement(StoreCode, '2821', 'RO-RI2820');

        // [WHEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [THEN] The Return ID is still 2820
        _Assert.AreEqual('2820', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Return ID"), 'The existing Return ID must not be overwritten.');
        // [THEN] The Entry ID is still 2821
        _Assert.AreEqual('2821', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'An Entry ID that differs from the Return ID must stay.');
    end;

    [Test]
    procedure PublicGetAssignedShopifyID_EntryIdOfReturnDocument_GivesItsReturnId()
    var
        SalesHeader: Record "Sales Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        ReturnReceiptHeader: Record "Return Receipt Header";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        ReturnOrderEntryId: Text[30];
        ReceiptEntryId: Text[30];
        CrMemoEntryId: Text[30];
    begin
        // [SCENARIO] An extension that reads a return document's Shopify id as Entry ID through the public codeunit gets the return id, as it did before returns had their own type, while no Entry ID is stored on the documents.
        // [GIVEN] A Return Order, a return receipt and a credit memo stamped with return 2840 as Return ID only
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertReturnOrderStamped('RO-RI2840', StoreCode, "NPR Spfy ID Type"::"Return ID", '2840', SalesHeader);
        _ReturnLib.InsertPostedReceiptStamped('SRR-RI2840', StoreCode, "NPR Spfy ID Type"::"Return ID", '2840', 'RO-RI2840');
        _ReturnLib.InsertPostedCrMemoStamped('SCM-RI2840', StoreCode, "NPR Spfy ID Type"::"Return ID", '2840');
        ReturnReceiptHeader.Get('SRR-RI2840');
        SalesCrMemoHeader.Get('SCM-RI2840');

        // [WHEN] Their Entry ID is read through the public codeunit
        ReturnOrderEntryId := SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID");
        ReceiptEntryId := SpfyAssignedIDMgt.GetAssignedShopifyID(ReturnReceiptHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID");
        CrMemoEntryId := SpfyAssignedIDMgt.GetAssignedShopifyID(SalesCrMemoHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID");

        // [THEN] Each gives the return id
        _Assert.AreEqual('2840', ReturnOrderEntryId, 'The Return Order must give its return id as Entry ID.');
        _Assert.AreEqual('2840', ReceiptEntryId, 'The return receipt must give its return id as Entry ID.');
        _Assert.AreEqual('2840', CrMemoEntryId, 'The credit memo must give its return id as Entry ID.');

        // [THEN] No Entry ID is stored on the documents
        _Assert.AreEqual(0, CountStamps(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'The Return Order must store no Entry ID.');
    end;

    [Test]
    procedure PublicGetAssignedShopifyID_ReturnOrderWithItsOwnEntryId_KeepsIt()
    var
        SalesHeader: Record "Sales Header";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        EntryId: Text[30];
    begin
        // [SCENARIO] A Return Order that carries an Entry ID of its own besides a Return ID gives that Entry ID through the public codeunit, not the return id.
        // [GIVEN] A Return Order stamped with Return ID 2841 and Entry ID 92841
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertReturnOrderStamped('RO-RI2841', StoreCode, "NPR Spfy ID Type"::"Return ID", '2841', SalesHeader);
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", '92841', false);

        // [WHEN] Its Entry ID is read through the public codeunit
        EntryId := SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID");

        // [THEN] It is its own Entry ID
        _Assert.AreEqual('92841', EntryId, 'A stored Entry ID must win over the fallback.');
    end;

    [Test]
    procedure PublicFilterWhereUsedInTable_ByEntryId_FindsReturnOrderByItsReturnId()
    var
        SalesHeader: Record "Sales Header";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] An extension that looks a Return Order up by Entry ID in the Sales Header table through the public codeunit finds it by its Return ID, as before returns had their own type.
        // [GIVEN] A Return Order stamped with return 2842 as Return ID only
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertReturnOrderStamped('RO-RI2842', StoreCode, "NPR Spfy ID Type"::"Return ID", '2842', SalesHeader);

        // [WHEN] Entry ID 2842 is looked up in the Sales Header table through the public codeunit
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Header", "NPR Spfy ID Type"::"Entry ID", '2842', ShopifyAssignedID);

        // [THEN] The Return Order is found
        _Assert.IsTrue(ShopifyAssignedID.FindFirst(), 'The Return Order must be found by Entry ID.');
        _Assert.AreEqual(Format(SalesHeader.RecordId()), Format(ShopifyAssignedID."BC Record ID"), 'The lookup must find the Return Order.');
    end;

    [Test]
    procedure PublicFilterWhereUsed_ByEntryId_FindsReturnDocumentsByTheirReturnId()
    var
        SalesHeader: Record "Sales Header";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        AppShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        SpfyAssignedIDMgtImpl: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A lookup by Entry ID in every table through the public codeunit finds the return documents stamped with that id as Return ID, while the app's own lookup finds none.
        // [GIVEN] A Return Order and a credit memo stamped with return 2843 as Return ID only
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.InsertReturnOrderStamped('RO-RI2843', StoreCode, "NPR Spfy ID Type"::"Return ID", '2843', SalesHeader);
        _ReturnLib.InsertPostedCrMemoStamped('SCM-RI2843', StoreCode, "NPR Spfy ID Type"::"Return ID", '2843');

        // [WHEN] Entry ID 2843 is looked up in every table, through the public codeunit and through the app's own one
        SpfyAssignedIDMgt.FilterWhereUsed("NPR Spfy ID Type"::"Entry ID", '2843', false, ShopifyAssignedID);
        SpfyAssignedIDMgtImpl.FilterWhereUsed("NPR Spfy ID Type"::"Entry ID", '2843', false, AppShopifyAssignedID);

        // [THEN] The public lookup finds both documents
        _Assert.AreEqual(2, ShopifyAssignedID.Count(), 'Both return documents must be found by Entry ID.');
        // [THEN] The app's own lookup finds neither
        _Assert.IsTrue(AppShopifyAssignedID.IsEmpty(), 'The app must not find a return document by Entry ID.');
    end;

    [Test]
    procedure Import_LegacyEntryIdReturnDraft_IsRecognisedAfterUpgrade()
    var
        SalesHeader: Record "Sales Header";
        FoundDraft: Record "Sales Header";
        SpfyAppUpgrade: Codeunit "NPR Spfy App Upgrade";
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        SourceDocType: Enum "NPR Spfy Legacy Return Source";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A Return Order an earlier build stamped with the return id as its Entry ID is still found as the return's draft once the upgrade has re-typed it.
        // [GIVEN] A store and a Return Order stamped Entry ID 2816, with the settlement row the builder writes for return 2816
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        RemoveReturnEvidence(StoreCode, '2816');
        _ReturnLib.InsertReturnOrderStamped('RO-RI2816', StoreCode, "NPR Spfy ID Type"::"Entry ID", '2816', SalesHeader);
        InsertReturnSettlement(StoreCode, '2816', 'RO-RI2816');

        // [WHEN] The upgrade re-types the return stamps
        SpfyAppUpgrade.RetypeReturnStamps();

        // [THEN] The draft is found by the return id
        _Assert.IsTrue(SpfyRefundMgt.FindDraftForReturn(StoreCode, SourceDocType::Return, '2816', FoundDraft), 'The re-typed draft must be found as the return''s.');
        _Assert.AreEqual(SalesHeader."No.", FoundDraft."No.", 'The draft found must be the re-typed Return Order.');
    end;

    [Test]
    procedure Posting_ReturnWithoutSettlement_SchedulesNoFulfillmentForTheReturnId()
    var
        ShopifyStore: Record "NPR Spfy Store";
        QueueRow: Record "NPR Spfy NC Return Queue";
        SalesHeader: Record "Sales Header";
        ReturnReceiptHeader: Record "Return Receipt Header";
        NcTask: Record "NPR Nc Task";
        SpfyTask: Record "NPR Spfy Task";
        SalesPost: Codeunit "Sales-Post";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
        Succeeded: Boolean;
    begin
        // [SCENARIO] Posting a Shopify return's Return Order that no settlement row covers schedules no order fulfillment for its return receipt, since its return id is no order id.
        // [GIVEN] A store that sends order fulfillments, and a Return Order built for return 2817 whose queue row and settlement row are gone
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Send Order Fulfillments" := true;
        ShopifyStore.Modify();
        _ReturnLib.InsertQueueRow(StoreCode, '2817', '92817', QueueRow);

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '92817', '2817', 2);

        _ReturnLib.BuildUnlinkedDraft(QueueRow, _ReturnLib.ReturnDetailResponse('2817', '92817', '#92817', Sku, '2817', 2, 400, 100, 25, '71001', _ReturnLib.RefundTxnJson('2817', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()), SalesHeader);
        QueueRow.Delete(false);
        _ReturnLib.DeleteSettlement(StoreCode, '2817');
        SalesHeader.Find();
        SalesHeader.Receive := true;
        SalesHeader.Invoice := true;
        Commit();

        // [WHEN] The Return Order is posted
        Succeeded := SalesPost.Run(SalesHeader);

        // Cleanup: switch fulfillments off again before asserting, since the posting committed.
        ShopifyStore.Find();
        ShopifyStore."Send Order Fulfillments" := false;
        ShopifyStore.Modify();
        Commit();

        // [THEN] The posting succeeded and a return receipt exists
        _Assert.IsTrue(Succeeded, 'The posting must succeed: ' + GetLastErrorText());
        ReturnReceiptHeader.SetRange("Return Order No.", SalesHeader."No.");
        _Assert.IsTrue(ReturnReceiptHeader.FindFirst(), 'Posting must create a return receipt.');

        // [THEN] Neither task list holds a fulfillment task for the receipt
        NcTask.SetRange("Table No.", Database::"Return Receipt Header");
        NcTask.SetRange("Record ID", ReturnReceiptHeader.RecordId());
        SpfyTask.SetRange("Table No.", Database::"Return Receipt Header");
        SpfyTask.SetRange("Record ID", ReturnReceiptHeader.RecordId());
        _Assert.IsTrue(NcTask.IsEmpty() and SpfyTask.IsEmpty(), 'A return id must not be sent as the order of a fulfillment.');
    end;

    [Test]
    procedure Import_CallerVariableHoldsAnOldDraftNumber_NewDraftTakesItsOwnNumber()
    var
        ShopifyStore: Record "NPR Spfy Store";
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        StaleDraft: Record "Sales Header";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A caller that reuses its Sales Header variable, still holding the number of a draft posted and deleted earlier, gets a new draft numbered by the number series.
        // [GIVEN] A store with automatic posting switched off
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        _ReturnLib.GetStore(StoreCode, ShopifyStore);
        ShopifyStore."Post Returns Automatically" := false;
        ShopifyStore.Modify();

        // [GIVEN] Business Central invoiced the units the return sends back
        _ReturnLib.InsertInvoicedOrderLine(StoreCode, '92822', '602', 2);

        // [GIVEN] A return of 2 units refunded 500 by card, answered by the mock
        MockClient.AddResponse('GetReturn', _ReturnLib.ReturnDetailResponse('2822', '92822', '#92822', Sku, '602', 2, 400, 100, 13, '71001', _ReturnLib.RefundTxnJson('1', 'shopify_payments', 500, _ReturnLib.Lcy(), ''), _ReturnLib.Lcy()));
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2822', '92822');

        // [GIVEN] The caller's Sales Header variable still holds Return Order RO-RI2822OLD, which no longer exists
        SalesHeader."Document Type" := SalesHeader."Document Type"::"Return Order";
        SalesHeader."No." := 'RO-RI2822OLD';

        // [WHEN] The import runs with that variable
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] A draft is built under a new number, not under the old one
        _Assert.AreEqual(TempImportBuffer.Outcome::"Draft Built", TempImportBuffer.Outcome, 'The draft must be built.');
        _Assert.AreNotEqual('RO-RI2822OLD', TempImportBuffer."Sales Header Doc. No.", 'The draft must not take the number left in the caller''s variable.');
        _Assert.IsFalse(StaleDraft.Get(StaleDraft."Document Type"::"Return Order", 'RO-RI2822OLD'), 'No Return Order may be created under the old number.');
    end;

    [Test]
    procedure Import_ReturnCreditedByHandInTheEventLog_NothingToCreditWithoutShopifyCall()
    var
        TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary;
        SalesHeader: Record "Sales Header";
        ReturnEntry: Record "NPR Spfy Event Log Entry";
        ImportLib: Codeunit "NPR Library Spfy Import";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        RefundImport: Codeunit "NPR Spfy Refund Import";
        StoreCode: Code[20];
        Sku: Code[20];
        CustomerNo: Code[20];
        LocationCode: Code[10];
    begin
        // [SCENARIO] A return marked as credited by hand in the Shopify event log is not credited when the legacy import reaches it after the Ecommerce feature is switched off.
        // [GIVEN] A store and a Return Order event log entry of return 2824 marked as credited by hand
        _ReturnLib.SetupLegacyReturnStore(StoreCode, Sku, CustomerNo, LocationCode);
        RemoveReturnEvidence(StoreCode, '2824');
        ImportLib.InsertOrderLogEntry(ReturnEntry, StoreCode, '2824', ReturnEntry."Document Type"::"Return Order", ReturnEntry."Document Status"::Closed, CurrentDateTime());
        ReturnEntry."Processing Status" := ReturnEntry."Processing Status"::"Nothing to Credit";
        ReturnEntry."Review Status" := ReturnEntry."Review Status"::"Credited by Hand";
        ReturnEntry.Modify();

        // [GIVEN] A buffer naming the return, and a mock with no responses
        RefundImport.SetGraphQLClient(MockClient);
        InitBuffer(TempImportBuffer, StoreCode, TempImportBuffer."Source Doc. Type"::Return, '2824', '92824');

        // [WHEN] The import runs
        RefundImport.Import(TempImportBuffer, SalesHeader);

        // [THEN] The return has nothing to credit, the note says it was credited by hand, and Shopify was not asked
        _Assert.AreEqual(TempImportBuffer.Outcome::"Nothing to Credit", TempImportBuffer.Outcome, 'A return credited by hand must not be credited again.');
        _Assert.IsTrue(StrPos(TempImportBuffer."Outcome Message", 'marked as credited by hand') > 0, 'The note must say the return was credited by hand: ' + TempImportBuffer."Outcome Message");
        _Assert.AreEqual(0, MockClient.RequestCount(), 'A return closed by hand needs no Shopify request.');

        // Cleanup
        RemoveReturnEvidence(StoreCode, '2824');
    end;

    local procedure AssertRetyped(DocumentRecordId: RecordId; ReturnId: Text[30]; StoreCode: Code[20])
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        ReturnIdMsg: Label '%1 must carry the return id as its Return ID.', Locked = true;
        NoEntryIdMsg: Label '%1 must carry no Entry ID.', Locked = true;
        StoreKeptMsg: Label '%1 must keep its store.', Locked = true;
    begin
        _Assert.AreEqual(ReturnId, SpfyAssignedIDMgt.GetAssignedShopifyID(DocumentRecordId, "NPR Spfy ID Type"::"Return ID"), StrSubstNo(ReturnIdMsg, DocumentRecordId));
        _Assert.AreEqual(0, CountStamps(DocumentRecordId, "NPR Spfy ID Type"::"Entry ID"), StrSubstNo(NoEntryIdMsg, DocumentRecordId));
        _Assert.AreEqual(StoreCode, SpfyAssignedIDMgt.GetAssignedShopifyID(DocumentRecordId, "NPR Spfy ID Type"::"Store Code"), StrSubstNo(StoreKeptMsg, DocumentRecordId));
    end;

    local procedure CountStamps(DocumentRecordId: RecordId; IdType: Enum "NPR Spfy ID Type"): Integer
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
    begin
        ShopifyAssignedID.SetRange("Table No.", DocumentRecordId.TableNo());
        ShopifyAssignedID.SetRange("BC Record ID", DocumentRecordId);
        ShopifyAssignedID.SetRange("Shopify ID Type", IdType);
        exit(ShopifyAssignedID.Count());
    end;

    local procedure InsertReturnSettlement(StoreCode: Code[20]; ReturnId: Text[30]; ReturnOrderNo: Code[20])
    var
        Settlement: Record "NPR Spfy Refund Settlement";
    begin
        Settlement.Init();
        Settlement."Shopify Store Code" := StoreCode;
        Settlement."Source Doc. Type" := Settlement."Source Doc. Type"::Return;
        Settlement."Shopify Id" := ReturnId;
        Settlement."Return Order No." := ReturnOrderNo;
        Settlement.Insert();
    end;

    local procedure InsertEcomReturnHeader(ExternalNo: Code[20])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader.Init();
        EcomSalesHeader."Entry No." := 0;
        EcomSalesHeader."External No." := ExternalNo;
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::"Return Order";
        EcomSalesHeader.Insert();
    end;

    local procedure SetCrMemoReturnOrderNo(CrMemoNo: Code[20]; ReturnOrderNo: Code[20])
    var
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
    begin
        SalesCrMemoHeader.Get(CrMemoNo);
        SalesCrMemoHeader."Return Order No." := ReturnOrderNo;
        SalesCrMemoHeader.Modify();
    end;

    /// <summary>
    /// Removes what an earlier run may have left that names the id as a return's: the store's settlement and queue rows, its Return Order event log entries, and Ecommerce return documents.
    /// </summary>
    local procedure RemoveReturnEvidence(StoreCode: Code[20]; ReturnId: Text[30])
    var
        Settlement: Record "NPR Spfy Refund Settlement";
        QueueRow: Record "NPR Spfy NC Return Queue";
        ReturnEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        Settlement.SetRange("Shopify Store Code", StoreCode);
        Settlement.SetRange("Shopify Id", ReturnId);
        Settlement.DeleteAll();
        QueueRow.SetRange("Shopify Store Code", StoreCode);
        QueueRow.SetRange("Source Doc. ID", ReturnId);
        QueueRow.DeleteAll();
        ReturnEntry.SetRange("Store Code", StoreCode);
        ReturnEntry.SetRange("Document Type", ReturnEntry."Document Type"::"Return Order");
        ReturnEntry.SetRange("Shopify ID", ReturnId);
        ReturnEntry.DeleteAll();
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::"Return Order");
        EcomSalesHeader.SetRange("External No.", ReturnId);
        EcomSalesHeader.DeleteAll();
    end;

    local procedure InitBuffer(var TempImportBuffer: Record "NPR Spfy Refund Import Buffer" temporary; StoreCode: Code[20]; SourceDocType: Enum "NPR Spfy Legacy Return Source"; ShopifyId: Text[30]; OrderId: Text[30])
    begin
        TempImportBuffer.Reset();
        TempImportBuffer.DeleteAll();
        TempImportBuffer.Init();
        TempImportBuffer."Shopify Store Code" := StoreCode;
        TempImportBuffer."Source Doc. Type" := SourceDocType;
        TempImportBuffer."Source Doc. ID" := ShopifyId;
        TempImportBuffer."Order Id" := OrderId;
        TempImportBuffer.Insert();
    end;
}
