codeunit 85576 "NPR Spfy Ord Amt Billing Tests"
{
    // [FEATURE] Shopify order amount billing events
    // A Shopify payment line is billed once in presentment and once in shop currency, under event ids stored on the line.
    // They are registered when the capture is confirmed and again when the line is posted; the stored ids make the second call a no-op.
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _LibBilling: Codeunit "NPR Library - Spfy Billing";
        _LibInventory: Codeunit "Library - Inventory";
        _LibSales: Codeunit "Library - Sales";
        _CardGLAccountNo: Code[20];
        _EcomStoreCode: Code[20];
        _EcomItemNo: Code[20];
        _EcomCustomerNo: Code[20];
        _TransactionNo: Integer;
        _OrderNo: Integer;
        _Initialized: Boolean;
        _EcomOrdersInitialized: Boolean;

    [Test]
    procedure CapturedLinePostedInFull_PostingQueuesNoSecondAmountEvent()
    var
        SalesHeader: Record "Sales Header";
        OrderPaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
        InvoiceNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] Posting an order whose Shopify payment was billed at capture copies the line onto the invoice with the stored event ids, so posting bills nothing more.
        Initialize();

        // [GIVEN] A sales order paid by a Shopify card line, captured and billed in both currencies
        CreateOrder(SalesHeader, 300, 0);
        AddShopifyCardLine(SalesHeader, OrderPaymentLine);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();
        ConfirmCapture(OrderPaymentLine);
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'The confirmed capture must queue one amount event in each currency.');

        // [WHEN] The order is shipped and invoiced
        InvoiceNo := _LibSales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] The posted invoice line keeps both event ids from the capture
        FindInvoicePaymentLine(InvoiceNo, InvoicePaymentLine);
        _Assert.IsTrue(InvoicePaymentLine.Posted, 'The payment line must be posted with the invoice.');
        _Assert.AreEqual(OrderPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The invoice line must keep the presentment currency event id stored at capture.');
        _Assert.AreEqual(OrderPaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", InvoicePaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'The invoice line must keep the shop currency event id stored at capture.');
        // [THEN] Posting queued no further amount event
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'Posting a payment already billed at capture must not bill it again.');
    end;

    [Test]
    procedure CapturedLineInvoicedInTwoParts_NeitherInvoiceQueuesAnAmountEvent()
    var
        SalesHeader: Record "Sales Header";
        OrderPaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A Shopify payment billed at capture and split over two partial invoices is billed once in total, not once per invoice.
        Initialize();

        // [GIVEN] A sales order of two lines paid by one Shopify card line, captured and billed in both currencies
        CreateOrder(SalesHeader, 100, 200);
        OrderNo := SalesHeader."No.";
        AddShopifyCardLine(SalesHeader, OrderPaymentLine);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();
        ConfirmCapture(OrderPaymentLine);
        // [GIVEN] The first line has been invoiced, which splits the card line
        SetLineToPost(SalesHeader, 1);
        FirstInvoiceNo := _LibSales.PostSalesDocument(SalesHeader, true, true);
        SalesHeader.Get(SalesHeader."Document Type"::Order, OrderNo);
        SetLineToPost(SalesHeader, 2);

        // [WHEN] The rest of the order is invoiced
        SecondInvoiceNo := _LibSales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] Both invoice lines carry the presentment currency event id stored at capture
        FindInvoicePaymentLine(FirstInvoiceNo, InvoicePaymentLine);
        _Assert.AreEqual(OrderPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The first invoice line must keep the event id stored at capture.');
        FindInvoicePaymentLine(SecondInvoiceNo, InvoicePaymentLine);
        _Assert.AreEqual(OrderPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The second invoice line must keep the event id stored at capture.');
        // [THEN] Only the two events of the capture are queued
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A payment split over two invoices must be billed once, at capture.');
    end;

    [Test]
    procedure UncapturedLinePosted_PostingQueuesEachAmountEventOnce()
    var
        SalesHeader: Record "Sales Header";
        OrderPaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        InvoiceNo: Code[20];
        StartEntryNo: BigInteger;
        ShopifyOrderId: Text[30];
    begin
        // [SCENARIO] A Shopify payment line posted before any capture was confirmed is still billed at posting, once in each currency, each event with its own amount and currency.
        Initialize();

        // [GIVEN] A sales order of a Shopify order, paid by a Shopify card line that has not been captured, worth 400 in the EUR shop currency
        CreateOrder(SalesHeader, 300, 0);
        ShopifyOrderId := '171000000004';
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyOrderId, false);
        AddShopifyCardLine(SalesHeader, OrderPaymentLine);
        OrderPaymentLine."Amount (Store Currency)" := 400;
        OrderPaymentLine."Requested Amt. (Store Curr.)" := 400;
        OrderPaymentLine."Store Currency Code" := 'EUR';
        OrderPaymentLine.Modify();
        _Assert.AreNotEqual('EUR', OrderPaymentLine.TransactionCurrencyCode(false), 'Precondition: the presentment and the shop currency must differ, or the currency of each event cannot be told apart.');
        _Assert.AreNotEqual(400, OrderPaymentLine.Amount, 'Precondition: the presentment and the shop currency amounts must differ, or the amount of each event cannot be told apart.');
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The order is shipped and invoiced
        InvoiceNo := _LibSales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] The posted invoice line is billed in both currencies under the ids stored on it, each event for its own amount
        FindInvoicePaymentLine(InvoiceNo, InvoicePaymentLine);
        _LibBilling.AssertSingleAmountQueueEntry(InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT, OrderPaymentLine.Amount);
        _LibBilling.AssertSingleAmountQueueEntry(InvoicePaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP, 400);
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'Posting must bill an uncaptured payment exactly once in each currency.');
        // [THEN] Each event names its own currency: the document's for the presentment event, the shop's for the shop currency event
        _Assert.AreEqual(OrderPaymentLine.TransactionCurrencyCode(false), _LibBilling.AmountQueueEntryMetadata(InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'currency'), 'The presentment currency event must carry the currency of the document.');
        _Assert.AreEqual('EUR', _LibBilling.AmountQueueEntryMetadata(InvoicePaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'currency'), 'The shop currency event must carry the shop currency.');
        // [THEN] Both events carry the order id that posting copied to the invoice, and are marked as billed on posting and not as a voucher
        AssertAmountEventMetadata(InvoicePaymentLine, ShopifyOrderId, TransactionId(), 'posting', false);
    end;

    [Test]
    procedure PostedLineCaptureConfirmedLater_IsNotBilledAgain()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        EventBillingClient: Codeunit "NPR Event Billing Client";
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A line posted before its capture was confirmed was billed at posting, so confirming its capture later bills nothing, also when an older version billed it without storing the presentment event id.
        Initialize();

        // [GIVEN] A posted Shopify invoice payment line of 500, worth 400 in shop currency, with no capture date, billed at posting the old way: presentment under its SystemId, shop currency under a stored id
        CreatePostedInvoicePaymentLine(PaymentLine, 500, 400);
        EventBillingClient.RegisterEvent(PaymentLine.SystemId, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT, 500);
        PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id" := CreateGuid();
        PaymentLine.Modify();
        EventBillingClient.RegisterEvent(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP, 400);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] Its capture is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] Nothing new is queued and the line gets no presentment event id
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A line billed at posting must not be billed again when its capture is confirmed.');
        _Assert.IsTrue(IsNullGuid(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id"), 'Confirming the capture of a posted line must not bill it, so it must not assign a presentment event id.');
    end;

    [Test]
    procedure LineCapturedOnEcomDocument_AmountEventsCarryTheStoreCode()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        StoreCode: Code[20];
    begin
        // [SCENARIO] A Shopify payment captured while its line still belongs to the ecommerce document, as virtual items are, is billed with the Shopify store the order came from.
        Initialize();

        // [GIVEN] A Shopify order on the ecommerce route, whose event log entry names its store, with a Shopify card payment line of 200 still on the ecommerce document
        StoreCode := CreateShopifyEcomOrder(EcomSalesHeader);
        CreateEcomDocumentPaymentLine(EcomSalesHeader, PaymentLine, 200);

        // [WHEN] Its capture is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] Both amount events carry the store code
        _Assert.AreEqual(StoreCode, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'shopify_store_code'), 'The presentment currency event must name the Shopify store of the order.');
        _Assert.AreEqual(StoreCode, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'shopify_store_code'), 'The shop currency event must name the Shopify store of the order.');
    end;

    [Test]
    procedure LineCapturedOnSalesOrder_AmountEventsCarryOrderTransactionAndCapture()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        ShopifyOrderId: Text[30];
    begin
        // [SCENARIO] A Shopify card payment captured on its sales order is billed with the Shopify order id and the payment transaction id, so a billed amount can be traced back to its order, and is marked as billed on capture.
        Initialize();

        // [GIVEN] A sales order imported from a Shopify order, paid by a Shopify card line
        CreateOrder(SalesHeader, 300, 0);
        ShopifyOrderId := '171000000001';
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyOrderId, false);
        AddShopifyCardLine(SalesHeader, PaymentLine);

        // [WHEN] Its capture is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] Both amount events carry the Shopify order id and the transaction id, are marked as billed on capture and not as a voucher
        AssertAmountEventMetadata(PaymentLine, ShopifyOrderId, TransactionId(), 'capture', false);
    end;

    [Test]
    procedure GiftCardLinePosted_AmountEventsCarryOrderTransactionPostingAndVoucher()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        ShopifyOrderId: Text[30];
    begin
        // [SCENARIO] A Shopify gift card payment line billed at posting takes the Shopify order id from the posted invoice, which posting copies from the sales order, and is marked as a voucher billed on posting.
        Initialize();

        // [GIVEN] A posted Shopify gift card payment line whose invoice carries the Shopify order id
        CreatePostedInvoicePaymentLine(PaymentLine, 500, 400);
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::Voucher;
        PaymentLine.Modify();
        ShopifyOrderId := '171000000002';
        LibrarySpfyImport.InsertPostedSalesInvoiceWithShopifyId(PaymentLine."Document No.", ShopifyOrderId);

        // [WHEN] Its billing events are registered, as posting the line does
        SpfyPaymentGatewayHdlr.RegisterBillingEvents(PaymentLine);

        // [THEN] Both amount events carry the Shopify order id and the transaction id, are marked as billed on posting and as a voucher
        AssertAmountEventMetadata(PaymentLine, ShopifyOrderId, TransactionId(), 'posting', true);
    end;

    [Test]
    procedure LineCapturedOnEcomDocument_AmountEventsCarryOrderTransactionAndCapture()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        // [SCENARIO] A Shopify card payment captured while its line still belongs to the ecommerce document is billed with the Shopify order id of the order's event log entry, and is marked as billed on capture.
        Initialize();

        // [GIVEN] A Shopify order on the ecommerce route with a Shopify card payment line of 200 still on the ecommerce document
        CreateShopifyEcomOrder(EcomSalesHeader);
        CreateEcomDocumentPaymentLine(EcomSalesHeader, PaymentLine, 200);

        // [WHEN] Its capture is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] Both amount events carry the Shopify order id and the transaction id, are marked as billed on capture and not as a voucher
        AssertAmountEventMetadata(PaymentLine, EcomSalesHeader."External No.", TransactionId(), 'capture', false);
    end;

    [Test]
    procedure OrderCountEvent_CarriesTheShopifyOrder()
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        ShopifyOrderId: Text[30];
    begin
        // [SCENARIO] The order count event carries the Shopify order id under the same key as the amount events, so the count and the amounts of one order can be joined in the billing database.
        Initialize();

        // [GIVEN] An imported Shopify order
        ShopifyOrderId := '171000000003';
        LibrarySpfyImport.InsertOrderLogEntry(SpfyEventLogEntry, 'SPFYBILL', ShopifyOrderId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());

        // [WHEN] Its order count event is registered
        SpfyEventLogEntry.RegisterEvent(SpfyEventLogEntry);

        // [THEN] The event carries the Shopify order id and is marked as an order
        _Assert.AreEqual(ShopifyOrderId, _LibBilling.AmountQueueEntryMetadata(SpfyEventLogEntry.SystemId, 'external_no'), 'The order count event must name the Shopify order.');
        _Assert.AreEqual('order', _LibBilling.AmountQueueEntryMetadata(SpfyEventLogEntry.SystemId, 'document_type'), 'The order count event of an order must be marked as an order.');
    end;

    [Test]
    procedure ReturnFinalizedOnEcomRoute_CountEventIsMarkedAsReturn()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        ShopifyReturnId: Text[30];
    begin
        // [SCENARIO] A Shopify return processed on the ecommerce route also registers an order count event, with the Shopify return id. The event is marked as a return, so the billing side can tell it from an order that was never paid.
        Initialize();

        // [GIVEN] A Shopify return on the ecommerce route, with its event log entry
        ShopifyReturnId := '172000000001';
        EcomSalesHeader.Init();
        EcomSalesHeader."External No." := ShopifyReturnId;
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::"Return Order";
        EcomSalesHeader.Insert(false);
        LibrarySpfyImport.InsertOrderLogEntry(SpfyEventLogEntry, 'SPFYBILL', ShopifyReturnId, "NPR SpfyEventLogDocType"::"Return Order", "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());

        // [WHEN] The return order created from it is finalized
        SalesHeader."Document Type" := SalesHeader."Document Type"::"Return Order";
        SpfyEventLogDocProcessr.FinalizeSalesOrder(SalesHeader, EcomSalesHeader);

        // [THEN] The count event carries the Shopify return id and is marked as a return
        _Assert.AreEqual(ShopifyReturnId, _LibBilling.AmountQueueEntryMetadata(SpfyEventLogEntry.SystemId, 'external_no'), 'The count event of a return must name the Shopify return.');
        _Assert.AreEqual('return', _LibBilling.AmountQueueEntryMetadata(SpfyEventLogEntry.SystemId, 'document_type'), 'The count event of a return must be marked as a return.');
    end;

    [Test]
    procedure BilledOrderDeletedAndLineRecreated_RecreatedLineIsNotBilledAgain()
    var
        SalesHeader: Record "Sales Header";
        DeletedPaymentLine: Record "NPR Magento Payment Line";
        PaymentLine: Record "NPR Magento Payment Line";
        PmtLineBillingIds: Record "NPR Spfy Pmt. Line Billing Ids";
        ShopifyTransactionID: Text[30];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] When a sales order whose Shopify payment was billed at capture is deleted and the order is imported again, the payment line re-created for the same transaction takes over the old event ids and is not billed a second time.
        Initialize();

        // [GIVEN] A sales order paid by a Shopify card line, captured and billed in both currencies
        CreateOrder(SalesHeader, 300, 0);
        AddShopifyCardLine(SalesHeader, DeletedPaymentLine);
        ShopifyTransactionID := TransactionId();
        ConfirmCapture(DeletedPaymentLine);
        // [GIVEN] The user deleted the order
        SalesHeader.Delete(true);
        // [GIVEN] The order was imported again, with a card line for the same Shopify transaction
        CreateOrder(SalesHeader, 300, 0);
        AddShopifyCardLineForTransaction(SalesHeader, PaymentLine, ShopifyTransactionID);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The capture of the re-created line is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] The re-created line carries the event ids of the deleted line
        _Assert.AreEqual(DeletedPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The re-created line must take over the presentment currency event id of the deleted line.');
        _Assert.AreEqual(DeletedPaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'The re-created line must take over the shop currency event id of the deleted line.');
        // [THEN] No further amount event is queued
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A transaction already billed must not be billed again when its payment line is re-created.');
        // [THEN] The kept ids are used up
        _Assert.IsFalse(PmtLineBillingIds.Get(ShopifyTransactionID), 'The kept event ids must be removed once a re-created line has taken them over.');
    end;

    [Test]
    procedure BilledOrderDeleted_LineForAnotherTransactionIsStillBilled()
    var
        SalesHeader: Record "Sales Header";
        DeletedPaymentLine: Record "NPR Magento Payment Line";
        PaymentLine: Record "NPR Magento Payment Line";
        PmtLineBillingIds: Record "NPR Spfy Pmt. Line Billing Ids";
        DeletedTransactionID: Text[30];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] Ids kept from a deleted payment line are taken over only by a line of the same Shopify transaction; a line of another transaction is billed under ids of its own.
        Initialize();

        // [GIVEN] A sales order paid by a Shopify card line, captured, billed and then deleted by the user
        CreateOrder(SalesHeader, 300, 0);
        AddShopifyCardLine(SalesHeader, DeletedPaymentLine);
        DeletedTransactionID := TransactionId();
        ConfirmCapture(DeletedPaymentLine);
        SalesHeader.Delete(true);
        // [GIVEN] Another sales order paid by a Shopify card line of a different transaction
        CreateOrder(SalesHeader, 300, 0);
        AddShopifyCardLine(SalesHeader, PaymentLine);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] Its capture is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] It is billed once in each currency, under ids that are not the deleted line's
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A line of another transaction must be billed once in each currency.');
        _Assert.AreNotEqual(DeletedPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'A line of another transaction must not take over the ids kept from the deleted line.');
        // [THEN] The ids kept from the deleted line still wait for their own transaction
        PmtLineBillingIds.Get(DeletedTransactionID);
        _Assert.AreEqual(DeletedPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", PmtLineBillingIds."PCY Event Id", 'The ids kept from the deleted line must stay until a line of its transaction takes them over.');
    end;

    [Test]
    procedure UnbilledOrderDeleted_KeepsNoIds()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        PmtLineBillingIds: Record "NPR Spfy Pmt. Line Billing Ids";
        ShopifyTransactionID: Text[30];
    begin
        // [SCENARIO] Deleting a sales order whose Shopify payment line was never billed keeps nothing, so a later line of that transaction is billed normally.
        Initialize();

        // [GIVEN] A sales order paid by a Shopify card line that has not been captured or billed
        CreateOrder(SalesHeader, 300, 0);
        AddShopifyCardLine(SalesHeader, PaymentLine);
        ShopifyTransactionID := TransactionId();

        // [WHEN] The user deletes the order
        SalesHeader.Delete(true);

        // [THEN] No event ids are kept for the transaction
        _Assert.IsFalse(PmtLineBillingIds.Get(ShopifyTransactionID), 'A payment line that was never billed must not leave kept event ids behind.');
    end;

    [Test]
    procedure BilledOrderPosted_KeepsNoIdsForRecreation()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        PmtLineBillingIds: Record "NPR Spfy Pmt. Line Billing Ids";
        ShopifyTransactionID: Text[30];
    begin
        // [SCENARIO] Posting deletes the sales order without keeping the billing event ids of its payment lines, since the posted invoice lines carry them.
        Initialize();

        // [GIVEN] A sales order paid by a Shopify card line, captured and billed in both currencies
        CreateOrder(SalesHeader, 300, 0);
        AddShopifyCardLine(SalesHeader, PaymentLine);
        ShopifyTransactionID := TransactionId();
        ConfirmCapture(PaymentLine);

        // [WHEN] The order is shipped and invoiced
        _LibSales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] No event ids are kept for the transaction
        _Assert.IsFalse(PmtLineBillingIds.Get(ShopifyTransactionID), 'Posting must not keep the event ids of the order payment lines it deletes.');
    end;

    [Test]
    procedure BilledLineDeletedBesideAnotherLineOfItsTransaction_OtherLineIsBilledOnItsOwn()
    var
        SalesHeader: Record "Sales Header";
        DeletedPaymentLine: Record "NPR Magento Payment Line";
        PaymentLine: Record "NPR Magento Payment Line";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        ShopifyTransactionID: Text[30];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A billed payment line deleted while another line of the same Shopify transaction stays on the order keeps no ids, since a later line of the transaction cannot be told apart as its replacement, so the remaining line is billed for its own amount.
        Initialize();

        // [GIVEN] A sales order with two card lines of one Shopify transaction, as the ecommerce route leaves a captured virtual item line beside the line for the rest; the first is captured and billed
        CreateOrder(SalesHeader, 100, 200);
        AddShopifyCardLine(SalesHeader, DeletedPaymentLine);
        ShopifyTransactionID := TransactionId();
        AddShopifyCardLineForTransaction(SalesHeader, PaymentLine, ShopifyTransactionID);
        ConfirmCapture(DeletedPaymentLine);
        // [GIVEN] The user deleted the billed line from the Payment Line List
        SpfyPaymentGatewayHdlr.KeepBillingEventIds(DeletedPaymentLine);
        DeletedPaymentLine.Delete(true);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The capture of the remaining line is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] The remaining line is billed once in each currency, under ids of its own
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'The remaining line of the transaction must be billed once in each currency.');
        _Assert.AreNotEqual(DeletedPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The remaining line must not take over the ids of the deleted line.');
    end;

    [Test]
    procedure RecreatedLineInvoicedInTwoParts_NeitherInvoiceIsBilledAgain()
    var
        SalesHeader: Record "Sales Header";
        DeletedPaymentLine: Record "NPR Magento Payment Line";
        PaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
        ShopifyTransactionID: Text[30];
        FirstInvoiceNo: Code[20];
        SecondInvoiceNo: Code[20];
        OrderNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A payment line re-created for a billed transaction and invoiced in two parts before any capture is confirmed is billed by neither invoice, because the order line takes over the kept ids before its first invoice copy is made.
        Initialize();

        // [GIVEN] A sales order paid by a Shopify card line, captured, billed and then deleted by the user
        CreateOrder(SalesHeader, 100, 200);
        AddShopifyCardLine(SalesHeader, DeletedPaymentLine);
        ShopifyTransactionID := TransactionId();
        ConfirmCapture(DeletedPaymentLine);
        SalesHeader.Delete(true);
        // [GIVEN] The order was imported again, with a card line for the same Shopify transaction that is not captured yet
        CreateOrder(SalesHeader, 100, 200);
        OrderNo := SalesHeader."No.";
        AddShopifyCardLineForTransaction(SalesHeader, PaymentLine, ShopifyTransactionID);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();
        // [GIVEN] The first line has been invoiced, which splits the card line
        SetLineToPost(SalesHeader, 1);
        FirstInvoiceNo := _LibSales.PostSalesDocument(SalesHeader, true, true);
        SalesHeader.Get(SalesHeader."Document Type"::Order, OrderNo);
        SetLineToPost(SalesHeader, 2);

        // [WHEN] The rest of the order is invoiced
        SecondInvoiceNo := _LibSales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] Both invoice lines carry the presentment currency event id of the deleted line
        FindInvoicePaymentLine(FirstInvoiceNo, InvoicePaymentLine);
        _Assert.AreEqual(DeletedPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The first invoice line must carry the event id kept from the deleted line.');
        FindInvoicePaymentLine(SecondInvoiceNo, InvoicePaymentLine);
        _Assert.AreEqual(DeletedPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The second invoice line must carry the event id kept from the deleted line.');
        // [THEN] Neither invoice queued an amount event
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A transaction already billed must not be billed again by the invoices of its re-created line.');
    end;

    [Test]
    procedure BilledEcomDocumentDeletedAndProcessedAgain_RecreatedLineIsNotBilledAgain()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        DeletedPaymentLine: Record "NPR Magento Payment Line";
        PaymentLine: Record "NPR Magento Payment Line";
        ShopifyTransactionID: Text[30];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] When an ecommerce document whose virtual item payment was billed at capture is deleted and the Shopify order is processed again, the payment line the new capture creates for the same transaction takes over the old event ids and is not billed a second time.
        Initialize();

        // [GIVEN] A Shopify order on the ecommerce route with a card payment line on the ecommerce document, captured and billed in both currencies
        CreateShopifyEcomOrder(EcomSalesHeader);
        CreateEcomDocumentPaymentLine(EcomSalesHeader, DeletedPaymentLine, 200);
        ShopifyTransactionID := TransactionId();
        ConfirmCapture(DeletedPaymentLine);
        // [GIVEN] The user deleted the ecommerce document
        EcomSalesHeader.Delete(true);
        // [GIVEN] The order was processed again into a new ecommerce document, with a card line for the same Shopify transaction
        CreateEcomDocument(EcomSalesHeader, EcomSalesHeader."External No.");
        CreateEcomDocumentPaymentLineForTransaction(EcomSalesHeader, PaymentLine, 200, ShopifyTransactionID);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The capture of the new line is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] The new line carries the event ids of the line on the deleted document
        _Assert.AreEqual(DeletedPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The new line must take over the presentment currency event id of the line on the deleted document.');
        _Assert.AreEqual(DeletedPaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'The new line must take over the shop currency event id of the line on the deleted document.');
        // [THEN] No further amount event is queued
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A transaction already billed must not be billed again when its ecommerce document is processed again.');
    end;

    [Test]
    procedure EcomDocumentDeletedTwice_LineOfTheThirdDocumentIsNotBilledAgain()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FirstPaymentLine: Record "NPR Magento Payment Line";
        PaymentLine: Record "NPR Magento Payment Line";
        ShopifyTransactionID: Text[30];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A payment line left behind by an ecommerce document deleted earlier does not count as another line of its transaction, so deleting the next document of the order keeps the ids again.
        Initialize();

        // [GIVEN] A Shopify order on the ecommerce route with a card payment line on the ecommerce document, captured and billed, then the document deleted
        CreateShopifyEcomOrder(EcomSalesHeader);
        CreateEcomDocumentPaymentLine(EcomSalesHeader, FirstPaymentLine, 200);
        ShopifyTransactionID := TransactionId();
        ConfirmCapture(FirstPaymentLine);
        EcomSalesHeader.Delete(true);
        // [GIVEN] The order processed again, the capture of the new line for the same transaction confirmed, and that document deleted too
        CreateEcomDocument(EcomSalesHeader, EcomSalesHeader."External No.");
        CreateEcomDocumentPaymentLineForTransaction(EcomSalesHeader, PaymentLine, 200, ShopifyTransactionID);
        ConfirmCapture(PaymentLine);
        EcomSalesHeader.Delete(true);
        // [GIVEN] The order processed a third time, with a card line for the same transaction
        CreateEcomDocument(EcomSalesHeader, EcomSalesHeader."External No.");
        CreateEcomDocumentPaymentLineForTransaction(EcomSalesHeader, PaymentLine, 200, ShopifyTransactionID);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The capture of the third line is confirmed
        ConfirmCapture(PaymentLine);

        // [THEN] The third line carries the event ids of the first line
        _Assert.AreEqual(FirstPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The line of the third document must carry the presentment currency event id the transaction was billed under.');
        // [THEN] No further amount event is queued
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A transaction already billed must not be billed again when its ecommerce document is deleted and processed again a second time.');
    end;

    [Test]
    procedure SaleAtImport_SalesOrderCreationBillsTheLineOnce()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        ShopifyTransactionID: Text[30];
        DateAuthorized: Date;
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A Shopify order the customer paid with a sale is billed when the ecommerce route creates its sales order, because the stored order data shows Shopify already took the money.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by a successful sale, stored as order data on its log entry, and its ecommerce document
        _TransactionNo += 1;
        ShopifyTransactionID := TransactionId();
        DateAuthorized := WorkDate() - 2;
        CreateShopifyEcomOrderPaidBy(ShopifyTransactionID, DateAuthorized, true, TransactionJson(ShopifyTransactionID, 'SALE', '', OrderAmount(), 0, DateAuthorized), EcomSalesHeader);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] The sales order's payment line is captured on the date of the sale
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(DateAuthorized, PaymentLine."Date Captured", 'A line paid by a sale must be captured on the date of the sale.');
        // [THEN] Exactly one presentment and one shop currency amount event are queued, each for the order amount
        _LibBilling.AssertSingleAmountQueueEntry(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT, OrderAmount());
        _LibBilling.AssertSingleAmountQueueEntry(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP, OrderAmount());
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'Creating the sales order must bill the captured line once in each currency.');
        // [THEN] Both events carry the Shopify order and transaction and are marked as billed on capture
        AssertAmountEventMetadata(PaymentLine, EcomSalesHeader."External No.", ShopifyTransactionID, 'capture', false);
    end;

    [Test]
    procedure CapturedAuthorizationAtImport_IsBilledOnceOnTheCaptureDate()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        AuthorizationID: Text[30];
        CaptureID: Text[30];
        DateAuthorized: Date;
        DateCaptured: Date;
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] An authorization Shopify already captured in full before the import is billed once when the sales order is created, and the line is captured on the date of the capture.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by an authorization with nothing left unsettled and a successful capture of it a day later, stored as order data, and its ecommerce document
        _TransactionNo += 1;
        AuthorizationID := TransactionId();
        _TransactionNo += 1;
        CaptureID := TransactionId();
        DateAuthorized := WorkDate() - 3;
        DateCaptured := WorkDate() - 1;
        CreateShopifyEcomOrderPaidBy(AuthorizationID, DateAuthorized, true,
            TransactionJson(AuthorizationID, 'AUTHORIZATION', '', OrderAmount(), 0, DateAuthorized) + ',' +
            TransactionJson(CaptureID, 'CAPTURE', AuthorizationID, OrderAmount(), 0, DateCaptured),
            EcomSalesHeader);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] The sales order's payment line is captured on the date of the capture
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(DateCaptured, PaymentLine."Date Captured", 'A captured authorization must be captured on the date of its capture.');
        // [THEN] The line is billed once in each currency
        _LibBilling.AssertSingleAmountQueueEntry(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT, OrderAmount());
        _Assert.AreEqual(2, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'Creating the sales order must bill the captured authorization once in each currency.');
    end;

    [Test]
    procedure OpenAuthorizationAtImport_IsNeitherMarkedNorBilled()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        AuthorizationID: Text[30];
        DateAuthorized: Date;
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] An authorization Shopify still holds open at import is left for the capture request: creating the sales order neither marks it captured nor bills it.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by an authorization with the whole amount still unsettled, stored as order data, and its ecommerce document
        _TransactionNo += 1;
        AuthorizationID := TransactionId();
        DateAuthorized := WorkDate() - 1;
        CreateShopifyEcomOrderPaidBy(AuthorizationID, DateAuthorized, true, TransactionJson(AuthorizationID, 'AUTHORIZATION', '', OrderAmount(), OrderAmount(), DateAuthorized), EcomSalesHeader);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] The sales order's payment line is not captured
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'An open authorization must not be marked captured.');
        // [THEN] No amount event is queued and the line holds no event id
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'An open authorization must not be billed.');
        _Assert.IsTrue(IsNullGuid(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id"), 'An open authorization must not get a billing event id.');
    end;

    [Test]
    procedure SaleRefundedInTheLaterEntryOfTheOrder_IsNeitherMarkedNorBilled()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        LibSpfyImport: Codeunit "NPR Library Spfy Import";
        OrderData: JsonToken;
        SaleID: Text[30];
        RefundID: Text[30];
        DateAuthorized: Date;
        StartEntryNo: BigInteger;
        OrderDataTok: Label '{"data":{"order":{"id":"gid://shopify/Order/%1","transactions":[%2]}}}', Locked = true;
    begin
        // [SCENARIO] When the order's Open entry stored only the sale and its later Closed entry stored the sale and a refund of part of it, creating the sales order goes by the later data, so the line is neither marked captured nor billed for an amount Shopify no longer kept.
        Initialize();

        // [GIVEN] A Shopify order of 300, its Open entry storing a successful sale of 300, and its ecommerce document
        _TransactionNo += 1;
        SaleID := TransactionId();
        DateAuthorized := WorkDate() - 2;
        CreateShopifyEcomOrderPaidBy(SaleID, DateAuthorized, true, TransactionJson(SaleID, 'SALE', '', OrderAmount(), 0, DateAuthorized), EcomSalesHeader);

        // [GIVEN] A later Closed entry of the same order storing the sale and a refund of 100 of it
        _TransactionNo += 1;
        RefundID := TransactionId();
        LibSpfyImport.InsertOrderLogEntry(ClosedEntry, _EcomStoreCode, EcomSalesHeader."External No.", "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CreateDateTime(WorkDate(), 130000T));
        OrderData.ReadFrom(StrSubstNo(OrderDataTok, EcomSalesHeader."External No.", TransactionJson(SaleID, 'SALE', '', OrderAmount(), 0, DateAuthorized) + ',' + TransactionJson(RefundID, 'REFUND', SaleID, 100, 0, WorkDate())));
        LibSpfyImport.WriteOrderDataBlob(ClosedEntry, OrderData);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] The sales order's payment line is not captured
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'A sale refunded in the later data must not be marked captured at creation.');
        // [THEN] No amount event is queued
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A sale refunded in the later data must not be billed at creation.');
    end;

    [Test]
    procedure VoidedAuthorizationAtImport_IsNeitherMarkedNorBilled()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        AuthorizationID: Text[30];
        VoidID: Text[30];
        DateAuthorized: Date;
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] An authorization with nothing left unsettled and no successful capture was voided or expired, so Shopify took no money: creating the sales order neither marks it captured nor bills it.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by an authorization with nothing unsettled and a void of it, but no capture, stored as order data, and its ecommerce document
        _TransactionNo += 1;
        AuthorizationID := TransactionId();
        _TransactionNo += 1;
        VoidID := TransactionId();
        DateAuthorized := WorkDate() - 2;
        CreateShopifyEcomOrderPaidBy(AuthorizationID, DateAuthorized, true,
            TransactionJson(AuthorizationID, 'AUTHORIZATION', '', OrderAmount(), 0, DateAuthorized) + ',' +
            TransactionJson(VoidID, 'VOID', AuthorizationID, OrderAmount(), 0, WorkDate() - 1),
            EcomSalesHeader);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] The sales order's payment line is not captured
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'A voided authorization must not be marked captured.');
        // [THEN] No amount event is queued and the line holds no event id
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A voided authorization must not be billed.');
        _Assert.IsTrue(IsNullGuid(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id"), 'A voided authorization must not get a billing event id.');
    end;

    [Test]
    procedure BilledAtCreationThenPosted_PostingQueuesNothing()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        OrderPaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
        ShopifyTransactionID: Text[30];
        DateAuthorized: Date;
        InvoiceNo: Code[20];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A Shopify order billed when the ecommerce route created its sales order is not billed again when the order is posted, because the invoice line carries the stored event ids.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by a successful sale, processed into a sales order that billed its payment line
        _TransactionNo += 1;
        ShopifyTransactionID := TransactionId();
        DateAuthorized := WorkDate() - 1;
        CreateShopifyEcomOrderPaidBy(ShopifyTransactionID, DateAuthorized, true, TransactionJson(ShopifyTransactionID, 'SALE', '', OrderAmount(), 0, DateAuthorized), EcomSalesHeader);
        ProcessEcomDocument(EcomSalesHeader);
        FindOrderPaymentLine(EcomSalesHeader, OrderPaymentLine);
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The sales order is shipped and invoiced
        InvoiceNo := _LibSales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] The posted invoice line keeps both event ids stored when the sales order was created
        FindInvoicePaymentLine(InvoiceNo, InvoicePaymentLine);
        _Assert.IsFalse(IsNullGuid(OrderPaymentLine."NPR Spfy Ord.Amt.PCY Event Id"), 'Creating the sales order must have billed the line.');
        _Assert.AreEqual(OrderPaymentLine."NPR Spfy Ord.Amt.PCY Event Id", InvoicePaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'The invoice line must keep the presentment currency event id stored at creation.');
        _Assert.AreEqual(OrderPaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", InvoicePaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'The invoice line must keep the shop currency event id stored at creation.');
        // [THEN] Posting queued no amount event
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'Posting an order billed at creation must not bill it again.');
    end;

    [Test]
    procedure NoOrderData_SalesOrderIsCreatedUnbilled()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        ShopifyTransactionID: Text[30];
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] Without stored order data the ecommerce route still creates the sales order, and leaves its payment line uncaptured and unbilled for the capture request to settle.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by a sale, whose log entry has no stored order data, and its ecommerce document
        _TransactionNo += 1;
        ShopifyTransactionID := TransactionId();
        CreateShopifyEcomOrderPaidBy(ShopifyTransactionID, WorkDate() - 1, false, '', EcomSalesHeader);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] The sales order has a payment line that is not captured
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0D, PaymentLine."Date Captured", 'Without stored order data the line must not be marked captured.');
        // [THEN] No amount event is queued
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'Without stored order data nothing must be billed at creation.');
    end;

    local procedure Initialize()
    var
        SalesSetup: Record "Sales & Receivables Setup";
        LibERM: Codeunit "Library - ERM";
        LibUtility: Codeunit "Library - Utility";
    begin
        if _Initialized then
            exit;

        SalesSetup.Get();
        if SalesSetup."Posted Shipment Nos." = '' then begin
            SalesSetup."Posted Shipment Nos." := LibUtility.GetGlobalNoSeriesCode();
            SalesSetup.Modify();
        end;
        _CardGLAccountNo := LibERM.CreateGLAccountNoWithDirectPosting();

        _Initialized := true;
        Commit();
    end;

    local procedure CreateOrder(var SalesHeader: Record "Sales Header"; Line1UnitPrice: Decimal; Line2UnitPrice: Decimal)
    begin
        _LibSales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, _LibSales.CreateCustomerNo());
        AddItemLine(SalesHeader, Line1UnitPrice);
        AddItemLine(SalesHeader, Line2UnitPrice);
    end;

    local procedure AddItemLine(SalesHeader: Record "Sales Header"; UnitPrice: Decimal)
    var
        SalesLine: Record "Sales Line";
    begin
        if UnitPrice = 0 then
            exit;
        _LibSales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, _LibInventory.CreateItemNo(), 1);
        SalesLine.Validate("Unit Price", UnitPrice);
        SalesLine.Modify(true);
    end;

    /// <summary>
    /// A card payment line for the whole order, linked to a Shopify transaction as the order import links it.
    /// </summary>
    local procedure AddShopifyCardLine(var SalesHeader: Record "Sales Header"; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        _TransactionNo += 1;
        AddShopifyCardLineForTransaction(SalesHeader, PaymentLine, TransactionId());
    end;

    local procedure AddShopifyCardLineForTransaction(var SalesHeader: Record "Sales Header"; var PaymentLine: Record "NPR Magento Payment Line"; ShopifyTransactionID: Text[30])
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        LineNo: Integer;
    begin
        SalesHeader.CalcFields("Amount Including VAT");
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        if PaymentLine.FindLast() then
            LineNo := PaymentLine."Line No.";
        PaymentLine.Reset();

        PaymentLine.Init();
        PaymentLine."Document Table No." := Database::"Sales Header";
        PaymentLine."Document Type" := SalesHeader."Document Type";
        PaymentLine."Document No." := SalesHeader."No.";
        PaymentLine."Line No." := LineNo + 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine.Description := 'Shopify card';
        PaymentLine."Account Type" := PaymentLine."Account Type"::"G/L Account";
        PaymentLine."Account No." := _CardGLAccountNo;
        PaymentLine."No." := CopyStr(ShopifyTransactionID, 1, MaxStrLen(PaymentLine."No."));
        PaymentLine."Posting Date" := SalesHeader."Posting Date";
        PaymentLine.Amount := SalesHeader."Amount Including VAT";
        PaymentLine."Requested Amount" := PaymentLine.Amount;
        PaymentLine."Amount (Store Currency)" := PaymentLine.Amount;
        PaymentLine."Requested Amt. (Store Curr.)" := PaymentLine.Amount;
        PaymentLine.Insert(true);
        SpfyAssignedIDMgt.AssignShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyTransactionID, false);
    end;

    local procedure CreatePostedInvoicePaymentLine(var PaymentLine: Record "NPR Magento Payment Line"; Amount: Decimal; StoreCurrencyAmount: Decimal)
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        LibUtility: Codeunit "Library - Utility";
    begin
        _TransactionNo += 1;

        PaymentLine.Init();
        PaymentLine."Document Table No." := Database::"Sales Invoice Header";
        PaymentLine."Document Type" := Enum::"Sales Document Type".FromInteger(0);
        PaymentLine."Document No." := LibUtility.GenerateGUID();
        PaymentLine."Line No." := 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine.Amount := Amount;
        PaymentLine."Amount (Store Currency)" := StoreCurrencyAmount;
        PaymentLine."Store Currency Code" := 'EUR';
        PaymentLine.Posted := true;
        PaymentLine.Insert();
        SpfyAssignedIDMgt.AssignShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", TransactionId(), false);
    end;

    /// <summary>
    /// An ecommerce order imported from Shopify, with the event log entry that records which store it came from. Returns the store code.
    /// </summary>
    local procedure CreateShopifyEcomOrder(var EcomSalesHeader: Record "NPR Ecom Sales Header") StoreCode: Code[20]
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        LibUtility: Codeunit "Library - Utility";
    begin
        StoreCode := LibUtility.GenerateGUID();
        CreateEcomDocument(EcomSalesHeader, LibUtility.GenerateGUID());

        SpfyEventLogEntry.Init();
        SpfyEventLogEntry."Entry No." := 0;
        SpfyEventLogEntry."Store Code" := StoreCode;
        SpfyEventLogEntry."Shopify ID" := EcomSalesHeader."External No.";
        SpfyEventLogEntry."Document Type" := SpfyEventLogEntry."Document Type"::Order;
        SpfyEventLogEntry.Insert(false);
    end;

    /// <summary>
    /// An ecommerce document for the Shopify order with the given number. Processing an order again after its document was deleted creates another one with the same number.
    /// </summary>
    local procedure CreateEcomDocument(var EcomSalesHeader: Record "NPR Ecom Sales Header"; ExternalNo: Code[20])
    begin
        Clear(EcomSalesHeader);
        EcomSalesHeader.Init();
        EcomSalesHeader."External No." := ExternalNo;
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader.Insert(false);
    end;

    /// <summary>
    /// A Shopify card payment line on the ecommerce document itself, as the virtual item capture creates it.
    /// </summary>
    local procedure CreateEcomDocumentPaymentLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; var PaymentLine: Record "NPR Magento Payment Line"; Amount: Decimal)
    begin
        _TransactionNo += 1;
        CreateEcomDocumentPaymentLineForTransaction(EcomSalesHeader, PaymentLine, Amount, TransactionId());
    end;

    local procedure CreateEcomDocumentPaymentLineForTransaction(EcomSalesHeader: Record "NPR Ecom Sales Header"; var PaymentLine: Record "NPR Magento Payment Line"; Amount: Decimal; ShopifyTransactionID: Text[30])
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        LineNo: Integer;
    begin
        // Lines left behind by a deleted document of the same order keep their numbers, so the capture numbers new lines after them.
        PaymentLine.SetRange("Document Table No.", Database::"NPR Ecom Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", EcomSalesHeader."External No.");
        if PaymentLine.FindLast() then
            LineNo := PaymentLine."Line No.";
        PaymentLine.Reset();

        PaymentLine.Init();
        PaymentLine."Document Table No." := Database::"NPR Ecom Sales Header";
        PaymentLine."Document Type" := PaymentLine."Document Type"::Order;
        PaymentLine."Document No." := EcomSalesHeader."External No.";
        PaymentLine."Line No." := LineNo + 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine.Amount := Amount;
        PaymentLine."Amount (Store Currency)" := Amount;
        PaymentLine."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        PaymentLine.Insert(false);
        SpfyAssignedIDMgt.AssignShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyTransactionID, false);
    end;

    /// <summary>
    /// What a capture attempt that finds the line captured by Shopify does: marks it captured, bills it through the shared capture hook and saves it.
    /// </summary>
    local procedure ConfirmCapture(var PaymentLine: Record "NPR Magento Payment Line")
    var
        xPaymentLine: Record "NPR Magento Payment Line";
        TempResponse: Record "NPR PG Payment Response" temporary;
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
    begin
        xPaymentLine := PaymentLine;
        PaymentLine."Date Captured" := WorkDate();
        SpfyPaymentGatewayHdlr.RegisterBillingEventsOnCapture(PaymentLine, xPaymentLine, TempResponse, true);
        PaymentLine.Modify();
    end;

    /// <summary>
    /// Ships and invoices only the given item line of the order (1-based, in line order) and leaves the other lines for later.
    /// </summary>
    local procedure SetLineToPost(SalesHeader: Record "Sales Header"; LineToPost: Integer)
    var
        SalesLine: Record "Sales Line";
        LineIndex: Integer;
    begin
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.FindSet(true);
        repeat
            LineIndex += 1;
            if LineIndex = LineToPost then
                SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity")
            else
                SalesLine.Validate("Qty. to Ship", 0);
            SalesLine.Modify(true);
        until SalesLine.Next() = 0;
    end;

    local procedure FindInvoicePaymentLine(InvoiceNo: Code[20]; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.FindFirst();
    end;

    [Test]
    procedure SalePartlyRefundedBeforeImport_IsNotBilledAtCreation()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        SaleID: Text[30];
        RefundID: Text[30];
        DateAuthorized: Date;
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A sale Shopify partly refunded before the import is not billed when the sales order is created, because its line still carries the gross amount and a billing event keeps the first amount it gets.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by a sale of 300 and a successful refund of 100 against it, stored as order data, and its ecommerce document
        _TransactionNo += 1;
        SaleID := TransactionId();
        _TransactionNo += 1;
        RefundID := TransactionId();
        DateAuthorized := WorkDate() - 2;
        CreateShopifyEcomOrderPaidBy(SaleID, DateAuthorized, true,
            TransactionJson(SaleID, 'SALE', '', OrderAmount(), 0, DateAuthorized) + ',' +
            TransactionJson(RefundID, 'REFUND', SaleID, 100, 0, DateAuthorized),
            EcomSalesHeader);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] No amount event is queued and the line holds no event id, so the capture request or posting bills what Shopify kept
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A partly refunded sale must not be billed at its gross amount.');
        _Assert.IsTrue(IsNullGuid(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id"), 'A partly refunded sale must not get a billing event id at creation.');
    end;

    [Test]
    procedure AuthorizationPartlyCapturedBeforeImport_IsNotBilledAtCreation()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        AuthorizationID: Text[30];
        CaptureID: Text[30];
        DateAuthorized: Date;
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] An authorization of 300 of which Shopify captured only 200, with nothing left unsettled, is not billed at 300 when the sales order is created.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by an authorization with nothing unsettled and one successful capture of 200, stored as order data, and its ecommerce document
        _TransactionNo += 1;
        AuthorizationID := TransactionId();
        _TransactionNo += 1;
        CaptureID := TransactionId();
        DateAuthorized := WorkDate() - 3;
        CreateShopifyEcomOrderPaidBy(AuthorizationID, DateAuthorized, true,
            TransactionJson(AuthorizationID, 'AUTHORIZATION', '', OrderAmount(), 0, DateAuthorized) + ',' +
            TransactionJson(CaptureID, 'CAPTURE', AuthorizationID, 200, 0, WorkDate() - 1),
            EcomSalesHeader);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] No amount event is queued and the line holds no event id
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A partly captured authorization must not be billed at the authorized amount.');
        _Assert.IsTrue(IsNullGuid(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id"), 'A partly captured authorization must not get a billing event id at creation.');
    end;

    [Test]
    procedure SaleWithAnotherPaymentLineOfTheSameTransaction_IsNotBilledAtCreation()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        OtherPaymentLine: Record "NPR Magento Payment Line";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        SaleID: Text[30];
        DateAuthorized: Date;
        StartEntryNo: BigInteger;
    begin
        // [SCENARIO] A sale that already has another payment line, such as the part captured for a virtual item, is not billed when the sales order is created, because billing ids are kept per transaction and only one line of it could get its ids back if the order were deleted and created again.
        Initialize();

        // [GIVEN] A Shopify order of 300 paid by a sale of 300, stored as order data, and its ecommerce document
        _TransactionNo += 1;
        SaleID := TransactionId();
        DateAuthorized := WorkDate() - 2;
        CreateShopifyEcomOrderPaidBy(SaleID, DateAuthorized, true, TransactionJson(SaleID, 'SALE', '', OrderAmount(), 0, DateAuthorized), EcomSalesHeader);

        // [GIVEN] Another payment line of the same sale on another document
        OtherPaymentLine.Init();
        OtherPaymentLine."Document Table No." := Database::"Sales Header";
        OtherPaymentLine."Document Type" := OtherPaymentLine."Document Type"::Order;
        OtherPaymentLine."Document No." := CopyStr('D10OTHER' + SaleID, 1, MaxStrLen(OtherPaymentLine."Document No."));
        OtherPaymentLine."Line No." := 10000;
        OtherPaymentLine."Payment Type" := OtherPaymentLine."Payment Type"::"Payment Method";
        OtherPaymentLine.Amount := 50;
        OtherPaymentLine.Insert();
        SpfyAssignedIDMgt.AssignShopifyID(OtherPaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", SaleID, false);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [WHEN] The ecommerce document is processed into a sales order
        ProcessEcomDocument(EcomSalesHeader);

        // [THEN] No amount event is queued for the sales order's line
        FindOrderPaymentLine(EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0, _LibBilling.AmountQueueEntriesSince(StartEntryNo), 'A line sharing its transaction with another line must not be billed at creation.');
        _Assert.IsTrue(IsNullGuid(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id"), 'A line sharing its transaction with another line must not get a billing event id at creation.');
    end;

    /// <summary>
    /// What the ecommerce route needs to build a Shopify sales order: the store with its ecommerce store and location, a stocked item, a customer, and a payment mapping to a payment method that balances on the card account.
    /// </summary>
    local procedure InitializeEcomOrders()
    var
        PaymentMapping: Record "NPR Magento Payment Mapping";
        PaymentMethod: Record "Payment Method";
        LibERM: Codeunit "Library - ERM";
        LibECommerce: Codeunit "NPR Library - E-Commerce";
        LibSpfyImport: Codeunit "NPR Library Spfy Import";
        Sku: Code[20];
        ItemNo: Code[20];
    begin
        if _EcomOrdersInitialized then
            exit;

        LibSpfyImport.SetupSimpleItemOrder(_EcomStoreCode, Sku, ItemNo);
        _EcomItemNo := _LibInventory.CreateItemNo();
        LibECommerce.IncreaseItemInventoryOnLocation(_EcomItemNo, 100, 'SPFYLOC');
        _EcomCustomerNo := _LibSales.CreateCustomerNo();

        LibERM.CreatePaymentMethod(PaymentMethod);
        PaymentMethod."Bal. Account Type" := PaymentMethod."Bal. Account Type"::"G/L Account";
        PaymentMethod."Bal. Account No." := _CardGLAccountNo;
        PaymentMethod.Modify();
        PaymentMapping.Init();
        PaymentMapping."External Payment Method Code" := EcomPaymentCode();
        PaymentMapping."External Payment Type" := EcomPaymentCode();
        PaymentMapping."Payment Method Code" := PaymentMethod.Code;
        PaymentMapping.Insert();

        _EcomOrdersInitialized := true;
        Commit();
    end;

    /// <summary>
    /// A Shopify order of OrderAmount() for one item, paid by the Shopify transaction PaymentTransactionID, as the ecommerce import leaves it: the log entry, with the order's transactions stored as its order data when StoreOrderData is set, and the ecommerce document with its item line and payment line.
    /// </summary>
    local procedure CreateShopifyEcomOrderPaidBy(PaymentTransactionID: Text[30]; DateAuthorized: Date; StoreOrderData: Boolean; TransactionsJsonText: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        GLSetup: Record "General Ledger Setup";
        LogEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        LibSpfyImport: Codeunit "NPR Library Spfy Import";
        OrderData: JsonToken;
        ShopifyOrderId: Text[30];
        OrderDataTok: Label '{"data":{"order":{"id":"gid://shopify/Order/%1","transactions":[%2]}}}', Locked = true;
    begin
        InitializeEcomOrders();
        GLSetup.Get();
        _OrderNo += 1;
        ShopifyOrderId := Format(173000000 + _OrderNo, 0, 9);

        LibSpfyImport.InsertOrderLogEntry(LogEntry, _EcomStoreCode, ShopifyOrderId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CreateDateTime(WorkDate(), 120000T));
        if StoreOrderData then begin
            OrderData.ReadFrom(StrSubstNo(OrderDataTok, ShopifyOrderId, TransactionsJsonText));
            LibSpfyImport.WriteOrderDataBlob(LogEntry, OrderData);
        end;

        Clear(EcomSalesHeader);
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Shopify;
        EcomSalesHeader."External No." := ShopifyOrderId;
        EcomSalesHeader."Ecommerce Store Code" := LibSpfyImport.EcStoreCode();
        EcomSalesHeader."Sell-to Customer No." := _EcomCustomerNo;
        EcomSalesHeader."API Version Date" := EcomSalesDocImplV2.GetApiVersion();
        EcomSalesHeader."Received Date" := WorkDate();
        EcomSalesHeader.Insert(true);

        EcomSalesLine.Init();
        EcomSalesLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesLine."Line No." := 10000;
        EcomSalesLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesLine."External Document No." := EcomSalesHeader."External No.";
        EcomSalesLine.Type := EcomSalesLine.Type::Item;
        EcomSalesLine.Subtype := EcomSalesLine.Subtype::Item;
        EcomSalesLine."No." := _EcomItemNo;
        EcomSalesLine.Quantity := 1;
        EcomSalesLine."Unit Price" := OrderAmount();
        EcomSalesLine."Line Amount" := OrderAmount();
        EcomSalesLine.Insert(true);

        EcomSalesPmtLine.Init();
        EcomSalesPmtLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesPmtLine."Line No." := 10000;
        EcomSalesPmtLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesPmtLine."External Document No." := EcomSalesHeader."External No.";
        EcomSalesPmtLine."Payment Method Type" := EcomSalesPmtLine."Payment Method Type"::"Payment Method";
        EcomSalesPmtLine."External Payment Method Code" := EcomPaymentCode();
        EcomSalesPmtLine."External Payment Type" := EcomPaymentCode();
        EcomSalesPmtLine."Payment Reference" := PaymentTransactionID;
        EcomSalesPmtLine."Shopify ID" := PaymentTransactionID;
        EcomSalesPmtLine.Amount := OrderAmount();
        EcomSalesPmtLine."Amount (Store Currency)" := OrderAmount();
        EcomSalesPmtLine."Store Currency Code" := GLSetup."LCY Code";
        EcomSalesPmtLine."Date Authorized" := DateAuthorized;
        EcomSalesPmtLine.Insert(true);
    end;

    /// <summary>
    /// One successful Shopify order transaction in the shape the order import stores it, in the local currency.
    /// </summary>
    local procedure TransactionJson(ShopifyTransactionID: Text[30]; Kind: Text; ParentTransactionID: Text[30]; Amount: Decimal; UnsettledAmount: Decimal; ProcessedOn: Date): Text
    var
        GLSetup: Record "General Ledger Setup";
        ParentTransaction: Text;
        ProcessedAt: Text;
        MoneySetTok: Label '{"presentmentMoney":{"amount":"%1","currencyCode":"%2"},"shopMoney":{"amount":"%1","currencyCode":"%2"}}', Locked = true;
        ParentTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"AUTHORIZATION"}', Locked = true;
        TransactionTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"%2","status":"SUCCESS","gateway":"shopify_payments","processedAt":"%3","createdAt":"%3","parentTransaction":%4,"amountSet":%5,"totalUnsettledSet":%6}', Locked = true;
    begin
        GLSetup.Get();
        ParentTransaction := 'null';
        if ParentTransactionID <> '' then
            ParentTransaction := StrSubstNo(ParentTok, ParentTransactionID);
        ProcessedAt := Format(CreateDateTime(ProcessedOn, 120000T), 0, 9);
        exit(StrSubstNo(TransactionTok, ShopifyTransactionID, Kind, ProcessedAt, ParentTransaction,
            StrSubstNo(MoneySetTok, Format(Amount, 0, 9), GLSetup."LCY Code"),
            StrSubstNo(MoneySetTok, Format(UnsettledAmount, 0, 9), GLSetup."LCY Code")));
    end;

    local procedure ProcessEcomDocument(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
    begin
        Commit();
        EcomSalesDocProcess.SetShowError(true);
        EcomSalesDocProcess.Run(EcomSalesHeader);
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", 'The ecommerce document must have become a sales order.');
    end;

    local procedure FindOrderPaymentLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.FindFirst();
    end;

    local procedure OrderAmount(): Decimal
    begin
        exit(300);
    end;

    local procedure EcomPaymentCode(): Code[50]
    begin
        exit('SPFYBILLCARD');
    end;

    local procedure TransactionId(): Text[30]
    begin
        exit(Format(170000000 + _TransactionNo, 0, 9));
    end;

    local procedure AssertAmountEventMetadata(PaymentLine: Record "NPR Magento Payment Line"; ShopifyOrderId: Text; ShopifyTransactionId: Text; BilledOn: Text; Voucher: Boolean)
    begin
        _Assert.AreEqual(ShopifyOrderId, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'external_no'), 'The presentment currency event must name the Shopify order.');
        _Assert.AreEqual(ShopifyOrderId, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'external_no'), 'The shop currency event must name the Shopify order.');
        _Assert.AreEqual(ShopifyTransactionId, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'shopify_transaction_id'), 'The presentment currency event must name the Shopify payment transaction.');
        _Assert.AreEqual(ShopifyTransactionId, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'shopify_transaction_id'), 'The shop currency event must name the Shopify payment transaction.');
        _Assert.AreEqual(BilledOn, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'billed_on'), 'The presentment currency event must name what billed it.');
        _Assert.AreEqual(BilledOn, _LibBilling.AmountQueueEntryMetadata(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'billed_on'), 'The shop currency event must name what billed it.');
        _Assert.AreEqual(Voucher, AmountQueueEntryMetadataBoolean(PaymentLine."NPR Spfy Ord.Amt.PCY Event Id", 'voucher'), 'The presentment currency event must tell whether a voucher paid it.');
        _Assert.AreEqual(Voucher, AmountQueueEntryMetadataBoolean(PaymentLine."NPR Ecom Spfy.Ord.Amt.Event Id", 'voucher'), 'The shop currency event must tell whether a voucher paid it.');
    end;

    local procedure AmountQueueEntryMetadataBoolean(EventId: Guid; MetadataKey: Text): Boolean
    var
        BillingQueueEntry: Record "NPR Billing Queue Entry";
        Metadata: JsonObject;
        MetadataValue: JsonToken;
    begin
        BillingQueueEntry.SetRange("Event ID", EventId);
        BillingQueueEntry.FindFirst();
        Metadata.ReadFrom(BillingQueueEntry.GetMetadata());
        Metadata.Get(MetadataKey, MetadataValue);
        exit(MetadataValue.AsValue().AsBoolean());
    end;
}
