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
        _Assert.AreEqual('2801', SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'Entry ID must be the return id.');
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
