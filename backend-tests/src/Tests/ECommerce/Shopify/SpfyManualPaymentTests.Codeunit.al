// [FEATURE] Shopify manual payments and unpaid orders in the e-commerce order flow
codeunit 85720 "NPR Spfy Manual Payment Tests"
{
    Subtype = Test;
    EventSubscriberInstance = Manual;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _LibSpfyImport: Codeunit "NPR Library Spfy Import";
        _LibBilling: Codeunit "NPR Library - Spfy Billing";
        _BankGLAccountNo: Code[20];
        _CaptureRequestsStoreCode: Code[20];
        _AllowPostingFrom: Date;
        _AllowPostingTo: Date;
        _IsInitialized: Boolean;
        _BankPaymentMethodTok: Label 'SPFYBANK', Locked = true;
        _CashPaymentMethodTok: Label 'SPFYCASH', Locked = true;
        _CardPaymentMethodTok: Label 'SPFYCARD', Locked = true;
        _GiftCardGatewayTok: Label 'gift_card', Locked = true;
        _GiftCardIdTok: Label '9274659', Locked = true;
        _GiftCardVoucherNoTok: Label 'SPFYEDGC01', Locked = true;
        _GiftCardVoucherTypeTok: Label 'SPFYEDGC', Locked = true;
        _GiftCardReferenceNoTok: Label 'SPFYEDGCREF01', Locked = true;
        _GiftCardSaleIdTok: Label '21074190000009', Locked = true;
        _PaidAmountErr: Label 'You may not invoice more than the paid amount %1.', Locked = true;
        _CustomerNoTok: Label 'SPFYTESTCUST', Locked = true;
        _VoucherTypeTok: Label 'SPFYMPVCHR', Locked = true;
        _BankTransferGatewayTok: Label 'Bank Transfer', Locked = true;
        _MobilePayGatewayTok: Label 'altapay_mobilepay', Locked = true;
        _WorldlineGatewayTok: Label 'Worldline', Locked = true;
        _CashOnDeliveryGatewayTok: Label 'Cash on Delivery (COD)', Locked = true;
        _ShopifyPaymentsGatewayTok: Label 'shopify_payments', Locked = true;
        _PendingManualSaleIdTok: Label '21074204393692', Locked = true;
        _ManualSaleChildIdTok: Label '21074204459228', Locked = true;
        _ManualSaleIdTok: Label '21074190000001', Locked = true;
        _PendingManualSaleQIdTok: Label '21074190000002', Locked = true;
        _PendingCardSaleIdTok: Label '21074190000003', Locked = true;
        _FailedCardSaleIdTok: Label '21074190000004', Locked = true;
        _AuthorizationIdTok: Label '21074190000005', Locked = true;
        _CaptureIdTok: Label '21074190000006', Locked = true;
        _MobilePaySaleIdTok: Label '21074190000007', Locked = true;
        _CodSaleIdTok: Label '21074190000005', Locked = true;
        _ShopifyPaymentsSaleIdTok: Label '21074190000007', Locked = true;
        _SplitManualSaleIdTok: Label '21074190000008', Locked = true;
        _NoPaymentIdSaleIdTok: Label '21074190401756', Locked = true;
        _RefundIdTok: Label '21074204500001', Locked = true;
        _ManualSalePaymentIdTok: Label 'rfdAVYSVYHN3lMWT0q85dLx0Y', Locked = true;
        _NoSuccessfulTransactionsErr: Label 'There are no successful transactions of type Authorization or Sale', Locked = true;
        _CaptureNotAllowedTxt: Label 'The order contains virtual items, which cannot be issued before the payment has been captured.', Locked = true;
        _VirtualItemsNotPaidErr: Label 'Shopify order %1 contains virtual items, which cannot be issued before Shopify has received the payment. The financial status of the order in Shopify is %2. After the payment, run "Get Order from Shopify" and then "Process Document" on this event.', Locked = true;
        _VirtualItemsNoPaymentErr: Label 'Shopify order %1 contains virtual items, which cannot be issued because the order has no successful payment transaction in Shopify. The financial status of the order in Shopify is %2.', Locked = true;

    #region Paid sales

    [Test]
    procedure GivenPaidManualSale_WhenOpenEventProcessed_ThenSalesOrderHasCapturedBankLine()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order paid by a bank transfer that Shopify marked as paid imports with a captured payment line.
        ShopifyId := '928640000101';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S1.a: an order of 1 item at 152.00 paid by the successful manual sale M of 152.00, mapped to SPFYBANK with "Captured Externally" = No
        Transactions.Add(ManualSaleM(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed with no error
        AssertEventProcessed('S1.a', OpenEntry);
        // [THEN] the e-commerce document has one payment line of SPFYBANK, 152.00, with the payment ID as its reference
        FindEcomDocument('S1.a', ShopifyId, EcomSalesHeader);
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesPmtLine.Count(), 'S1.a: e-commerce payment lines');
        EcomSalesPmtLine.FindFirst();
        _Assert.AreEqual(_BankPaymentMethodTok, MappedPaymentMethod(EcomSalesPmtLine), 'S1.a: payment method of the e-commerce payment line');
        _Assert.AreEqual(152.00, EcomSalesPmtLine.Amount, 'S1.a: amount of the e-commerce payment line');
        _Assert.AreEqual(_ManualSalePaymentIdTok, EcomSalesPmtLine."Payment Reference", 'S1.a: payment reference of the e-commerce payment line');
        // [THEN] the sales order has one payment line of SPFYBANK, 152.00, captured
        FindSalesOrderPaymentLines('S1.a', EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'S1.a: sales order payment lines');
        PaymentLine.FindFirst();
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentLine."Source No.", 'S1.a: payment method of the sales order payment line');
        _Assert.AreEqual(152.00, PaymentLine.Amount, 'S1.a: amount of the sales order payment line');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'S1.a: "Date Captured" of the sales order payment line');
    end;

    [Test]
    procedure GivenMobilePaySaleWithEmptyReceipt_WhenOpenEventProcessed_ThenPaymentMethodLine()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A successful sale of a card gateway whose receipt is empty imports as a payment-method line.
        ShopifyId := '928640000102';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S2.a: an order of 152.00 paid by a successful "altapay_mobilepay" sale of 152.00 with receipt {}
        Transactions.Add(TransactionJson(_MobilePaySaleIdTok, 'SALE', 'SUCCESS', _MobilePayGatewayTok, '{}', 'mp-2a', '', '', 152, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed and the document has one payment-method line of SPFYBANK, 152.00
        AssertEventProcessed('S2.a', OpenEntry);
        AssertOnePaymentMethodLine('S2.a', ShopifyId, 152.00);
    end;

    [Test]
    procedure GivenBankTransferSaleWithoutReceipt_WhenOpenEventProcessed_ThenPaymentMethodLine()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A successful sale that carries no receipt at all imports as a payment-method line.
        ShopifyId := '928640000103';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S2.b: an order of 152.00 paid by a successful "Bank Transfer" sale of 152.00 that has no receipt
        Transactions.Add(TransactionJson(_ManualSaleIdTok, 'SALE', 'SUCCESS', _BankTransferGatewayTok, '', _ManualSalePaymentIdTok, '', '', 152, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed and the document has one payment-method line of SPFYBANK, 152.00
        AssertEventProcessed('S2.b', OpenEntry);
        AssertOnePaymentMethodLine('S2.b', ShopifyId, 152.00);
    end;

    [Test]
    procedure GivenSaleWithoutPaymentId_WhenOpenEventProcessed_ThenTransactionIdIsTheReference()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A payment for which Shopify sends no payment ID takes the Shopify transaction ID as its reference.
        ShopifyId := '928640000104';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S10.a: an order of 152.00 paid by the successful "Bank Transfer" sale 21074190401756 of 152.00, receipt {}, with no payment ID
        Transactions.Add(TransactionJson(_NoPaymentIdSaleIdTok, 'SALE', 'SUCCESS', _BankTransferGatewayTok, '{}', '', '', '', 152, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed
        AssertEventProcessed('S10.a', OpenEntry);
        // [THEN] the e-commerce payment reference is the transaction ID
        FindEcomDocument('S10.a', ShopifyId, EcomSalesHeader);
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesPmtLine.Count(), 'S10.a: e-commerce payment lines');
        EcomSalesPmtLine.FindFirst();
        _Assert.AreEqual(_NoPaymentIdSaleIdTok, EcomSalesPmtLine."Payment Reference", 'S10.a: payment reference of the e-commerce payment line');
        // [THEN] the sales order payment line carries the transaction ID as "No." and "Transaction ID"
        FindSalesOrderPaymentLines('S10.a', EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'S10.a: sales order payment lines');
        PaymentLine.FindFirst();
        _Assert.AreEqual(_NoPaymentIdSaleIdTok, PaymentLine."No.", 'S10.a: "No." of the sales order payment line');
        _Assert.AreEqual(_NoPaymentIdSaleIdTok, PaymentLine."Transaction ID", 'S10.a: "Transaction ID" of the sales order payment line');
    end;

    #endregion

    #region Unpaid orders of normal items

    [Test]
    procedure GivenPendingManualSaleOnly_WhenOpenEventProcessed_ThenOrderImportedWithoutPayment()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid order of a manual payment method imports with no payment line.
        ShopifyId := '928640000111';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S3.a: a Pending order of 1 item at 152.00 whose only transaction is the pending manual sale P
        Transactions.Add(PendingManualSaleP(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, the document has no payment line, and its sales order of 152.00 has none
        AssertUnpaidOrderImported('S3.a', OpenEntry, ShopifyId);
    end;

    [Test]
    procedure GivenNoTransactions_WhenOpenEventProcessed_ThenOrderImportedWithoutPayment()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order on payment terms, with no transaction, imports with no payment line.
        ShopifyId := '928640000112';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S3.b: a Pending order of 1 item at 152.00 with no transaction
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, the document has no payment line, and its sales order of 152.00 has none
        AssertUnpaidOrderImported('S3.b', OpenEntry, ShopifyId);
    end;

    [Test]
    procedure GivenPendingCardSaleOnly_WhenOpenEventProcessed_ThenNoSuccessfulTransactionsError()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order whose only payment is a pending card payment keeps today's error.
        ShopifyId := '928640000113';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S3.c: a Pending order of 1 item at 152.00 whose only transaction is the pending Worldline sale K
        Transactions.Add(TransactionJson(_PendingCardSaleIdTok, 'SALE', 'PENDING', _WorldlineGatewayTok, '{}', 'wl-3', '', '', 152, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the "no successful transactions" error, and no document and no sales order exist
        AssertEventError('S3.c', OpenEntry, _NoSuccessfulTransactionsErr);
        AssertNothingCreated('S3.c', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenFailedCardSaleThenPendingManualSale_WhenOpenEventProcessed_ThenOrderImportedWithoutPayment()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order whose card payment failed before the customer chose a bank transfer imports with no payment line.
        ShopifyId := '928640000114';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S3.d: a Pending order of 1 item at 152.00 with a failed Worldline sale of 152.00, then the pending manual sale P
        Transactions.Add(TransactionJson(_FailedCardSaleIdTok, 'SALE', 'FAILURE', _WorldlineGatewayTok, '{}', 'wl-4', '', '', 152, 0));
        Transactions.Add(PendingManualSaleP(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, the document has no payment line, and its sales order of 152.00 has none
        AssertUnpaidOrderImported('S3.d', OpenEntry, ShopifyId);
    end;

    [Test]
    procedure GivenEntriaDocumentWithoutPaymentLines_WhenProcessed_ThenNoPaymentLinesError()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        LibraryInventory: Codeunit "Library - Inventory";
        LibraryUtility: Codeunit "Library - Utility";
        NoPaymentLinesErr: Label 'Document %1 has no payment lines.', Locked = true;
    begin
        // [SCENARIO] An Entria order with an amount and no payment line is still refused before its sales order is created.
        // [GIVEN] S4.a: an Entria Order document of store TEST-STORE with one line of 100.00 and no payment line
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader."External No." := LibraryUtility.GenerateGUID();
        EcomSalesHeader."Ecommerce Store Code" := 'TEST-STORE';
        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Entria;
        EcomSalesHeader."Received Date" := WorkDate();
        EcomSalesHeader.Insert(true);
        EcomSalesLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesLine."Line No." := 10000;
        EcomSalesLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesLine."External Document No." := EcomSalesHeader."External No.";
        EcomSalesLine.Type := EcomSalesLine.Type::Item;
        EcomSalesLine.Subtype := EcomSalesLine.Subtype::Item;
        EcomSalesLine."No." := LibraryInventory.CreateItemNo();
        EcomSalesLine.Quantity := 1;
        EcomSalesLine."Unit Price" := 100;
        EcomSalesLine."Line Amount" := 100;
        EcomSalesLine.Insert(true);

        // [WHEN] the e-commerce job tries to create the sales order
        asserterror EcomSalesDocImplV2.Process(EcomSalesHeader);

        // [THEN] it is refused with "Document <external no.> has no payment lines.", and no sales order is created
        _Assert.ExpectedError(StrSubstNo(NoPaymentLinesErr, EcomSalesHeader."External No."));
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        _Assert.AreEqual(0, SalesHeader.Count(), 'S4.a: sales orders of the e-commerce document');
    end;

    #endregion

    #region Paid orders with virtual items

    [Test]
    procedure GivenVoucherPaidByManualSaleCapturedExternally_WhenOpenEventProcessed_ThenVoucherIssuedAndLineCaptured()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher paid by a manual sale on a "Captured Externally" mapping is issued, and the sales order gets one captured payment line.
        ShopifyId := '928640000121';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S5.a: a Paid order of a retail voucher of 100.00 paid by the manual sale M of 100.00, "Bank Transfer" mapped as "Captured Externally"
        Transactions.Add(ManualSaleM(100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed and one retail voucher of 100.00 is issued for the order
        AssertEventProcessed('S5.a', OpenEntry);
        FindEcomDocument('S5.a', ShopifyId, EcomSalesHeader);
        AssertVoucherIssued('S5.a', EcomSalesHeader, 100.00);
        // [THEN] the sales order has exactly one payment line, SPFYBANK, 100.00, captured; the voucher-only order is posted at once, so the line is read on its invoice
        FindPostedInvoice('S5.a', ShopifyId, SalesInvoiceHeader);
        FindInvoicePaymentLines(SalesInvoiceHeader, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'S5.a: sales order payment lines');
        PaymentLine.FindFirst();
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentLine."Source No.", 'S5.a: payment method of the sales order payment line');
        _Assert.AreEqual(100.00, PaymentLine.Amount, 'S5.a: amount of the sales order payment line');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'S5.a: "Date Captured" of the sales order payment line');
    end;

    [Test]
    procedure GivenVoucherPaidByUncapturedAuthorization_WhenOpenEventProcessed_ThenCaptureError()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher paid by an authorization that is not captured, on a store that sends no capture requests, keeps today's capture error.
        ShopifyId := '928640000122';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S5.b: an Authorized order of a retail voucher of 100.00 paid by a successful, uncaptured "altapay_mobilepay" authorization of 100.00
        Transactions.Add(AuthorizationJson(100, 100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'AUTHORIZED'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the capture error, and no document, no voucher and no sales order exist
        AssertEventErrorStartsWith('S5.b', OpenEntry, _CaptureNotAllowedTxt);
        AssertNothingCreated('S5.b', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenVoucherAndItemPartlyPaidByAuthorization_WhenOpenEventProcessed_ThenCaptureError()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order paid by a manual sale and an uncaptured authorization keeps today's capture error.
        ShopifyId := '928640000123';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S5.d: a Partially paid order of a voucher of 100.00 and 1 item at 52.00, paid by the manual sale M of 100.00 and an uncaptured "altapay_mobilepay" authorization of 52.00
        Transactions.Add(ManualSaleM(100));
        Transactions.Add(AuthorizationJson(52, 52));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ',' + ItemLine('2', Sku, 52) + ']', Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the capture error, and no document, no voucher and no sales order exist
        AssertEventErrorStartsWith('S5.d', OpenEntry, _CaptureNotAllowedTxt);
        AssertNothingCreated('S5.d', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenVoucherAndItemPaidBySplitManualSale_WhenOpenEventProcessed_ThenAllPaymentLinesCaptured()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A manual sale that pays a voucher and an item is split over the voucher and the rest, and every sales order payment line is captured.
        ShopifyId := '928640000124';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S5.e: a Paid order of a voucher of 100.00 and 1 item at 52.00, paid by one successful "Bank Transfer" sale of 152.00 with payment ID rfd-152, mapped as "Captured Externally"
        Transactions.Add(TransactionJson(_SplitManualSaleIdTok, 'SALE', 'SUCCESS', _BankTransferGatewayTok, '{}', 'rfd-152', '', '', 152, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ',' + ItemLine('2', Sku, 52) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed and the voucher of 100.00 is issued
        AssertEventProcessed('S5.e', OpenEntry);
        FindEcomDocument('S5.e', ShopifyId, EcomSalesHeader);
        AssertVoucherIssued('S5.e', EcomSalesHeader, 100.00);
        // [THEN] the sales order payment lines add up to 152.00 and none of them is uncaptured; the voucher line is posted at once, so the lines are read on the sales order and on its invoice
        FindPostedInvoice('S5.e', ShopifyId, SalesInvoiceHeader);
        FindInvoicePaymentLines(SalesInvoiceHeader, InvoicePaymentLine);
        InvoicePaymentLine.CalcSums(Amount);
        FindSalesOrderPaymentLines('S5.e', EcomSalesHeader, PaymentLine);
        PaymentLine.CalcSums(Amount);
        _Assert.AreEqual(152.00, PaymentLine.Amount + InvoicePaymentLine.Amount, 'S5.e: sum of the payment lines on the sales order and its invoice');
        _Assert.AreEqual(100.00, InvoicePaymentLine.Amount, 'S5.e: payment of the posted invoice of the voucher');
        _Assert.AreEqual(52.00, PaymentLine.Amount, 'S5.e: payment left on the sales order for the item');
        _Assert.AreEqual(52.00, SalesOrderOutstandingAmount(EcomSalesHeader), 'S5.e: amount of the item left on the sales order');
        PaymentLine.SetRange("Date Captured", 0D);
        InvoicePaymentLine.SetRange("Date Captured", 0D);
        _Assert.AreEqual(0, PaymentLine.Count() + InvoicePaymentLine.Count(), 'S5.e: payment lines on the sales order and its invoice that are not captured');
    end;

    [Test]
    procedure GivenVoucherPaidByManualSaleNotCapturedExternally_WhenOpenEventProcessed_ThenCaptureError()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher paid by a manual sale whose mapping is not "Captured Externally" is refused as a card sale is today.
        ShopifyId := '928640000125';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S5.g: a Paid order of a voucher of 100.00 paid by the manual sale M of 100.00, "Bank Transfer" mapped with "Captured Externally" = No
        Transactions.Add(ManualSaleM(100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the capture error, and no document, no voucher and no sales order exist
        AssertEventErrorStartsWith('S5.g', OpenEntry, _CaptureNotAllowedTxt);
        AssertNothingCreated('S5.g', StoreCode, ShopifyId);
    end;

    #endregion

    #region Unpaid orders with virtual items

    [Test]
    procedure GivenPendingVoucherOrder_WhenOpenEventProcessed_ThenVirtualItemsRefused()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid voucher order on a store with no capture requests is refused with the virtual-items error.
        ShopifyId := '928640000131';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.a: a Pending order of a voucher of 100.00 whose only transaction is the pending manual sale Q of 100.00
        Transactions.Add(PendingManualSaleQ(100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the virtual-items text, and no document, no voucher and no sales order exist
        AssertEventError('S6.a', OpenEntry, StrSubstNo(_VirtualItemsNotPaidErr, ShopifyId, 'PENDING'));
        AssertNothingCreated('S6.a', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenPendingVoucherOrderOnCaptureStore_WhenOpenEventProcessed_ThenVirtualItemsRefused()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Subscribers: Codeunit "NPR Spfy Manual Payment Tests";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid voucher order is refused with the virtual-items error also on a store that sends capture requests.
        ShopifyId := '928640000132';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.b: a store that sends payment capture requests, and a Pending order of a voucher of 100.00 whose only transaction is the pending manual sale Q of 100.00
        Subscribers.BindForCaptureRequests(StoreCode);
        Transactions.Add(PendingManualSaleQ(100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);
        UnbindSubscription(Subscribers);

        // [THEN] the event is in Error with the virtual-items text, and no document, no voucher and no sales order exist
        AssertEventError('S6.b', OpenEntry, StrSubstNo(_VirtualItemsNotPaidErr, ShopifyId, 'PENDING'));
        AssertNothingCreated('S6.b', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenFreeVoucherOrder_WhenOpenEventProcessed_ThenVoucherIssuedAndZeroInvoicePosted()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher given away at a 100% discount imports, is issued, and its sales order is posted at once as an invoice of 0.00 with no payment line.
        ShopifyId := '928640000134';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.d: a posting setup that posts the line discount of the voucher line, and a Paid order of total 0.00 with one voucher of 100.00 at a 100% discount and no transaction
        EnsureVoucherLineDiscountAccount();
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 100) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, the document is created and its voucher is issued
        AssertEventProcessed('S6.d', OpenEntry);
        FindEcomDocument('S6.d', ShopifyId, EcomSalesHeader);
        AssertVoucherIssued('S6.d', EcomSalesHeader);
        // [THEN] the import recorded no posting error
        _Assert.AreEqual('', EcomSalesHeader."Last Posting Error Message", 'S6.d: posting error of the e-commerce document');
        // [THEN] one invoice of 0.00 is posted with no payment line, and no payment line is left for the sales order number
        FindPostedInvoice('S6.d', ShopifyId, SalesInvoiceHeader);
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(0.00, SalesInvoiceHeader."Amount Including VAT", 'S6.d: amount of the posted invoice');
        FindInvoicePaymentLines(SalesInvoiceHeader, InvoicePaymentLine);
        _Assert.AreEqual(0, InvoicePaymentLine.Count(), 'S6.d: payment lines of the posted invoice');
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        _Assert.AreEqual(0, PaymentLine.Count(), 'S6.d: payment lines of the sales order number');
    end;

    [Test]
    procedure GivenVoucherOrderOnPaymentTerms_WhenOpenEventProcessed_ThenVirtualItemsRefused()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid voucher order on payment terms, with no transaction, is refused with the virtual-items error.
        ShopifyId := '928640000135';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.e: a Pending order of a voucher of 100.00 with no transaction
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the virtual-items text, and no document, no voucher and no sales order exist
        AssertEventError('S6.e', OpenEntry, StrSubstNo(_VirtualItemsNotPaidErr, ShopifyId, 'PENDING'));
        AssertNothingCreated('S6.e', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenUnpaidItemAndFreeVoucher_WhenOpenEventProcessed_ThenVoucherIssuedWithoutPayment()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid order whose voucher costs nothing imports, the voucher is issued, and the sales order has no payment line.
        ShopifyId := '928640000137';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.g: a Pending order of 1 item at 152.00 and a voucher at 0.00, whose only transaction is the pending manual sale Q of 152.00
        Transactions.Add(PendingManualSaleQ(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ',' + VoucherLine('2', Sku, 100, 100) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, the document is created and its voucher is issued
        AssertEventProcessed('S6.g', OpenEntry);
        FindEcomDocument('S6.g', ShopifyId, EcomSalesHeader);
        AssertVoucherIssued('S6.g', EcomSalesHeader);
        // [THEN] the sales order has no payment line
        FindSalesOrderPaymentLines('S6.g', EcomSalesHeader, PaymentLine);
        _Assert.AreEqual(0, PaymentLine.Count(), 'S6.g: sales order payment lines');
    end;

    [Test]
    procedure GivenPaidVoucherOrderWithoutTransactions_WhenOpenEventProcessed_ThenVirtualItemsRefused()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order that Shopify shows as Paid with no transaction is refused with the virtual-items error.
        ShopifyId := '928640000143';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.p: a Paid order of a voucher of 100.00 with no transaction
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the no-payment-transaction text, and no document, no voucher and no sales order exist
        AssertEventError('S6.p', OpenEntry, StrSubstNo(_VirtualItemsNoPaymentErr, ShopifyId, 'PAID'));
        AssertNothingCreated('S6.p', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenTaxedVoucherPartlyPaidBelowItsTax_WhenOpenEventProcessed_ThenVirtualItemsRefused()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A partly paid voucher order whose successful sale pays the voucher's price but not its tax is refused with the virtual-items error.
        ShopifyId := '928640000144';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S6.s: a Partially paid order, prices excluding tax, of a voucher of 100.00 with a tax line of 25% (25.00), with the manual sale M of 100.00 and the pending manual sale Q of 25.00, "Bank Transfer" mapped as "Captured Externally"
        Transactions.Add(ManualSaleM(100));
        Transactions.Add(PendingManualSaleQ(25));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0, TaxLines(25, 25)) + ']', Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the virtual-items text, and no document, no voucher and no sales order exist
        AssertEventError('S6.s', OpenEntry, StrSubstNo(_VirtualItemsNotPaidErr, ShopifyId, 'PARTIALLY_PAID'));
        AssertNothingCreated('S6.s', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenPartlyRefundedVoucherAndItemOrder_WhenOpenEventProcessed_ThenVoucherIssued()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order paid by a manual sale that was partly refunded before the import imports, and its voucher is issued.
        ShopifyId := '928640000145';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S6.u: a Partially refunded order of a voucher of 100.00 and 1 item at 52.00, with a successful "Bank Transfer" sale of 152.00 with payment ID rfd-152 and a successful refund of 10.00 of it, "Bank Transfer" mapped as "Captured Externally"
        Transactions.Add(TransactionJson(_SplitManualSaleIdTok, 'SALE', 'SUCCESS', _BankTransferGatewayTok, '{}', 'rfd-152', '', '', 152, 0));
        Transactions.Add(TransactionJson(_RefundIdTok, 'REFUND', 'SUCCESS', _BankTransferGatewayTok, '{}', '', _SplitManualSaleIdTok, 'SALE', 10, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ',' + ItemLine('2', Sku, 52) + ']', Transactions, 'PARTIALLY_REFUNDED'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed and the document has one payment-method line of SPFYBANK, 152.00
        AssertEventProcessed('S6.u', OpenEntry);
        AssertOnePaymentMethodLine('S6.u', ShopifyId, 152.00);
        // [THEN] the voucher of 100.00 is issued
        FindEcomDocument('S6.u', ShopifyId, EcomSalesHeader);
        AssertVoucherIssued('S6.u', EcomSalesHeader, 100.00);
    end;

    [Test]
    procedure GivenVoucherAndItemPartlyPaidByManualSale_WhenOpenEventProcessed_ThenVoucherIssuedAndItemUnpaid()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A partly paid voucher order whose manual sale pays the voucher imports, the voucher is issued and invoiced with that payment, and the item stays on the sales order unpaid.
        ShopifyId := '928640000138';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S6.h: a Partially paid order of a voucher of 100.00 and 1 item at 52.00, with the manual sale M of 100.00 and the pending manual sale Q of 52.00, "Bank Transfer" mapped as "Captured Externally"
        Transactions.Add(ManualSaleM(100));
        Transactions.Add(PendingManualSaleQ(52));
        InsertPartlyPaidVoucherAndItemOrder(OpenEntry, StoreCode, ShopifyId, Sku, Transactions);

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the voucher of 100.00 is issued and invoiced at once with one captured SPFYBANK payment of 100.00, and the item of 52.00 stays on the sales order
        AssertVoucherInvoicedAndItemUnpaid('S6.h', OpenEntry, ShopifyId, Sku);
    end;

    [Test]
    procedure GivenVoucherAndItemPartlyPaidByCardSale_WhenOpenEventProcessed_ThenVoucherIssuedAndItemUnpaid()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order paid by a card sale, with an item added in Shopify after the payment, imports as a partly paid order whose voucher is issued and invoiced.
        ShopifyId := '928640000146';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.r: "altapay_mobilepay" mapped to SPFYBANK as "Captured Externally", and a Partially paid order of a voucher of 100.00 and 1 item at 52.00 added after the payment, with one successful "altapay_mobilepay" sale of 100.00, receipt {}
        SetPaymentMapping(StoreCode, _MobilePayGatewayTok, true);
        Transactions.Add(TransactionJson(_MobilePaySaleIdTok, 'SALE', 'SUCCESS', _MobilePayGatewayTok, '{}', 'mp-6r', '', '', 100, 0));
        InsertPartlyPaidVoucherAndItemOrder(OpenEntry, StoreCode, ShopifyId, Sku, Transactions);

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the voucher of 100.00 is issued and invoiced at once with one captured SPFYBANK payment of 100.00, and the item of 52.00 stays on the sales order
        AssertVoucherInvoicedAndItemUnpaid('S6.r', OpenEntry, ShopifyId, Sku);
    end;

    [Test]
    procedure GivenVoucherAndItemPartlyPaidByGiftCard_WhenOpenEventProcessed_ThenVoucherIssuedWithGiftCardPayment()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order paid by a Shopify gift card, with an item added in Shopify after the payment, imports with a voucher payment line, and its voucher is issued.
        ShopifyId := '928640000147';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.t: the BC voucher SPFYEDGC01 of Shopify gift card 9274659, and a Partially paid order of a voucher of 100.00 and 1 item at 52.00 added after the payment, with one successful "gift_card" sale of 100.00 whose receipt names gift card 9274659
        PrepareShopifyGiftCard(StoreCode);
        Transactions.Add(TransactionJson(_GiftCardSaleIdTok, 'SALE', 'SUCCESS', _GiftCardGatewayTok, '{"gift_card_id":"gid://shopify/GiftCard/' + _GiftCardIdTok + '"}', '', '', '', 100, 0));
        InsertPartlyPaidVoucherAndItemOrder(OpenEntry, StoreCode, ShopifyId, Sku, Transactions);

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed
        AssertEventProcessed('S6.t', OpenEntry);
        // [THEN] the document has one voucher payment line of 100.00 for the voucher SPFYEDGC01
        FindEcomDocument('S6.t', ShopifyId, EcomSalesHeader);
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesPmtLine.Count(), 'S6.t: e-commerce payment lines');
        EcomSalesPmtLine.FindFirst();
        _Assert.AreEqual(EcomSalesPmtLine."Payment Method Type"::Voucher, EcomSalesPmtLine."Payment Method Type", 'S6.t: type of the e-commerce payment line');
        _Assert.AreEqual(100.00, EcomSalesPmtLine.Amount, 'S6.t: amount of the e-commerce payment line');
        _Assert.AreEqual(_GiftCardReferenceNoTok, EcomSalesPmtLine."Payment Reference", 'S6.t: reference of the voucher SPFYEDGC01 on the e-commerce payment line');
        // [THEN] the voucher of 100.00 is issued
        AssertVoucherIssued('S6.t', EcomSalesHeader, 100.00);
    end;

    [Test]
    procedure GivenAuthorizedVoucherOrderOnCaptureStore_WhenOpenEventProcessed_ThenDocumentWaitsForCapture()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Subscribers: Codeunit "NPR Spfy Manual Payment Tests";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An authorized card order with a voucher imports on a store that sends capture requests, and the voucher waits for the capture.
        ShopifyId := '928640000139';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.k: a store that sends payment capture requests, and an Authorized order of a voucher of 100.00 paid by a successful "altapay_mobilepay" authorization of 100.00
        Subscribers.BindForCaptureRequests(StoreCode);
        Transactions.Add(AuthorizationJson(100, 100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'AUTHORIZED'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);
        UnbindSubscription(Subscribers);

        // [THEN] the event is Processed, the document has one payment line of 100.00 and no voucher is issued
        AssertDocumentWaitsForCapture('S6.k', OpenEntry, ShopifyId);
    end;

    [Test]
    procedure GivenVoucherPaidByPendingSaleMarkedAsPaid_WhenOpenEventProcessed_ThenVoucherIssuedAndOneCapturedLine()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order marked as paid in Shopify, which keeps its pending sale next to the successful one, is issued with one captured payment line.
        ShopifyId := '928640000140';
        PrepareVoucherOrderStore(ShopifyId, true, StoreCode, Sku);

        // [GIVEN] S6.l: a Paid order of a voucher of 100.00 with the pending manual sale P of 100.00 and its successful child C of 100.00, "Bank Transfer" mapped as "Captured Externally"
        Transactions.Add(PendingManualSaleP(100));
        Transactions.Add(ManualSaleC(100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed and the voucher of 100.00 is issued
        AssertEventProcessed('S6.l', OpenEntry);
        FindEcomDocument('S6.l', ShopifyId, EcomSalesHeader);
        AssertVoucherIssued('S6.l', EcomSalesHeader, 100.00);
        // [THEN] the sales order has exactly one payment line, SPFYBANK, 100.00, captured; the voucher-only order is posted at once, so the line is read on its invoice
        FindPostedInvoice('S6.l', ShopifyId, SalesInvoiceHeader);
        FindInvoicePaymentLines(SalesInvoiceHeader, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'S6.l: sales order payment lines');
        PaymentLine.FindFirst();
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentLine."Source No.", 'S6.l: payment method of the sales order payment line');
        _Assert.AreEqual(100.00, PaymentLine.Amount, 'S6.l: amount of the sales order payment line');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'S6.l: "Date Captured" of the sales order payment line');
    end;

    [Test]
    procedure GivenVoucherPartlyPaidByCardSale_WhenOpenEventProcessed_ThenVirtualItemsRefused()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order of which a card sale paid only a part is refused with the virtual-items error.
        ShopifyId := '928640000141';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.m: a Partially paid order of a voucher of 100.00 with one successful "altapay_mobilepay" sale of 20.00, receipt {}
        Transactions.Add(TransactionJson(_MobilePaySaleIdTok, 'SALE', 'SUCCESS', _MobilePayGatewayTok, '{}', 'mp-6m', '', '', 20, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the virtual-items text, and no document, no voucher and no sales order exist
        AssertEventError('S6.m', OpenEntry, StrSubstNo(_VirtualItemsNotPaidErr, ShopifyId, 'PARTIALLY_PAID'));
        AssertNothingCreated('S6.m', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenPartlyCapturedAuthorizationOnCaptureStore_WhenOpenEventProcessed_ThenDocumentWaitsForCapture()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Subscribers: Codeunit "NPR Spfy Manual Payment Tests";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A voucher order whose card authorization was partly captured in the Shopify admin imports, and no voucher is issued yet.
        ShopifyId := '928640000142';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.o: a store that sends payment capture requests, and a Partially paid order of a voucher of 100.00 with a successful "altapay_mobilepay" authorization of 100.00 and a successful capture of 60.00 of it
        Subscribers.BindForCaptureRequests(StoreCode);
        Transactions.Add(AuthorizationJson(100, 40));
        Transactions.Add(TransactionJson(_CaptureIdTok, 'CAPTURE', 'SUCCESS', _MobilePayGatewayTok, '{}', 'mp-cap', _AuthorizationIdTok, 'AUTHORIZATION', 60, 0));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);
        UnbindSubscription(Subscribers);

        // [THEN] the event is Processed, the document has one payment line of 100.00 and no voucher is issued
        AssertDocumentWaitsForCapture('S6.o', OpenEntry, ShopifyId);
    end;

    #endregion

    #region Closed orders that BC never imported

    [Test]
    procedure GivenClosedPendingVoucherOrderNotInBC_WhenClosedEventProcessed_ThenVirtualItemsRefused()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A closed unpaid voucher order that BC never imported is refused with the virtual-items error, and nothing is posted.
        ShopifyId := '928640000133';
        PrepareVoucherOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S6.c: a Closed event, and no document in BC, for a Pending order of a voucher of 100.00 whose only transaction is the pending manual sale Q of 100.00
        Transactions.Add(PendingManualSaleQ(100));
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ']', Transactions, 'PENDING'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the event is in Error with the virtual-items text, no document, voucher or sales order exists, and nothing is posted
        AssertEventError('S6.c', ClosedEntry, StrSubstNo(_VirtualItemsNotPaidErr, ShopifyId, 'PENDING'));
        AssertNothingCreated('S6.c', StoreCode, ShopifyId);
    end;

    [Test]
    procedure GivenClosedUnpaidOrderNotInBC_WhenClosedEventProcessed_ThenPostedWithOpenCustomerEntry()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A closed unpaid order that BC never imported is created and posted with no payment, and the customer owes its amount.
        ShopifyId := '928640000151';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S7.a: a Closed event, and no document in BC, for a fulfilled Pending order of 1 item at 152.00 whose only transaction is the pending manual sale P
        Transactions.Add(PendingManualSaleP(152));
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, ClosedOrderJson(ShopifyId, '[' + FulfilledItemLine('1', Sku, 152) + ']', '1', 152, Transactions, 'PENDING'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the event is Processed and one invoice of 152.00 is posted with no payment line
        AssertEventProcessed('S7.a', ClosedEntry);
        FindPostedInvoice('S7.a', ShopifyId, SalesInvoiceHeader);
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SalesInvoiceHeader."Amount Including VAT", 'S7.a: amount of the posted invoice');
        FindInvoicePaymentLines(SalesInvoiceHeader, PaymentLine);
        _Assert.AreEqual(0, PaymentLine.Count(), 'S7.a: payment lines of the posted invoice');
        // [THEN] the invoice leaves an open customer ledger entry of 152.00 for SPFYTESTCUST
        FindInvoiceCustLedgerEntry('S7.a', SalesInvoiceHeader, CustLedgerEntry);
        _Assert.AreEqual(_CustomerNoTok, CustLedgerEntry."Customer No.", 'S7.a: customer of the invoice entry');
        _Assert.AreEqual(152.00, CustLedgerEntry."Remaining Amount", 'S7.a: remaining amount of the invoice entry');
        _Assert.IsTrue(CustLedgerEntry.Open, 'S7.a: the invoice entry is open');
    end;

    #endregion

    #region Orders imported unpaid and closed later

    [Test]
    procedure GivenOrderImportedUnpaid_WhenClosedAfterMarkAsPaid_ThenPostedWithCapturedPayment()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OpenEventResult: Text;
    begin
        // [SCENARIO] An order imported unpaid gets its bank payment at the Closed event after "Mark as paid", and the payment settles the invoice.
        ShopifyId := '928640000161';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S8.a: the Open event of a Pending order of 1 item at 152.00 with only the pending manual sale P was processed
        OpenEventResult := ImportUnpaidOpenOrder(StoreCode, ShopifyId, Sku);
        // [GIVEN] S8.a: the order was marked as paid, fulfilled and closed: its Closed event has P and its successful child C of 152.00
        Transactions.Add(PendingManualSaleP(152));
        Transactions.Add(ManualSaleC(152));
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, ClosedOrderJson(ShopifyId, '[' + FulfilledItemLine('1', Sku, 152) + ']', '1', 152, Transactions, 'PAID'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the Closed event and the Open event before it are Processed
        AssertClosedAndOpenProcessed('S8.a', ClosedEntry, OpenEventResult);
        // [THEN] one invoice of 152.00 is posted with one captured SPFYBANK payment line of 152.00
        FindPostedInvoice('S8.a', ShopifyId, SalesInvoiceHeader);
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SalesInvoiceHeader."Amount Including VAT", 'S8.a: amount of the posted invoice');
        FindInvoicePaymentLines(SalesInvoiceHeader, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'S8.a: payment lines of the posted invoice');
        PaymentLine.FindFirst();
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentLine."Source No.", 'S8.a: payment method of the invoice payment line');
        _Assert.AreEqual(152.00, PaymentLine.Amount, 'S8.a: amount of the invoice payment line');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'S8.a: "Date Captured" of the invoice payment line');
        // [THEN] the payment is posted against the invoice, so nothing remains on the customer entry
        FindInvoiceCustLedgerEntry('S8.a', SalesInvoiceHeader, CustLedgerEntry);
        _Assert.AreEqual(0.00, CustLedgerEntry."Remaining Amount", 'S8.a: remaining amount of the invoice entry');
    end;

    [Test]
    procedure GivenOrderImportedUnpaid_WhenClosedStillUnpaid_ThenPostedWithOpenCustomerEntry()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OpenEventResult: Text;
    begin
        // [SCENARIO] An order imported unpaid and fulfilled and archived while still unpaid is posted with no payment, and the customer owes its amount.
        ShopifyId := '928640000162';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S8.b: the Open event of a Pending order of 1 item at 152.00 with only the pending manual sale P was processed
        OpenEventResult := ImportUnpaidOpenOrder(StoreCode, ShopifyId, Sku);
        // [GIVEN] S8.b: the order was fulfilled and archived by hand while unpaid: its Closed event has only P
        Transactions.Add(PendingManualSaleP(152));
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, ClosedOrderJson(ShopifyId, '[' + FulfilledItemLine('1', Sku, 152) + ']', '1', 152, Transactions, 'PENDING'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the Closed event and the Open event before it are Processed
        AssertClosedAndOpenProcessed('S8.b', ClosedEntry, OpenEventResult);
        // [THEN] one invoice of 152.00 is posted with no payment line
        FindPostedInvoice('S8.b', ShopifyId, SalesInvoiceHeader);
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SalesInvoiceHeader."Amount Including VAT", 'S8.b: amount of the posted invoice');
        FindInvoicePaymentLines(SalesInvoiceHeader, PaymentLine);
        _Assert.AreEqual(0, PaymentLine.Count(), 'S8.b: payment lines of the posted invoice');
        // [THEN] 152.00 remains on the customer entry
        FindInvoiceCustLedgerEntry('S8.b', SalesInvoiceHeader, CustLedgerEntry);
        _Assert.AreEqual(152.00, CustLedgerEntry."Remaining Amount", 'S8.b: remaining amount of the invoice entry');
    end;

    [Test]
    procedure GivenGiftCardAndPendingManualSale_WhenClosedEventProcessed_ThenPostingRefused()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order paid in part by a Shopify gift card and archived by hand while its bank transfer is still pending is not posted: the Closed event stays in Error and the sales order keeps the gift card payment (accepted limit D13).
        ShopifyId := '928640000207';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] D13: the BC voucher SPFYEDGC01 of Shopify gift card 9274659, and the processed Open event of a Partially paid order of 1 item at 152.00 with a successful "gift_card" sale of 52.00 whose receipt names gift card 9274659, then the pending manual sale P of 100.00
        PrepareShopifyGiftCard(StoreCode);
        Transactions.Add(TransactionJson(_GiftCardSaleIdTok, 'SALE', 'SUCCESS', _GiftCardGatewayTok, '{"gift_card_id":"gid://shopify/GiftCard/' + _GiftCardIdTok + '"}', '', '', '', 52, 0));
        Transactions.Add(PendingManualSaleP(100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PARTIALLY_PAID'));
        ProcessEntry(OpenEntry, ShopifyId);
        // [GIVEN] D13: the order was fulfilled and archived by hand before the bank transfer arrived: its Closed event has the same transactions
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, ClosedOrderJson(ShopifyId, '[' + FulfilledItemLine('1', Sku, 152) + ']', '1', 152, Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the Open event is Processed, and the Closed event fails with the paid-amount error for the 52.00 of the gift card
        AssertEventProcessed('D13', OpenEntry);
        AssertEventError('D13', ClosedEntry, StrSubstNo(_PaidAmountErr, 52.00));
        // [THEN] no invoice is posted, and the sales order stays with exactly one payment line: the gift card voucher payment of 52.00
        SalesOrderNo := SalesOrderNoOf(ShopifyId);
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, SalesOrderNo), 'D13: the sales order still exists');
        _Assert.AreEqual(0, PostedInvoiceCount(SalesOrderNo), 'D13: posted invoices of the sales order');
        FilterDocumentPaymentLines(Database::"Sales Header", SalesOrderNo, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'D13: payment lines of the sales order');
        PaymentLine.FindFirst();
        _Assert.AreEqual(PaymentLine."Payment Type"::Voucher, PaymentLine."Payment Type", 'D13: type of the sales order payment line');
        _Assert.AreEqual(_GiftCardVoucherNoTok, PaymentLine."Source No.", 'D13: voucher of the sales order payment line');
        _Assert.AreEqual(_GiftCardReferenceNoTok, PaymentLine."No.", 'D13: voucher reference of the sales order payment line');
        _Assert.AreEqual(52.00, PaymentLine.Amount, 'D13: amount of the sales order payment line');
    end;

    #endregion

    #region Pending sale with a successful child

    [Test]
    procedure GivenSaleMarkedAsPaidBeforeImport_WhenClosedEventProcessed_ThenOnePaymentLineBilledOnce()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OpenEventResult: Text;
        StartEntryNo: BigInteger;
        OpenBilledPresentment: Decimal;
        OpenBilledShop: Decimal;
    begin
        // [SCENARIO] A pending sale marked as paid before the import gives one payment line, posted against the invoice and billed once.
        ShopifyId := '928640000171';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [GIVEN] S9.a: the Open event of a Paid order of 1 item at 152.00 with the pending manual sale P and its successful child C of 152.00 was processed
        Transactions.Add(PendingManualSaleP(152));
        Transactions.Add(ManualSaleC(152));
        OpenEventResult := ImportOpenOrderWithResult(StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PAID'));
        OpenBilledPresentment := _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT);
        OpenBilledShop := _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP);
        // [GIVEN] S9.a: the order was fulfilled and closed with its order lines unchanged and the transactions P and C
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, ClosedOrderJson(ShopifyId, '[' + FulfilledItemLine('1', Sku, 152) + ']', '1', 152, Transactions, 'PAID'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the Closed event and the Open event before it are Processed
        AssertClosedAndOpenProcessed('S9.a', ClosedEntry, OpenEventResult);
        // [THEN] the invoice of 152.00 has exactly one captured payment line of 152.00
        FindPostedInvoice('S9.a', ShopifyId, SalesInvoiceHeader);
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SalesInvoiceHeader."Amount Including VAT", 'S9.a: amount of the posted invoice');
        FindInvoicePaymentLines(SalesInvoiceHeader, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'S9.a: payment lines of the posted invoice');
        PaymentLine.FindFirst();
        _Assert.AreEqual(152.00, PaymentLine.Amount, 'S9.a: amount of the invoice payment line');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'S9.a: "Date Captured" of the invoice payment line');
        // [THEN] the payment is posted against the invoice, so nothing remains on the customer entry
        FindInvoiceCustLedgerEntry('S9.a', SalesInvoiceHeader, CustLedgerEntry);
        _Assert.AreEqual(0.00, CustLedgerEntry."Remaining Amount", 'S9.a: remaining amount of the invoice entry');
        // [THEN] 152.00 was billed in each billing stream at the Open event, and the billing events still add up to 152.00 in each stream
        _Assert.AreEqual(152.00, OpenBilledPresentment, 'S9.a: billed in presentment currency at the Open event');
        _Assert.AreEqual(152.00, OpenBilledShop, 'S9.a: billed in shop currency at the Open event');
        _Assert.AreEqual(152.00, _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT), 'S9.a: billed in presentment currency');
        _Assert.AreEqual(152.00, _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP), 'S9.a: billed in shop currency');
    end;

    [Test]
    procedure GivenSaleMarkedAsPaidBeforeImport_WhenClosedAfterPartRefund_ThenOneReducedPaymentLineBilledOnce()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        PaymentLine: Record "NPR Magento Payment Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        Transactions: JsonArray;
        ClosedTransactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OpenEventResult: Text;
        StartEntryNo: BigInteger;
        OpenBilledPresentment: Decimal;
        OpenBilledShop: Decimal;
    begin
        // [SCENARIO] A pending sale marked as paid before the import, partly refunded before the Closed event, gives one payment line of what Shopify kept, billed once.
        ShopifyId := '928640000172';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);
        StartEntryNo := _LibBilling.LastBillingQueueEntryNo();

        // [GIVEN] S9.b: the Open event of a Paid order of 1 item at 100.00 and 1 item at 52.00 with the pending manual sale P and its successful child C of 152.00 was processed
        Transactions.Add(PendingManualSaleP(152));
        Transactions.Add(ManualSaleC(152));
        OpenEventResult := ImportOpenOrderWithResult(StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 100) + ',' + ItemLine('2', Sku, 52) + ']', Transactions, 'PAID'));
        OpenBilledPresentment := _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT);
        OpenBilledShop := _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP);
        // [GIVEN] S9.b: the 52.00 line was removed and refunded on C, and the order was fulfilled and closed
        ClosedTransactions.Add(PendingManualSaleP(152));
        ClosedTransactions.Add(ManualSaleC(152));
        ClosedTransactions.Add(TransactionJson(_RefundIdTok, 'REFUND', 'SUCCESS', _BankTransferGatewayTok, '{}', '#1189.3', _ManualSaleChildIdTok, 'SALE', 52, 0));
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId,
            ClosedOrderJson(ShopifyId, '[' + FulfilledItemLine('1', Sku, 100) + ',' + _LibSpfyImport.RemovedLineNodeText('2', Sku, 52, 1, false, 1, 0) + ']', '1', 100, ClosedTransactions, 'PARTIALLY_REFUNDED'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the Closed event and the Open event before it are Processed
        AssertClosedAndOpenProcessed('S9.b', ClosedEntry, OpenEventResult);
        // [THEN] the invoice of 100.00 has exactly one captured payment line of 100.00
        FindPostedInvoice('S9.b', ShopifyId, SalesInvoiceHeader);
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(100.00, SalesInvoiceHeader."Amount Including VAT", 'S9.b: amount of the posted invoice');
        FindInvoicePaymentLines(SalesInvoiceHeader, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'S9.b: payment lines of the posted invoice');
        PaymentLine.FindFirst();
        _Assert.AreEqual(100.00, PaymentLine.Amount, 'S9.b: amount of the invoice payment line');
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'S9.b: "Date Captured" of the invoice payment line');
        // [THEN] the payment is posted against the invoice, so nothing remains on the customer entry
        FindInvoiceCustLedgerEntry('S9.b', SalesInvoiceHeader, CustLedgerEntry);
        _Assert.AreEqual(0.00, CustLedgerEntry."Remaining Amount", 'S9.b: remaining amount of the invoice entry');
        // [THEN] 152.00 was billed in each billing stream at the Open event, and the billing events still add up to 152.00 in each stream
        _Assert.AreEqual(152.00, OpenBilledPresentment, 'S9.b: billed in presentment currency at the Open event');
        _Assert.AreEqual(152.00, OpenBilledShop, 'S9.b: billed in shop currency at the Open event');
        _Assert.AreEqual(152.00, _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT), 'S9.b: billed in presentment currency');
        _Assert.AreEqual(152.00, _LibBilling.AmountQueueQuantitySince(StartEntryNo, "NPR Billing Event Type"::ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP), 'S9.b: billed in shop currency');
    end;

    #endregion

    #region Unpaid orders of a customer whose payment method has a balancing account

    [Test]
    procedure GivenUnpaidOrderOfCashCustomer_WhenClosedEventPosts_ThenInvoiceStaysOpenWithoutBalancingEntry()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OpenEventResult: Text;
    begin
        // [SCENARIO] An unpaid order of a customer whose payment method has a balancing account, closed unpaid in Shopify, posts as an open invoice with no balancing entry.
        ShopifyId := '928640000191';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S11.a: customer SPFYTESTCUST has payment method SPFYCASH with a balancing G/L account
        SetCustomerCashPaymentMethod();
        // [GIVEN] S11.a: the Open event of a Pending order of 1 item at 152.00 with only the pending manual sale P was processed
        OpenEventResult := ImportUnpaidOpenOrder(StoreCode, ShopifyId, Sku);
        // [GIVEN] S11.a: the order was fulfilled and closed while unpaid: its Closed event has only P
        Transactions.Add(PendingManualSaleP(152));
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, ClosedOrderJson(ShopifyId, '[' + FulfilledItemLine('1', Sku, 152) + ']', '1', 152, Transactions, 'PENDING'));

        // [WHEN] the Closed event is processed
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the Closed event and the Open event before it are Processed
        AssertClosedAndOpenProcessed('S11.a', ClosedEntry, OpenEventResult);
        // [THEN] the invoice of 152.00 leaves 152.00 open on the customer, posts nothing to the balancing account of SPFYBANK or of SPFYCASH, and keeps payment method SPFYBANK
        FindPostedInvoice('S11.a', ShopifyId, SalesInvoiceHeader);
        AssertInvoiceOpenWithPaymentMethod('S11.a', SalesInvoiceHeader);
        ResetSharedState();
    end;

    [Test]
    procedure GivenUnpaidOrderOfCashCustomer_WhenUserPostsSalesOrder_ThenInvoiceStaysOpenWithoutBalancingEntry()
    var
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        LibrarySales: Codeunit "Library - Sales";
        StoreCode: Code[20];
        Sku: Code[20];
        InvoiceNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid order of a customer whose payment method has a balancing account, posted by a user in BC, posts as an open invoice with no balancing entry.
        ShopifyId := '928640000192';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S11.b: customer SPFYTESTCUST has payment method SPFYCASH with a balancing G/L account
        SetCustomerCashPaymentMethod();
        // [GIVEN] S11.b: the Open event of a Pending order of 1 item at 152.00 with only the pending manual sale P was processed, and a user set the whole order to ship
        ImportUnpaidOpenOrder(StoreCode, ShopifyId, Sku);
        SalesHeader.Get(SalesHeader."Document Type"::Order, SalesOrderNoOf(ShopifyId));
        SetWholeOrderToShip(SalesHeader);

        // [WHEN] the user posts the sales order, ship and invoice
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] the invoice of 152.00 leaves 152.00 open on the customer, posts nothing to the balancing account of SPFYBANK or of SPFYCASH, and keeps payment method SPFYBANK
        SalesInvoiceHeader.Get(InvoiceNo);
        AssertInvoiceOpenWithPaymentMethod('S11.b', SalesInvoiceHeader);
        ResetSharedState();
    end;

    [Test]
    procedure GivenUnpaidOrderOfCashCustomerWithoutEcomDocument_WhenUserPostsSalesOrder_ThenInvoiceStaysOpenWithoutBalancingEntry()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        LibrarySales: Codeunit "Library - Sales";
        StoreCode: Code[20];
        Sku: Code[20];
        InvoiceNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid order of a customer whose payment method has a balancing account, whose e-commerce document a user deleted before deletion was blocked, posts as an open invoice with no balancing entry.
        ShopifyId := '928640000194';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S11.d: customer SPFYTESTCUST has payment method SPFYCASH with a balancing G/L account
        SetCustomerCashPaymentMethod();
        // [GIVEN] S11.d: the Open event of a Pending order of 1 item at 152.00 with only the pending manual sale P was processed, a user set the whole order to ship, and a user deleted the e-commerce document before deletion was blocked
        ImportUnpaidOpenOrder(StoreCode, ShopifyId, Sku);
        SalesHeader.Get(SalesHeader."Document Type"::Order, SalesOrderNoOf(ShopifyId));
        SetWholeOrderToShip(SalesHeader);
        FindEcomDocument('S11.d', ShopifyId, EcomSalesHeader);
        EcomSalesHeader.Delete(false);

        // [WHEN] the user posts the sales order, ship and invoice
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] the invoice of 152.00 leaves 152.00 open on the customer, posts nothing to the balancing account of SPFYBANK or of SPFYCASH, and keeps payment method SPFYBANK
        SalesInvoiceHeader.Get(InvoiceNo);
        AssertInvoiceOpenWithPaymentMethod('S11.d', SalesInvoiceHeader);
        ResetSharedState();
    end;

    [Test]
    procedure GivenBCSalesOrderOfCashCustomer_WhenUserPostsSalesOrder_ThenInvoiceIsBalanced()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        GLEntry: Record "G/L Entry";
        LibrarySales: Codeunit "Library - Sales";
        StoreCode: Code[20];
        Sku: Code[20];
        InvoiceNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A sales order that a user made in BC for a customer whose payment method has a balancing account still posts against that account.
        ShopifyId := '928640000193';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S11.c: customer SPFYTESTCUST has payment method SPFYCASH with a balancing G/L account, and a user made a sales order of 1 item at 152.00 including VAT, with no e-commerce document
        SetCustomerCashPaymentMethod();
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, _CustomerNoTok);
        SalesHeader.Validate("Location Code", 'SPFYLOC');
        SalesHeader.Validate("Prices Including VAT", true);
        SalesHeader.Validate("External Document No.", ShopifyId);
        SalesHeader.Modify(true);
        LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, Sku, 1);
        SalesLine.Validate("Unit Price", 152);
        SalesLine.Modify(true);
        _Assert.AreEqual(_CashPaymentMethodTok, SalesHeader."Payment Method Code", 'S11.c: payment method of the sales order');

        // [WHEN] the user posts the sales order, ship and invoice
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] one invoice of 152.00 with payment method SPFYCASH is posted, and nothing remains on the customer entry
        SalesInvoiceHeader.Get(InvoiceNo);
        _Assert.AreEqual(_CashPaymentMethodTok, SalesInvoiceHeader."Payment Method Code", 'S11.c: payment method of the posted invoice');
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SalesInvoiceHeader."Amount Including VAT", 'S11.c: amount of the posted invoice');
        FindInvoiceCustLedgerEntry('S11.c', SalesInvoiceHeader, CustLedgerEntry);
        _Assert.AreEqual(0.00, CustLedgerEntry."Remaining Amount", 'S11.c: remaining amount of the invoice entry');
        // [THEN] 152.00 is posted to the balancing account of SPFYCASH
        GLEntry.SetRange("G/L Account No.", CashBalAccountNo());
        GLEntry.SetRange("Document No.", InvoiceNo);
        GLEntry.CalcSums(Amount);
        _Assert.AreEqual(152.00, GLEntry.Amount, 'S11.c: amount posted to the balancing account of SPFYCASH');
        ResetSharedState();
    end;

    #endregion

    #region Payment method of the sales order

    [Test]
    procedure GivenPaidManualSaleOfCashCustomer_WhenOpenEventProcessed_ThenSalesOrderHasBankPaymentMethod()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order paid by a manual sale gets the payment method of the sale's mapping on its sales order, also when the customer card has another payment method.
        ShopifyId := '928640000201';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S13.a: customer SPFYTESTCUST has payment method SPFYCASH, and a Paid order of 1 item at 152.00 paid by the successful manual sale M of 152.00, "Bank Transfer" mapped to SPFYBANK
        SetCustomerCashPaymentMethod();
        Transactions.Add(ManualSaleM(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, and the sales order has payment method SPFYBANK with the balancing account of SPFYBANK
        AssertSalesOrderPaymentMethod('S13.a', OpenEntry, ShopifyId, _BankPaymentMethodTok);
        ResetSharedState();
    end;

    [Test]
    procedure GivenPendingManualSaleOfCashCustomer_WhenOpenEventProcessed_ThenSalesOrderHasBankPaymentMethod()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An unpaid order of a manual payment method gets the payment method of the pending sale's mapping on its sales order, also when the customer card has another payment method.
        ShopifyId := '928640000202';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S13.b: customer SPFYTESTCUST has payment method SPFYCASH, and a Pending order of 1 item at 152.00 whose only transaction is the pending manual sale P of 152.00, "Bank Transfer" mapped to SPFYBANK
        SetCustomerCashPaymentMethod();
        Transactions.Add(PendingManualSaleP(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, and the sales order has payment method SPFYBANK with the balancing account of SPFYBANK
        AssertSalesOrderPaymentMethod('S13.b', OpenEntry, ShopifyId, _BankPaymentMethodTok);
        ResetSharedState();
    end;

    [Test]
    procedure GivenNoTransactionsOfCashCustomer_WhenOpenEventProcessed_ThenSalesOrderKeepsCustomerPaymentMethod()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order on payment terms, with no transaction, keeps the payment method of the customer card on its sales order.
        ShopifyId := '928640000203';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S13.c: customer SPFYTESTCUST has payment method SPFYCASH, and a Pending order of 1 item at 152.00 with no transaction
        SetCustomerCashPaymentMethod();
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, and the sales order has payment method SPFYCASH with the balancing account of SPFYCASH
        AssertSalesOrderPaymentMethod('S13.c', OpenEntry, ShopifyId, _CashPaymentMethodTok);
        ResetSharedState();
    end;

    [Test]
    procedure GivenPendingCodSaleWithoutMapping_WhenOpenEventProcessed_ThenNoPaymentMappingError()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        NoPaymentMappingErr: Label 'There is no payment mapping set for Shopify store %1, payment gateway "%2" and credit card company "%3".', Locked = true;
    begin
        // [SCENARIO] An unpaid order whose pending manual sale has a gateway with no payment mapping is refused, and nothing is created for it.
        ShopifyId := '928640000204';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S13.d: customer SPFYTESTCUST has payment method SPFYCASH, gateway "Cash on Delivery (COD)" has no payment mapping, and a Pending order of 1 item at 152.00 whose only transaction is the pending manual sale D of 152.00 of that gateway
        SetCustomerCashPaymentMethod();
        RemoveCodPaymentMapping(StoreCode);
        Transactions.Add(PendingCodSaleD(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is in Error with the missing payment mapping error, and no document and no sales order exist
        AssertEventError('S13.d', OpenEntry, StrSubstNo(NoPaymentMappingErr, StoreCode, _CashOnDeliveryGatewayTok, ''));
        AssertNothingCreated('S13.d', StoreCode, ShopifyId);
        ResetSharedState();
    end;

    [Test]
    procedure GivenEntriaDocumentOfCashCustomer_WhenProcessed_ThenSalesOrderKeepsCustomerPaymentMethod()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
        LibraryInventory: Codeunit "Library - Inventory";
        LibraryUtility: Codeunit "Library - Utility";
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        Processed: Boolean;
    begin
        // [SCENARIO] An Entria order keeps the payment method of the customer card on its sales order, also when its payment line is mapped to another payment method.
        Initialize();
        _LibSpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        MakeFixtureCustomerPostable();

        // [GIVEN] S13.e: customer SPFYTESTCUST has payment method SPFYCASH, and an Entria Order document of store TEST-STORE for a contact of that customer, with one line of 100.00 and one payment-method line of 100.00 whose mapping gives SPFYBANK
        SetCustomerCashPaymentMethod();
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader."External No." := LibraryUtility.GenerateGUID();
        EcomSalesHeader."Ecommerce Store Code" := 'TEST-STORE';
        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Entria;
        EcomSalesHeader."Sell-to Customer No." := CreateFixtureCustomerContact();
        EcomSalesHeader."Location Code" := 'SPFYLOC';
        EcomSalesHeader."Received Date" := WorkDate();
        EcomSalesHeader.Insert(true);
        EcomSalesLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesLine."Line No." := 10000;
        EcomSalesLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesLine."External Document No." := EcomSalesHeader."External No.";
        EcomSalesLine.Type := EcomSalesLine.Type::Item;
        EcomSalesLine.Subtype := EcomSalesLine.Subtype::Item;
        EcomSalesLine."No." := LibraryInventory.CreateItemNo();
        EcomSalesLine.Quantity := 1;
        EcomSalesLine."Unit Price" := 100;
        EcomSalesLine."Line Amount" := 100;
        EcomSalesLine.Insert(true);
        InsertEntriaBankPaymentLine(EcomSalesHeader, 100);

        // [WHEN] the e-commerce job creates the sales order
        Processed := EcomSalesDocImplV2.Process(EcomSalesHeader);

        // [THEN] the document is processed into one sales order, which has payment method SPFYCASH with the balancing account of SPFYCASH
        _Assert.IsTrue(Processed, 'S13.e: the e-commerce job processed the document');
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        _Assert.AreEqual(1, SalesHeader.Count(), 'S13.e: sales orders of the e-commerce document');
        SalesHeader.FindFirst();
        AssertSalesHeaderPaymentMethod('S13.e', SalesHeader, _CashPaymentMethodTok);
    end;

    [Test]
    procedure GivenGiftCardAndPendingManualSaleOfCashCustomer_WhenOpenEventProcessed_ThenSalesOrderHasBankPaymentMethod()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order paid in part by a Shopify gift card and in part by a pending manual sale gets the payment method of the manual sale's mapping on its sales order.
        ShopifyId := '928640000205';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S13.f: customer SPFYTESTCUST has payment method SPFYCASH, the BC voucher SPFYEDGC01 of Shopify gift card 9274659, and a Partially paid order of 1 item at 152.00 with a successful "gift_card" sale of 52.00 whose receipt names gift card 9274659, then the pending manual sale P of 100.00, "Bank Transfer" mapped to SPFYBANK
        SetCustomerCashPaymentMethod();
        PrepareShopifyGiftCard(StoreCode);
        Transactions.Add(TransactionJson(_GiftCardSaleIdTok, 'SALE', 'SUCCESS', _GiftCardGatewayTok, '{"gift_card_id":"gid://shopify/GiftCard/' + _GiftCardIdTok + '"}', '', '', '', 52, 0));
        Transactions.Add(PendingManualSaleP(100));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, and the sales order has payment method SPFYBANK with the balancing account of SPFYBANK
        AssertSalesOrderPaymentMethod('S13.f', OpenEntry, ShopifyId, _BankPaymentMethodTok);
        ResetSharedState();
    end;

    [Test]
    procedure GivenManualSaleThenCardSaleOfCashCustomer_WhenOpenEventProcessed_ThenSalesOrderHasBankPaymentMethod()
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order paid by a manual sale and then by a card sale of another mapping gets the payment method of the first payment on its sales order.
        ShopifyId := '928640000206';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S13.g: customer SPFYTESTCUST has payment method SPFYCASH, "shopify_payments" mapped to SPFYCARD, and a Paid order of 1 item at 152.00 paid by the successful manual sale M of 100.00, mapped to SPFYBANK, then the successful "shopify_payments" sale W of 52.00
        SetCustomerCashPaymentMethod();
        SetCardPaymentMapping(StoreCode);
        Transactions.Add(ManualSaleM(100));
        Transactions.Add(ShopifyPaymentsSaleW(52));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PAID'));

        // [WHEN] the Open event is processed
        ProcessEntry(OpenEntry, ShopifyId);

        // [THEN] the event is Processed, and the sales order has payment method SPFYBANK with the balancing account of SPFYBANK
        AssertSalesOrderPaymentMethod('S13.g', OpenEntry, ShopifyId, _BankPaymentMethodTok);
        ResetSharedState();
    end;

    #endregion

    #region Money of a paid child sale on a part-invoiced order

    [Test]
    procedure GivenPartInvoicedOrderPaidThenEnlarged_WhenCaptureTaskThenClosedEvent_ThenSalesOrderGetsTheRestOfThePayment()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        FirstInvoiceNo: Code[20];
        PaymentMethod: Code[20];
        ShopifyId: Text[30];
        TransactionKey: Text[30];
        DateCaptured: Date;
        LineCount: Integer;
        Amount: Decimal;
        TotalAfterCapture: Decimal;
    begin
        // [SCENARIO] When the capture task refreshes the part invoice before the Closed event, the sales order gets only the money the part invoice left, and the unpaid added goods stop the posting.
        ShopifyId := '928640000181';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S12.a: the Open event of a Pending order of 1 item at 100.00 and 1 item at 52.00 with only the pending manual sale P was processed, and a user posted an invoice of 100.00 for the first line
        ImportUnpaidTwoLineOrder(StoreCode, ShopifyId, Sku);
        FirstInvoiceNo := PostFirstLineAsInvoice(ShopifyId, SalesOrderNo);
        // [GIVEN] S12.a: the order was marked as paid (C of 152.00, parent P), 1 item at 100.00 was added and not paid, and the order was fulfilled and closed
        Transactions := MarkedAsPaidTransactions();
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, PartInvoicedClosedOrderJson(ShopifyId, Sku, 100, Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the capture task refreshes the first invoice with P and C, and then the Closed event is processed
        RefreshInvoicePaymentLines(FirstInvoiceNo, StoreCode, Transactions);
        ReadDocumentPayment(Database::"Sales Invoice Header", FirstInvoiceNo, LineCount, Amount, TransactionKey, PaymentMethod, DateCaptured);
        TotalAfterCapture := OrderPaymentTotal(SalesOrderNo);
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] right after the capture task the first invoice holds one captured payment line of 100.00 keyed on P, and the order's documents hold 100.00
        _Assert.AreEqual(1, LineCount, 'S12.a: payment lines of the first invoice');
        _Assert.AreEqual(100.00, Amount, 'S12.a: payment amount of the first invoice');
        _Assert.AreEqual(_PendingManualSaleIdTok, TransactionKey, 'S12.a: Shopify transaction of the first invoice payment line');
        _Assert.AreNotEqual(0D, DateCaptured, 'S12.a: "Date Captured" of the first invoice payment line');
        _Assert.AreEqual(100.00, TotalAfterCapture, 'S12.a: payment on the order''s documents after the capture task');
        // [THEN] the Closed event fails with the paid-amount error
        AssertEventError('S12.a', ClosedEntry, StrSubstNo(_PaidAmountErr, 52.00));
        // [THEN] the sales order keeps exactly one SPFYBANK payment line of 52.00, nothing more is posted, and the order's documents hold 152.00
        ReadDocumentPayment(Database::"Sales Header", SalesOrderNo, LineCount, Amount, TransactionKey, PaymentMethod, DateCaptured);
        _Assert.AreEqual(1, LineCount, 'S12.a: payment lines of the sales order');
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentMethod, 'S12.a: payment method of the sales order payment line');
        _Assert.AreEqual(52.00, Amount, 'S12.a: payment amount of the sales order');
        _Assert.AreEqual(1, PostedInvoiceCount(SalesOrderNo), 'S12.a: posted invoices of the sales order');
        _Assert.AreEqual(152.00, OrderPaymentTotal(SalesOrderNo), 'S12.a: payment on the order''s documents after the Closed event');
    end;

    [Test]
    procedure GivenPartInvoicedOrderPaidThenEnlarged_WhenClosedEventThenCaptureTask_ThenFirstInvoiceGetsNoPayment()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SecondInvoice: Record "Sales Invoice Header";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        FirstInvoiceNo: Code[20];
        PaymentMethod: Code[20];
        ShopifyId: Text[30];
        TransactionKey: Text[30];
        DateCaptured: Date;
        LineCount: Integer;
        FirstInvoiceLinesAfterClosed: Integer;
        Amount: Decimal;
        TotalAfterClosed: Decimal;
    begin
        // [SCENARIO] When the Closed event posts the sales order with the paid child sale before the capture task runs, the capture task gives the part invoice no payment.
        ShopifyId := '928640000182';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S12.b: the Open event of a Pending order of 1 item at 100.00 and 1 item at 52.00 with only the pending manual sale P was processed, and a user posted an invoice of 100.00 for the first line
        ImportUnpaidTwoLineOrder(StoreCode, ShopifyId, Sku);
        FirstInvoiceNo := PostFirstLineAsInvoice(ShopifyId, SalesOrderNo);
        // [GIVEN] S12.b: the order was marked as paid (C of 152.00, parent P), 1 item at 100.00 was added and not paid, and the order was fulfilled and closed
        Transactions := MarkedAsPaidTransactions();
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, PartInvoicedClosedOrderJson(ShopifyId, Sku, 100, Transactions, 'PARTIALLY_PAID'));

        // [WHEN] the Closed event is processed, and then the capture task refreshes the first invoice with P and C
        ProcessEntry(ClosedEntry, ShopifyId);
        FirstInvoiceLinesAfterClosed := DocumentPaymentLineCount(Database::"Sales Invoice Header", FirstInvoiceNo);
        TotalAfterClosed := OrderPaymentTotal(SalesOrderNo);
        RefreshInvoicePaymentLines(FirstInvoiceNo, StoreCode, Transactions);

        // [THEN] the Closed event is Processed, and the sales order posts as an invoice of 152.00 with exactly one SPFYBANK payment line of 152.00 keyed on C
        AssertEventProcessed('S12.b', ClosedEntry);
        FindSecondInvoice('S12.b', SalesOrderNo, FirstInvoiceNo, SecondInvoice);
        SecondInvoice.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SecondInvoice."Amount Including VAT", 'S12.b: amount of the invoice the Closed event posted');
        ReadDocumentPayment(Database::"Sales Invoice Header", SecondInvoice."No.", LineCount, Amount, TransactionKey, PaymentMethod, DateCaptured);
        _Assert.AreEqual(1, LineCount, 'S12.b: payment lines of the invoice the Closed event posted');
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentMethod, 'S12.b: payment method of the payment line of the invoice the Closed event posted');
        _Assert.AreEqual(152.00, Amount, 'S12.b: payment amount of the invoice the Closed event posted');
        _Assert.AreEqual(_ManualSaleChildIdTok, TransactionKey, 'S12.b: Shopify transaction of the payment line of the invoice the Closed event posted');
        // [THEN] after the Closed event the first invoice has no payment line, and the order's documents hold 152.00
        _Assert.AreEqual(0, FirstInvoiceLinesAfterClosed, 'S12.b: payment lines of the first invoice after the Closed event');
        _Assert.AreEqual(152.00, TotalAfterClosed, 'S12.b: payment on the order''s documents after the Closed event');
        // [THEN] after the capture task the first invoice has no payment line and no payment amount, and the order's documents hold 152.00
        ReadDocumentPayment(Database::"Sales Invoice Header", FirstInvoiceNo, LineCount, Amount, TransactionKey, PaymentMethod, DateCaptured);
        _Assert.AreEqual(0, LineCount, 'S12.b: payment lines of the first invoice after the capture task');
        _Assert.AreEqual(0.00, Amount, 'S12.b: payment amount of the first invoice after the capture task');
        _Assert.AreEqual(152.00, OrderPaymentTotal(SalesOrderNo), 'S12.b: payment on the order''s documents after the capture task');
    end;

    [Test]
    procedure GivenPartInvoicedOrderPaidThenEnlarged_WhenClosedFailsThenCaptureTaskThenClosedAgain_ThenOnePaymentOnTheSalesOrder()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        FirstAttemptEntry: Record "NPR Spfy Event Log Entry";
        SecondInvoice: Record "Sales Invoice Header";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        FirstInvoiceNo: Code[20];
        PaymentMethod: Code[20];
        FirstAttemptPaymentMethod: Code[20];
        ShopifyId: Text[30];
        TransactionKey: Text[30];
        FirstAttemptTransactionKey: Text[30];
        DateCaptured: Date;
        LineCount: Integer;
        FirstAttemptLineCount: Integer;
        Amount: Decimal;
        FirstAttemptAmount: Decimal;
        CaptureLineCount: Integer;
        CaptureAmount: Decimal;
        TotalAfterFirstAttempt: Decimal;
        TotalAfterCapture: Decimal;
    begin
        // [SCENARIO] When the capture task runs between a failed Closed event and its retry, the money of the paid child sale stays on the sales order once, and the retry posts it.
        ShopifyId := '928640000183';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S12.c: the Open event of a Pending order of 1 item at 100.00 and 1 item at 52.00 with only the pending manual sale P was processed, and a user posted an invoice of 100.00 for the first line
        ImportUnpaidTwoLineOrder(StoreCode, ShopifyId, Sku);
        FirstInvoiceNo := PostFirstLineAsInvoice(ShopifyId, SalesOrderNo);
        // [GIVEN] S12.c: the order was marked as paid (C of 152.00, parent P), 1 item at 100.00 was added and not paid, and the order was fulfilled and closed
        Transactions := MarkedAsPaidTransactions();
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, PartInvoicedClosedOrderJson(ShopifyId, Sku, 100, Transactions, 'PARTIALLY_PAID'));
        // [GIVEN] S12.c: the allowed posting period excludes the posting date of the Closed event
        BlockPostingPeriod();

        // [WHEN] the Closed event is processed and its posting fails, the capture task refreshes the first invoice with P and C, the posting period is allowed again, and the Closed event is processed again
        ProcessEntry(ClosedEntry, ShopifyId);
        FirstAttemptEntry := ClosedEntry;
        ReadDocumentPayment(Database::"Sales Header", SalesOrderNo, FirstAttemptLineCount, FirstAttemptAmount, FirstAttemptTransactionKey, FirstAttemptPaymentMethod, DateCaptured);
        TotalAfterFirstAttempt := OrderPaymentTotal(SalesOrderNo);
        RefreshInvoicePaymentLines(FirstInvoiceNo, StoreCode, Transactions);
        ReadDocumentPayment(Database::"Sales Invoice Header", FirstInvoiceNo, CaptureLineCount, CaptureAmount, TransactionKey, PaymentMethod, DateCaptured);
        TotalAfterCapture := OrderPaymentTotal(SalesOrderNo);
        RestorePostingPeriod();
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the first attempt fails on the posting date, with exactly one SPFYBANK payment line of 152.00 keyed on C saved on the sales order, and the order's documents hold 152.00
        AssertPostingDateError('S12.c', FirstAttemptEntry);
        _Assert.AreEqual(1, FirstAttemptLineCount, 'S12.c: payment lines of the sales order after the first attempt');
        _Assert.AreEqual(_BankPaymentMethodTok, FirstAttemptPaymentMethod, 'S12.c: payment method of the sales order payment line after the first attempt');
        _Assert.AreEqual(152.00, FirstAttemptAmount, 'S12.c: payment amount of the sales order after the first attempt');
        _Assert.AreEqual(_ManualSaleChildIdTok, FirstAttemptTransactionKey, 'S12.c: Shopify transaction of the sales order payment line after the first attempt');
        _Assert.AreEqual(152.00, TotalAfterFirstAttempt, 'S12.c: payment on the order''s documents after the first attempt');
        // [THEN] right after the capture task the first invoice has no payment line and no payment amount, and the order's documents hold 152.00
        _Assert.AreEqual(0, CaptureLineCount, 'S12.c: payment lines of the first invoice after the capture task');
        _Assert.AreEqual(0.00, CaptureAmount, 'S12.c: payment amount of the first invoice after the capture task');
        _Assert.AreEqual(152.00, TotalAfterCapture, 'S12.c: payment on the order''s documents after the capture task');
        // [THEN] the second attempt is Processed, and the sales order posts as an invoice of 152.00 with exactly that one payment line
        AssertEventProcessed('S12.c', ClosedEntry);
        FindSecondInvoice('S12.c', SalesOrderNo, FirstInvoiceNo, SecondInvoice);
        SecondInvoice.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SecondInvoice."Amount Including VAT", 'S12.c: amount of the invoice the second attempt posted');
        ReadDocumentPayment(Database::"Sales Invoice Header", SecondInvoice."No.", LineCount, Amount, TransactionKey, PaymentMethod, DateCaptured);
        _Assert.AreEqual(1, LineCount, 'S12.c: payment lines of the invoice the second attempt posted');
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentMethod, 'S12.c: payment method of the payment line of the invoice the second attempt posted');
        _Assert.AreEqual(152.00, Amount, 'S12.c: payment amount of the invoice the second attempt posted');
        _Assert.AreEqual(_ManualSaleChildIdTok, TransactionKey, 'S12.c: Shopify transaction of the payment line of the invoice the second attempt posted');
        _Assert.AreEqual(152.00, OrderPaymentTotal(SalesOrderNo), 'S12.c: payment on the order''s documents after the second attempt');
    end;

    [Test]
    procedure GivenPartInvoicedOrderPaid_WhenClosedFailsThenCaptureTaskThenGoodsAddedThenClosedAgain_ThenNoSecondPaymentLine()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        FirstAttemptEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        FirstInvoiceNo: Code[20];
        PaymentMethod: Code[20];
        FirstAttemptPaymentMethod: Code[20];
        ShopifyId: Text[30];
        TransactionKey: Text[30];
        FirstAttemptTransactionKey: Text[30];
        DateCaptured: Date;
        LineCount: Integer;
        FirstAttemptLineCount: Integer;
        Amount: Decimal;
        FirstAttemptAmount: Decimal;
        CaptureTransactionKey: Text[30];
        CaptureDateCaptured: Date;
        CaptureLineCount: Integer;
        CaptureAmount: Decimal;
        TotalAfterFirstAttempt: Decimal;
        TotalAfterCapture: Decimal;
    begin
        // [SCENARIO] When goods are added after the capture task ran between a failed Closed event and its retry, the retry adds no second payment line, and the unpaid goods stop the posting.
        ShopifyId := '928640000184';
        PrepareOrderStore(ShopifyId, false, StoreCode, Sku);

        // [GIVEN] S12.d: the Open event of a Pending order of 1 item at 100.00 and 1 item at 52.00 with only the pending manual sale P was processed, and a user posted an invoice of 100.00 for the first line
        ImportUnpaidTwoLineOrder(StoreCode, ShopifyId, Sku);
        FirstInvoiceNo := PostFirstLineAsInvoice(ShopifyId, SalesOrderNo);
        // [GIVEN] S12.d: the order was marked as paid (C of 152.00, parent P) and fulfilled and closed with no goods added
        Transactions := MarkedAsPaidTransactions();
        InsertClosedEntry(ClosedEntry, StoreCode, ShopifyId, PartInvoicedClosedOrderJson(ShopifyId, Sku, 0, Transactions, 'PAID'));
        // [GIVEN] S12.d: the allowed posting period excludes the posting date of the Closed event
        BlockPostingPeriod();

        // [WHEN] the Closed event is processed and its posting fails, the capture task refreshes the first invoice with P and C, 1 item at 52.00 is added in Shopify and not paid, the posting period is allowed again, and the Closed event is processed again
        ProcessEntry(ClosedEntry, ShopifyId);
        FirstAttemptEntry := ClosedEntry;
        ReadDocumentPayment(Database::"Sales Header", SalesOrderNo, FirstAttemptLineCount, FirstAttemptAmount, FirstAttemptTransactionKey, FirstAttemptPaymentMethod, DateCaptured);
        TotalAfterFirstAttempt := OrderPaymentTotal(SalesOrderNo);
        RefreshInvoicePaymentLines(FirstInvoiceNo, StoreCode, Transactions);
        ReadDocumentPayment(Database::"Sales Invoice Header", FirstInvoiceNo, CaptureLineCount, CaptureAmount, CaptureTransactionKey, PaymentMethod, CaptureDateCaptured);
        TotalAfterCapture := OrderPaymentTotal(SalesOrderNo);
        _LibSpfyImport.WriteOrderDataBlob(ClosedEntry, PartInvoicedClosedOrderJson(ShopifyId, Sku, 52, Transactions, 'PARTIALLY_PAID'));
        RestorePostingPeriod();
        ProcessEntry(ClosedEntry, ShopifyId);

        // [THEN] the first attempt fails on the posting date, with exactly one SPFYBANK payment line of 52.00 keyed on C saved on the sales order
        AssertPostingDateError('S12.d', FirstAttemptEntry);
        _Assert.AreEqual(1, FirstAttemptLineCount, 'S12.d: payment lines of the sales order after the first attempt');
        _Assert.AreEqual(_BankPaymentMethodTok, FirstAttemptPaymentMethod, 'S12.d: payment method of the sales order payment line after the first attempt');
        _Assert.AreEqual(52.00, FirstAttemptAmount, 'S12.d: payment amount of the sales order after the first attempt');
        _Assert.AreEqual(_ManualSaleChildIdTok, FirstAttemptTransactionKey, 'S12.d: Shopify transaction of the sales order payment line after the first attempt');
        _Assert.AreEqual(52.00, TotalAfterFirstAttempt, 'S12.d: payment on the order''s documents after the first attempt');
        // [THEN] right after the capture task the first invoice holds one captured payment line of 100.00 keyed on P, and the order's documents hold 152.00
        _Assert.AreEqual(1, CaptureLineCount, 'S12.d: payment lines of the first invoice after the capture task');
        _Assert.AreEqual(100.00, CaptureAmount, 'S12.d: payment amount of the first invoice after the capture task');
        _Assert.AreEqual(_PendingManualSaleIdTok, CaptureTransactionKey, 'S12.d: Shopify transaction of the first invoice payment line after the capture task');
        _Assert.AreNotEqual(0D, CaptureDateCaptured, 'S12.d: "Date Captured" of the first invoice payment line after the capture task');
        _Assert.AreEqual(152.00, TotalAfterCapture, 'S12.d: payment on the order''s documents after the capture task');
        // [THEN] the second attempt fails with the paid-amount error, the sales order still has exactly one SPFYBANK payment line of 52.00 keyed on C, nothing more is posted, and the order's documents hold 152.00
        AssertEventError('S12.d', ClosedEntry, StrSubstNo(_PaidAmountErr, 52.00));
        ReadDocumentPayment(Database::"Sales Header", SalesOrderNo, LineCount, Amount, TransactionKey, PaymentMethod, DateCaptured);
        _Assert.AreEqual(1, LineCount, 'S12.d: payment lines of the sales order after the second attempt');
        _Assert.AreEqual(_BankPaymentMethodTok, PaymentMethod, 'S12.d: payment method of the sales order payment line after the second attempt');
        _Assert.AreEqual(52.00, Amount, 'S12.d: payment amount of the sales order after the second attempt');
        _Assert.AreEqual(_ManualSaleChildIdTok, TransactionKey, 'S12.d: Shopify transaction of the sales order payment line after the second attempt');
        _Assert.AreEqual(1, PostedInvoiceCount(SalesOrderNo), 'S12.d: posted invoices of the sales order');
        _Assert.AreEqual(152.00, OrderPaymentTotal(SalesOrderNo), 'S12.d: payment on the order''s documents after the second attempt');
    end;

    #endregion

    #region Fixtures

    local procedure Initialize()
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
        PaymentMethod: Record "Payment Method";
        SalesReceivablesSetup: Record "Sales & Receivables Setup";
        LibraryERM: Codeunit "Library - ERM";
        LibrarySales: Codeunit "Library - Sales";
    begin
        ResetSharedState();
        if _IsInitialized then
            exit;

        GeneralLedgerSetup.Get();
        _AllowPostingFrom := GeneralLedgerSetup."Allow Posting From";
        _AllowPostingTo := GeneralLedgerSetup."Allow Posting To";

        LibrarySales.SetStockoutWarning(false);
        LibrarySales.SetCreditWarningsToNoWarnings();
        SalesReceivablesSetup.Get();
        if (SalesReceivablesSetup."Posted Invoice Nos." = '') or (SalesReceivablesSetup."Posted Shipment Nos." = '') then
            LibrarySales.SetPostedNoSeriesInSetup();

        _BankGLAccountNo := LibraryERM.CreateGLAccountNoWithDirectPosting();
        if not PaymentMethod.Get(_BankPaymentMethodTok) then begin
            PaymentMethod.Init();
            PaymentMethod.Code := _BankPaymentMethodTok;
            PaymentMethod.Insert();
        end;
        PaymentMethod.Description := 'Bank transfer';
        PaymentMethod."Bal. Account Type" := PaymentMethod."Bal. Account Type"::"G/L Account";
        PaymentMethod."Bal. Account No." := _BankGLAccountNo;
        PaymentMethod.Modify();

        _IsInitialized := true;
        Commit();
    end;

    /// <summary>Sets back what a test of this codeunit committed on shared setup: the allowed posting period and the payment method of the fixture customer.</summary>
    local procedure ResetSharedState()
    var
        Customer: Record Customer;
        GeneralLedgerSetup: Record "General Ledger Setup";
        Changed: Boolean;
    begin
        if not _IsInitialized then
            exit;
        GeneralLedgerSetup.Get();
        if (GeneralLedgerSetup."Allow Posting From" <> _AllowPostingFrom) or (GeneralLedgerSetup."Allow Posting To" <> _AllowPostingTo) then begin
            GeneralLedgerSetup."Allow Posting From" := _AllowPostingFrom;
            GeneralLedgerSetup."Allow Posting To" := _AllowPostingTo;
            GeneralLedgerSetup.Modify();
            Changed := true;
        end;
        if Customer.Get(_CustomerNoTok) then
            if Customer."Payment Method Code" <> '' then begin
                Customer."Payment Method Code" := '';
                Customer.Modify();
                Changed := true;
            end;
        if Changed then
            Commit();
    end;

    /// <summary>An allowed posting period of General Ledger Setup that no posting date of the tests falls in.</summary>
    local procedure BlockPostingPeriod()
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
    begin
        GeneralLedgerSetup.Get();
        GeneralLedgerSetup."Allow Posting From" := DMY2Date(30, 12, 9998);
        GeneralLedgerSetup."Allow Posting To" := DMY2Date(31, 12, 9998);
        GeneralLedgerSetup.Modify();
    end;

    local procedure RestorePostingPeriod()
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
    begin
        GeneralLedgerSetup.Get();
        GeneralLedgerSetup."Allow Posting From" := _AllowPostingFrom;
        GeneralLedgerSetup."Allow Posting To" := _AllowPostingTo;
        GeneralLedgerSetup.Modify();
    end;

    /// <summary>Gives customer SPFYTESTCUST the payment method SPFYCASH, whose balancing account BC puts on each of the customer's sales orders.</summary>
    local procedure SetCustomerCashPaymentMethod()
    var
        Customer: Record Customer;
        PaymentMethod: Record "Payment Method";
        LibraryERM: Codeunit "Library - ERM";
    begin
        if not PaymentMethod.Get(_CashPaymentMethodTok) then begin
            PaymentMethod.Init();
            PaymentMethod.Code := _CashPaymentMethodTok;
            PaymentMethod.Insert();
        end;
        PaymentMethod.Description := 'Cash';
        PaymentMethod."Bal. Account Type" := PaymentMethod."Bal. Account Type"::"G/L Account";
        PaymentMethod."Bal. Account No." := LibraryERM.CreateGLAccountNoWithDirectPosting();
        PaymentMethod.Modify();

        Customer.Get(_CustomerNoTok);
        Customer."Payment Method Code" := PaymentMethod.Code;
        Customer.Modify();
    end;

    local procedure CashBalAccountNo(): Code[20]
    var
        PaymentMethod: Record "Payment Method";
    begin
        PaymentMethod.Get(_CashPaymentMethodTok);
        exit(PaymentMethod."Bal. Account No.");
    end;

    /// <summary>Removes what an earlier run left on the gift card voucher, then creates the BC voucher SPFYEDGC01 of 300.00 for Shopify gift card 9274659.</summary>
    local procedure PrepareShopifyGiftCard(StoreCode: Code[20])
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        VoucherType: Record "NPR NpRv Voucher Type";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        NpRvModulePayShopify: Codeunit "NPR NpRv Module Pay. - Shopify";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        VoucherEntry.SetRange("Voucher No.", _GiftCardVoucherNoTok);
        if not VoucherEntry.IsEmpty() then
            VoucherEntry.DeleteAll();
        NpRvSalesLine.SetRange("Voucher No.", _GiftCardVoucherNoTok);
        if not NpRvSalesLine.IsEmpty() then
            NpRvSalesLine.DeleteAll();
        if Voucher.Get(_GiftCardVoucherNoTok) then
            Voucher.Delete();
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR NpRv Voucher", "NPR Spfy ID Type"::"Entry ID", _GiftCardIdTok, ShopifyAssignedID);
        if not ShopifyAssignedID.IsEmpty() then
            ShopifyAssignedID.DeleteAll();

        // A Shopify gift card pays only what the order needs and keeps the rest.
        LibrarySpfyVoucher.CreateVoucherType(_GiftCardVoucherTypeTok, StoreCode, VoucherType);
        VoucherType."Apply Payment Module" := NpRvModulePayShopify.ModuleCode();
        VoucherType.Modify();
        LibrarySpfyVoucher.CreateVoucher(_GiftCardVoucherNoTok, VoucherType.Code, _GiftCardReferenceNoTok, 300, Voucher);
        LibrarySpfyVoucher.SetVoucherSendFromShopify(Voucher, false);
        SpfyAssignedIDMgt.AssignShopifyID(Voucher.RecordId(), "NPR Spfy ID Type"::"Entry ID", _GiftCardIdTok, false);
    end;

    /// <summary>A store with no payment capture requests, a postable customer and item, and both gateways mapped to SPFYBANK.</summary>
    local procedure PrepareOrderStore(ShopifyId: Text[30]; BankTransferCapturedExternally: Boolean; var StoreCode: Code[20]; var Sku: Code[20])
    var
        Item: Record Item;
        NpEcStore: Record "NPR NpEc Store";
        SpfyStore: Record "NPR Spfy Store";
        LibraryECommerce: Codeunit "NPR Library - E-Commerce";
        LibraryInventory: Codeunit "Library - Inventory";
        ItemNo: Code[20];
    begin
        Initialize();
        CleanupOrder(ShopifyId);
        _LibSpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);

        // The fixture item has no posting setup, so the order line is a library item that can be posted.
        LibraryInventory.CreateItem(Item);
        LibraryECommerce.IncreaseItemInventoryOnLocation(Item."No.", 10, 'SPFYLOC');
        Sku := Item."No.";

        MakeFixtureCustomerPostable();
        NpEcStore.Get(_LibSpfyImport.EcStoreCode());
        NpEcStore."Spfy Customer No." := _CustomerNoTok;
        NpEcStore.Modify();

        SpfyStore.Get(StoreCode);
        SpfyStore."Currency Blank for LCY" := true;
        SpfyStore.Modify();

        SetPaymentMapping(StoreCode, _BankTransferGatewayTok, BankTransferCapturedExternally);
        SetPaymentMapping(StoreCode, _MobilePayGatewayTok, false);
    end;

    local procedure PrepareVoucherOrderStore(ShopifyId: Text[30]; BankTransferCapturedExternally: Boolean; var StoreCode: Code[20]; var Sku: Code[20])
    var
        DefaultVoucherType: Record "NPR NpRv Voucher Type";
        VoucherType: Record "NPR NpRv Voucher Type";
        SpfyStore: Record "NPR Spfy Store";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        NpRvModulePayShopify: Codeunit "NPR NpRv Module Pay. - Shopify";
    begin
        PrepareOrderStore(ShopifyId, BankTransferCapturedExternally, StoreCode, Sku);

        // E-commerce refuses to sell a voucher type with the default payment module.
        LibraryPOSMasterData.CreateDefaultVoucherType(DefaultVoucherType, false);
        if not VoucherType.Get(_VoucherTypeTok) then begin
            VoucherType.Init();
            VoucherType.Code := _VoucherTypeTok;
            VoucherType.Insert();
        end;
        VoucherType.TransferFields(DefaultVoucherType, false);
        VoucherType."Apply Payment Module" := NpRvModulePayShopify.ModuleCode();
        VoucherType."Integrate with Shopify" := false;
        VoucherType.Modify();

        SpfyStore.Get(StoreCode);
        SpfyStore."Voucher Type (Sold at Shopify)" := VoucherType.Code;
        SpfyStore.Modify();
    end;

    /// <summary>A sales line discount account on the posting setup of the fixture customer and the voucher account, which a fully discounted voucher line posts to.</summary>
    local procedure EnsureVoucherLineDiscountAccount()
    var
        Customer: Record Customer;
        GeneralPostingSetup: Record "General Posting Setup";
        GLAccount: Record "G/L Account";
        VoucherType: Record "NPR NpRv Voucher Type";
        LibraryERM: Codeunit "Library - ERM";
    begin
        Customer.Get(_CustomerNoTok);
        VoucherType.Get(_VoucherTypeTok);
        GLAccount.Get(VoucherType."Account No.");
        if not GeneralPostingSetup.Get(Customer."Gen. Bus. Posting Group", GLAccount."Gen. Prod. Posting Group") then
            exit;
        if GeneralPostingSetup."Sales Line Disc. Account" <> '' then
            exit;
        GeneralPostingSetup."Sales Line Disc. Account" := LibraryERM.CreateGLAccountNoWithDirectPosting();
        GeneralPostingSetup.Modify();
    end;

    local procedure MakeFixtureCustomerPostable()
    var
        Customer: Record Customer;
        PostableCustomer: Record Customer;
        LibrarySales: Codeunit "Library - Sales";
    begin
        Customer.Get(_CustomerNoTok);
        if (Customer."Customer Posting Group" <> '') and (Customer."Gen. Bus. Posting Group" <> '') and (Customer."VAT Bus. Posting Group" <> '') then
            exit;
        LibrarySales.CreateCustomer(PostableCustomer);
        Customer."Customer Posting Group" := PostableCustomer."Customer Posting Group";
        Customer."Gen. Bus. Posting Group" := PostableCustomer."Gen. Bus. Posting Group";
        Customer."VAT Bus. Posting Group" := PostableCustomer."VAT Bus. Posting Group";
        Customer."Payment Terms Code" := PostableCustomer."Payment Terms Code";
        Customer.Modify();
    end;

    local procedure SetPaymentMapping(StoreCode: Code[20]; Gateway: Text; CapturedExternally: Boolean)
    begin
        SetPaymentMapping(StoreCode, Gateway, CapturedExternally, _BankPaymentMethodTok);
    end;

    local procedure SetPaymentMapping(StoreCode: Code[20]; Gateway: Text; CapturedExternally: Boolean; PaymentMethodCode: Code[10])
    var
        PaymentMapping: Record "NPR Magento Payment Mapping";
        ExternalPaymentType: Text;
        ExternalPaymentTypeTok: Label '%1_%2', Locked = true;
    begin
        ExternalPaymentType := LowerCase(StrSubstNo(ExternalPaymentTypeTok, StoreCode, Gateway));
        if not PaymentMapping.Get('Shopify', ExternalPaymentType) then begin
            PaymentMapping.Init();
            PaymentMapping."External Payment Method Code" := 'Shopify';
            PaymentMapping."External Payment Type" := CopyStr(ExternalPaymentType, 1, MaxStrLen(PaymentMapping."External Payment Type"));
            PaymentMapping.Insert();
        end;
        PaymentMapping."Payment Method Code" := PaymentMethodCode;
        PaymentMapping."Captured Externally" := CapturedExternally;
        PaymentMapping.Modify();
    end;

    /// <summary>The payment method SPFYCARD with its own balancing G/L account, and gateway "shopify_payments" mapped to it with "Captured Externally" = No.</summary>
    local procedure SetCardPaymentMapping(StoreCode: Code[20])
    var
        PaymentMethod: Record "Payment Method";
        LibraryERM: Codeunit "Library - ERM";
    begin
        if not PaymentMethod.Get(_CardPaymentMethodTok) then begin
            PaymentMethod.Init();
            PaymentMethod.Code := _CardPaymentMethodTok;
            PaymentMethod.Insert();
        end;
        PaymentMethod.Description := 'Card';
        PaymentMethod."Bal. Account Type" := PaymentMethod."Bal. Account Type"::"G/L Account";
        PaymentMethod."Bal. Account No." := LibraryERM.CreateGLAccountNoWithDirectPosting();
        PaymentMethod.Modify();

        SetPaymentMapping(StoreCode, _ShopifyPaymentsGatewayTok, false, PaymentMethod.Code);
    end;

    /// <summary>Removes every payment mapping that the import could find for gateway "Cash on Delivery (COD)" of the store.</summary>
    local procedure RemoveCodPaymentMapping(StoreCode: Code[20])
    var
        ExternalPaymentTypeID: Record "NPR External Payment Type ID";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        ExternalPaymentTypeTok: Label '%1_%2', Locked = true;
    begin
        if PaymentMapping.Get('Shopify', LowerCase(StrSubstNo(ExternalPaymentTypeTok, StoreCode, _CashOnDeliveryGatewayTok))) then
            PaymentMapping.Delete();
        ExternalPaymentTypeID.SetRange("Store Code", StoreCode);
        ExternalPaymentTypeID.SetRange("Payment Gateway", _CashOnDeliveryGatewayTok);
        if not ExternalPaymentTypeID.IsEmpty() then
            ExternalPaymentTypeID.DeleteAll();
    end;

    /// <summary>A company contact linked to customer SPFYTESTCUST through a business relation, which the e-commerce job reads as that customer.</summary>
    local procedure CreateFixtureCustomerContact(): Code[20]
    var
        Contact: Record Contact;
        ContactBusinessRelation: Record "Contact Business Relation";
        LibraryMarketing: Codeunit "Library - Marketing";
    begin
        LibraryMarketing.CreateCompanyContact(Contact);
        LibraryMarketing.CreateBusinessRelationBetweenContactAndCustomer(ContactBusinessRelation, Contact."No.", _CustomerNoTok);
        exit(Contact."No.");
    end;

    /// <summary>A payment-method line of the Entria document whose external payment method is mapped to SPFYBANK.</summary>
    local procedure InsertEntriaBankPaymentLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; Amount: Decimal)
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        ExternalPaymentMethodCodeTok: Label 'SPFYENTRIA', Locked = true;
        ExternalPaymentTypeTok: Label 'spfyentria_bank_transfer', Locked = true;
    begin
        if not PaymentMapping.Get(ExternalPaymentMethodCodeTok, ExternalPaymentTypeTok) then begin
            PaymentMapping.Init();
            PaymentMapping."External Payment Method Code" := ExternalPaymentMethodCodeTok;
            PaymentMapping."External Payment Type" := ExternalPaymentTypeTok;
            PaymentMapping.Insert();
        end;
        PaymentMapping."Payment Method Code" := _BankPaymentMethodTok;
        PaymentMapping."Captured Externally" := false;
        PaymentMapping.Modify();

        EcomSalesPmtLine."Document Entry No." := EcomSalesHeader."Entry No.";
        EcomSalesPmtLine."Line No." := 10000;
        EcomSalesPmtLine."Document Type" := EcomSalesHeader."Document Type";
        EcomSalesPmtLine."External Document No." := EcomSalesHeader."External No.";
        EcomSalesPmtLine."Payment Method Type" := EcomSalesPmtLine."Payment Method Type"::"Payment Method";
        EcomSalesPmtLine."External Payment Method Code" := ExternalPaymentMethodCodeTok;
        EcomSalesPmtLine."External Payment Type" := ExternalPaymentTypeTok;
        EcomSalesPmtLine."Payment Reference" := 'SPFYENTRIAREF01';
        EcomSalesPmtLine.Amount := Amount;
        EcomSalesPmtLine.Insert(true);
    end;

    /// <summary>Removes what an earlier run committed under the order id and the fixed transaction ids.</summary>
    local procedure CleanupOrder(ShopifyId: Text[30])
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        TransactionIds: List of [Text[30]];
        TransactionId: Text[30];
    begin
        _LibSpfyImport.CleanupCommittedPostedOrderIds(ShopifyId);
        _LibSpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);

        PaymentLine.SetRange("Document Table No.", Database::"NPR Ecom Sales Header");
        PaymentLine.SetRange("Document No.", ShopifyId);
        if not PaymentLine.IsEmpty() then
            PaymentLine.DeleteAll();
        NpRvSalesLine.SetRange("External Document No.", ShopifyId);
        if not NpRvSalesLine.IsEmpty() then
            NpRvSalesLine.DeleteAll();

        TransactionIds.Add(_PendingManualSaleIdTok);
        TransactionIds.Add(_ManualSaleChildIdTok);
        TransactionIds.Add(_ManualSaleIdTok);
        TransactionIds.Add(_PendingManualSaleQIdTok);
        TransactionIds.Add(_PendingCardSaleIdTok);
        TransactionIds.Add(_FailedCardSaleIdTok);
        TransactionIds.Add(_AuthorizationIdTok);
        TransactionIds.Add(_CaptureIdTok);
        TransactionIds.Add(_MobilePaySaleIdTok);
        TransactionIds.Add(_SplitManualSaleIdTok);
        TransactionIds.Add(_NoPaymentIdSaleIdTok);
        TransactionIds.Add(_RefundIdTok);
        TransactionIds.Add(_GiftCardSaleIdTok);
        foreach TransactionId in TransactionIds do begin
            EcomSalesPmtLine.SetRange("Shopify ID", TransactionId);
            if not EcomSalesPmtLine.IsEmpty() then
                EcomSalesPmtLine.DeleteAll();
            SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR Magento Payment Line", "NPR Spfy ID Type"::"Entry ID", TransactionId, ShopifyAssignedID);
            if not ShopifyAssignedID.IsEmpty() then
                ShopifyAssignedID.DeleteAll();
        end;
        Commit();
    end;

    internal procedure BindForCaptureRequests(StoreCode: Code[20])
    begin
        _CaptureRequestsStoreCode := StoreCode;
        BindSubscription(this);
    end;

    // Turning capture requests on through the store needs the whole integration on, which the committing tests would leave on.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Spfy Integration Events", 'OnBeforeCheckIfStoreIntegrationAreaIsEnabled', '', false, false)]
    local procedure SendCaptureRequestsForStore(IntegrationArea: Enum "NPR Spfy Integration Area"; ShopifyStoreCode: Code[20]; var AreaIsEnabled: Boolean; var Handled: Boolean)
    begin
        if _CaptureRequestsStoreCode = '' then
            exit;
        if (IntegrationArea <> IntegrationArea::"Payment Capture Requests") or (ShopifyStoreCode <> _CaptureRequestsStoreCode) then
            exit;
        AreaIsEnabled := true;
        Handled := true;
    end;

    #endregion

    #region Order data

    local procedure OrderJson(ShopifyId: Text; LineItemsText: Text; Transactions: JsonArray; FinancialStatus: Text) OrderResponse: JsonToken
    var
        OrderToken: JsonToken;
    begin
        OrderResponse := _LibSpfyImport.WrapOrderText(ShopifyId, LineItemsText, '[]');
        OrderResponse.SelectToken('data.order', OrderToken);
        OrderToken.AsObject().Replace('transactions', Transactions);
        OrderToken.AsObject().Add('displayFinancialStatus', FinancialStatus);
    end;

    local procedure ClosedOrderJson(ShopifyId: Text; LineItemsText: Text; FulfilledLineId: Text; FulfilledLinePrice: Decimal; Transactions: JsonArray; FinancialStatus: Text) OrderResponse: JsonToken
    var
        OrderToken: JsonToken;
        Fulfillments: JsonArray;
        FulfillmentsTok: Label '[{"id":"gid://shopify/Fulfillment/1","status":"SUCCESS","displayStatus":"FULFILLED","createdAt":"%3","updatedAt":"%3","orderId":"gid://shopify/Order/%1","fulfillmentLineItems":[{"cursor":"a","node":{"id":"gid://shopify/FulfillmentLineItem/1","quantity":1,"lineItem":{"id":"gid://shopify/LineItem/%2","currentQuantity":1,"variant":{"price":"%4"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0,"isGiftCard":false,"originalUnitPriceSet":{"presentmentMoney":{"amount":"%4"}}}}}]}]', Locked = true;
    begin
        OrderResponse := OrderJson(ShopifyId, LineItemsText, Transactions, FinancialStatus);
        OrderResponse.SelectToken('data.order', OrderToken);
        Fulfillments.ReadFrom(StrSubstNo(FulfillmentsTok, ShopifyId, FulfilledLineId, TransactionDateText(), Format(FulfilledLinePrice, 0, 9)));
        OrderToken.AsObject().Add('fulfillments', Fulfillments);
    end;

    local procedure ItemLine(LineId: Text; Sku: Code[20]; UnitPrice: Decimal): Text
    begin
        exit(_LibSpfyImport.ItemLineNodeText(LineId, Sku, UnitPrice, 1, '[]'));
    end;

    local procedure FulfilledItemLine(LineId: Text; Sku: Code[20]; UnitPrice: Decimal): Text
    begin
        exit(_LibSpfyImport.ItemLineNodeText(LineId, Sku, UnitPrice, 1, 0, '[]'));
    end;

    /// <summary>A retail voucher line: an order line marked as an NP gift card.</summary>
    local procedure VoucherLine(LineId: Text; Sku: Code[20]; UnitPrice: Decimal; DiscountAmount: Decimal): Text
    begin
        exit(VoucherLine(LineId, Sku, UnitPrice, DiscountAmount, '[]'));
    end;

    local procedure VoucherLine(LineId: Text; Sku: Code[20]; UnitPrice: Decimal; DiscountAmount: Decimal; TaxLinesText: Text): Text
    var
        Amount: Text;
        DiscountAllocations: Text;
    begin
        Amount := Format(UnitPrice, 0, 9);
        DiscountAllocations := '[]';
        if DiscountAmount <> 0 then
            DiscountAllocations := '[{"allocatedAmountSet":{"presentmentMoney":{"amount":"' + Format(DiscountAmount, 0, 9) + '"}}}]';
        exit(
            '{"node":{' +
            '"id":"gid://shopify/LineItem/' + LineId + '",' +
            '"sku":"' + Sku + '",' +
            '"title":"Gift voucher","name":"Gift voucher","variantTitle":null,' +
            '"quantity":1,"unfulfilledQuantity":1,"currentQuantity":1,"nonFulfillableQuantity":0,' +
            '"isGiftCard":false,' +
            '"product":{"id":"gid://shopify/Product/1","productType":"snowboard"},' +
            '"variant":{"price":"' + Amount + '"},' +
            '"originalUnitPriceSet":{"presentmentMoney":{"amount":"' + Amount + '"},"shopMoney":{"amount":"' + Amount + '"}},' +
            '"taxLines":' + TaxLinesText + ',"discountAllocations":' + DiscountAllocations + ',' +
            '"customAttributes":[{"key":"is_giftcard","value":"true"}]' +
            '}}');
    end;

    local procedure TaxLines(RatePercentage: Decimal; TaxAmount: Decimal): Text
    begin
        exit('[{"title":"VAT","ratePercentage":' + Format(RatePercentage, 0, 9) + ',"priceSet":{"presentmentMoney":{"amount":"' + Format(TaxAmount, 0, 9) + '"}}}]');
    end;

    /// <summary>The order of 1 item at 100.00 and 1 item at 52.00, closed after 1 item at the added price was added; no line is added when the added price is 0. Every line is fulfilled.</summary>
    local procedure PartInvoicedClosedOrderJson(ShopifyId: Text; Sku: Code[20]; AddedLinePrice: Decimal; Transactions: JsonArray; FinancialStatus: Text) OrderResponse: JsonToken
    var
        OrderToken: JsonToken;
        Fulfillments: JsonArray;
        LineItemsText: Text;
        FulfillmentLineItemsText: Text;
        FulfillmentsTok: Label '[{"id":"gid://shopify/Fulfillment/1","status":"SUCCESS","displayStatus":"FULFILLED","createdAt":"%2","updatedAt":"%2","orderId":"gid://shopify/Order/%1","fulfillmentLineItems":[%3]}]', Locked = true;
    begin
        LineItemsText := FulfilledItemLine('1', Sku, 100) + ',' + FulfilledItemLine('2', Sku, 52);
        FulfillmentLineItemsText := FulfillmentLineItem('1', 100) + ',' + FulfillmentLineItem('2', 52);
        if AddedLinePrice <> 0 then begin
            LineItemsText += ',' + FulfilledItemLine('3', Sku, AddedLinePrice);
            FulfillmentLineItemsText += ',' + FulfillmentLineItem('3', AddedLinePrice);
        end;
        OrderResponse := OrderJson(ShopifyId, '[' + LineItemsText + ']', Transactions, FinancialStatus);
        OrderResponse.SelectToken('data.order', OrderToken);
        Fulfillments.ReadFrom(StrSubstNo(FulfillmentsTok, ShopifyId, TransactionDateText(), FulfillmentLineItemsText));
        OrderToken.AsObject().Add('fulfillments', Fulfillments);
    end;

    local procedure FulfillmentLineItem(LineId: Text; UnitPrice: Decimal): Text
    var
        FulfillmentLineItemTok: Label '{"cursor":"%1","node":{"id":"gid://shopify/FulfillmentLineItem/%1","quantity":1,"lineItem":{"id":"gid://shopify/LineItem/%1","currentQuantity":1,"variant":{"price":"%2"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0,"isGiftCard":false,"originalUnitPriceSet":{"presentmentMoney":{"amount":"%2"}}}}}', Locked = true;
    begin
        exit(StrSubstNo(FulfillmentLineItemTok, LineId, Format(UnitPrice, 0, 9)));
    end;

    /// <summary>The pending manual sale P of 152.00 and its successful child C of 152.00 that "Mark as paid" gave.</summary>
    local procedure MarkedAsPaidTransactions() Transactions: JsonArray
    begin
        Transactions.Add(PendingManualSaleP(152));
        Transactions.Add(ManualSaleC(152));
    end;

    local procedure PendingManualSaleP(Amount: Decimal): JsonObject
    begin
        exit(TransactionJson(_PendingManualSaleIdTok, 'SALE', 'PENDING', _BankTransferGatewayTok, '{}', '#1189.1', '', '', Amount, 0));
    end;

    local procedure ManualSaleC(Amount: Decimal): JsonObject
    begin
        exit(TransactionJson(_ManualSaleChildIdTok, 'SALE', 'SUCCESS', _BankTransferGatewayTok, '{}', '#1189.2', _PendingManualSaleIdTok, 'SALE', Amount, 0));
    end;

    local procedure ManualSaleM(Amount: Decimal): JsonObject
    begin
        exit(TransactionJson(_ManualSaleIdTok, 'SALE', 'SUCCESS', _BankTransferGatewayTok, '{}', _ManualSalePaymentIdTok, '', '', Amount, 0));
    end;

    /// <summary>A pending cash-on-delivery sale that Shopify marks as a manual payment.</summary>
    local procedure PendingCodSaleD(Amount: Decimal) Transaction: JsonObject
    begin
        Transaction := TransactionJson(_CodSaleIdTok, 'SALE', 'PENDING', _CashOnDeliveryGatewayTok, '{}', '', '', '', Amount, 0);
        Transaction.Replace('manualPaymentGateway', true);
    end;

    local procedure ShopifyPaymentsSaleW(Amount: Decimal): JsonObject
    begin
        exit(TransactionJson(_ShopifyPaymentsSaleIdTok, 'SALE', 'SUCCESS', _ShopifyPaymentsGatewayTok, '{}', 'sp-7', '', '', Amount, 0));
    end;

    local procedure PendingManualSaleQ(Amount: Decimal): JsonObject
    begin
        exit(TransactionJson(_PendingManualSaleQIdTok, 'SALE', 'PENDING', _BankTransferGatewayTok, '{}', '', '', '', Amount, 0));
    end;

    local procedure AuthorizationJson(Amount: Decimal; UnsettledAmount: Decimal): JsonObject
    begin
        exit(TransactionJson(_AuthorizationIdTok, 'AUTHORIZATION', 'SUCCESS', _MobilePayGatewayTok, '{}', 'mp-auth', '', '', Amount, UnsettledAmount));
    end;

    /// <summary>A blank receipt or payment ID leaves the key out; a blank parent writes null.</summary>
    local procedure TransactionJson(TransactionId: Text; Kind: Text; Status: Text; Gateway: Text; ReceiptText: Text; PaymentId: Text; ParentId: Text; ParentKind: Text; Amount: Decimal; UnsettledAmount: Decimal) Transaction: JsonObject
    var
        ParentTransaction: JsonObject;
        NullValue: JsonValue;
    begin
        Transaction.Add('id', 'gid://shopify/OrderTransaction/' + TransactionId);
        Transaction.Add('kind', Kind);
        Transaction.Add('status', Status);
        Transaction.Add('gateway', Gateway);
        Transaction.Add('manualPaymentGateway', Gateway = _BankTransferGatewayTok);
        if PaymentId <> '' then
            Transaction.Add('paymentId', PaymentId);
        Transaction.Add('processedAt', TransactionDateText());
        Transaction.Add('createdAt', TransactionDateText());
        if ParentId <> '' then begin
            ParentTransaction.Add('id', 'gid://shopify/OrderTransaction/' + ParentId);
            ParentTransaction.Add('kind', ParentKind);
            Transaction.Add('parentTransaction', ParentTransaction);
        end else begin
            NullValue.SetValueToNull();
            Transaction.Add('parentTransaction', NullValue);
        end;
        Transaction.Add('amountSet', MoneySet(Amount));
        Transaction.Add('totalUnsettledSet', MoneySet(UnsettledAmount));
        if ReceiptText <> '' then
            Transaction.Add('receiptJson', ReceiptText);
    end;

    local procedure MoneySet(Amount: Decimal) Money: JsonObject
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
        CurrencyMoney: JsonObject;
    begin
        GeneralLedgerSetup.Get();
        CurrencyMoney.Add('amount', Format(Amount, 0, 9));
        CurrencyMoney.Add('currencyCode', GeneralLedgerSetup."LCY Code");
        Money.Add('presentmentMoney', CurrencyMoney.Clone());
        Money.Add('shopMoney', CurrencyMoney.Clone());
    end;

    local procedure TransactionDateText(): Text
    begin
        exit(Format(CreateDateTime(WorkDate(), 090000T), 0, 9));
    end;

    #endregion

    #region Events

    local procedure InsertOpenEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; ShopifyId: Text[30]; OrderJsonToken: JsonToken)
    begin
        _LibSpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CreateDateTime(WorkDate(), 100000T));
        _LibSpfyImport.WriteOrderDataBlob(LogEntry, OrderJsonToken);
        LogEntry.SetRecFilter();
    end;

    local procedure InsertClosedEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; ShopifyId: Text[30]; OrderJsonToken: JsonToken)
    begin
        _LibSpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CreateDateTime(WorkDate(), 120000T));
        // The importer posts a closed order on its closing date.
        LogEntry."Closed Date-Time" := CreateDateTime(WorkDate(), 120000T);
        _LibSpfyImport.WriteOrderDataBlob(LogEntry, OrderJsonToken);
        LogEntry.SetRecFilter();
    end;

    /// <summary>Processes the event as the event job does, with the cancel check stubbed to "not canceled" and Sentry captured.</summary>
    local procedure ProcessEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyId: Text[30])
    var
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Sentry: Codeunit "NPR Sentry";
    begin
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction
        SpfyOrderCancelStub.SetOrderOpen(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);
        SentryCapture.Start();
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);
        Sentry.FinalizeScope();
        SentryCapture.Stop();
        UnbindSubscription(SpfyOrderCancelStub);
        LogEntry.Get(LogEntry."Entry No.");
    end;

    local procedure ImportUnpaidOpenOrder(StoreCode: Code[20]; ShopifyId: Text[30]; Sku: Code[20]): Text
    var
        Transactions: JsonArray;
    begin
        Transactions.Add(PendingManualSaleP(152));
        exit(ImportOpenOrderWithResult(StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 152) + ']', Transactions, 'PENDING')));
    end;

    /// <summary>Returns the Open event's status and error, separated by a backslash, for the Then to assert.</summary>
    local procedure ImportOpenOrderWithResult(StoreCode: Code[20]; ShopifyId: Text[30]; OrderJsonToken: JsonToken): Text
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        ResultTok: Label '%1\%2', Locked = true;
    begin
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJsonToken);
        ProcessEntry(OpenEntry, ShopifyId);
        exit(StrSubstNo(ResultTok, Format(OpenEntry."Processing Status"), OpenEntry."Last Error Message"));
    end;

    /// <summary>The Open event of a Partially paid order of a voucher of 100.00 and 1 item at 52.00 with the given transactions.</summary>
    local procedure InsertPartlyPaidVoucherAndItemOrder(var OpenEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; ShopifyId: Text[30]; Sku: Code[20]; Transactions: JsonArray)
    begin
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + VoucherLine('1', Sku, 100, 0) + ',' + ItemLine('2', Sku, 52) + ']', Transactions, 'PARTIALLY_PAID'));
    end;

    /// <summary>Processes the Open event of a Pending order of 1 item at 100.00 and 1 item at 52.00 whose only transaction is the pending manual sale P of 152.00.</summary>
    local procedure ImportUnpaidTwoLineOrder(StoreCode: Code[20]; ShopifyId: Text[30]; Sku: Code[20])
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        Transactions: JsonArray;
    begin
        Transactions.Add(PendingManualSaleP(152));
        InsertOpenEntry(OpenEntry, StoreCode, ShopifyId, OrderJson(ShopifyId, '[' + ItemLine('1', Sku, 100) + ',' + ItemLine('2', Sku, 52) + ']', Transactions, 'PENDING'));
        ProcessEntry(OpenEntry, ShopifyId);
    end;

    local procedure SalesOrderNoOf(ShopifyId: Text[30]): Code[20]
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetRange("External No.", ShopifyId);
        EcomSalesHeader.FindFirst();
        exit(EcomSalesHeader."Created Doc No.");
    end;

    /// <summary>As a user who ships the whole order.</summary>
    local procedure SetWholeOrderToShip(SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.FindSet();
        repeat
            SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity");
            SalesLine.Modify(true);
        until SalesLine.Next() = 0;
    end;

    /// <summary>As a user who ships and invoices the line of 100.00 of the order's sales order, and nothing else. Returns the posted invoice.</summary>
    local procedure PostFirstLineAsInvoice(ShopifyId: Text[30]; var SalesOrderNo: Code[20]): Code[20]
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
    begin
        SalesOrderNo := SalesOrderNoOf(ShopifyId);
        SalesHeader.Get(SalesHeader."Document Type"::Order, SalesOrderNo);
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.FindSet();
        repeat
            if SalesLine."Unit Price" = 100 then
                SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity")
            else
                SalesLine.Validate("Qty. to Ship", 0);
            SalesLine.Modify(true);
        until SalesLine.Next() = 0;
        exit(LibrarySales.PostSalesDocument(SalesHeader, true, true));
    end;

    /// <summary>The capture task's refresh of the payment lines of a posted invoice on the Shopify Task List, with the order's transactions given in place of a call to Shopify.</summary>
    local procedure RefreshInvoicePaymentLines(InvoiceNo: Code[20]; StoreCode: Code[20]; Transactions: JsonArray)
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SpfyTask: Record "NPR Spfy Task";
        TempSpfyTransactionBuffer: Record "NPR Spfy Transaction Buffer" temporary;
        SpfyTaskCapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        Transaction: JsonToken;
    begin
        SalesInvoiceHeader.Get(InvoiceNo);
        SpfyTask."Record ID" := SalesInvoiceHeader.RecordId();
        SpfyTask."Store Code" := StoreCode;
        foreach Transaction in Transactions do
            SpfyTaskCapturePayment.ProcessTransaction(Transaction, SpfyTask, TempSpfyTransactionBuffer);
        SpfyTaskCapturePayment.UpdatePmtLines(SpfyTask, Transactions, TempSpfyTransactionBuffer);
    end;

    #endregion

    #region Assertions

    local procedure AssertEventProcessed(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", StrSubstNo('%1: event processing status (last error: %2)', RowId, LogEntry."Last Error Message"));
        _Assert.AreEqual('', LogEntry."Last Error Message", StrSubstNo('%1: event error', RowId));
    end;

    local procedure AssertEventError(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry"; ExpectedError: Text)
    begin
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", StrSubstNo('%1: event processing status (last error: %2)', RowId, LogEntry."Last Error Message"));
        _Assert.AreEqual(ExpectedError, LogEntry."Last Error Message", StrSubstNo('%1: event error', RowId));
    end;

    local procedure AssertEventErrorStartsWith(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry"; ExpectedErrorStart: Text)
    begin
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", StrSubstNo('%1: event processing status (last error: %2)', RowId, LogEntry."Last Error Message"));
        _Assert.AreEqual(ExpectedErrorStart, CopyStr(LogEntry."Last Error Message", 1, StrLen(ExpectedErrorStart)), StrSubstNo('%1: start of the event error (whole error: %2)', RowId, LogEntry."Last Error Message"));
    end;

    /// <summary>One comparison of both statuses, so a failed Open event in the Given fails the test in its Then.</summary>
    local procedure AssertClosedAndOpenProcessed(RowId: Text; ClosedEntry: Record "NPR Spfy Event Log Entry"; OpenEventResult: Text)
    var
        OpenEventStatus: Text;
        OpenEventError: Text;
        ProcessedText: Text;
        StatusesTok: Label '%1 | %2', Locked = true;
    begin
        SplitEventResult(OpenEventResult, OpenEventStatus, OpenEventError);
        ProcessedText := Format(ClosedEntry."Processing Status"::Processed);
        _Assert.AreEqual(
            StrSubstNo(StatusesTok, ProcessedText, ProcessedText),
            StrSubstNo(StatusesTok, Format(ClosedEntry."Processing Status"), OpenEventStatus),
            StrSubstNo('%1: Closed event status | Open event status (Closed event error: %2; Open event error: %3)', RowId, ClosedEntry."Last Error Message", OpenEventError));
        _Assert.AreEqual('', ClosedEntry."Last Error Message", StrSubstNo('%1: Closed event error', RowId));
    end;

    local procedure SplitEventResult(EventResult: Text; var EventStatus: Text; var EventError: Text)
    var
        SeparatorPos: Integer;
    begin
        SeparatorPos := StrPos(EventResult, '\');
        EventStatus := CopyStr(EventResult, 1, SeparatorPos - 1);
        EventError := CopyStr(EventResult, SeparatorPos + 1);
    end;

    local procedure AssertOnePaymentMethodLine(RowId: Text; ShopifyId: Text[30]; ExpectedAmount: Decimal)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
    begin
        FindEcomDocument(RowId, ShopifyId, EcomSalesHeader);
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesPmtLine.Count(), StrSubstNo('%1: e-commerce payment lines', RowId));
        EcomSalesPmtLine.FindFirst();
        _Assert.AreEqual(EcomSalesPmtLine."Payment Method Type"::"Payment Method", EcomSalesPmtLine."Payment Method Type", StrSubstNo('%1: type of the e-commerce payment line', RowId));
        _Assert.AreEqual(_BankPaymentMethodTok, MappedPaymentMethod(EcomSalesPmtLine), StrSubstNo('%1: payment method of the e-commerce payment line', RowId));
        _Assert.AreEqual(ExpectedAmount, EcomSalesPmtLine.Amount, StrSubstNo('%1: amount of the e-commerce payment line', RowId));
    end;

    local procedure AssertUnpaidOrderImported(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyId: Text[30])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentLine: Record "NPR Magento Payment Line";
        SalesHeader: Record "Sales Header";
    begin
        AssertEventProcessed(RowId, LogEntry);
        FindEcomDocument(RowId, ShopifyId, EcomSalesHeader);
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(0, EcomSalesPmtLine.Count(), StrSubstNo('%1: e-commerce payment lines', RowId));
        FindSalesOrderPaymentLines(RowId, EcomSalesHeader, PaymentLine);
        SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No.");
        SalesHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SalesHeader."Amount Including VAT", StrSubstNo('%1: amount of the sales order', RowId));
        _Assert.AreEqual(0, PaymentLine.Count(), StrSubstNo('%1: sales order payment lines', RowId));
    end;

    local procedure AssertNothingCreated(RowId: Text; StoreCode: Code[20]; ShopifyId: Text[30])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
    begin
        EcomSalesHeader.SetRange("External No.", ShopifyId);
        _Assert.AreEqual(0, EcomSalesHeader.Count(), StrSubstNo('%1: e-commerce documents of the order', RowId));
        NpRvSalesLine.SetRange("External Document No.", ShopifyId);
        _Assert.AreEqual(0, NpRvSalesLine.Count(), StrSubstNo('%1: vouchers reserved or issued for the order', RowId));
        _Assert.IsFalse(SpfyOrderMgt.SalesOrderExists(StoreCode, ShopifyId), StrSubstNo('%1: sales order of the order', RowId));
        _Assert.IsFalse(SpfyOrderMgt.PostedDocumentExists(StoreCode, ShopifyId, true), StrSubstNo('%1: posted invoice of the order', RowId));
    end;

    local procedure AssertDocumentWaitsForCapture(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyId: Text[30])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
    begin
        AssertEventProcessed(RowId, LogEntry);
        FindEcomDocument(RowId, ShopifyId, EcomSalesHeader);
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesPmtLine.Count(), StrSubstNo('%1: e-commerce payment lines', RowId));
        EcomSalesPmtLine.FindFirst();
        _Assert.AreEqual(100.00, EcomSalesPmtLine.Amount, StrSubstNo('%1: amount of the e-commerce payment line', RowId));
        AssertVoucherLinkCount(RowId, EcomSalesHeader, 0);
    end;

    local procedure AssertVoucherIssued(RowId: Text; EcomSalesHeader: Record "NPR Ecom Sales Header"; ExpectedAmount: Decimal)
    var
        Voucher: Record "NPR NpRv Voucher";
    begin
        FindIssuedVoucher(RowId, EcomSalesHeader, Voucher);
        _Assert.AreEqual(ExpectedAmount, Voucher."Initial Amount", StrSubstNo('%1: amount of the issued voucher', RowId));
    end;

    local procedure AssertVoucherIssued(RowId: Text; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        Voucher: Record "NPR NpRv Voucher";
    begin
        FindIssuedVoucher(RowId, EcomSalesHeader, Voucher);
    end;

    local procedure FindIssuedVoucher(RowId: Text; EcomSalesHeader: Record "NPR Ecom Sales Header"; var Voucher: Record "NPR NpRv Voucher")
    var
        VoucherLink: Record "NPR Ecom Sales Voucher Link";
    begin
        AssertVoucherLinkCount(RowId, EcomSalesHeader, 1);
        FindVoucherLinks(EcomSalesHeader, VoucherLink);
        VoucherLink.FindFirst();
        _Assert.IsTrue(Voucher.Get(VoucherLink."Voucher No."), StrSubstNo('%1: the voucher linked to the order exists', RowId));
        Voucher.CalcFields("Initial Amount", "Issue Date");
        _Assert.AreNotEqual(0D, Voucher."Issue Date", StrSubstNo('%1: issue date of the linked voucher', RowId));
    end;

    local procedure AssertVoucherLinkCount(RowId: Text; EcomSalesHeader: Record "NPR Ecom Sales Header"; ExpectedCount: Integer)
    var
        VoucherLink: Record "NPR Ecom Sales Voucher Link";
    begin
        FindVoucherLinks(EcomSalesHeader, VoucherLink);
        _Assert.AreEqual(ExpectedCount, VoucherLink.Count(), StrSubstNo('%1: vouchers issued for the order (capture status %2, last capture error: %3)', RowId, Format(EcomSalesHeader."Capture Processing Status"), EcomSalesHeader."Last Capture Error Message"));
    end;

    local procedure FindVoucherLinks(EcomSalesHeader: Record "NPR Ecom Sales Header"; var VoucherLink: Record "NPR Ecom Sales Voucher Link")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
    begin
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::Voucher);
        EcomSalesLine.FindFirst();
        VoucherLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
    end;

    local procedure SalesOrderOutstandingAmount(EcomSalesHeader: Record "NPR Ecom Sales Header"): Decimal
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        SalesLine.CalcSums("Outstanding Amount");
        exit(SalesLine."Outstanding Amount");
    end;

    local procedure FindEcomDocument(RowId: Text; ShopifyId: Text[30]; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Reset();
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetRange("External No.", ShopifyId);
        _Assert.IsTrue(EcomSalesHeader.FindFirst(), StrSubstNo('%1: e-commerce document of the order', RowId));
    end;

    local procedure FindSalesOrderPaymentLines(RowId: Text; EcomSalesHeader: Record "NPR Ecom Sales Header"; var PaymentLine: Record "NPR Magento Payment Line")
    var
        SalesHeader: Record "Sales Header";
    begin
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", StrSubstNo('%1: sales order of the e-commerce document (creation status %2, last error: %3)', RowId, Format(EcomSalesHeader."Creation Status"), EcomSalesHeader."Last Error Message"));
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No."), StrSubstNo('%1: sales order %2 exists', RowId, EcomSalesHeader."Created Doc No."));
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
    end;

    local procedure FindPostedInvoice(RowId: Text; ShopifyId: Text[30]; var SalesInvoiceHeader: Record "Sales Invoice Header")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        FindEcomDocument(RowId, ShopifyId, EcomSalesHeader);
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", StrSubstNo('%1: sales order of the e-commerce document (creation status %2, last error: %3)', RowId, Format(EcomSalesHeader."Creation Status"), EcomSalesHeader."Last Error Message"));
        SalesInvoiceHeader.SetRange("Order No.", EcomSalesHeader."Created Doc No.");
        _Assert.AreEqual(1, SalesInvoiceHeader.Count(), StrSubstNo('%1: posted invoices of the order', RowId));
        SalesInvoiceHeader.FindFirst();
    end;

    local procedure FindInvoicePaymentLines(SalesInvoiceHeader: Record "Sales Invoice Header"; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", SalesInvoiceHeader."No.");
    end;

    local procedure FindInvoiceCustLedgerEntry(RowId: Text; SalesInvoiceHeader: Record "Sales Invoice Header"; var CustLedgerEntry: Record "Cust. Ledger Entry")
    begin
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::Invoice);
        CustLedgerEntry.SetRange("Document No.", SalesInvoiceHeader."No.");
        _Assert.IsTrue(CustLedgerEntry.FindFirst(), StrSubstNo('%1: customer ledger entry of the invoice', RowId));
        CustLedgerEntry.CalcFields("Remaining Amount");
    end;

    /// <summary>The voucher of 100.00 is issued and invoiced at once with its captured SPFYBANK payment of 100.00, and the item of 52.00 stays on the sales order.</summary>
    local procedure AssertVoucherInvoicedAndItemUnpaid(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyId: Text[30]; Sku: Code[20])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesInvoiceLine: Record "Sales Invoice Line";
        SalesLine: Record "Sales Line";
        PaymentLine: Record "NPR Magento Payment Line";
        InvoicePaymentLine: Record "NPR Magento Payment Line";
    begin
        AssertEventProcessed(RowId, LogEntry);
        FindEcomDocument(RowId, ShopifyId, EcomSalesHeader);
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesPmtLine.Count(), StrSubstNo('%1: e-commerce payment lines', RowId));
        EcomSalesPmtLine.FindFirst();
        _Assert.AreEqual(100.00, EcomSalesPmtLine.Amount, StrSubstNo('%1: amount of the e-commerce payment line', RowId));
        AssertVoucherIssued(RowId, EcomSalesHeader, 100.00);

        FindPostedInvoice(RowId, ShopifyId, SalesInvoiceHeader);
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(100.00, SalesInvoiceHeader."Amount Including VAT", StrSubstNo('%1: amount of the posted invoice of the voucher', RowId));
        FindInvoicePaymentLines(SalesInvoiceHeader, InvoicePaymentLine);
        _Assert.AreEqual(1, InvoicePaymentLine.Count(), StrSubstNo('%1: payment lines of the posted invoice', RowId));
        InvoicePaymentLine.FindFirst();
        _Assert.AreEqual(_BankPaymentMethodTok, InvoicePaymentLine."Source No.", StrSubstNo('%1: payment method of the invoice payment line', RowId));
        _Assert.AreEqual(100.00, InvoicePaymentLine.Amount, StrSubstNo('%1: amount of the invoice payment line', RowId));
        _Assert.AreNotEqual(0D, InvoicePaymentLine."Date Captured", StrSubstNo('%1: "Date Captured" of the invoice payment line', RowId));

        SalesInvoiceLine.SetRange("Document No.", SalesInvoiceHeader."No.");
        SalesInvoiceLine.SetFilter(Quantity, '<>%1', 0);
        _Assert.AreEqual(1, SalesInvoiceLine.Count(), StrSubstNo('%1: lines of the posted invoice', RowId));
        SalesInvoiceLine.FindFirst();
        _Assert.AreEqual(SalesInvoiceLine.Type::"G/L Account", SalesInvoiceLine.Type, StrSubstNo('%1: type of the posted invoice line (the voucher)', RowId));
        _Assert.AreEqual(VoucherAccountNo(), SalesInvoiceLine."No.", StrSubstNo('%1: account of the posted invoice line (the voucher)', RowId));
        _Assert.AreEqual(100.00, SalesInvoiceLine."Amount Including VAT", StrSubstNo('%1: amount of the posted invoice line (the voucher)', RowId));

        FindSalesOrderPaymentLines(RowId, EcomSalesHeader, PaymentLine);
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        _Assert.AreEqual(1, SalesLine.Count(), StrSubstNo('%1: item lines of the sales order', RowId));
        SalesLine.FindFirst();
        _Assert.AreEqual(Sku, SalesLine."No.", StrSubstNo('%1: item of the sales order item line', RowId));
        _Assert.AreEqual(1, SalesLine."Outstanding Quantity", StrSubstNo('%1: quantity still to ship on the sales order item line', RowId));
        _Assert.AreEqual(0, SalesLine."Quantity Invoiced", StrSubstNo('%1: quantity invoiced of the sales order item line', RowId));
        _Assert.AreEqual(52.00, SalesLine."Outstanding Amount", StrSubstNo('%1: amount still to ship on the sales order item line', RowId));
        PaymentLine.CalcSums(Amount);
        InvoicePaymentLine.CalcSums(Amount);
        _Assert.AreEqual(100.00, PaymentLine.Amount + InvoicePaymentLine.Amount, StrSubstNo('%1: sum of the payment lines on the sales order and its invoice', RowId));
    end;

    local procedure VoucherAccountNo(): Code[20]
    var
        VoucherType: Record "NPR NpRv Voucher Type";
    begin
        VoucherType.Get(_VoucherTypeTok);
        exit(VoucherType."Account No.");
    end;

    /// <summary>An invoice of 152.00 that leaves 152.00 open on the customer, posts nothing to the balancing account of SPFYBANK or of SPFYCASH, and keeps payment method SPFYBANK.</summary>
    local procedure AssertInvoiceOpenWithPaymentMethod(RowId: Text; SalesInvoiceHeader: Record "Sales Invoice Header")
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        GLEntry: Record "G/L Entry";
    begin
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        _Assert.AreEqual(152.00, SalesInvoiceHeader."Amount Including VAT", StrSubstNo('%1: amount of the posted invoice', RowId));
        FindInvoiceCustLedgerEntry(RowId, SalesInvoiceHeader, CustLedgerEntry);
        _Assert.AreEqual(152.00, CustLedgerEntry."Remaining Amount", StrSubstNo('%1: remaining amount of the invoice entry', RowId));
        _Assert.IsTrue(CustLedgerEntry.Open, StrSubstNo('%1: the invoice entry is open', RowId));
        GLEntry.SetRange("Document No.", SalesInvoiceHeader."No.");
        GLEntry.SetRange("G/L Account No.", _BankGLAccountNo);
        _Assert.AreEqual(0, GLEntry.Count(), StrSubstNo('%1: entries of the invoice on the balancing account of SPFYBANK', RowId));
        GLEntry.SetRange("G/L Account No.", CashBalAccountNo());
        _Assert.AreEqual(0, GLEntry.Count(), StrSubstNo('%1: entries of the invoice on the balancing account of SPFYCASH', RowId));
        _Assert.AreEqual(_BankPaymentMethodTok, SalesInvoiceHeader."Payment Method Code", StrSubstNo('%1: payment method of the posted invoice', RowId));
    end;

    /// <summary>The event is Processed, and the sales order of its e-commerce document has the payment method and that payment method's balancing account.</summary>
    local procedure AssertSalesOrderPaymentMethod(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry"; ShopifyId: Text[30]; ExpectedPaymentMethodCode: Code[10])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
    begin
        AssertEventProcessed(RowId, LogEntry);
        FindEcomDocument(RowId, ShopifyId, EcomSalesHeader);
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", StrSubstNo('%1: sales order of the e-commerce document (creation status %2, last error: %3)', RowId, Format(EcomSalesHeader."Creation Status"), EcomSalesHeader."Last Error Message"));
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No."), StrSubstNo('%1: sales order %2 exists', RowId, EcomSalesHeader."Created Doc No."));
        AssertSalesHeaderPaymentMethod(RowId, SalesHeader, ExpectedPaymentMethodCode);
    end;

    local procedure AssertSalesHeaderPaymentMethod(RowId: Text; SalesHeader: Record "Sales Header"; ExpectedPaymentMethodCode: Code[10])
    var
        PaymentMethod: Record "Payment Method";
    begin
        _Assert.AreEqual(ExpectedPaymentMethodCode, SalesHeader."Payment Method Code", StrSubstNo('%1: payment method of the sales order', RowId));
        PaymentMethod.Get(ExpectedPaymentMethodCode);
        _Assert.AreEqual(PaymentMethod."Bal. Account No.", SalesHeader."Bal. Account No.", StrSubstNo('%1: balancing account of the sales order (the balancing account of %2)', RowId, ExpectedPaymentMethodCode));
    end;

    local procedure AssertPostingDateError(RowId: Text; LogEntry: Record "NPR Spfy Event Log Entry")
    var
        SalesHeader: Record "Sales Header";
        PostingDateNotAllowedErr: Label '%1 is not within your range of allowed posting dates.', Locked = true;
    begin
        _Assert.AreEqual(LogEntry."Processing Status"::Error, LogEntry."Processing Status", StrSubstNo('%1: status of the first attempt (last error: %2)', RowId, LogEntry."Last Error Message"));
        _Assert.AreEqual(StrSubstNo(PostingDateNotAllowedErr, SalesHeader.FieldCaption("Posting Date")), LogEntry."Last Error Message", StrSubstNo('%1: error of the first attempt', RowId));
    end;

    /// <summary>Count and sum of the payment lines of a sales order or a posted invoice, and the Shopify transaction, payment method and capture date of its last line.</summary>
    local procedure ReadDocumentPayment(DocumentTableNo: Integer; DocumentNo: Code[20]; var LineCount: Integer; var Amount: Decimal; var TransactionKey: Text[30]; var PaymentMethod: Code[20]; var DateCaptured: Date)
    var
        PaymentLine: Record "NPR Magento Payment Line";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        FilterDocumentPaymentLines(DocumentTableNo, DocumentNo, PaymentLine);
        LineCount := PaymentLine.Count();
        PaymentLine.CalcSums(Amount);
        Amount := PaymentLine.Amount;
        TransactionKey := '';
        PaymentMethod := '';
        DateCaptured := 0D;
        if PaymentLine.FindLast() then begin
            TransactionKey := SpfyAssignedIDMgt.GetAssignedShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID");
            PaymentMethod := PaymentLine."Source No.";
            DateCaptured := PaymentLine."Date Captured";
        end;
    end;

    local procedure DocumentPaymentLineCount(DocumentTableNo: Integer; DocumentNo: Code[20]): Integer
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        FilterDocumentPaymentLines(DocumentTableNo, DocumentNo, PaymentLine);
        exit(PaymentLine.Count());
    end;

    local procedure FilterDocumentPaymentLines(DocumentTableNo: Integer; DocumentNo: Code[20]; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.SetRange("Document Table No.", DocumentTableNo);
        if DocumentTableNo = Database::"Sales Header" then
            PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", DocumentNo);
    end;

    /// <summary>What the payment lines of the sales order and of every invoice posted from it add up to.</summary>
    local procedure OrderPaymentTotal(SalesOrderNo: Code[20]) Total: Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        FilterDocumentPaymentLines(Database::"Sales Header", SalesOrderNo, PaymentLine);
        PaymentLine.CalcSums(Amount);
        Total := PaymentLine.Amount;
        SalesInvoiceHeader.SetRange("Order No.", SalesOrderNo);
        if SalesInvoiceHeader.FindSet() then
            repeat
                Clear(PaymentLine);
                FilterDocumentPaymentLines(Database::"Sales Invoice Header", SalesInvoiceHeader."No.", PaymentLine);
                PaymentLine.CalcSums(Amount);
                Total += PaymentLine.Amount;
            until SalesInvoiceHeader.Next() = 0;
    end;

    local procedure PostedInvoiceCount(SalesOrderNo: Code[20]): Integer
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
    begin
        SalesInvoiceHeader.SetRange("Order No.", SalesOrderNo);
        exit(SalesInvoiceHeader.Count());
    end;

    local procedure FindSecondInvoice(RowId: Text; SalesOrderNo: Code[20]; FirstInvoiceNo: Code[20]; var SalesInvoiceHeader: Record "Sales Invoice Header")
    begin
        SalesInvoiceHeader.SetRange("Order No.", SalesOrderNo);
        SalesInvoiceHeader.SetFilter("No.", '<>%1', FirstInvoiceNo);
        _Assert.AreEqual(1, SalesInvoiceHeader.Count(), StrSubstNo('%1: invoices posted from the sales order after the first invoice', RowId));
        SalesInvoiceHeader.FindFirst();
    end;

    local procedure MappedPaymentMethod(EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"): Code[10]
    var
        PaymentMapping: Record "NPR Magento Payment Mapping";
    begin
        PaymentMapping.SetRange("External Payment Method Code", EcomSalesPmtLine."External Payment Method Code");
        PaymentMapping.SetRange("External Payment Type", EcomSalesPmtLine."External Payment Type");
        if not PaymentMapping.FindFirst() then
            exit('');
        exit(PaymentMapping."Payment Method Code");
    end;

    #endregion
}
