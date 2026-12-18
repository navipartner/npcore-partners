#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 85389 "NPR Spfy Order Import Tests"
{
    // [Feature] Shopify order import
    Subtype = Test;
    EventSubscriberInstance = Manual;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _MemberModuleLib: Codeunit "NPR Library - Member Module";
        _MembershipItemNoLbl: Label 'T-SPFY-MMSHIP', Locked = true;
        _AlterationItemNoLbl: Label 'T-SPFY-MMALTER', Locked = true;
        _MembershipIdLbl: Label '{6F9619FF-8B86-D011-B42D-00CF4FC964FF}', Locked = true;
        _OptionIdLbl: Label '{9A1C0E52-4A6D-4B2E-9C1E-2F0E5A7B3D41}', Locked = true;
        _EditedOrderVoucherNoLbl: Label 'SPFYEDGC01', Locked = true;
        _EditedOrderGiftCardIdLbl: Label '9274659', Locked = true;
        _EditedOrderCardGatewayLbl: Label 'edited_order_card', Locked = true;
        _DirectGiftCardAccount: Code[20];
        _FailCancellationCheck: Boolean;
        _MissingMappingSku: Code[20];
        _RejectedListRequests: Integer;
        _MessageCount: Integer;
        _LastMessageText: Text;

    [Test]
    [HandlerFunctions('RejectShopifyListRequest')]
    procedure RepeatedImportFailureWarnsOnceWithoutResponseBody()
    var
        Store: Record "NPR Spfy Store";
        Job: Codeunit "NPR Spfy Order Import JQ";
        Capture: Codeunit "NPR Library - Sentry Capture";
        Stores: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        ExceptionsAfterFirstRequest: Integer;
        RejectedRequestsAfterFirstRun: Integer;
    begin
        // [Scenario] Repeated HTTP failures produce one warning without the response body.
        // [Given] Shopify rejects the return-order request with a private response body.
        Store.Code := 'ZZ-SPFY-FETCH';
        SetUpReturnImport(Store, Stores);
        _RejectedListRequests := 0;
        Capture.Start();

        // [When] The import job makes the same failed request twice.
        Job.Process(Stores);
        RejectedRequestsAfterFirstRun := _RejectedListRequests;
        ExceptionsAfterFirstRequest := Capture.ExceptionCount();
        Job.Process(Stores);
        Capture.Stop();

        // [Then] The first rejection reports the failing procedure without the body. The repeat adds no exception.
        _Assert.AreEqual(1, RejectedRequestsAfterFirstRun, 'The first import run must receive one rejection.');
        _Assert.AreEqual(2, _RejectedListRequests, 'Both import attempts must reach the rejecting endpoint.');
        _Assert.AreEqual(1, ExceptionsAfterFirstRequest, 'The first rejected request must emit one warning.');
        _Assert.AreEqual(ExceptionsAfterFirstRequest, Capture.ExceptionCount(), 'The repeat must not emit another exception.');
        _Assert.IsTrue(Capture.HasExceptionFrames('shopify.order.import order_import_failed', 'GetOrderListPage'), 'Keep the grouping frame and the failing request procedure.');
        _Assert.IsFalse(Capture.Contains('PRIVATE-RESPONSE'), 'Exclude the response body.');
    end;

    [HttpClientHandler]
    procedure RejectShopifyListRequest(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    begin
        _RejectedListRequests += 1;
        Response.HttpStatusCode := 401;
        Response.Content.WriteFrom('PRIVATE-RESPONSE This is a programming bug');
        exit(false);
    end;

    [Test]
    [HandlerFunctions('ReturnShopifyGraphQLError')]
    procedure GraphQLErrorMessageStaysOutOfSentry()
    var
        Store: Record "NPR Spfy Store";
        Job: Codeunit "NPR Spfy Order Import JQ";
        Capture: Codeunit "NPR Library - Sentry Capture";
        Stores: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
    begin
        // [Scenario] A GraphQL error message stays out of the import failure telemetry.
        // [Given] Shopify returns HTTP 200 with a private diagnostic in the response.
        Store.Code := 'ZZ-SPFY-GQL';
        SetUpReturnImport(Store, Stores);
        Capture.Start();

        // [When] The import job reads the response.
        Job.Process(Stores);
        Capture.Stop();

        // [Then] The capture includes the failed import, and no payload contains the private diagnostic.
        _Assert.IsTrue(Capture.PayloadCount() > 0, 'The failed import must produce a payload to inspect for private text.');
        _Assert.IsFalse(Capture.Contains('PRIVATE-GRAPHQL'), 'Keep the remote message out of Sentry.');
    end;

    [HttpClientHandler]
    procedure ReturnShopifyGraphQLError(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    begin
        Response.HttpStatusCode := 200;
        Response.Content.WriteFrom('{"errors":[{"message":"PRIVATE-GRAPHQL This is a programming bug."}]}');
        exit(false);
    end;

    local procedure SetUpReturnImport(var Store: Record "NPR Spfy Store"; var Stores: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]])
    var
        LibraryEntria: Codeunit "NPR Library - Entria";
        Areas: Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean];
    begin
        LibraryEntria.SetHttpClientRequestsAllowed(true);
        Store."Shopify Url" := 'https://test.myshopify.com';
        Store."Shopify Access Token" := 'test';
        Store.Insert();
        Areas.Add("NPR SpfyEventLogDocType"::"Return Order", true);
        Stores.Add(Store.Code, Areas);
    end;

    [Test]
    procedure FailedProcessingRecordsRetryAndKeepsThrowSite()
    var
        Entry: Record "NPR Spfy Event Log Entry";
        LibrarySpfy: Codeunit "NPR Library Spfy Import";
        Processor: Codeunit "NPR Spfy Event Log DocProcessr";
        Integration: Codeunit "NPR Spfy Integration Mgt.";
        Capture: Codeunit "NPR Library - Sentry Capture";
        Subscribers: Codeunit "NPR Spfy Order Import Tests";
        RetryLimit: Integer;
    begin
        // [Scenario] A failed processing attempt at the retry limit is recorded in BC and grouped by its throw site.
        // [Given] The order is at the retry limit and checking its cancellation status raises a native error.
        LibrarySpfy.InitLogEntry(Entry, 'ZZ-SPFY-PROCESS', '935730001011');
        RetryLimit := Integration.GetMaxDocRetryCount();
        Entry."Process Retry Count" := RetryLimit;
        Entry.Modify();
        Commit();
        Subscribers.BindForCancellationFailure();
        Capture.Start();

        // [When] The Shopify event processor attempts the order.
        Processor.ProcessLogEntry(Entry);
        UnbindSubscription(Subscribers);
        Capture.Stop();

        // [Then] BC records the failed attempt and Sentry retains the original throw site.
        Entry.Get(Entry."Entry No.");
        _Assert.AreEqual(Entry."Processing Status"::Error, Entry."Processing Status", 'The entry still fails.');
        _Assert.AreEqual(RetryLimit + 1, Entry."Process Retry Count", 'The processor records the failed attempt.');
        _Assert.IsTrue(Capture.HasExceptionFrames('shopify.order.process platform_bug', 'FailCancellationCheck'), 'Retain the native error frame.');
        LibrarySpfy.CleanupCommittedLogEntries(Entry."Store Code", Entry."Shopify ID");
    end;

    internal procedure BindForCancellationFailure()
    begin
        _FailCancellationCheck := true;
        BindSubscription(this);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Spfy Order Cancel Check", 'OnBeforeGetGraphQLClient', '', false, false)]
    local procedure FailCancellationCheck()
    var
        Zero: Integer;
    begin
        if _FailCancellationCheck then
            Zero := 1 div Zero;
    end;

    [Test]
    procedure InvalidItemMappingKeepsSkuOutOfSentry()
    var
        Entry: Record "NPR Spfy Event Log Entry";
        LibrarySpfy: Codeunit "NPR Library Spfy Import";
        LibraryUtility: Codeunit "Library - Utility";
        CancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        Subscribers: Codeunit "NPR Spfy Order Import Tests";
        Processor: Codeunit "NPR Spfy Event Log DocProcessr";
        Integration: Codeunit "NPR Spfy Integration Mgt.";
        Capture: Codeunit "NPR Library - Sentry Capture";
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [Scenario] BC keeps the SKU for an invalid item mapping and Sentry groups the failure by its resolver.
        // [Given] An extension maps an unknown SKU to a missing item on the final processing attempt.
        ShopifyId := '935730001012';
        LibrarySpfy.CleanupCommittedSimpleItemOrder(ShopifyId);
        LibrarySpfy.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        Sku := LibraryUtility.GenerateGUID();
        LibrarySpfy.InitLogEntry(Entry, StoreCode, ShopifyId);
        LibrarySpfy.WriteOrderDataBlob(Entry, LibrarySpfy.BuildReplayableItemOrderJson(ShopifyId, Sku, 0));
        Entry."Process Retry Count" := Integration.GetMaxDocRetryCount();
        Entry.Modify();
        Commit();
        CancelStub.SetOrderOpen(ShopifyId);
        BindSubscription(CancelStub);
        Subscribers.BindForMissingItemMapping(Sku);
        Capture.Start();

        // [When] The Shopify processor imports the order line.
        Processor.ProcessLogEntry(Entry);
        UnbindSubscription(Subscribers);
        UnbindSubscription(CancelStub);
        Capture.Stop();

        // [Then] The order keeps the diagnostic in BC and Sentry reports the resolver without the SKU.
        Entry.Get(Entry."Entry No.");
        _Assert.ExpectedMessage(Sku, Entry."Last Error Message");
        _Assert.IsTrue(Capture.HasExceptionFrames('shopify.order.process platform_bug', 'ResolveUnknownItem'), 'Keep the resolver throw site.');
        _Assert.IsFalse(Capture.Contains(Sku), 'The SKU must stay out of Sentry.');
        LibrarySpfy.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    internal procedure BindForMissingItemMapping(Sku: Code[20])
    begin
        _MissingMappingSku := Sku;
        BindSubscription(this);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Spfy Integration Events", 'OnResolveUnknownItem', '', false, false)]
    local procedure MapSkuToMissingItem(Sku: Text; var ItemVariant: Record "Item Variant")
    begin
        if (_MissingMappingSku <> '') and (Sku = _MissingMappingSku) then
            ItemVariant."Item No." := _MissingMappingSku;
    end;

    [Test]
    procedure EcomVoucher_BCDeliveryOff_KeepsShopifyDelivery()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        OrderResponse: JsonToken;
    begin
        // [SCENARIO] An imported NP voucher keeps Shopify delivery when BC delivery is off.
        // [GIVEN] A buyer with an email and a voucher type with both delivery settings off
        SetupEcomVoucherDeliveryOrder('941640000003', VoucherType, LogEntry, OrderResponse);

        // [WHEN] The Shopify order is imported and its voucher is issued
        ImportAndIssueEcomVoucher(LogEntry, OrderResponse, Voucher);

        // [THEN] The issued voucher uses Shopify delivery without enabling BC email
        _Assert.IsTrue(Voucher."Spfy Send from Shopify", 'BC delivery off must keep Shopify delivery independently of the POS setting.');
        _Assert.IsFalse(Voucher."Send via E-mail", 'Shopify delivery must not also enable BC email.');
        _Assert.AreEqual('buyer@example.com', Voucher."E-mail", 'The issued voucher must retain the buyer email.');
    end;

    [Test]
    procedure EcomVoucher_BCDeliveryOn_EnablesBCEmail()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        OrderResponse: JsonToken;
    begin
        // [SCENARIO] An imported NP voucher uses BC email when BC delivery is on.
        // [GIVEN] BC delivery for Shopify orders and Shopify delivery for POS sales are enabled
        SetupEcomVoucherDeliveryOrder('941640000004', VoucherType, LogEntry, OrderResponse);
        VoucherType."Spfy Send Vouchers from BC" := true;
        VoucherType."Spfy Send from Shopify" := true;
        VoucherType.Modify();

        // [WHEN] The Shopify order is imported and its voucher is issued
        ImportAndIssueEcomVoucher(LogEntry, OrderResponse, Voucher);

        // [THEN] The issued voucher uses BC email despite the POS setting being on
        _Assert.IsFalse(Voucher."Spfy Send from Shopify", 'BC delivery on must disable Shopify delivery independently of the POS setting.');
        _Assert.IsTrue(Voucher."Send via E-mail", 'BC delivery on must enable email on the issued voucher.');
        _Assert.AreEqual('buyer@example.com', Voucher."E-mail", 'The issued voucher must retain the buyer email.');
    end;

    [Test]
    procedure EcomVoucher_BCDeliveryOn_UsesCheckoutRecipient()
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Voucher: Record "NPR NpRv Voucher";
        OrderResponse: JsonToken;
        BuyerNo: Code[20];
        Attributes: JsonToken;
        Recipient: JsonObject;
    begin
        // [SCENARIO] BC emails the checkout recipient while keeping the buyer as the voucher customer.
        // [GIVEN] A buyer orders an NP voucher for Jane with BC delivery enabled
        BuyerNo := SetupEcomVoucherDeliveryOrder('941640000005', VoucherType, LogEntry, OrderResponse);
        VoucherType."Spfy Send Vouchers from BC" := true;
        VoucherType.Modify();
        OrderResponse.SelectToken('data.order.lineItems[0].node.customAttributes', Attributes);
        Recipient.Add('key', 'recipient_email');
        Recipient.Add('value', 'jane@example.com');
        Attributes.AsArray().Add(Recipient);

        // [WHEN] The Shopify order is imported and the voucher is issued
        ImportAndIssueEcomVoucher(LogEntry, OrderResponse, Voucher);

        // [THEN] BC email is enabled for Jane and the voucher belongs to the buyer
        _Assert.AreEqual('jane@example.com', Voucher."E-mail", 'The voucher email must be the checkout recipient.');
        _Assert.AreEqual(BuyerNo, Voucher."Customer No.", 'The voucher customer must remain the buyer.');
        _Assert.IsTrue(Voucher."Send via E-mail", 'The issued voucher must be marked for BC email.');
        _Assert.IsFalse(Voucher."Spfy Send from Shopify", 'Shopify must not also send the voucher.');
    end;

    local procedure SetupEcomVoucherDeliveryOrder(ShopifyOrderId: Text[30]; var VoucherType: Record "NPR NpRv Voucher Type"; var LogEntry: Record "NPR Spfy Event Log Entry"; var OrderResponse: JsonToken): Code[20]
    var
        ShopifyStore: Record "NPR Spfy Store";
        NpEcStore: Record "NPR NpEc Store";
        Customer: Record Customer;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        LineJson: Text;
    begin
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        NpEcStore.SetRange("Shopify Store Code", StoreCode);
        NpEcStore.SetRange("Shopify Source Name", 'web');
        NpEcStore.FindFirst();
        Customer.Get(NpEcStore."Spfy Customer No.");
        Customer."E-Mail" := 'buyer@example.com';
        Customer.Modify();

        LibraryPOSMasterData.CreateDefaultVoucherType(VoucherType, false);
        VoucherType."Integrate with Shopify" := false;
        VoucherType."Spfy Send Vouchers from BC" := false;
        VoucherType."Spfy Send from Shopify" := false;
        VoucherType.Modify();
        ShopifyStore.Get(StoreCode);
        ShopifyStore."Voucher Type (Sold at Shopify)" := VoucherType.Code;
        ShopifyStore.Modify();

        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyOrderId);
        LineJson := LibrarySpfyImport.ItemLineNodeText(ShopifyOrderId, Sku, 100, 1, '[]');
        OrderResponse := LibrarySpfyImport.WrapOrderText(LogEntry."Shopify ID", '[' + LineJson + ']', '[]');
        AddCustomAttributes(OrderResponse, 'data.order.lineItems[0].node', '[{"key":"is_giftcard","value":"true"}]');
        exit(Customer."No.");
    end;

    local procedure ImportAndIssueEcomVoucher(var LogEntry: Record "NPR Spfy Event Log Entry"; OrderResponse: JsonToken; var Voucher: Record "NPR NpRv Voucher")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        VoucherLink: Record "NPR Ecom Sales Voucher Link";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        EcomCreateVchrImpl: Codeunit "NPR EcomCreateVchrImpl";
    begin
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'The Shopify order must import successfully.');
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Type, EcomSalesLine.Type::Voucher);
        _Assert.AreEqual(1, EcomSalesLine.Count(), 'The order must contain exactly one voucher line.');
        EcomSalesLine.FindFirst();
        EcomSalesLine.Captured := true;
        EcomSalesLine.Modify();
        _Assert.IsTrue(EcomCreateVchrImpl.Process(EcomSalesLine), 'The imported voucher line must be processed successfully.');
        VoucherLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        _Assert.AreEqual(1, VoucherLink.Count(), 'The imported line must issue exactly one voucher.');
        VoucherLink.FindFirst();
        Voucher.Get(VoucherLink."Voucher No.");
        Voucher.CalcFields("Initial Amount");
        _Assert.AreEqual(100, Voucher."Initial Amount", 'The voucher must have an issued balance.');
    end;

    [Test]
    procedure LegacyVoucher_BCDeliveryOff_UsesShopify()
    var
        SalesHeader: Record "Sales Header";
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        Order: JsonToken;
    begin
        // [SCENARIO] A Shopify NP voucher keeps Shopify delivery when BC delivery is disabled.
        // [GIVEN] An NP voucher order with both voucher-type delivery flags disabled
        SetupLegacyVoucherDelivery('941640000001', SalesHeader, VoucherType, Order);
        VoucherType."Spfy Send Vouchers from BC" := false;
        VoucherType."Spfy Send from Shopify" := false;
        VoucherType.Modify();

        // [WHEN] The legacy import creates the order line and the order is posted
        ImportAndPostLegacyVoucher(SalesHeader, Order, Voucher);

        // [THEN] The issued voucher uses Shopify delivery and retains the buyer email
        _Assert.IsTrue(Voucher."Spfy Send from Shopify", 'Shopify must deliver when BC delivery is disabled.');
        _Assert.IsFalse(Voucher."Send via E-mail", 'BC must not email a voucher delivered by Shopify.');
        _Assert.AreEqual('buyer@npretail.test', Voucher."E-mail", 'The buyer email must survive import and posting.');
    end;

    [Test]
    procedure LegacyVoucher_BCDeliveryOn_UsesBCEmail()
    var
        SalesHeader: Record "Sales Header";
        VoucherType: Record "NPR NpRv Voucher Type";
        Voucher: Record "NPR NpRv Voucher";
        Order: JsonToken;
    begin
        // [SCENARIO] A Shopify NP voucher uses BC email when BC delivery is enabled.
        // [GIVEN] An NP voucher order with both voucher-type delivery flags enabled
        SetupLegacyVoucherDelivery('941640000002', SalesHeader, VoucherType, Order);
        VoucherType."Spfy Send Vouchers from BC" := true;
        VoucherType."Spfy Send from Shopify" := true;
        VoucherType.Modify();

        // [WHEN] The legacy import creates the order line and the order is posted
        ImportAndPostLegacyVoucher(SalesHeader, Order, Voucher);

        // [THEN] The issued voucher uses BC email independently of the POS delivery setting
        _Assert.IsFalse(Voucher."Spfy Send from Shopify", 'Shopify must not deliver when BC delivery is enabled.');
        _Assert.IsTrue(Voucher."Send via E-mail", 'BC email must be enabled on the issued voucher.');
        _Assert.AreEqual('buyer@npretail.test', Voucher."E-mail", 'The buyer email must survive import and posting.');
    end;

    [Test]
    procedure DirectGiftCardSaleNeedsNoVoucherType()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        SalesVoucher: Record "NPR NpRv Sales Line";
        Store: Record "NPR Spfy Store";
        LibrarySales: Codeunit "Library - Sales";
        LibraryERM: Codeunit "Library - ERM";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        OrderId: Code[20];
    begin
        // [SCENARIO] A native gift sale does not require a retail voucher type.

        // [GIVEN] A Shopify gift line for 100 and a store without a voucher type.
        OrderId := '941640000044';
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, LibrarySales.CreateCustomerNo());
        SalesHeader."NPR External Order No." := OrderId;
        SalesHeader.Modify();
        LibrarySpfyImport.CreateStore('SPFYBCDELIVERY');
        Store.Get('SPFYBCDELIVERY');
        Store."Voucher Type (Sold at Shopify)" := '';
        Store.Modify();
        Order := LibrarySpfyImport.LegacyOrderJson(OrderId, LibrarySpfyImport.LegacyOrderLineText(OrderId, '', 100, 1, 1, '', true), '');
        _DirectGiftCardAccount := LibraryERM.CreateGLAccountWithSalesSetup();

        // [WHEN] The order is imported with a direct sale account.
        BindSubscription(this);
        OrderMgt.UpsertSalesLines('SPFYBCDELIVERY', Order, SalesHeader, false);
        UnbindSubscription(this);

        // [THEN] One G/L line records the full price and no voucher is issued.
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        _Assert.AreEqual(1, SalesLine.Count(), 'Expected one direct gift card sale.');
        SalesLine.FindFirst();
        SalesLine.TestField(Type, SalesLine.Type::"G/L Account");
        SalesLine.TestField("No.", _DirectGiftCardAccount);
        SalesLine.TestField(Quantity, 1);
        SalesLine.TestField("Unit Price", 100);
        SalesVoucher.SetRange("Document Type", SalesHeader."Document Type");
        SalesVoucher.SetRange("Document No.", SalesHeader."No.");
        _Assert.IsTrue(SalesVoucher.IsEmpty(), 'A direct gift card sale must not issue a voucher.');
    end;

    [Test]
    procedure DirectGiftCardReplayRemovesOnlyItsUnpostedVoucherLine()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        SalesVoucher: Record "NPR NpRv Sales Line";
        PaymentVoucher: Record "NPR NpRv Sales Line";
        VoucherType: Record "NPR NpRv Voucher Type";
        LibraryERM: Codeunit "Library - ERM";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        OrderId: Text[30];
        Fulfillment: Text;
    begin
        // [SCENARIO] Replaying a sale in direct mode preserves payment reservations.

        // [GIVEN] An unposted voucher issue and a payment reservation share a line number.
        OrderId := '941640000042';
        SetupLegacyVoucherDelivery(OrderId, SalesHeader, VoucherType, Order);
        Fulfillment := '{"status":"success","line_items":[{"id":941640000042,"quantity":1,"fulfillment_status":"fulfilled"}],"receipt":{"gift_cards":[{"line_item_id":941640000042,"id":941640000043,"masked_code":"4242"}]}}';
        Order := LibrarySpfyImport.LegacyOrderJson(OrderId, LibrarySpfyImport.LegacyOrderLineText(OrderId, '', 100, 1, 0, 'fulfilled', true), Fulfillment);
        OrderMgt.UpsertSalesLines('SPFYBCDELIVERY', Order, SalesHeader, false);
        SalesVoucher.SetRange("Document Source", SalesVoucher."Document Source"::"Sales Document");
        SalesVoucher.SetRange("Document Type", SalesHeader."Document Type");
        SalesVoucher.SetRange("Document No.", SalesHeader."No.");
        SalesVoucher.FindFirst();

        PaymentVoucher := SalesVoucher;
        PaymentVoucher.Id := CreateGuid();
        PaymentVoucher."Document Source" := PaymentVoucher."Document Source"::"Payment Line";
        PaymentVoucher.Insert();

        // [WHEN] The sale is imported again with a direct sale account.
        _DirectGiftCardAccount := LibraryERM.CreateGLAccountWithSalesSetup();
        BindSubscription(this);
        OrderMgt.UpsertSalesLines('SPFYBCDELIVERY', Order, SalesHeader, false);
        UnbindSubscription(this);

        // [THEN] The sale moves to the G/L account and only the unposted issue is removed.
        SalesLine.Get(SalesHeader."Document Type", SalesHeader."No.", SalesVoucher."Document Line No.");
        _Assert.AreEqual(_DirectGiftCardAccount, SalesLine."No.", 'The unposted line must use the configured sale account.');
        _Assert.IsTrue(SalesVoucher.IsEmpty(), 'Direct sale replay must clear the unposted voucher issue before posting.');
        _Assert.IsTrue(PaymentVoucher.Get(PaymentVoucher.Id), 'Replaying a sale must preserve a payment reservation with the same line number.');
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Spfy Integration Events", OnBeforeFillInSalesLine, '', false, false)]
    local procedure FillDirectGiftCardSalesLine(OrderLine: JsonToken; FulfilledQty: Decimal; ForPosting: Boolean; SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line"; var Handled: Boolean)
    var
        Shopify: Codeunit "NPR Spfy Integration Public";
    begin
        if Handled or (_DirectGiftCardAccount = '') or not (SalesHeader."NPR External Order No." in ['941640000042', '941640000044']) then
            exit;
        Shopify.FillGiftCardSalesLine('SPFYBCDELIVERY', OrderLine, FulfilledQty, ForPosting, SalesHeader, SalesLine, _DirectGiftCardAccount);
        Handled := true;
    end;

    local procedure SetupLegacyVoucherDelivery(ShopifyOrderId: Text[30]; var SalesHeader: Record "Sales Header"; var VoucherType: Record "NPR NpRv Voucher Type"; var Order: JsonToken)
    var
        Customer: Record Customer;
        ShopifyStore: Record "NPR Spfy Store";
        LibrarySales: Codeunit "Library - Sales";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        OrderLine: JsonObject;
        Properties: JsonArray;
        Property: JsonObject;
        OrderLineText: Text;
    begin
        LibrarySales.CreateCustomer(Customer);
        Customer."E-Mail" := 'buyer@npretail.test';
        Customer.Modify();
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, Customer."No.");
        SalesHeader."NPR External Order No." := ShopifyOrderId;
        SalesHeader.Modify();

        LibraryPOSMasterData.CreateDefaultVoucherType(VoucherType, false);
        VoucherType."Integrate with Shopify" := false;
        VoucherType."Spfy Auto-Fulfill" := true;
        VoucherType.Modify();
        LibrarySpfyImport.CreateStore('SPFYBCDELIVERY');
        ShopifyStore.Get('SPFYBCDELIVERY');
        ShopifyStore."Voucher Type (Sold at Shopify)" := VoucherType.Code;
        ShopifyStore.Modify();

        OrderLine.ReadFrom(LibrarySpfyImport.LegacyOrderLineText(ShopifyOrderId, '', 100, 1, 1, '', false));
        Property.Add('name', 'is_giftcard');
        Property.Add('value', 'true');
        Properties.Add(Property);
        OrderLine.Replace('properties', Properties);
        OrderLine.WriteTo(OrderLineText);
        Order := LibrarySpfyImport.LegacyOrderJson(ShopifyOrderId, OrderLineText, '');
    end;

    local procedure ImportAndPostLegacyVoucher(var SalesHeader: Record "Sales Header"; Order: JsonToken; var Voucher: Record "NPR NpRv Voucher")
    var
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        LibrarySales: Codeunit "Library - Sales";
        DeliverySubscriber: Codeunit "NPR Spfy Order Import Tests";
        InvoiceNo: Code[20];
    begin
        OrderMgt.UpsertSalesLines('SPFYBCDELIVERY', Order, SalesHeader, true);
        BindSubscription(DeliverySubscriber);
        InvoiceNo := LibrarySales.PostSalesDocument(SalesHeader, true, true);
        UnbindSubscription(DeliverySubscriber);

        VoucherEntry.SetRange("Document Type", VoucherEntry."Document Type"::Invoice);
        VoucherEntry.SetRange("Document No.", InvoiceNo);
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::"Issue Voucher");
        _Assert.AreEqual(1, VoucherEntry.Count(), 'The imported order must issue exactly one voucher.');
        VoucherEntry.FindFirst();
        Voucher.Get(VoucherEntry."Voucher No.");
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR NpRv Module Mgt.", 'OnAfterSendSalesDocVoucherSelection', '', false, false)]
    local procedure SkipLegacyVoucherDeliveryDuringTest(var VoucherEntry: Record "NPR NpRv Voucher Entry"; var SalesHeader: Record "Sales Header"; SalesInvHdrNo: Code[20]; SalesCrMemoNo: Code[20])
    begin
        if SalesHeader."NPR External Order No." in ['941640000001', '941640000002'] then
            VoucherEntry.SetRange("Entry No.", 0);
    end;

    [Test]
    procedure GiftCardSearchBoundUsesCreatedAtNotUpdatedAt()
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
        GiftCardLineId: Text[30];
    begin
        // [SCENARIO] A gift-card fulfillment whose createdAt (11:58:31) precedes its updatedAt (11:58:32).
        // The Shopify gift card is issued at createdAt, so the gift-card search must be bounded by createdAt.
        // Using updatedAt (the previous behaviour) excluded the already-issued gift card -> "No gift cards found".
        GiftCardLineId := '50379026825261';
        SpfyFulfillmentCache.ClearCache();

        // [WHEN] the fulfillment is cached
        Assert.IsTrue(SpfyOrderApiHelper.CacheFulfillment(GiftCardFulfilmentFixture(), SpfyFulfillmentCache), 'Caching the fulfillment failed.');

        // [THEN] the cached gift-card line carries the fulfillment createdAt as the gift-card search bound
        Assert.IsTrue(SpfyFulfillmentCache.GetLineFromCache(GiftCardLineId, TempSpfyFulfillmentBuffer), 'Gift card line was not cached.');
        Assert.AreNotEqual(0DT, TempSpfyFulfillmentBuffer."Created At", 'Created At must be populated from the fulfillment createdAt.');
        Assert.IsTrue(
            TempSpfyFulfillmentBuffer."Created At" < TempSpfyFulfillmentBuffer."Updated At",
            'Gift card search bound must be the fulfillment createdAt (earlier than updatedAt), not updatedAt.');
    end;

    [Test]
    procedure CalculateVAT_IgnoresTaxLineWithZeroAmount()
    var
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        Expected: Decimal;
    begin
        // [SCENARIO] VAT% is the sum of ratePercentage over tax lines that actually carry an amount.
        // A tax line with a zero amount (e.g. the gift-card line on order 1179) must be ignored.

        // [THEN] taxable line (rate 13, amount 118.43) -> 13
        Expected := 13;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalculateVAT(ParseJson('{"taxLines":[{"ratePercentage":13.0,"priceSet":{"presentmentMoney":{"amount":"118.43"}}}]}')), 'Taxable line VAT%.');

        // [THEN] zero-amount tax line (rate 0, amount 0) -> 0
        Expected := 0;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalculateVAT(ParseJson('{"taxLines":[{"ratePercentage":0.0,"priceSet":{"presentmentMoney":{"amount":"0.0"}}}]}')), 'Zero-amount tax line must be ignored.');

        // [THEN] no tax lines -> 0
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalculateVAT(ParseJson('{"taxLines":[]}')), 'No tax lines -> 0.');
    end;

    [Test]
    procedure CalcLineDiscountAmount_SumsAllocations()
    var
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        Expected: Decimal;
    begin
        // [SCENARIO] The raw line discount is the sum of all discountAllocations presentment amounts.

        // [THEN] two allocations (20 + 10) -> 30
        Expected := 30;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalcLineDiscountAmount(ParseJson('{"discountAllocations":[{"allocatedAmountSet":{"presentmentMoney":{"amount":"20.0"}}},{"allocatedAmountSet":{"presentmentMoney":{"amount":"10.0"}}}]}')), 'Sum of discount allocations.');

        // [THEN] no allocations -> 0
        Expected := 0;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalcLineDiscountAmount(ParseJson('{"discountAllocations":[]}')), 'No allocations -> 0.');
    end;

    [Test]
    procedure GiftCardSearchLowerBound_AppliesMargin()
    var
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Assert: Codeunit Assert;
        CreatedAt: DateTime;
        LowerBound: DateTime;
    begin
        // [SCENARIO] The gift-card search lower bound is the fulfillment createdAt widened backwards, so a gift card
        // issued at createdAt is never excluded by Shopify's created_at filter - the exact width is a margin, not a
        // measurement, so asserting it would only restate the literal it is supposed to protect. What matters is that
        // the bound never lands at or after createdAt (the card would drop out of the search and the import would fail
        // with "no gift cards found"), never grows so wide that the search stops discriminating, and never turns a
        // blank createdAt into a negative datetime.
        CreatedAt := CreateDateTime(DMY2Date(23, 6, 2026), 115832T);
        LowerBound := SpfyOrderApiHelper.GiftCardSearchLowerBound(CreatedAt);

        // [THEN] the bound is strictly before createdAt and still within a sane distance of it
        Assert.IsTrue(LowerBound < CreatedAt, 'The search bound must be strictly earlier than the fulfillment createdAt.');
        Assert.IsTrue(LowerBound >= CreatedAt - (60 * 60 * 1000), 'The search bound must stay within an hour of the fulfillment createdAt.');

        // [THEN] a blank createdAt stays blank (no negative datetime)
        Assert.AreEqual(0DT, SpfyOrderApiHelper.GiftCardSearchLowerBound(0DT), 'Blank createdAt must stay blank.');
    end;

    [Test]
    procedure CalcProratedLineDiscount_ProratesByLineQuantity()
    var
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        Disc30: Text;
        Expected: Decimal;
    begin
        // [SCENARIO] One shared proration for both create (Ecom) and update (Sales) paths.
        Disc30 := '{"discountAllocations":[{"allocatedAmountSet":{"presentmentMoney":{"amount":"30.0"}}}]}';

        // [THEN] full discount when the whole ordered quantity is on the line
        Expected := 30;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalcProratedLineDiscount(ParseJson(Disc30), 2, 2), 'Full when lineQty = originalQty.');

        // [THEN] prorated when only part of the ordered quantity is on the line (30 / 2 * 1)
        Expected := 15;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalcProratedLineDiscount(ParseJson(Disc30), 1, 2), 'Prorated 30/2*1.');

        // [THEN] full discount when originalQty is 0 (no proration base)
        Expected := 30;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalcProratedLineDiscount(ParseJson(Disc30), 2, 0), 'Full when originalQty = 0.');

        // [THEN] zero when there are no allocations
        Expected := 0;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalcProratedLineDiscount(ParseJson('{"discountAllocations":[]}'), 1, 2), 'No discount -> 0.');
    end;

    [Test]
    procedure ResolveUnitPriceAndDiscount_CompareAtBooksTheDifference()
    var
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Assert: Codeunit Assert;
        Discount: Decimal;
        UnitPrice: Decimal;
        Expected: Decimal;
    begin
        // [SCENARIO] One shared compare-at resolution for both create (Ecom) and update (Sales) paths.

        // [THEN] compare-at (100) > actual (80), qty 2 -> unit price 100, discount += (100-80)*2 = 40
        Discount := 0;
        UnitPrice := OrderMgt.ResolveUnitPriceAndDiscount(true, 100, 80, 2, Discount);
        Expected := 100;
        Assert.AreEqual(Expected, UnitPrice, 'Compare-at price becomes the unit price.');
        Expected := 40;
        Assert.AreEqual(Expected, Discount, 'Difference (compare-at - actual) * qty is booked as discount.');

        // [THEN] compare-at (50) <= actual (80) -> actual price, discount untouched
        Discount := 5;
        UnitPrice := OrderMgt.ResolveUnitPriceAndDiscount(true, 50, 80, 2, Discount);
        Expected := 80;
        Assert.AreEqual(Expected, UnitPrice, 'Below-actual compare-at is ignored.');
        Expected := 5;
        Assert.AreEqual(Expected, Discount, 'Discount unchanged when compare-at <= actual.');

        // [THEN] non-item -> actual price regardless of compare-at
        Discount := 0;
        UnitPrice := OrderMgt.ResolveUnitPriceAndDiscount(false, 100, 80, 2, Discount);
        Expected := 80;
        Assert.AreEqual(Expected, UnitPrice, 'Non-item uses the actual price.');
        Expected := 0;
        Assert.AreEqual(Expected, Discount, 'Non-item leaves discount untouched.');

        // [THEN] item without compare-at (CompareAtPrice = 0) -> actual price
        Discount := 0;
        UnitPrice := OrderMgt.ResolveUnitPriceAndDiscount(true, 0, 80, 2, Discount);
        Expected := 80;
        Assert.AreEqual(Expected, UnitPrice, 'No compare-at price -> actual price.');
    end;

    [Test]
    procedure BuildsFulfillmentCacheFromOrderBlobJson()
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
        GiftCardLineId: Text[30];
    begin
        // [SCENARIO] The fulfillment cache can be rebuilt purely from the unified order JSON (the blob
        // shape) - foundation for replaying the blob / driving tests without HTTP.
        GiftCardLineId := '50379026825261';
        SpfyFulfillmentCache.ClearCache();

        // [WHEN] the cache is built from the unified order JSON
        Assert.IsTrue(SpfyOrderApiHelper.BuildFulfillmentCacheFromOrderJson(GiftCardOrderJsonFixture(), SpfyFulfillmentCache), 'Gift card should be detected from the order JSON.');

        // [THEN] the gift-card line is cached, carrying the fulfillment createdAt as its search bound
        Assert.IsTrue(SpfyFulfillmentCache.GetLineFromCache(GiftCardLineId, TempSpfyFulfillmentBuffer), 'Gift card line was not cached from JSON.');
        Assert.AreNotEqual(0DT, TempSpfyFulfillmentBuffer."Created At", 'Created At must be populated from the JSON fulfillment.');
        Assert.IsTrue(
            TempSpfyFulfillmentBuffer."Created At" < TempSpfyFulfillmentBuffer."Updated At",
            'Search bound (createdAt) must be earlier than updatedAt, rebuilt from JSON.');
    end;

    local procedure GiftCardOrderJsonFixture() OrderResponse: JsonToken
    var
        Root: JsonObject;
        DataObj: JsonObject;
        OrderObj: JsonObject;
        LineItemsToken: JsonToken;
    begin
        // Unified order JSON (data.order.{fulfillments,lineItems}) - same shape as the "Order Data" blob.
        LineItemsToken := ParseJson('[{"node":{"id":"gid://shopify/LineItem/50379026825261","currentQuantity":1,"isGiftCard":true,"variant":{"price":"100.00"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0}}]');
        OrderObj.Add('fulfillments', GiftCardFulfilmentFixture());
        OrderObj.Add('lineItems', LineItemsToken.AsArray());
        DataObj.Add('order', OrderObj);
        Root.Add('data', DataObj);
        OrderResponse := Root.AsToken();
    end;

    [Test]
    procedure CalculateVAT_SumsMultipleTaxLines()
    var
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        Expected: Decimal;
    begin
        // [SCENARIO] VAT% sums ratePercentage over all tax lines that carry an amount; zero-amount lines ignored.
        Expected := 15;
        Assert.AreEqual(Expected, SpfyEcomSalesDocImport.CalculateVAT(ParseJson(
            '{"taxLines":[' +
            '{"ratePercentage":10.0,"priceSet":{"presentmentMoney":{"amount":"5.0"}}},' +
            '{"ratePercentage":5.0,"priceSet":{"presentmentMoney":{"amount":"2.0"}}},' +
            '{"ratePercentage":99.0,"priceSet":{"presentmentMoney":{"amount":"0.0"}}}]}')),
            'Sum of taxed lines (10+5), zero-amount line ignored.');
    end;

    [Test]
    procedure BuildFulfillmentCache_ItemOnly_NoGiftCard()
    var
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] An item-only order reports no gift card.
        SpfyFulfillmentCache.ClearCache();
        Assert.IsFalse(
            SpfyOrderApiHelper.BuildFulfillmentCacheFromOrderJson(UnifiedOrder(
                '[{"node":{"id":"gid://shopify/LineItem/999","currentQuantity":1,"isGiftCard":false,"variant":{"price":"50.00"},"unfulfilledQuantity":1,"nonFulfillableQuantity":0}}]', '[]'), SpfyFulfillmentCache),
            'Item-only order must not report a gift card.');
    end;

    [Test]
    procedure GiftCardWithoutFulfillment_NotAllFulfilled()
    var
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] Gift-card line present but NOT fulfilled -> readiness gate must report not-all-fulfilled
        // (the trigger that postpones processing instead of failing the gift-card lookup).
        SpfyFulfillmentCache.ClearCache();
        SpfyOrderApiHelper.BuildFulfillmentCacheFromOrderJson(UnifiedOrder(
            '[{"node":{"id":"gid://shopify/LineItem/50379026825261","currentQuantity":1,"isGiftCard":true,"variant":{"price":"100.00"},"unfulfilledQuantity":1,"nonFulfillableQuantity":0}}]', '[]'), SpfyFulfillmentCache);
        Assert.IsFalse(SpfyFulfillmentCache.AllFulfilled(), 'Unfulfilled gift card must report NOT all fulfilled.');
    end;

    [Test]
    procedure GiftCardWithFulfillment_AllFulfilled()
    var
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] Gift-card line fulfilled (SUCCESS) -> readiness gate reports all fulfilled -> proceed.
        SpfyFulfillmentCache.ClearCache();
        SpfyOrderApiHelper.CacheFulfillment(OrderFulfilmentsFixture(), SpfyFulfillmentCache);
        Assert.IsTrue(SpfyFulfillmentCache.AllFulfilled(), 'Fulfilled gift card must report all fulfilled.');
    end;

    [Test]
    procedure CreatesEcomDocumentForSimpleItemOrder()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
        UnitPrice: Decimal;
        Expected: Decimal;
    begin
        // [SCENARIO] A simple Shopify item order (no gift card) builds an Ecom Sales Header + one item line,
        // driven from the order JSON without any HTTP (integration test of the create path).
        ShopifyId := '900000000001';
        UnitPrice := 666;
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);

        // [WHEN] the create path runs from the order JSON
        Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, LibrarySpfyImport.BuildSimpleItemOrderJson(ShopifyId, Sku, UnitPrice), EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] the header is created for this order with one item line at the right unit price
        Assert.AreEqual(ShopifyId, EcomSalesHeader."External No.", 'Ecom header external no. should be the Shopify order id.');
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        Assert.AreEqual(1, EcomSalesLine.Count(), 'Exactly one ecom sales line expected.');
        EcomSalesLine.FindFirst();
        Assert.AreEqual(ItemNo, CopyStr(EcomSalesLine."No.", 1, MaxStrLen(ItemNo)), 'Line item no.');
        Expected := 1;
        Assert.AreEqual(Expected, EcomSalesLine.Quantity, 'Line quantity.');
        Assert.AreEqual(UnitPrice, EcomSalesLine."Unit Price", 'Line unit price.');
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_TokenAndLineIdFromCustomAttributes()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Token and line ID are read from the order and line custom attributes of a storefront payload.
        // [GIVEN] order attributes _npReservationKey, expiresAt and a null-valued attribute listed before reservationToken
        // [GIVEN] ticket line properties _ticket_item_no and _selected_schedule listed before _lineId, no metafields
        ShopifyId := '926380000001';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000001', TicketItemNo,
            '[{"key":"_npReservationKey","value":"662d54ca-83eb-454e-b757-0da93788025c"},{"key":"expiresAt","value":"2026-10-29T15:33:19.287Z"},{"key":"giftNote","value":null},{"key":"reservationToken","value":"D282766FD1F84CB1A9EDF4009EF0318D"}]',
            '[{"key":"_ticket_item_no","value":"' + TicketItemNo + '"},{"key":"_selected_schedule","value":"2026-10-30 10:00"},{"key":"_lineId","value":"69f4a389-aad3-f111-a057-70a8a55deb46"}]',
            '', '');

        // [WHEN] the create path runs from the order JSON
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] the header token is the reservationToken value and the ticket line ID is the _lineId value
        AssertTicketReservation(EcomSalesHeader, 'D282766FD1F84CB1A9EDF4009EF0318D', '69f4a389-aad3-f111-a057-70a8a55deb46');
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_LineIdKeyCasingIgnored()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The line property key is matched without regard to casing.
        // [GIVEN] order attribute reservationToken and a ticket line property named _lineID
        ShopifyId := '926380000002';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000002', TicketItemNo,
            '[{"key":"reservationToken","value":"TOKEN2638A2"}]',
            '[{"key":"_lineID","value":"2638a002-0000-4000-8000-000000000002"}]',
            '', '');

        // [WHEN] the create path runs from the order JSON
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] the ticket line ID is the _lineID value
        AssertTicketReservation(EcomSalesHeader, 'TOKEN2638A2', '2638a002-0000-4000-8000-000000000002');
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_NoOrderAttribute_MetafieldPairUsed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Without the reservationToken order attribute, token and line ID come from the np-ticket metafields.
        // [GIVEN] np-ticket metafields only, no order or line custom attributes
        ShopifyId := '926380000003';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000003', TicketItemNo,
            '', '',
            'TOKEN2638M3', '2638b003-0000-4000-8000-000000000003');

        // [WHEN] the create path runs from the order JSON
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] token and ticket line ID are the metafield values
        AssertTicketReservation(EcomSalesHeader, 'TOKEN2638M3', '2638b003-0000-4000-8000-000000000003');
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_BothSources_CustomAttributesWin()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] When both sources are present, token and line ID both come from the custom attributes.
        // [GIVEN] custom attributes with token T1 and line ID G1, np-ticket metafields with token T2 and line ID G2
        ShopifyId := '926380000004';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000004', TicketItemNo,
            '[{"key":"reservationToken","value":"TOKEN2638A4"}]',
            '[{"key":"_lineId","value":"2638a004-0000-4000-8000-000000000004"}]',
            'TOKEN2638M4', '2638b004-0000-4000-8000-000000000004');

        // [WHEN] the create path runs from the order JSON
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] token is T1 and the ticket line ID is G1
        AssertTicketReservation(EcomSalesHeader, 'TOKEN2638A4', '2638a004-0000-4000-8000-000000000004');
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_AttributeToken_LineWithoutLineId_Errors()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
        MissingLineIdPropertyErr: Label 'No %1 was found in the _lineId property of Shopify line item "%2"', Locked = true;
    begin
        // [SCENARIO] With the reservationToken order attribute, a ticket line without _lineId fails the import even
        // when the metafield map holds an ID for that line.
        // [GIVEN] order attribute reservationToken, ticket line properties without _lineId, metafields with the line GID
        ShopifyId := '926380000005';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000005', TicketItemNo,
            '[{"key":"reservationToken","value":"TOKEN2638A5"}]',
            '[{"key":"_ticket_item_no","value":"' + TicketItemNo + '"},{"key":"_admission_code","value":"ADM2638"}]',
            'TOKEN2638M5', '2638b005-0000-4000-8000-000000000005');

        // [WHEN] the create path runs from the order JSON
        asserterror SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader);

        // [THEN] the import stops on the missing _lineId property
        _Assert.ExpectedError(StrSubstNo(MissingLineIdPropertyErr, EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), 'gid://shopify/LineItem/926381000005'));
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_AttributeToken_InvalidLineId_Errors()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
        InvalidReservationLineIdErr: Label 'The %1 "%2" for Shopify line item "%3" is invalid.', Locked = true;
    begin
        // [SCENARIO] A _lineId value that is not a GUID fails the import.
        // [GIVEN] order attribute reservationToken and a ticket line with _lineId = abc
        ShopifyId := '926380000006';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000006', TicketItemNo,
            '[{"key":"reservationToken","value":"TOKEN2638A6"}]',
            '[{"key":"_lineId","value":"abc"}]',
            '', '');

        // [WHEN] the create path runs from the order JSON
        asserterror SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader);

        // [THEN] the import stops on the invalid line ID
        _Assert.ExpectedError(StrSubstNo(InvalidReservationLineIdErr, EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), 'abc', 'gid://shopify/LineItem/926381000006'));
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_AttributeToken_NullGuidLineId_Errors()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
        InvalidReservationLineIdErr: Label 'The %1 "%2" for Shopify line item "%3" is invalid.', Locked = true;
    begin
        // [SCENARIO] A _lineId value that is the empty GUID fails the import.
        // [GIVEN] order attribute reservationToken and a ticket line with _lineId = 00000000-0000-0000-0000-000000000000
        ShopifyId := '926380000007';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000007', TicketItemNo,
            '[{"key":"reservationToken","value":"TOKEN2638A7"}]',
            '[{"key":"_lineId","value":"00000000-0000-0000-0000-000000000000"}]',
            '', '');

        // [WHEN] the create path runs from the order JSON
        asserterror SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader);

        // [THEN] the import stops on the invalid line ID
        _Assert.ExpectedError(StrSubstNo(InvalidReservationLineIdErr, EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), '00000000-0000-0000-0000-000000000000', 'gid://shopify/LineItem/926381000007'));
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_BlankAttributeToken_MetafieldPairUsed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A reservationToken order attribute holding only whitespace counts as missing.
        // [GIVEN] order attribute reservationToken = two spaces, metafields with token T2 and line ID G2, no _lineId
        ShopifyId := '926380000008';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000008', TicketItemNo,
            '[{"key":"reservationToken","value":"  "}]',
            '',
            'TOKEN2638M8', '2638b008-0000-4000-8000-000000000008');

        // [WHEN] the create path runs from the order JSON
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] token is T2 and the ticket line ID is G2
        AssertTicketReservation(EcomSalesHeader, 'TOKEN2638M8', '2638b008-0000-4000-8000-000000000008');
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_AttributeToken_InvalidMetafieldIgnored()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] With the reservationToken attribute present, the np-ticket metafields are not read, so an invalid metafield line ID does not stop the import.
        // [GIVEN] custom attributes with token T1 and line ID G1, np-ticket metafields with token T2 and line ID not-a-guid
        ShopifyId := '926380000009';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000009', TicketItemNo,
            '[{"key":"reservationToken","value":"TOKEN2638A9"}]',
            '[{"key":"_lineId","value":"2638a009-0000-4000-8000-000000000009"}]',
            'TOKEN2638M9', 'not-a-guid');

        // [WHEN] the create path runs from the order JSON
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] token is T1 and the ticket line ID is G1
        AssertTicketReservation(EcomSalesHeader, 'TOKEN2638A9', '2638a009-0000-4000-8000-000000000009');
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_NoOrderAttribute_InvalidMetafieldLineId_Errors()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        ShopifyId: Text[30];
        InvalidReservationLineIdErr: Label 'The %1 "%2" for Shopify line item "%3" is invalid.', Locked = true;
    begin
        // [SCENARIO] Without the reservationToken order attribute, an invalid metafield line ID fails the import.
        // [GIVEN] np-ticket metafields with token T2 and line ID not-a-guid, no order or line custom attributes
        ShopifyId := '926380000010';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        OrderResponse := BuildTicketOrderJson(
            ShopifyId, '926381000010', TicketItemNo,
            '', '',
            'TOKEN2638M10', 'not-a-guid');

        // [WHEN] the create path runs from the order JSON
        asserterror SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader);

        // [THEN] the import stops on the invalid metafield line ID
        _Assert.ExpectedError(StrSubstNo(InvalidReservationLineIdErr, EcomSalesLine.FieldCaption("Ticket Reservation Line Id"), 'not-a-guid', 'gid://shopify/LineItem/926381000010'));
    end;

    [Test]
    procedure CreateEcomDoc_Ticket_AttributeToken_TwoTicketLinesAndItemLine_EachLineOwnLineId()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        TicketItemNo: Code[20];
        StoreCode: Code[20];
        PlainSku: Code[20];
        PlainItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] In attribute mode each ticket line keeps its own _lineId, and a non-ticket line on the same order imports without one.
        // [GIVEN] two lines of the same ticket item with line IDs G1 and G2, one plain item line, and token T1 as an order attribute
        ShopifyId := '926380000011';
        TicketItemNo := SetupTicketOrder(ShopifyId, LogEntry);
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, PlainSku, PlainItemNo);
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId,
            '[' + LibrarySpfyImport.ItemLineNodeText('926381000011', TicketItemNo, 100, 1, '[]') +
            ',' + LibrarySpfyImport.ItemLineNodeText('926381000012', TicketItemNo, 100, 1, '[]') +
            ',' + LibrarySpfyImport.ItemLineNodeText('926381000013', PlainSku, 50, 1, '[]') + ']', '[]');
        AddCustomAttributes(OrderResponse, 'data.order', '[{"key":"reservationToken","value":"TOKEN2638A11"}]');
        AddCustomAttributes(OrderResponse, 'data.order.lineItems[0].node', '[{"key":"_lineId","value":"2638a011-0000-4000-8000-000000000011"}]');
        AddCustomAttributes(OrderResponse, 'data.order.lineItems[1].node', '[{"key":"_lineId","value":"2638a012-0000-4000-8000-000000000012"}]');

        // [WHEN] the create path runs from the order JSON
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'CreateEcommerceDocumentFromJson should succeed.');

        // [THEN] token is T1, the ticket lines get G1 and G2, and the plain line has no line ID
        _Assert.IsTrue(EcomSalesHeader.Find(), 'Ecom header should exist.');
        _Assert.AreEqual('TOKEN2638A11', EcomSalesHeader."Ticket Reservation Token", 'Ticket Reservation Token.');
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(3, EcomSalesLine.Count(), 'Exactly three ecom sales lines expected.');
        AssertLineReservation(EcomSalesHeader, '926381000011', '2638a011-0000-4000-8000-000000000011', EcomSalesLine.Subtype::Ticket);
        AssertLineReservation(EcomSalesHeader, '926381000012', '2638a012-0000-4000-8000-000000000012', EcomSalesLine.Subtype::Ticket);
        AssertLineReservation(EcomSalesHeader, '926381000013', '', EcomSalesLine.Subtype::Item);
    end;

    local procedure SetupTicketOrder(ShopifyId: Text[30]; var LogEntry: Record "NPR Spfy Event Log Entry"): Code[20]
    var
        TicketItem: Record Item;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibraryInventory: Codeunit "Library - Inventory";
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
    begin
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);
        LibraryInventory.CreateItem(TicketItem);
        LibrarySpfyImport.MakeItemATicketItem(TicketItem."No.");
        exit(TicketItem."No.");
    end;

    local procedure BuildTicketOrderJson(ShopifyId: Text; LineId: Text; Sku: Code[20]; OrderAttributesText: Text; LineAttributesText: Text; MetafieldToken: Text; MetafieldLineId: Text) OrderResponse: JsonToken
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        OrderToken: JsonToken;
        LineToken: JsonToken;
        OrderAttributes: JsonArray;
        LineAttributes: JsonArray;
        ReservationTokenMetafield: JsonObject;
        LineItemsDataMetafield: JsonObject;
        LineItemsData: JsonObject;
        LineItemData: JsonObject;
        LineItemsDataText: Text;
    begin
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(LineId, Sku, 100, 1, '[]') + ']', '[]');
        OrderResponse.SelectToken('data.order', OrderToken);

        if OrderAttributesText <> '' then begin
            OrderAttributes.ReadFrom(OrderAttributesText);
            OrderToken.AsObject().Add('customAttributes', OrderAttributes);
        end;

        if MetafieldToken <> '' then begin
            ReservationTokenMetafield.Add('value', MetafieldToken);
            OrderToken.AsObject().Add('reservationToken', ReservationTokenMetafield);
            LineItemData.Add('lineId', MetafieldLineId);
            LineItemsData.Add('gid://shopify/LineItem/' + LineId, LineItemData);
            LineItemsData.WriteTo(LineItemsDataText);
            LineItemsDataMetafield.Add('value', LineItemsDataText);
            OrderToken.AsObject().Add('lineItemsData', LineItemsDataMetafield);
        end;

        if LineAttributesText <> '' then begin
            LineAttributes.ReadFrom(LineAttributesText);
            OrderResponse.SelectToken('data.order.lineItems[0].node', LineToken);
            LineToken.AsObject().Add('customAttributes', LineAttributes);
        end;
    end;

    local procedure AssertTicketReservation(EcomSalesHeader: Record "NPR Ecom Sales Header"; ExpectedToken: Text; ExpectedLineIdText: Text)
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        ExpectedLineId: Guid;
    begin
        Evaluate(ExpectedLineId, ExpectedLineIdText);
        _Assert.IsTrue(EcomSalesHeader.Find(), 'Ecom header should exist.');
        _Assert.AreEqual(ExpectedToken, EcomSalesHeader."Ticket Reservation Token", 'Ticket Reservation Token.');
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesLine.Count(), 'Exactly one ecom sales line expected.');
        EcomSalesLine.FindFirst();
        _Assert.AreEqual(ExpectedLineId, EcomSalesLine."Ticket Reservation Line Id", 'Ticket Reservation Line Id.');
    end;

    local procedure AddCustomAttributes(OrderResponse: JsonToken; TokenPath: Text; AttributesText: Text)
    var
        Token: JsonToken;
        AttributesArray: JsonArray;
    begin
        AttributesArray.ReadFrom(AttributesText);
        OrderResponse.SelectToken(TokenPath, Token);
        Token.AsObject().Add('customAttributes', AttributesArray);
    end;

    local procedure AssertLineReservation(EcomSalesHeader: Record "NPR Ecom Sales Header"; ShopifyLineId: Text[30]; ExpectedLineIdText: Text; ExpectedSubtype: Enum "NPR Ecom Sales Line Subtype")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        ExpectedLineId: Guid;
    begin
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange("Shopify ID", ShopifyLineId);
        _Assert.IsTrue(EcomSalesLine.FindFirst(), StrSubstNo('Ecom sales line for Shopify line %1 should exist.', ShopifyLineId));
        if ExpectedLineIdText <> '' then
            Evaluate(ExpectedLineId, ExpectedLineIdText)
        else
            Clear(ExpectedLineId);
        _Assert.AreEqual(ExpectedLineId, EcomSalesLine."Ticket Reservation Line Id", StrSubstNo('Ticket Reservation Line Id of Shopify line %1.', ShopifyLineId));
        _Assert.AreEqual(ExpectedSubtype, EcomSalesLine.Subtype, StrSubstNo('Subtype of Shopify line %1.', ShopifyLineId));
    end;

    [Test]
    procedure CreatesEcomDocumentWithLineDiscount()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
        UnitPrice: Decimal;
        Expected: Decimal;
    begin
        // [SCENARIO] An item line with a line discount books the discount and the net line amount.
        ShopifyId := '900000000002';
        UnitPrice := 666;
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);

        Assert.IsTrue(
            SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, LibrarySpfyImport.BuildItemOrderWithDiscountJson(ShopifyId, Sku, UnitPrice, 50), EcomSalesHeader),
            'Create with discount should succeed.');

        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        Assert.IsTrue(EcomSalesLine.FindFirst(), 'Item line expected.');
        Expected := 50;
        Assert.AreEqual(Expected, EcomSalesLine."Line Discount Amount", 'Line discount amount.');
        Expected := 616; // 666 * 1 - 50
        Assert.AreEqual(Expected, EcomSalesLine."Line Amount", 'Net line amount = unit price * qty - discount.');
    end;

    [Test]
    procedure CreatesEcomDocumentWithMultipleLines()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order with two item lines produces two Ecommerce sales lines.
        ShopifyId := '900000000003';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);

        Assert.IsTrue(
            SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, LibrarySpfyImport.BuildMultiLineItemOrderJson(ShopifyId, Sku, 666), EcomSalesHeader),
            'Create with multiple lines should succeed.');

        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        Assert.AreEqual(2, EcomSalesLine.Count(), 'Two ecom sales lines expected.');
    end;

    [Test]
    procedure CreatesEcomDocumentWithShippingFee()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
        Expected: Decimal;
    begin
        // [SCENARIO] A shipping line maps to a shipment fee line on the Ecommerce document.
        ShopifyId := '900000000004';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.SetupShipmentMapping('STD');
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);

        Assert.IsTrue(
            SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, LibrarySpfyImport.BuildItemOrderWithShippingJson(ShopifyId, Sku, 666, 'STD', 15), EcomSalesHeader),
            'Create with shipping fee should succeed.');

        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Type, EcomSalesLine.Type::"Shipment Fee");
        Assert.IsTrue(EcomSalesLine.FindFirst(), 'A shipment fee line is expected.');
        Expected := 15;
        Assert.AreEqual(Expected, EcomSalesLine."Unit Price", 'Shipment fee unit price.');
    end;

    [Test]
    procedure ReplaysOrderDataBlobWithoutFetch()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Assert: Codeunit Assert;
        Response: JsonToken;
        OrderToken: JsonToken;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] With a usable Order Data blob for a non-gift-card order, GetOrderDetails replays it
        // instead of fetching from Shopify. (A real fetch would error here - the test Spfy Store has no URL/token,
        // so the test passing proves the HTTP fetch was skipped.)
        ShopifyId := '900000000005';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, LibrarySpfyImport.BuildReplayableItemOrderJson(ShopifyId, Sku, 666));

        // [WHEN] order details are requested
        SpfyOrderApiHelper.GetOrderDetails(LogEntry, Response);

        // [THEN] the response is the replayed blob (no fetch happened, otherwise it would have errored)
        Assert.IsTrue(Response.SelectToken('data.order', OrderToken), 'Replayed response should contain data.order.');
    end;

    [Test]
    procedure FulfillmentCache_SurvivesSetRunGetRoundTrip()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        SourceCache: Codeunit "NPR Spfy Fulfillment Cache";
        RoundTripCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
        ExpectedQty: Decimal;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] The fulfillment cache is a codeunit holding a temporary record, handed in before the run and read
        // back after it. Every quantity to ship on a closed order comes out of that cache, so if the codeunit-to-
        // codeunit assignment did not carry the record, the caller would read an empty cache and post every order as
        // unfulfilled - silently. Driven through the replay branch, so no Shopify call is made: the fulfillment is in
        // the stored order data and is cached while the run is replaying it.
        ShopifyId := '920000000001';
        OrderLineId := '920000000101';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, ReplayableOrderWithFulfillmentJson(ShopifyId, OrderLineId, Sku, 666));
        SpfyOrderApiHelper.SetFulfillmentCache(SourceCache);

        // [GIVEN] the cache handed in is empty, so anything read back can only have been put there during the run.
        // (The replay rebuilds the cache from the stored order data, which is why this is the honest control here -
        // a pre-filled cache would be cleared, not carried through.)
        Assert.IsFalse(SourceCache.GetLineFromCache(OrderLineId, TempSpfyFulfillmentBuffer), 'The cache handed in must start empty.');
        Commit(); // the return value of Codeunit.Run is read, which the platform only allows outside a write transaction

        // [WHEN] the order details are produced and the cache is read back out
        Assert.IsTrue(SpfyOrderApiHelper.Run(LogEntry), 'Replaying the stored order data should succeed without any Shopify call.');
        SpfyOrderApiHelper.GetFulfillmentCache(RoundTripCache);

        // [THEN] the fulfillment the run cached is in the cache the caller reads
        Assert.IsTrue(RoundTripCache.GetLineFromCache(OrderLineId, TempSpfyFulfillmentBuffer), 'The fulfilled line must survive the Set/Run/Get round trip.');
        ExpectedQty := 1;
        Assert.AreEqual(ExpectedQty, TempSpfyFulfillmentBuffer."Fulfilled Quantity", 'The fulfilled quantity must survive the round trip.');
        Assert.AreNotEqual(0DT, TempSpfyFulfillmentBuffer."Created At", 'The fulfillment creation time must survive the round trip.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    /// <summary>Stored order data the replay path accepts - one SUCCESS AUTHORIZATION transaction and no gift card -
    /// that also carries a SUCCESS fulfillment for the given order line, so the fulfillment cache is filled from the
    /// blob instead of from Shopify.</summary>
    local procedure ReplayableOrderWithFulfillmentJson(ShopifyId: Text; OrderLineId: Text[30]; Sku: Code[20]; UnitPrice: Decimal) OrderResponse: JsonToken
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        Builder: TextBuilder;
        Amount: Text;
    begin
        Amount := Format(UnitPrice, 0, 9);
        Builder.Append('{"data":{"order":{');
        Builder.Append('"id":"gid://shopify/Order/' + ShopifyId + '",');
        Builder.Append('"name":"#' + ShopifyId + '",');
        Builder.Append('"number":1001,"taxesIncluded":false,');
        Builder.Append('"customer":{"firstName":"Test","lastName":"Buyer","defaultAddress":{"phone":null}},');
        Builder.Append('"lineItems":[' + LibrarySpfyImport.ItemLineNodeText(OrderLineId, Sku, UnitPrice, 1, '[]') + '],');
        Builder.Append('"fulfillments":[{"id":"gid://shopify/Fulfillment/1","status":"SUCCESS","displayStatus":"FULFILLED",');
        Builder.Append('"createdAt":"2026-06-23T11:58:31Z","updatedAt":"2026-06-23T11:58:32Z",');
        Builder.Append('"orderId":"gid://shopify/Order/' + ShopifyId + '","email":"buyer@test.com",');
        Builder.Append('"fulfillmentLineItems":[{"cursor":"a","node":{"id":"gid://shopify/FulfillmentLineItem/1","quantity":1,');
        Builder.Append('"lineItem":{"id":"gid://shopify/LineItem/' + OrderLineId + '","currentQuantity":1,"variant":{"price":"' + Amount + '"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0,"isGiftCard":false,"originalUnitPriceSet":{"presentmentMoney":{"amount":"' + Amount + '"}}}}}]}],');
        Builder.Append('"shippingLines":[],');
        Builder.Append('"transactions":[{"id":"gid://shopify/OrderTransaction/1","kind":"AUTHORIZATION","status":"SUCCESS",');
        Builder.Append('"amountSet":{"presentmentMoney":{"amount":"' + Amount + '","currencyCode":"USD"},"shopMoney":{"amount":"' + Amount + '","currencyCode":"USD"}}}]');
        Builder.Append('}}}');
        OrderResponse := ParseJson(Builder.ToText());
    end;

    [Test]
    procedure UpdatesExistingSalesLineFromFulfillment()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
        Expected: Decimal;
    begin
        // [SCENARIO] Update path: an existing Sales Line (qty 1) is updated to the fulfilled quantity (2)
        // coming from Shopify - exercised directly from the order JSON (no HTTP fetch).
        ShopifyId := '900000000006';
        OrderLineId := '700000000001';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 666, SalesHeader, SalesLine);

        // [WHEN] the update path applies a fulfillment of qty 2 for that line
        // The SKU is the item the sales order fixture created, not the shared one from SetupSimpleItemOrder: the line
        // has to resolve back to the item on the sales line, or the update is applied to something another test left
        // in the database.
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, LibrarySpfyImport.BuildUpdateOrderJson(ShopifyId, OrderLineId, SalesLine."No.", 666, 2), LogEntry);

        // [THEN] the existing sales line quantity is updated to the fulfilled quantity
        SalesLine.Find();
        Expected := 2;
        Assert.AreEqual(Expected, SalesLine.Quantity, 'Sales line quantity should be updated to the fulfilled quantity.');
    end;

    [Test]
    procedure CancelledFirstImport_DoesNotCreateOrPost()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order first seen as Cancelled (no prior Open/Closed entry) creates and posts no document, and
        // its entry ends as Processed with a note that there was nothing to process: nothing was ever created for
        // the order, so there is nothing to delete and nothing for anyone to act on. This also pins the
        // Closed/Cancelled separation that the first-import-Closed posting fix relies on (Closed requires
        // cancelledAt = 0D, so a cancelled order must never flow into CreateAndProcess + posting).
        ShopifyId := '900000000007';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);
        LogEntry."Document Status" := LogEntry."Document Status"::Cancelled;
        LogEntry.Modify();
        Commit(); // ProcessEcommerceDocument reads the result of Codeunit.Run, which requires the setup writes to be committed first (in production the entry is an already-committed row picked up by the job queue).

        // [WHEN] the cancelled first-import entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntry(LogEntry);

        // [THEN] no Ecommerce document was created for this order
        EcomSalesHeader.SetRange("External No.", ShopifyId);
        Assert.IsTrue(EcomSalesHeader.IsEmpty(), 'A cancelled first-import order must not create an Ecommerce document.');

        // [THEN] the entry is Processed and says why nothing was done
        LogEntry.Find();
        Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'A cancelled first-import entry has nothing to do and must end as Processed.');
        Assert.AreNotEqual('', LogEntry."Last Error Message", 'The entry must say why nothing was processed.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    [Test]
    procedure ResolveTopUpVoucher_MatchesExistingGiftCardEntryId()
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        ResolvedVoucher: Record "NPR NpRv Voucher";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        GiftCardId: Text[30];
    begin
        // [SCENARIO] Top-up parity with legacy SetRetailVoucher: a Shopify gift-card Entry ID that already
        // maps to a BC voucher must resolve to that voucher (a reload/top-up), so a recurring gift-card id
        // does not mint a duplicate voucher. A fresh id (standard Shopify) must NOT resolve -> new voucher.
        GiftCardId := 'GC-TOPUP-0001';

        // [GIVEN] an existing voucher carrying that gift-card Entry ID
        NpRvVoucher.Init();
        NpRvVoucher."No." := 'SPFYTOPUPVCH1';
        NpRvVoucher.Insert(); // no OnInsert trigger: isolated unit test of the Entry-ID -> voucher lookup only
        SpfyAssignedIDMgt.AssignShopifyID(NpRvVoucher.RecordId(), "NPR Spfy ID Type"::"Entry ID", GiftCardId, false);

        // [THEN] the same gift-card id resolves to that voucher (top-up)
        Assert.IsTrue(SpfyEcomSalesDocImport.ResolveTopUpVoucher(GiftCardId, ResolvedVoucher), 'A known gift-card Entry ID must resolve to a top-up.');
        Assert.AreEqual(NpRvVoucher."No.", ResolvedVoucher."No.", 'Top-up must reuse the voucher already carrying the Entry ID.');

        // [THEN] an unknown gift-card id does not resolve (a fresh id -> new voucher)
        Assert.IsFalse(SpfyEcomSalesDocImport.ResolveTopUpVoucher('GC-UNKNOWN-9999', ResolvedVoucher), 'An unknown gift-card id must not resolve to a top-up.');

        // [THEN] a blank gift-card id does not resolve
        Assert.IsFalse(SpfyEcomSalesDocImport.ResolveTopUpVoucher('', ResolvedVoucher), 'A blank gift-card id must not resolve to a top-up.');
    end;

    local procedure UnifiedOrder(LineItemsArrText: Text; FulfilmentsArrText: Text) OrderResponse: JsonToken
    var
        Root: JsonObject;
        DataObj: JsonObject;
        OrderObj: JsonObject;
    begin
        OrderObj.Add('lineItems', ParseJson(LineItemsArrText).AsArray());
        OrderObj.Add('fulfillments', ParseJson(FulfilmentsArrText).AsArray());
        DataObj.Add('order', OrderObj);
        Root.Add('data', DataObj);
        OrderResponse := Root.AsToken();
    end;

    local procedure ParseJson(JsonText: Text): JsonToken
    var
        Token: JsonToken;
        InvalidJsonErr: Label 'Test fixture JSON is not valid: %1', Locked = true;
    begin
        if not Token.ReadFrom(JsonText) then
            Error(InvalidJsonErr, JsonText);
        exit(Token);
    end;

    [Test]
    procedure CancelledFulfillmentIgnored_GiftCardUsesCreatedAt()
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
        ExpectedQty: Decimal;
    begin
        // [SCENARIO] Real order 18742205677613: item-fulfillment (SUCCESS), gift-card-fulfillment
        // (SUCCESS), and a CANCELLED item-fulfillment for the same item line. The cancelled one must
        // be ignored, and the gift card must carry its fulfillment createdAt as the search bound.
        SpfyFulfillmentCache.ClearCache();

        // [WHEN] all three fulfillments are cached
        Assert.IsTrue(SpfyOrderApiHelper.CacheFulfillment(OrderFulfilmentsFixture(), SpfyFulfillmentCache), 'Caching the fulfillments failed.');

        // [THEN] the gift-card line is cached with createdAt (< updatedAt) as the search bound
        Assert.IsTrue(SpfyFulfillmentCache.GetLineFromCache('50379026825261', TempSpfyFulfillmentBuffer), 'Gift card line was not cached.');
        Assert.IsTrue(TempSpfyFulfillmentBuffer."Gift Card", 'Line should be flagged as a gift card.');
        Assert.IsTrue(TempSpfyFulfillmentBuffer."Created At" < TempSpfyFulfillmentBuffer."Updated At", 'Gift card search bound must be createdAt (earlier than updatedAt).');
        ExpectedQty := 1;
        Assert.AreEqual(ExpectedQty, TempSpfyFulfillmentBuffer."Fulfilled Quantity", 'Gift card fulfilled quantity.');

        // [THEN] the item line counts only the SUCCESS fulfillment - the CANCELLED one is ignored (qty 1, not 2)
        Assert.IsTrue(SpfyFulfillmentCache.GetLineFromCache('50379026858029', TempSpfyFulfillmentBuffer), 'Item line was not cached.');
        ExpectedQty := 1;
        Assert.AreEqual(ExpectedQty, TempSpfyFulfillmentBuffer."Fulfilled Quantity", 'Cancelled fulfillment must not be counted (expected qty 1).');
    end;

    local procedure OrderFulfilmentsFixture() Fulfilments: JsonArray
    var
        Json: JsonToken;
        Builder: TextBuilder;
        InvalidFixtureErr: Label 'Test fixture JSON is not valid.', Locked = true;
    begin
        // Three fulfillments for order 18742205677613 (AddFulfilmentInfo shape), from the real Shopify response.
        Builder.Append('[');
        // 1) item fulfillment - SUCCESS (the re-fulfilled snowboard)
        Builder.Append('{"id":"gid://shopify/Fulfillment/7101523656749","status":"SUCCESS","displayStatus":"FULFILLED",');
        Builder.Append('"createdAt":"2026-06-23T11:59:30Z","updatedAt":"2026-06-23T11:59:30Z",');
        Builder.Append('"orderId":"gid://shopify/Order/18742205677613","email":"mmilekdub@gmail.com",');
        Builder.Append('"fulfillmentLineItems":[{"cursor":"a","node":{"id":"gid://shopify/FulfillmentLineItem/1","quantity":1,');
        Builder.Append('"lineItem":{"id":"gid://shopify/LineItem/50379026858029","currentQuantity":1,"variant":{"price":"666.00"},"unfulfilledQuantity":0,"nonFulfillableQuantity":1,"isGiftCard":false,"originalUnitPriceSet":{"presentmentMoney":{"amount":"666.0"}}}}}]},');
        // 2) gift-card fulfillment - SUCCESS (createdAt 11:58:31 < updatedAt 11:58:32)
        Builder.Append('{"id":"gid://shopify/Fulfillment/7101523001389","status":"SUCCESS","displayStatus":"FULFILLED",');
        Builder.Append('"createdAt":"2026-06-23T11:58:31Z","updatedAt":"2026-06-23T11:58:32Z",');
        Builder.Append('"orderId":"gid://shopify/Order/18742205677613","email":"mmilekdub@gmail.com",');
        Builder.Append('"fulfillmentLineItems":[{"cursor":"b","node":{"id":"gid://shopify/FulfillmentLineItem/2","quantity":1,');
        Builder.Append('"lineItem":{"id":"gid://shopify/LineItem/50379026825261","currentQuantity":1,"variant":{"price":"100.00"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0,"isGiftCard":true,"originalUnitPriceSet":{"presentmentMoney":{"amount":"100.0"}}}}}]},');
        // 3) item fulfillment - CANCELLED (same item line; must be ignored)
        Builder.Append('{"id":"gid://shopify/Fulfillment/7101522837549","status":"CANCELLED","displayStatus":"CANCELED",');
        Builder.Append('"createdAt":"2026-06-23T11:58:09Z","updatedAt":"2026-06-23T11:58:55Z",');
        Builder.Append('"orderId":"gid://shopify/Order/18742205677613","email":"mmilekdub@gmail.com",');
        Builder.Append('"fulfillmentLineItems":[{"cursor":"c","node":{"id":"gid://shopify/FulfillmentLineItem/3","quantity":1,');
        Builder.Append('"lineItem":{"id":"gid://shopify/LineItem/50379026858029","currentQuantity":1,"variant":{"price":"666.00"},"unfulfilledQuantity":0,"nonFulfillableQuantity":1,"isGiftCard":false,"originalUnitPriceSet":{"presentmentMoney":{"amount":"666.0"}}}}}]}');
        Builder.Append(']');

        if not Json.ReadFrom(Builder.ToText()) then
            Error(InvalidFixtureErr);
        Fulfilments := Json.AsArray();
    end;

    local procedure GiftCardFulfilmentFixture(): JsonArray
    var
        Json: JsonToken;
        Builder: TextBuilder;
        InvalidFixtureErr: Label 'Test fixture JSON is not valid.', Locked = true;
    begin
        // Shape matches the per-fulfillment objects produced by SpfyOrderApiHelper.AddFulfilmentInfo,
        // built from the real Shopify GetFulfilments response for order 18742205677613 (gift card line).
        Builder.Append('[{');
        Builder.Append('"id":"gid://shopify/Fulfillment/7101523001389",');
        Builder.Append('"status":"SUCCESS",');
        Builder.Append('"displayStatus":"FULFILLED",');
        Builder.Append('"createdAt":"2026-06-23T11:58:31Z",');
        Builder.Append('"updatedAt":"2026-06-23T11:58:32Z",');
        Builder.Append('"orderId":"gid://shopify/Order/18742205677613",');
        Builder.Append('"email":"mmilekdub@gmail.com",');
        Builder.Append('"fulfillmentLineItems":[{"cursor":"x","node":{');
        Builder.Append('"id":"gid://shopify/FulfillmentLineItem/18243344465965",');
        Builder.Append('"quantity":1,');
        Builder.Append('"lineItem":{');
        Builder.Append('"id":"gid://shopify/LineItem/50379026825261",');
        Builder.Append('"currentQuantity":1,');
        Builder.Append('"variant":{"price":"100.00"},');
        Builder.Append('"unfulfilledQuantity":0,');
        Builder.Append('"nonFulfillableQuantity":0,');
        Builder.Append('"isGiftCard":true,');
        Builder.Append('"originalUnitPriceSet":{"presentmentMoney":{"amount":"100.0"}}');
        Builder.Append('}}}]');
        Builder.Append('}]');

        if not Json.ReadFrom(Builder.ToText()) then
            Error(InvalidFixtureErr);
        exit(Json.AsArray());
    end;

    // [Feature] Shopify order import - event log entry processing state
    // The "does a BC sales document already exist" predicate, the reopen-an-already-processed-entry path,
    // the stored order data discard paths (per entry and per import marker rollback) and the sibling wait.
    [Test]
    procedure OpenEntry_UnpostedSalesOrderExists_NotHandled()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] After Md1, an Open entry with only an unposted sales order is no longer short-circuited to
        // Processed. It must fall through into the Ecommerce flow, which surfaces
        // "not created by the Ecommerce flow" instead of silently marking the entry Processed.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000001';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::Order, 'SPFYLOG-O01', ShopifyId);

        // [WHEN] the entry is checked for an already handled document
        // [THEN] the predicate reports "not handled" so the caller keeps the entry in its import job
        Assert.IsFalse(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'Open entry with only an unposted sales order must not be treated as already handled after Md1.');

        // [THEN] the entry is not silently closed off as Processed
        LogEntry.Find();
        Assert.AreNotEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must not be marked Processed.');
    end;

    [Test]
    procedure OpenEntry_PostedInvoiceOnly_MarkedProcessed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Either kind of document completes an Open entry - a posted invoice is enough on its own.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000002';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertPostedSalesInvoiceWithShopifyId('SPFYLOG-I02', ShopifyId);

        Assert.IsTrue(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'An Open entry with a posted invoice must be treated as already handled.');
        LogEntry.Find();
        Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'Processing Status.');
    end;

    [Test]
    procedure ClosedEntry_UnpostedSalesOrderOnly_NotHandled()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A Closed entry has to post, so an unposted sales order does NOT complete it. It must fall
        // through to the posting path instead of being silently marked Processed.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000003';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::Order, 'SPFYLOG-O03', ShopifyId);

        Assert.IsFalse(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'A Closed entry with an unposted sales order must not be treated as already handled.');
        LogEntry.Find();
        Assert.AreNotEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must not be marked Processed.');
    end;

    [Test]
    procedure ClosedEntry_PostedInvoiceExists_MarkedProcessed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Only a posted document completes a Closed entry - once the operator posts, the next
        // Process Document run closes the entry.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000004';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.InsertPostedSalesInvoiceWithShopifyId('SPFYLOG-I04', ShopifyId);

        Assert.IsTrue(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'A Closed entry with a posted invoice must be treated as already handled.');
        LogEntry.Find();
        Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'Processing Status.');
    end;

    [Test]
    procedure ClosedEntry_PostedInvoiceAndUnpostedOrder_NotHandled()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A Closed entry with BOTH a posted invoice AND a still-unposted sales order carrying the same
        // Shopify id must not be treated as already handled. The Closed branch is 'PostedExists and not
        // UnpostedExists' - a partially-posted state means there is still open work (typically a return or a second
        // document generated by the same import), so the entry must fall through to the posting path rather than be
        // silently marked Processed.

        // [GIVEN] a Closed Open-Order-Import log entry with both a Posted Sales Invoice and an unposted Sales Header
        // carrying the same Shopify id
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000010';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.InsertPostedSalesInvoiceWithShopifyId('SPFYLOG-I10', ShopifyId);
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::Order, 'SPFYLOG-O10', ShopifyId);

        // [WHEN] the entry is checked for an already handled document
        // [THEN] the predicate reports "not handled" - the partially-posted state keeps the entry in its import job
        Assert.IsFalse(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'A Closed entry with a posted invoice AND an unposted sales order must not be treated as already handled.');

        // [THEN] the entry is not silently closed off as Processed
        LogEntry.Find();
        Assert.AreNotEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must not be marked Processed while an unposted document still exists.');
    end;

    [Test]
    procedure Entry_NoSalesDocumentAtAll_NotHandled()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Nothing exists yet -> the entry keeps its normal import job.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000005';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());

        Assert.IsFalse(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'Without any sales document there is nothing already handled.');
        LogEntry.Find();
        Assert.AreNotEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must not be marked Processed.');
    end;

    [Test]
    procedure CancelledEntry_PostedInvoiceExists_NotHandled()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The predicate only decides for Open and Closed; Cancelled keeps its existing behaviour and
        // is never short-circuited to Processed by an existing document.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000006';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Cancelled, CurrentDateTime());
        LibrarySpfyImport.InsertPostedSalesInvoiceWithShopifyId('SPFYLOG-I06', ShopifyId);

        Assert.IsFalse(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'A Cancelled entry must keep its existing behaviour.');
    end;

    [Test]
    procedure OpenEntry_EcommerceDocumentStillExists_NotHandled()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An Ecommerce document still around means the regular create/update paths own this entry,
        // even when a sales document with the Shopify id already exists.
        ShopifyId := '910000000007';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, LibrarySpfyImport.BuildSimpleItemOrderJson(ShopifyId, Sku, 666), EcomSalesHeader), 'Ecommerce document setup failed.');
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::Order, 'SPFYLOG-O07', ShopifyId);

        Assert.IsFalse(SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(LogEntry), 'An entry that still has an Ecommerce document must be left to the regular paths.');
    end;

    [Test]
    procedure OpenEntry_SalesDocumentOfAnotherStore_NotHandled()
    var
        OtherStoreEntry: Record "NPR Spfy Event Log Entry";
        OwnStoreEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        OtherStoreCode: Code[20];
        OtherStoreShopifyId: Text[30];
        OwnStoreShopifyId: Text[30];
    begin
        // [SCENARIO] Shopify order ids are unique per store, not across stores - the event log itself dedupes on
        // (Store Code, Shopify ID), so the codebase does not assume global uniqueness. A document belonging to another
        // store must therefore not complete this store's entry: that would mark the entry Processed with nothing
        // imported - no document, no capture, no virtual items - and leave the operator a green row.
        // The own-store control below asserts that after Md1 an Open entry with only an unposted sales order is
        // no longer short-circuited to Processed either - the flow must instead surface
        // "not created by the Ecommerce flow" (covered by OpenEntry_UnpostedSalesOrderExists_NotHandled).
        StoreCode := 'SPFYSTOA';
        OtherStoreCode := 'SPFYSTOB';
        OtherStoreShopifyId := '910000000021';
        OwnStoreShopifyId := '910000000022';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.CreateStore(OtherStoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(OtherStoreEntry, StoreCode, OtherStoreShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::Order, 'SPFYSTO-B21', OtherStoreShopifyId, OtherStoreCode);

        // [WHEN] the entry of one store is checked against a document stamped for the other store
        // [THEN] the document is not accepted
        Assert.IsFalse(
            SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(OtherStoreEntry),
            'A sales document belonging to another Shopify store must not complete this store''s entry.');
        OtherStoreEntry.Find();
        Assert.AreNotEqual(OtherStoreEntry."Processing Status"::Processed, OtherStoreEntry."Processing Status", 'The entry must keep its import job.');

        // [GIVEN + THEN] the control: the very same shape, stamped for the entry's own store. After Md1 an
        // unposted-only own-store document no longer short-circuits the entry to Processed either - the flow
        // must fall through to the Ecommerce path. Without this control the "other store" assertion would also
        // pass if the store-scoped lookup stopped finding any document at all, so we still exercise it here
        // but pin the Md1 semantics ("not handled") instead of the pre-Md1 semantics ("handled").
        LibrarySpfyImport.InsertOrderLogEntry(OwnStoreEntry, StoreCode, OwnStoreShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::Order, 'SPFYSTO-A22', OwnStoreShopifyId, StoreCode);
        Assert.IsFalse(
            SpfyEventLogDocProcessr.MarkProcessedIfDocumentAlreadyExists(OwnStoreEntry),
            'Same-store unposted-only sales order must not short-circuit after Md1 - the flow should surface ''not created by the Ecommerce flow'' instead.');
    end;

    [Test]
    procedure SalesDocumentLookupIgnoresDocumentType()
    var
        SalesHeader: Record "Sales Header";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The assigned id is looked up per table, not per document type: the lookup filters the assigned
        // ids of "Sales Header" on the Shopify order id alone, so a return order carrying that id is returned to a
        // caller asking on behalf of an Order entry. Whether the flow should then refuse it is a decision of the
        // caller and is not asserted here - nothing in SalesOrderExists/FindSalesOrder compares the document type
        // (or reads the store code), so an assertion about that comparison would only restate a mapping helper.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000008';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::"Return Order", 'SPFYLOG-R08', ShopifyId);

        // [THEN] the lookup returns the return order even though we asked on behalf of an Order entry
        Assert.IsTrue(OrderMgt.FindSalesOrder(StoreCode, ShopifyId, SalesHeader), 'The assigned id must resolve the sales document regardless of its document type.');
        Assert.AreEqual(SalesHeader."Document Type"::"Return Order", SalesHeader."Document Type", 'The resolved document is the return order.');
    end;

    [Test]
    procedure ProcessedEntryWithoutAnyDocument_IsReopenedAndReprocessed()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
        ExpectedRetryCount: Integer;
    begin
        // [SCENARIO] A Processed entry that has neither an Ecommerce document nor a sales document left is reset
        // to a state indistinguishable from never-processed and imported again. The reset is observable through
        // the retry count: the reopened entry starts counting from zero, so a failing reattempt lands on 1 and
        // not on 8, and the job queue keeps picking the entry up.
        ShopifyId := '910000000009';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        // No stored order data, so the reattempt has to go to Shopify - which fails, because the test store has
        // no URL or token. That failure is what makes the reset visible in the retry count.
        LibrarySpfyImport.SetProcessingState(LogEntry, LogEntry."Processing Status"::Processed, 7);
        LogEntry.SetRecFilter();
        Commit(); // Processing traps errors via Codeunit.Run, which requires the setup writes to be committed first (in production the entry is an already-committed row picked up by the job queue).

        // [WHEN] the entry is processed again
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] it was reopened (retry count restarted from zero) and the import was actually attempted
        UpdatedEntry.Get(LogEntry."Entry No.");
        ExpectedRetryCount := 1;
        Assert.AreEqual(ExpectedRetryCount, UpdatedEntry."Process Retry Count", 'The reopened entry must start counting retries from zero again.');
        Assert.AreNotEqual(UpdatedEntry."Processing Status"::Processed, UpdatedEntry."Processing Status", 'The entry must no longer be Processed after a failed reattempt.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    [Test]
    procedure ProcessedEntryWithSalesDocument_IsNotReopened()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        ExpectedRetryCount: Integer;
    begin
        // [SCENARIO] A Processed entry whose sales document is still there is skipped - reprocessing it would
        // duplicate the document.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000010';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetProcessingStateWithOrderData(LogEntry, LogEntry."Processing Status"::Processed, 7);
        LibrarySpfyImport.InsertSalesHeaderWithShopifyId("Sales Document Type"::Order, 'SPFYLOG-O10', ShopifyId);
        LogEntry.SetRecFilter();

        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        UpdatedEntry.Get(LogEntry."Entry No.");
        Assert.AreEqual(UpdatedEntry."Processing Status"::Processed, UpdatedEntry."Processing Status", 'The entry must stay Processed.');
        ExpectedRetryCount := 7;
        Assert.AreEqual(ExpectedRetryCount, UpdatedEntry."Process Retry Count", 'A skipped entry must be left completely untouched.');
    end;

    [Test]
    procedure ProcessedEntryWithEcommerceDocument_IsNotReopened()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
        ExpectedRetryCount: Integer;
    begin
        // [SCENARIO] A Processed entry whose Ecommerce document is still there is skipped as well.
        ShopifyId := '910000000011';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, LibrarySpfyImport.BuildSimpleItemOrderJson(ShopifyId, Sku, 666), EcomSalesHeader), 'Ecommerce document setup failed.');
        LogEntry.Find();
        LibrarySpfyImport.SetProcessingStateWithOrderData(LogEntry, LogEntry."Processing Status"::Processed, 7);
        LogEntry.SetRecFilter();

        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        UpdatedEntry.Get(LogEntry."Entry No.");
        Assert.AreEqual(UpdatedEntry."Processing Status"::Processed, UpdatedEntry."Processing Status", 'The entry must stay Processed.');
        ExpectedRetryCount := 7;
        Assert.AreEqual(ExpectedRetryCount, UpdatedEntry."Process Retry Count", 'A skipped entry must be left completely untouched.');
    end;

    [Test]
    procedure ProcessedCancelledEntry_IsNotReopened()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        ExpectedRetryCount: Integer;
    begin
        // [SCENARIO] Only Open and Closed entries are reopened; a Processed Cancelled entry is left alone even
        // though it has no documents at all.
        StoreCode := 'SPFYLOGST';
        ShopifyId := '910000000012';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Cancelled, CurrentDateTime());
        LibrarySpfyImport.SetProcessingStateWithOrderData(LogEntry, LogEntry."Processing Status"::Processed, 7);
        LogEntry.SetRecFilter();

        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        UpdatedEntry.Get(LogEntry."Entry No.");
        Assert.AreEqual(UpdatedEntry."Processing Status"::Processed, UpdatedEntry."Processing Status", 'A Cancelled entry must stay Processed.');
        ExpectedRetryCount := 7;
        Assert.AreEqual(ExpectedRetryCount, UpdatedEntry."Process Retry Count", 'A skipped entry must be left completely untouched.');
    end;

    [Test]
    procedure Marker_NotMovedWhenNothingWasListed()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        Assert: Codeunit Assert;
        AreaEnabled: Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean];
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        MarkerBefore: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] The whole point of the poller's contract: a cycle that could not list what Shopify has must
        // leave the watermark where it was. Moving it would skip every order in the window that was never examined,
        // silently and permanently - nothing downstream can recover a document that never reached the event log.
        StoreCode := 'SPFYMRK1';
        MarkerBefore := CreateDateTime(DMY2Date(1, 6, 2026), 120000T);
        LibrarySpfyImport.CreateStore(StoreCode); // no Shopify URL and no token, so listing the orders fails
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(MarkerBefore);
        AreaEnabled.Set("NPR SpfyEventLogDocType"::Order, true);
        AreaEnabled.Set("NPR SpfyEventLogDocType"::"Return Order", false);
        StoresDict.Add(StoreCode, AreaEnabled);

        // [WHEN] a poll cycle runs and the list request fails
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] the marker is untouched
        Assert.AreEqual(MarkerBefore, LastOrdersImportedAt(StoreCode), 'A cycle that failed to list must leave the marker where it was.');
    end;

    [Test]
    procedure Marker_SessionMaxAdvancedAndNothingStopped_IsWritten()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        Assert: Codeunit Assert;
        MarkerBefore: DateTime;
        SessionMax: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] The control for the two tests below. A cycle that listed something and hit no failure must move the
        // marker - otherwise "the marker did not move" proves nothing anywhere else, which is exactly the hole the
        // failed-poll test above leaves: there the session max never advanced, so TryUpdateMarker returns on its
        // "nothing new" guard and the marker-stop logic is never reached at all.
        StoreCode := 'SPFYMRK2';
        MarkerBefore := CreateDateTime(DMY2Date(1, 6, 2026), 120000T);
        SessionMax := MarkerBefore + 60000;
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(MarkerBefore);
        SpfyStore.Get(StoreCode);

        // [WHEN] a cycle advances the session max and finishes without stopping the marker
        SpfyOrderImportJQ.SetMarkers(SpfyStore, "NPR SpfyEventLogDocType"::Order);
        SpfyOrderImportJQ.UpdateSessionMax(StoreCode, "NPR SpfyEventLogDocType"::Order, SessionMax);
        SpfyOrderImportJQ.TryUpdateMarker(SpfyStore, "NPR SpfyEventLogDocType"::Order);

        // [THEN] the marker moves to what the cycle examined
        Assert.AreEqual(SessionMax, LastOrdersImportedAt(StoreCode), 'A clean cycle must move the marker up to the newest order it examined.');
    end;

    [Test]
    procedure Marker_StoppedAfterSessionMaxAdvanced_IsNotWritten()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        Assert: Codeunit Assert;
        MarkerBefore: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] The marker-stop contract, on the only state where it can matter: the session max already advanced,
        // so the "nothing new" guard would let the write through, and only the stop keeps it out. Every failure routes
        // through LogError, which stops the marker for the whole cycle - because something in the window was not
        // examined to the end, and moving the marker past it would drop those orders silently and permanently.
        StoreCode := 'SPFYMRK3';
        MarkerBefore := CreateDateTime(DMY2Date(1, 6, 2026), 120000T);
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(MarkerBefore);
        SpfyStore.Get(StoreCode);

        // [WHEN] the session max advanced but something in the cycle failed
        SpfyOrderImportJQ.SetMarkers(SpfyStore, "NPR SpfyEventLogDocType"::Order);
        SpfyOrderImportJQ.UpdateSessionMax(StoreCode, "NPR SpfyEventLogDocType"::Order, MarkerBefore + 60000);
        SpfyOrderImportJQ.StopMarker(StoreCode, "NPR SpfyEventLogDocType"::Order);
        SpfyOrderImportJQ.TryUpdateMarker(SpfyStore, "NPR SpfyEventLogDocType"::Order);

        // [THEN] the marker stays where it was, so the window is polled again
        Assert.AreEqual(MarkerBefore, LastOrdersImportedAt(StoreCode), 'A stopped marker must not be written, even when the session max advanced.');
    end;

    [Test]
    procedure Marker_LogErrorFiredWithAdvancedSessionMax_MarkerNotWritten()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        Assert: Codeunit Assert;
        AreaEnabled: Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean];
        StoresDict: Dictionary of [Code[20], Dictionary of [Enum "NPR SpfyEventLogDocType", Boolean]];
        MarkerBefore: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] End-to-end wiring behind Marker_StoppedAfterSessionMaxAdvanced_IsNotWritten: a real cycle whose
        // session max has already moved and whose list request then fails must not write the marker. The stop can only
        // reach TryUpdateMarker if LogError calls StopMarker; deleting that call from LogError must fail this test.
        StoreCode := 'SPFYMRK4';
        MarkerBefore := CreateDateTime(DMY2Date(1, 6, 2026), 120000T);

        // [GIVEN] a store whose marker is set and whose session max is seeded above the marker on the JQ instance
        //         that will run the cycle; the store has no URL or token so listing the orders will fail
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(MarkerBefore);
        SpfyStore.Get(StoreCode);
        SpfyOrderImportJQ.SetMarkers(SpfyStore, "NPR SpfyEventLogDocType"::Order);
        SpfyOrderImportJQ.UpdateSessionMax(StoreCode, "NPR SpfyEventLogDocType"::Order, MarkerBefore + 60 * 60000);
        AreaEnabled.Set("NPR SpfyEventLogDocType"::Order, true);
        AreaEnabled.Set("NPR SpfyEventLogDocType"::"Return Order", false);
        StoresDict.Add(StoreCode, AreaEnabled);

        // [WHEN] the cycle runs and the list request fails, so LogError fires on the same JQ instance
        SpfyOrderImportJQ.Process(StoresDict);

        // [THEN] the marker stays where it was: LogError must have called StopMarker, and the following TryUpdateMarker
        //       must have honoured it even though the seeded session max would otherwise have let the write through
        Assert.AreEqual(MarkerBefore, LastOrdersImportedAt(StoreCode), 'LogError must call StopMarker, so TryUpdateMarker must not write the marker even though session max advanced.');
    end;

    [Test]
    procedure Marker_RolledBackMidCycle_IsNotOverwrittenWithTheStaleMax()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        Assert: Codeunit Assert;
        MarkerBefore: DateTime;
        RewoundMarker: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] An operator rewinding the marker while a cycle is running must win. The cycle is holding a session
        // max from before the rewind, and writing it would undo the rewind and skip exactly the period the operator
        // asked to re-read.
        StoreCode := 'SPFYMRK4';
        MarkerBefore := CreateDateTime(DMY2Date(1, 6, 2026), 120000T);
        RewoundMarker := MarkerBefore - 3600000; // one hour back
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(MarkerBefore);
        SpfyStore.Get(StoreCode);

        // [WHEN] the cycle has advanced its session max and the stored marker is rewound underneath it
        SpfyOrderImportJQ.SetMarkers(SpfyStore, "NPR SpfyEventLogDocType"::Order);
        SpfyOrderImportJQ.UpdateSessionMax(StoreCode, "NPR SpfyEventLogDocType"::Order, MarkerBefore + 60000);
        SpfyStore.SetLastOrdersImportedAt(RewoundMarker);
        SpfyStore.Get(StoreCode);
        SpfyOrderImportJQ.TryUpdateMarker(SpfyStore, "NPR SpfyEventLogDocType"::Order);

        // [THEN] the rewind stands
        Assert.AreEqual(RewoundMarker, LastOrdersImportedAt(StoreCode), 'A marker rewound during a cycle must not be overwritten by the session max the cycle was holding.');
    end;

    [Test]
    procedure UpdateSalesLines_LineWithoutFulfillmentOrSalesLine_IsAdded()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        AddedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExpectedQty: Decimal;
        ExpectedCount: Integer;
        ExistingLineId: Text[30];
        NewLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order line that exists in Shopify but has neither a fulfillment nor a sales line of its own
        // - a line added to the order after the document was created - is put on the document, the way the legacy
        // importer does it. Dropping it silently would leave it off a document that is about to be posted.
        StoreCode := 'SPFYQTY1';
        ShopifyId := '916000000001';
        ExistingLineId := '916000000101';
        NewLineId := '916000000102';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, SalesLine);

        // [WHEN] the order comes back carrying a line the document does not have, and no fulfillments at all
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(NewLineId, SalesLine."No.", 100, 2, '[]') + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the document has the extra line, carrying the order's open quantity and nothing to ship
        AddedLine.SetRange("Document Type", SalesHeader."Document Type");
        AddedLine.SetRange("Document No.", SalesHeader."No.");
        AddedLine.SetFilter("Line No.", '>%1', SalesLine."Line No.");
        Assert.IsTrue(AddedLine.FindFirst(), 'The line that is only in Shopify must be added to the document.');
        ExpectedQty := 2;
        Assert.AreEqual(ExpectedQty, AddedLine.Quantity, 'The added line must carry the quantity still open in Shopify.');
        ExpectedQty := 0;
        Assert.AreEqual(ExpectedQty, AddedLine."Qty. to Ship", 'Nothing was fulfilled, so the added line must not be shipped.');
        // Counted on the same filter, which already excludes the line the fixture created.
        ExpectedCount := 1;
        Assert.AreEqual(ExpectedCount, AddedLine.Count(), 'Exactly one line may be added.');
        Assert.AreEqual(NewLineId, SpfyAssignedIDMgt.GetAssignedShopifyID(AddedLine.RecordId(), "NPR Spfy ID Type"::"Entry ID"),
            'The added line must carry the Shopify order line ID. Without it the line is invisible to the ID lookup and the next pass adds it again.');
    end;

    [Test]
    procedure AddNewSaleLine_ShopifyReportsNoTax_ForcesZeroVATPercent()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        AddedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExpectedVATPct: Decimal;
        ExistingLineId: Text[30];
        NewLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Shopify's tax data wins over the VAT posting setup, including when Shopify reports no tax at all.
        // CalculateVAT cannot tell "0 %" from "no tax data", and the write is unconditional on purpose so the document
        // matches what the customer was charged in Shopify. That is a deliberate decision, so it is pinned here instead
        // of being rediscovered as a bug - and pinned against a setup that really does carry a rate.
        StoreCode := 'SPFYVAT1';
        ShopifyId := '917000000001';
        ExistingLineId := '917000000101';
        NewLineId := '917000000102';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, SalesLine);
        LibrarySpfyImport.ApplyVATRateToSalesLine(25, SalesHeader, SalesLine);

        // [GIVEN] the item really is taxed in Business Central, or the assertion below would prove nothing
        ExpectedVATPct := 25;
        Assert.AreEqual(ExpectedVATPct, SalesLine."VAT %", 'The fixture line must carry the VAT rate of its posting setup.');

        // [WHEN] Shopify sends a line with an empty taxLines array (ItemLineNodeText always does)
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(NewLineId, SalesLine."No.", 100, 2, '[]') + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the added line carries 0 %, not the 25 % of its posting setup
        AddedLine.SetRange("Document Type", SalesHeader."Document Type");
        AddedLine.SetRange("Document No.", SalesHeader."No.");
        AddedLine.SetFilter("Line No.", '>%1', SalesLine."Line No.");
        Assert.IsTrue(AddedLine.FindFirst(), 'The line that is only in Shopify must be added to the document.');
        ExpectedVATPct := 0;
        Assert.AreEqual(ExpectedVATPct, AddedLine."VAT %", 'A line Shopify reports without tax lines must land on the document with VAT % 0.');
    end;

    [Test]
    procedure UpdateSalesLines_LineWithoutFulfillmentOrSalesLine_IsNotAddedTwice()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        AddedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExpectedCount: Integer;
        ExistingLineId: Text[30];
        NewLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The line added on the first pass is recognized on the next one. The added line is matched only by its
        // assigned Shopify order line ID, so a line inserted without that ID is re-inserted on every retry of the same
        // entry and the document is posted with duplicated quantities.
        StoreCode := 'SPFYQTY6';
        ShopifyId := '916000000006';
        ExistingLineId := '916000000601';
        NewLineId := '916000000602';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, SalesLine);
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(NewLineId, SalesLine."No.", 100, 2, '[]') + ']', '[]');

        // [WHEN] the same order is processed twice, the way a retry of the entry does it
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the line was added once
        AddedLine.SetRange("Document Type", SalesHeader."Document Type");
        AddedLine.SetRange("Document No.", SalesHeader."No.");
        AddedLine.SetFilter("Line No.", '>%1', SalesLine."Line No.");
        ExpectedCount := 1;
        Assert.AreEqual(ExpectedCount, AddedLine.Count(),
            'The line that is only in Shopify must be added exactly once, no matter how many times the entry is processed.');
    end;

    [Test]
    procedure UpdateSalesLines_UnfulfilledLine_RepricedOnlyWhenNotVirtual()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        VirtualHeader: Record "Sales Header";
        VirtualLine: Record "Sales Line";
        PlainHeader: Record "Sales Header";
        PlainLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExpectedPrice: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A price edit on a line Shopify reports without a fulfillment reaches BC - unless the line is a
        // virtual item. The fulfilled path refuses that same delta outright (IsVirtualLineChanged compares Unit Price
        // and Line Discount Amount, and ValidateAndUpdateExistingSalesLineFromShopify raises VirtualItemExtraErr), so
        // repricing a virtual line here would invoice a provisioned ticket or voucher at an amount it was never issued
        // for. Both halves are asserted together: the plain line is the control that proves the virtual half is not
        // passing simply because no reprice happens on this path at all. The virtual item is a ticket rather than a
        // gift card on purpose: CacheGiftCardOrderLine puts every gift-card order line into the fulfillment buffer, so
        // a gift-card line resolves through the snapshot and never reaches the path this test is about.
        StoreCode := 'SPFYVRT1';
        ShopifyId := '918000000001';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());

        // [GIVEN] one document whose only line is a virtual item, and one whose only line is an ordinary item, both at 100
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('918000000101', 100, VirtualHeader, VirtualLine);
        LibrarySpfyImport.MakeItemATicketItem(VirtualLine."No.");
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('918000000102', 100, PlainHeader, PlainLine);

        // [WHEN] Shopify reports each of them at 250, with no fulfillments and the quantity unchanged
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText('918000000101', VirtualLine."No.", 250, 1, '[]') + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(VirtualHeader, OrderResponse, LogEntry);

        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText('918000000102', PlainLine."No.", 250, 1, '[]') + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(PlainHeader, OrderResponse, LogEntry);

        // [THEN] the ordinary line took the new price and the virtual line kept the one it was issued at
        PlainLine.Get(PlainLine."Document Type", PlainLine."Document No.", PlainLine."Line No.");
        ExpectedPrice := 250;
        Assert.AreEqual(ExpectedPrice, PlainLine."Unit Price", 'An unfulfilled ordinary line must take the price Shopify reports.');

        VirtualLine.Get(VirtualLine."Document Type", VirtualLine."Document No.", VirtualLine."Line No.");
        ExpectedPrice := 100;
        Assert.AreEqual(ExpectedPrice, VirtualLine."Unit Price", 'An unfulfilled virtual line must keep the price it was issued at - the fulfilled path refuses this change outright.');
    end;

    [Test]
    procedure UpdateSalesLines_NewVirtualLineOnlyInShopify_IsRefused()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExistingLineId: Text[30];
        NewLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The line that is only in Shopify is a gift card, i.e. a virtual item. Adding it would put an
        // unprovisioned voucher on a document that is about to be posted, so the add path has to refuse instead. The
        // classifier is reached with the Shopify order line id of the line being added, which is what lets it resolve
        // the line at all - the same argument that used to be blank on this path.
        StoreCode := 'SPFYQTY7';
        ShopifyId := '916000000007';
        ExistingLineId := '916000000701';
        NewLineId := '916000000702';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, SalesLine);

        // [WHEN] the order comes back with a gift-card line the document does not have, and no fulfillments at all
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.GiftCardLineNodeText(NewLineId, SalesLine."No.", 100, 1) + ']', '[]');
        asserterror SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] it stops and hands the change over. Nothing is read back: the error rolls the fixture back with it.
        Assert.ExpectedError('It is not possible to change virtual items');
    end;

    [Test]
    procedure UpdateSalesLines_RemovedLineOnTheOrder_IsSizedToZero()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] When the Ecommerce path updates a Sales Order, a line Shopify refunded before shipping is sized to nothing instead of keeping its quantity.
        // [GIVEN] A Sales Order with one line for Shopify order line 936300000701
        StoreCode := 'SPFYREM1';
        ShopifyId := '936300000700';
        OrderLineId := '936300000701';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);

        // [WHEN] The order comes back with that line refunded before it shipped
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.RemovedLineNodeText(OrderLineId, SalesLine."No.", 100, 1, false) + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] The line keeps no quantity
        SalesLine.Find();
        Expected := 0;
        _Assert.AreEqual(Expected, SalesLine.Quantity, 'A line refunded before shipping must not keep its quantity.');
    end;

    [Test]
    procedure UpdateSalesLines_RemovedLineNotOnTheOrder_IsNotAdded()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CountLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] When the Ecommerce path updates a Sales Order, a line Shopify refunded before shipping that the Sales Order never had is not added.
        // [GIVEN] A Sales Order with one line
        StoreCode := 'SPFYREM2';
        ShopifyId := '936300000800';
        OrderLineId := '936300000801';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);

        // [WHEN] The order comes back with that line and a second one refunded before it shipped
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId,
            '[' + LibrarySpfyImport.ItemLineNodeText(OrderLineId, SalesLine."No.", 100, 1, '[]') + ',' +
            LibrarySpfyImport.RemovedLineNodeText('936300000802', SalesLine."No.", 100, 1, false) + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] The Sales Order still has one line
        CountLine.SetRange("Document Type", SalesHeader."Document Type");
        CountLine.SetRange("Document No.", SalesHeader."No.");
        _Assert.AreEqual(1, CountLine.Count(), 'A refunded line that is not on the order must not be added.');
    end;

    [Test]
    procedure UpdateSalesLines_RemovedGiftCardLine_KeepsItsQuantity()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        ItemLine: Record "Sales Line";
        GiftCardLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] When the Ecommerce path updates a Sales Order, a gift card line Shopify refunded before fulfilling it keeps the quantity Business Central has and does not fail the update, as virtual lines do on this path.
        // [GIVEN] A Sales Order with a gift card line that carries a voucher line
        StoreCode := 'SPFYREM3';
        ShopifyId := '936300000900';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300000901', 100, SalesHeader, ItemLine);
        AddGiftCardLineWithVoucherLine(StoreCode, SalesHeader, '936300000902', GiftCardLine);

        // [WHEN] The order comes back with the gift card refunded before it was fulfilled
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.RemovedLineNodeText('936300000902', '', 50, 1, true) + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] The gift card line keeps its quantity
        GiftCardLine.Find();
        Expected := 1;
        _Assert.AreEqual(Expected, GiftCardLine.Quantity, 'A virtual line keeps the quantity Business Central has.');
    end;

    [Test]
    procedure UpdateSalesLines_RemovedLineWithADiscount_IsSizedToZero()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] When the Ecommerce path updates a Sales Order, a discounted line Shopify refunded before shipping is sized to nothing and carries no discount, without an error.
        // [GIVEN] A Sales Order with one line for Shopify order line 936300001001
        StoreCode := 'SPFYREM4';
        ShopifyId := '936300001000';
        OrderLineId := '936300001001';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);

        // [WHEN] The order comes back with that line refunded, its unit reported as non-fulfillable and a discount of 20 still allocated
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.RemovedLineNodeText(OrderLineId, SalesLine."No.", 100, 1, false, 1, 20) + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] The line has no quantity and no discount
        SalesLine.Find();
        Expected := 0;
        _Assert.AreEqual(Expected, SalesLine.Quantity, 'A line refunded before shipping must not keep its quantity.');
        _Assert.AreEqual(Expected, SalesLine."Line Discount Amount", 'A line without quantity must not carry a discount.');
    end;

    [Test]
    procedure UpdateSalesLines_RemovedVirtualLinePartlyFulfilled_KeepsItsQuantity()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        TicketLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] When the Ecommerce path updates a Sales Order, a virtual line with one unit fulfilled that Shopify then refunded in full keeps the quantity Business Central has and does not fail the update.
        // [GIVEN] A Sales Order with a ticket line of quantity 2
        StoreCode := 'SPFYREM5';
        ShopifyId := '936300001100';
        OrderLineId := '936300001101';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, TicketLine);
        LibrarySpfyImport.MakeItemATicketItem(TicketLine."No.");
        TicketLine.Validate(Quantity, 2);
        TicketLine.Modify(true);

        // [WHEN] The order comes back with the line refunded in full and a fulfillment of one unit
        OrderResponse := LibrarySpfyImport.BuildUpdateOrderJsonWithLine(ShopifyId, OrderLineId, LibrarySpfyImport.RemovedLineNodeText(OrderLineId, TicketLine."No.", 100, 2, false, 2, 0), 100, 1);
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] The ticket line keeps its quantity
        TicketLine.Find();
        Expected := 2;
        _Assert.AreEqual(Expected, TicketLine.Quantity, 'A virtual line keeps the quantity Business Central has.');
    end;

    [Test]
    procedure UpdateSalesLines_RemovedLineThatShipped_IsSizedToWhatShipped()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderResponse: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] When the Ecommerce path updates a Sales Order, a line that shipped and was then refunded in Shopify is sized to the shipped unit and set to ship.
        // [GIVEN] A Sales Order with one line for Shopify order line 936300001201
        StoreCode := 'SPFYREM6';
        ShopifyId := '936300001200';
        OrderLineId := '936300001201';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);

        // [WHEN] The order comes back with that line refunded and a fulfillment of one unit
        OrderResponse := LibrarySpfyImport.BuildUpdateOrderJsonWithLine(ShopifyId, OrderLineId, LibrarySpfyImport.RemovedLineNodeText(OrderLineId, SalesLine."No.", 100, 1, false, 1, 0), 100, 1);
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] The line is sized to the shipped unit and is set to ship it
        SalesLine.Find();
        Expected := 1;
        _Assert.AreEqual(Expected, SalesLine.Quantity, 'The line must keep the unit that shipped.');
        _Assert.AreEqual(Expected, SalesLine."Qty. to Ship", 'The shipped unit must be set to ship.');
    end;

    [Test]
    procedure UpdateSalesLines_ExistingLineWithoutFulfillment_DoesNotError()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        UpdatedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExpectedQty: Decimal;
        OrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The other side of the previous test: a line that IS on the document and simply has nothing
        // fulfilled is normal - an order closed before everything shipped - and must pass without an error. This is
        // what keeps the check on unplaceable lines from firing on ordinary orders.
        // The quantities to post are not what this proves: UpdateSalesLinesFromJson zeroes them for every line up
        // front (SetQuantities), so asserting them alone could not fail. What is asserted is that the call went
        // through and left the line on the document.
        StoreCode := 'SPFYQTY2';
        ShopifyId := '916000000002';
        OrderLineId := '916000000201';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);

        // [WHEN] the order comes back with that same line and no fulfillments
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(OrderLineId, SalesLine."No.", 100, 1, '[]') + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the line survived, kept the quantity the order still holds, and has nothing left to post
        Assert.IsTrue(UpdatedLine.Get(SalesLine."Document Type", SalesLine."Document No.", SalesLine."Line No."), 'The line must still be on the document.');
        // The quantity is the assertion that carries this test: the two below are zeroed for every line by
        // SetQuantities before the branch under test even runs, so they hold no matter what it does.
        ExpectedQty := 1;
        Assert.AreEqual(ExpectedQty, UpdatedLine.Quantity, 'The quantity must stay what the order holds.');
        ExpectedQty := 0;
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Ship", 'A line without a fulfillment must not be shipped.');
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Invoice", 'A line without a fulfillment must not be invoiced.');
    end;

    [Test]
    procedure UpdateSalesLines_LineWithoutFulfillmentRepriced_FollowsShopify()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        UpdatedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        DiscountAlloc: Text;
        Expected: Decimal;
        OrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A price or discount change made in Shopify on a line that is still unfulfilled has to reach the
        // document. The line for which a fulfillment exists is re-synced on every pass, so leaving the unfulfilled one
        // out means the amounts that get posted are whatever Shopify said when the document was created - money, not
        // cosmetics. The quantity is deliberately left unchanged here: that is the case the old early exit skipped, so
        // a test where the quantity also moves would pass either way.
        StoreCode := 'SPFYQTY8';
        ShopifyId := '916000000008';
        OrderLineId := '916000000801';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);

        // [GIVEN] the line starts at the old price with no discount, so a later assertion of the new ones can fail
        Expected := 100;
        Assert.AreEqual(Expected, SalesLine."Unit Price", 'The fixture line must start at the old unit price.');
        Expected := 0;
        Assert.AreEqual(Expected, SalesLine."Line Discount Amount", 'The fixture line must start without a discount.');
        Expected := 1;
        Assert.AreEqual(Expected, SalesLine.Quantity, 'The fixture line must start at the quantity the order keeps.');

        // [WHEN] the order comes back with the same quantity but a new price and a discount, and no fulfillments
        DiscountAlloc := '[{"allocatedAmountSet":{"presentmentMoney":{"amount":"20.0"}}}]';
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(OrderLineId, SalesLine."No.", 150, 1, DiscountAlloc) + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the line carries Shopify's price and discount, and its quantity is untouched
        UpdatedLine.Get(SalesLine."Document Type", SalesLine."Document No.", SalesLine."Line No.");
        Expected := 150;
        Assert.AreEqual(Expected, UpdatedLine."Unit Price", 'The unit price must follow Shopify even when the quantity did not change.');
        Expected := 20;
        Assert.AreEqual(Expected, UpdatedLine."Line Discount Amount", 'The line discount must follow Shopify even when the quantity did not change.');
        Expected := 1;
        Assert.AreEqual(Expected, UpdatedLine.Quantity, 'The quantity must stay what the order holds.');
    end;

    [Test]
    procedure ClosedEntry_DocumentAlreadyInvoiced_IsProcessedNotFailed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The Ecommerce document of a closed entry is already invoiced - the entry did its job. It has to
        // end as Processed. Treating it as a failure would put a finished entry into Error, spend its retries and
        // eventually report it to Sentry as if something had gone wrong.
        StoreCode := 'SPFYPOST1';
        ShopifyId := '918000000001';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.CreateInvoicedEcomDocument(StoreCode, ShopifyId, EcomSalesHeader);
        LogEntry.SetRecFilter();
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] the entry is processed again
        SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry);

        // [THEN] it completes instead of failing
        UpdatedEntry.Get(LogEntry."Entry No.");
        Assert.AreEqual(UpdatedEntry."Processing Status"::Processed, UpdatedEntry."Processing Status", 'An entry whose document is already invoiced must end as Processed.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    [Test]
    procedure ClosedEntry_UpdatePath_NothingToPost_KeepsSalesOrder()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
        Expected: Decimal;
    begin
        // [SCENARIO] An order already imported as a sales order is closed in Shopify without being fulfilled. Nothing
        // can be posted, so the sales order has to stay, even with "Delete After Final Post" on.
        ShopifyId := '926000000001';
        OrderLineId := '926000000101';
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        BindSubscription(SpfyOrderImportTests);

        // [GIVEN] the open order was imported and created a sales order
        SalesOrderNo := ImportOpenOrder(StoreCode, ShopifyId, OrderLineId, Sku, EcomSalesHeader);

        // [GIVEN] the closed entry of the same order, with no fulfillments
        InsertReplayableOrderEntry(ClosedEntry, StoreCode, ShopifyId, OrderLineId, Sku, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime() - 1000);
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] the closed entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);

        // [THEN] the entry completed, the sales order is still there and the Ecommerce document is still Created
        AssertEntryProcessedWithoutError(ClosedEntry."Entry No.");
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, SalesOrderNo), 'A closed order that posted nothing must keep its sales order.');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'The Ecommerce document must stay Created when its sales order is kept.');

        // [THEN] and nothing on it is set to ship, because Shopify reported no fulfillment
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        _Assert.IsTrue(SalesLine.FindFirst(), 'The kept sales order must still have its item line.');
        Expected := 0;
        _Assert.AreEqual(Expected, SalesLine."Qty. to Ship", 'An unfulfilled line must have nothing to ship.');

        UnbindSubscription(SpfyOrderImportTests);
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    [Test]
    procedure ClosedEntry_FirstImportClosed_NothingToPost_KeepsSalesOrder()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] The first entry seen for an order is already Closed and nothing on it was fulfilled. The import
        // creates the sales order and has nothing to post, so the sales order has to stay, even with
        // "Delete After Final Post" on.
        ShopifyId := '926000000002';
        OrderLineId := '926000000102';
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        BindSubscription(SpfyOrderImportTests);

        // [GIVEN] a closed entry with no fulfillments, and no earlier entry for the order
        InsertReplayableOrderEntry(ClosedEntry, StoreCode, ShopifyId, OrderLineId, Sku, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime() - 1000);
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [GIVEN] Shopify reports the order as not canceled
        SpfyOrderCancelStub.SetOrderOpen(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);

        // [WHEN] the closed entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);

        // [THEN] the entry completed, the sales order it created is still there and the Ecommerce document is Created
        AssertEntryProcessedWithoutError(ClosedEntry."Entry No.");
        FindEcomOrder(ShopifyId, EcomSalesHeader);
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", 'The import must have created a sales order.');
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No."), 'A closed order that posted nothing must keep its sales order.');
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'The Ecommerce document must stay Created when its sales order is kept.');

        UnbindSubscription(SpfyOrderCancelStub);
        UnbindSubscription(SpfyOrderImportTests);
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    [Test]
    procedure ClosedEntry_FirstImportClosed_LocationFromFulfillment_ReopensTheReleasedOrder()
    var
        SalesHeader: Record "Sales Header";
    begin
        // [SCENARIO] A store releases the orders it imports and takes the line location from the fulfillment. The first entry seen for an
        // order is already Closed, so the import creates the sales order, the store releases it, and the import then brings its lines in
        // line with Shopify. A released order does not let a line change its location, so the import must reopen the order first.
        // [GIVEN] a closed entry with nothing fulfilled, so nothing is posted and the sales order stays
        // [WHEN] the closed entry is processed
        ProcessFirstClosedEntryOnStoreThatReleasesOrders('926000000031', '926000000131', true, SalesHeader);

        // [THEN] the sales order is open
        _Assert.AreEqual(SalesHeader.Status::Open, SalesHeader.Status, 'The import must reopen the released order so that its lines can move to the fulfillment location.');
    end;

    [Test]
    procedure ClosedEntry_FirstImportClosed_LocationFromFulfillmentOff_OrderStaysReleased()
    var
        SalesHeader: Record "Sales Header";
    begin
        // [SCENARIO] The same order on a store that does not take the line location from the fulfillment. The order must stay released, as
        // it did before the option existed. It also shows that the store in ClosedEntry_FirstImportClosed_LocationFromFulfillment_ReopensTheReleasedOrder
        // released the order before the import reopened it.
        // [GIVEN] a closed entry with nothing fulfilled, so nothing is posted and the sales order stays
        // [WHEN] the closed entry is processed
        ProcessFirstClosedEntryOnStoreThatReleasesOrders('926000000032', '926000000132', false, SalesHeader);

        // [THEN] the sales order is still released
        _Assert.AreEqual(SalesHeader.Status::Released, SalesHeader.Status, 'With the option off, the import must leave the order released.');
    end;

    [Test]
    procedure OpenEntry_LocationFromFulfillment_SalesLinesKeepTheLocationOfTheirEcommerceLines()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        FulfillmentLocation: Record Location;
        NonInventoryItem: Record Item;
        LibraryInventory: Codeunit "Library - Inventory";
        LibrarySpfyFulfillment: Codeunit "NPR Library - Spfy Fulfillment";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibraryWarehouse: Codeunit "Library - Warehouse";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        AssignedLocations: JsonArray;
        OrderJson: JsonToken;
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        ShopifyId: Text[30];
        LineIdA: Text[30];
        LineIdB: Text[30];
    begin
        // [SCENARIO] With "Set Location from Fulfillment" on, the import gives each Ecommerce line the BC location linked to the Shopify
        // location that fulfills it. The sales order created from the Ecommerce document must keep that location instead of the location
        // of the document. A line for an item that is not an inventory item must get a blank location.
        ShopifyId := '926000000033';
        LineIdA := '926000000133';
        LineIdB := '926000000233';
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        LibraryInventory.CreateItem(NonInventoryItem);
        NonInventoryItem.Validate(Type, NonInventoryItem.Type::"Non-Inventory");
        NonInventoryItem.Modify(true);
        BindSubscription(SpfyOrderImportTests);

        // [GIVEN] the store takes the line location from the fulfillment, and Shopify location 933 is linked to a BC location that is not the location of the store
        LibraryWarehouse.CreateLocation(FulfillmentLocation);
        LibrarySpfyFulfillment.LinkLocationToShopifyLocation(FulfillmentLocation.Code, StoreCode, '933');
        SetLocationFromFulfillment(StoreCode, true);

        // [GIVEN] an open order with an inventory item line that Shopify assigned to location 933, and a line for a non-inventory item
        OrderJson := LibrarySpfyImport.BuildReplayableTwoLineOrderJson(ShopifyId, LineIdA, Sku, LineIdB, NonInventoryItem."No.", false);
        AssignedLocations.Add(AssignedLocationJson(LineIdA, '933', 1));
        AddAssignedLocations(OrderJson, AssignedLocations);

        // [WHEN] the open entry is processed and creates the sales order
        SalesOrderNo := ImportOpenOrder(StoreCode, ShopifyId, OrderJson, EcomSalesHeader);
        UnbindSubscription(SpfyOrderImportTests);
        SetLocationFromFulfillment(StoreCode, false);
        Commit();

        // [THEN] the inventory item line is at the location linked to Shopify location 933, and the non-inventory item line has no location
        _Assert.AreEqual(FulfillmentLocation.Code, SalesLineLocationCode(SalesOrderNo, Sku), 'The sales line must keep the location of its Ecommerce line, not take the location of the document.');
        _Assert.AreEqual('', SalesLineLocationCode(SalesOrderNo, NonInventoryItem."No."), 'A line for an item that is not an inventory item must get a blank location.');

        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    [Test]
    procedure OpenEntry_OrderCancelledInShopify_NoDocumentAndEntryIsProcessedWithNote()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        OpenEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelCheck: Codeunit "NPR Spfy Order Cancel Check";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] An open entry that still holds order data from before the order was canceled in Shopify creates no Ecommerce document or sales order, and ends as Processed with the reason on it.
        ShopifyId := '926000000007';
        OrderLineId := '926000000107';

        // [GIVEN] a store on which this open entry would create a sales order
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        BindSubscription(SpfyOrderImportTests);

        // [GIVEN] an open entry whose stored order data shows the order as not canceled
        InsertReplayableOrderEntry(OpenEntry, StoreCode, ShopifyId, OrderLineId, Sku, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime() - 1000);
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [GIVEN] the order has been canceled in Shopify since
        SpfyOrderCancelStub.SetOrderCancelled(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);

        // [WHEN] the entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(OpenEntry);

        // [THEN] no Ecommerce document was created
        EcomSalesHeader.SetRange("External No.", ShopifyId);
        _Assert.IsTrue(EcomSalesHeader.IsEmpty(), 'A canceled order must not get an Ecommerce document.');

        // [THEN] no sales order was created
        _Assert.IsFalse(SpfyOrderMgt.SalesOrderExists(StoreCode, ShopifyId), 'A canceled order must not get a sales order.');

        // [THEN] the entry is Processed and says that the order was canceled
        OpenEntry.Get(OpenEntry."Entry No.");
        _Assert.AreEqual(OpenEntry."Processing Status"::Processed, OpenEntry."Processing Status", 'The entry has nothing left to do and must end as Processed.');
        _Assert.AreEqual(SpfyOrderCancelCheck.NoDocumentCreatedMsg(), OpenEntry."Last Error Message", 'The entry must say why nothing was created.');

        UnbindSubscription(SpfyOrderCancelStub);
        UnbindSubscription(SpfyOrderImportTests);
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    [Test]
    procedure ClosedEntry_FirstImportClosed_OrderCancelledInShopify_NoDocumentAndEntryIsProcessedWithNote()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelCheck: Codeunit "NPR Spfy Order Cancel Check";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        StoreCode: Code[20];
        Sku: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] A closed entry that is the first one seen for its order, processed after the order was canceled in Shopify, creates and posts nothing and ends as Processed with the reason on it.
        ShopifyId := '926000000008';
        OrderLineId := '926000000108';

        // [GIVEN] a store on which this closed entry would create a sales order
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        BindSubscription(SpfyOrderImportTests);

        // [GIVEN] a closed entry whose stored order data shows the order as not canceled, and no earlier entry for the order
        InsertReplayableOrderEntry(ClosedEntry, StoreCode, ShopifyId, OrderLineId, Sku, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime() - 1000);
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [GIVEN] the order has been canceled in Shopify since
        SpfyOrderCancelStub.SetOrderCancelled(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);

        // [WHEN] the entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);

        // [THEN] no Ecommerce document was created
        EcomSalesHeader.SetRange("External No.", ShopifyId);
        _Assert.IsTrue(EcomSalesHeader.IsEmpty(), 'A canceled order must not get an Ecommerce document.');

        // [THEN] no sales order was created
        _Assert.IsFalse(SpfyOrderMgt.SalesOrderExists(StoreCode, ShopifyId), 'A canceled order must not get a sales order.');

        // [THEN] no invoice was posted
        _Assert.IsFalse(SpfyOrderMgt.PostedDocumentExists(StoreCode, ShopifyId, true), 'A canceled order must not be invoiced.');

        // [THEN] the entry is Processed and says that the order was canceled
        ClosedEntry.Get(ClosedEntry."Entry No.");
        _Assert.AreEqual(ClosedEntry."Processing Status"::Processed, ClosedEntry."Processing Status", 'The entry has nothing left to do and must end as Processed.');
        _Assert.AreEqual(SpfyOrderCancelCheck.NoDocumentCreatedMsg(), ClosedEntry."Last Error Message", 'The entry must say why nothing was created.');

        UnbindSubscription(SpfyOrderCancelStub);
        UnbindSubscription(SpfyOrderImportTests);
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    [Test]
    procedure ClosedEntry_FirstImportClosed_EditedBelowGiftCard_GiftCardPaysWhatShopifyKept()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        StoreCode: Code[20];
        Sku: Code[20];
        RemovedSku: Code[20];
        ShopifyId: Text[30];
        ShippedLineId: Text[30];
        RemovedLineId: Text[30];
        AuthorizationId: Text[30];
        GiftCardSaleId: Text[30];
        GiftCardRefundId: Text[30];
        Expected: Decimal;
    begin
        // [SCENARIO] An order first seen as Closed, edited down to 16.50 below its gift card payment of 100 with the 83.50 difference refunded to the gift card, is posted with the gift card paying 16.50 and the card nothing.
        ShopifyId := '927465000001';
        ShippedLineId := '927465000101';
        RemovedLineId := '927465000201';
        AuthorizationId := '927465000301';
        GiftCardSaleId := '927465000302';
        GiftCardRefundId := '927465000303';

        // [GIVEN] a store that posts Shopify orders, a payment mapping for the card and a Shopify gift card voucher with 300 on it
        PrepareGiftCardOrderStore(ShopifyId, AuthorizationId, GiftCardSaleId, GiftCardRefundId, StoreCode, Sku, RemovedSku);

        // [GIVEN] a closed entry, and no earlier entry, for an order whose 16.50 line shipped and whose 732.60 line was removed, paid with a card authorization of 649.10 and a gift card sale of 100 of which 83.50 was refunded to the gift card
        // The posting date comes from the entry, so it is kept on the work date.
        InsertOrderEntryWithData(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyAPIDocumentStatus"::Closed, CreateDateTime(WorkDate(), 120000T),
            GiftCardEditedDownOrderJson(ShopifyId, ShippedLineId, Sku, RemovedLineId, RemovedSku, AuthorizationId, GiftCardSaleId, GiftCardRefundId, 83.5));
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [GIVEN] Shopify reports the order as not canceled
        SpfyOrderCancelStub.SetOrderOpen(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);

        // [WHEN] the closed entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);

        // [THEN] the entry completed without an error
        AssertEntryProcessedWithoutError(ClosedEntry."Entry No.");

        // [THEN] one invoice of 16.50 was posted from the sales order the import created
        FindEcomOrder(ShopifyId, EcomSalesHeader);
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", 'The import must have created a sales order.');
        SalesInvoiceHeader.SetRange("Order No.", EcomSalesHeader."Created Doc No.");
        _Assert.AreEqual(1, SalesInvoiceHeader.Count(), 'The shipped line must have been invoiced once.');
        SalesInvoiceHeader.FindFirst();
        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        Expected := 16.5;
        _Assert.AreEqual(Expected, SalesInvoiceHeader."Amount Including VAT", 'Only the shipped line may be invoiced.');

        // [THEN] the gift card pays the 16.50 on the invoice and the card pays nothing
        _Assert.AreEqual(Expected, PaymentLinesAmount(Database::"Sales Invoice Header", Enum::"Sales Document Type".FromInteger(0), SalesInvoiceHeader."No.", Enum::"NPR Magento Payment Type"::Voucher), 'The gift card must pay the invoice with what Shopify kept of it.');
        Expected := 0;
        _Assert.AreEqual(Expected, PaymentLinesAmount(Database::"Sales Invoice Header", Enum::"Sales Document Type".FromInteger(0), SalesInvoiceHeader."No.", Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay nothing on an invoice the gift card covers.');

        // [THEN] the voucher was redeemed for 16.50 only, so the 83.50 Shopify refunded stays on it and nothing is left reserved
        VoucherEntry.SetRange("Voucher No.", _EditedOrderVoucherNoLbl);
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::Payment);
        VoucherEntry.CalcSums(Amount);
        Expected := -16.5;
        _Assert.AreEqual(Expected, VoucherEntry.Amount, 'The voucher must be redeemed for what the invoice took from the gift card.');
        Voucher.Get(_EditedOrderVoucherNoLbl);
        Voucher.CalcFields(Amount);
        Expected := 283.5;
        _Assert.AreEqual(Expected, Voucher.Amount, 'The voucher must keep the 83.50 Shopify refunded to the gift card.');
        NpRvSalesLine.SetRange("Voucher No.", _EditedOrderVoucherNoLbl);
        NpRvSalesLine.SetRange(Posted, false);
        NpRvSalesLine.CalcSums(Amount);
        Expected := 0;
        _Assert.AreEqual(Expected, NpRvSalesLine.Amount, 'Nothing may stay reserved on the voucher once the order is invoiced.');

        CleanupGiftCardOrder(ShopifyId, AuthorizationId, GiftCardSaleId, GiftCardRefundId);
    end;

    [Test]
    procedure ClosedEntry_FirstImportClosed_GiftCardKeepsMoreThanTheOrder_IsRefused()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        StoreCode: Code[20];
        Sku: Code[20];
        RemovedSku: Code[20];
        ShopifyId: Text[30];
        ShippedLineId: Text[30];
        RemovedLineId: Text[30];
        AuthorizationId: Text[30];
        GiftCardSaleId: Text[30];
        GiftCardRefundId: Text[30];
        Expected: Decimal;
    begin
        // [SCENARIO] An order first seen as Closed, edited down to 16.50 while Shopify refunded only 50 of its gift card payment of 100, is refused at posting, because the gift card would pay 50 for an order of 16.50.
        ShopifyId := '927465000002';
        ShippedLineId := '927465000102';
        RemovedLineId := '927465000202';
        AuthorizationId := '927465000311';
        GiftCardSaleId := '927465000312';
        GiftCardRefundId := '927465000313';

        // [GIVEN] a store that posts Shopify orders, a payment mapping for the card and a Shopify gift card voucher with 300 on it
        PrepareGiftCardOrderStore(ShopifyId, AuthorizationId, GiftCardSaleId, GiftCardRefundId, StoreCode, Sku, RemovedSku);

        // [GIVEN] a closed entry, and no earlier entry, for an order whose 16.50 line shipped and whose 732.60 line was removed, paid with a card authorization of 649.10 and a gift card sale of 100 of which only 50 was refunded to the gift card
        // The posting date comes from the entry, so it is kept on the work date.
        InsertOrderEntryWithData(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyAPIDocumentStatus"::Closed, CreateDateTime(WorkDate(), 120000T),
            GiftCardEditedDownOrderJson(ShopifyId, ShippedLineId, Sku, RemovedLineId, RemovedSku, AuthorizationId, GiftCardSaleId, GiftCardRefundId, 50));
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [GIVEN] Shopify reports the order as not canceled
        SpfyOrderCancelStub.SetOrderOpen(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);

        // [WHEN] the closed entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);

        // [THEN] the entry failed with an error and nothing was invoiced
        ClosedEntry.Get(ClosedEntry."Entry No.");
        _Assert.AreEqual(ClosedEntry."Processing Status"::Error, ClosedEntry."Processing Status", 'An order the gift card would overpay must fail the entry.');
        _Assert.AreNotEqual('', ClosedEntry."Last Error Message", 'The entry must carry the posting error.');
        FindEcomOrder(ShopifyId, EcomSalesHeader);
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", 'The import must have created a sales order.');
        SalesInvoiceHeader.SetRange("Order No.", EcomSalesHeader."Created Doc No.");
        _Assert.IsTrue(SalesInvoiceHeader.IsEmpty(), 'Nothing may be invoiced while the gift card would pay more than the order.');

        // [THEN] the sales order stays as refreshed right before posting: its voucher line holds the 50 Shopify kept on the gift card and its card line nothing
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No."), 'The sales order must be kept when posting is refused.');
        Expected := 50;
        _Assert.AreEqual(Expected, PaymentLinesAmount(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.", Enum::"NPR Magento Payment Type"::Voucher), 'The voucher line must hold what Shopify kept on the gift card.');
        Expected := 0;
        _Assert.AreEqual(Expected, PaymentLinesAmount(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.", Enum::"NPR Magento Payment Type"::"Payment Method"), 'The card must pay nothing on an order the gift card covers.');

        // [THEN] the voucher was not redeemed
        VoucherEntry.SetRange("Voucher No.", _EditedOrderVoucherNoLbl);
        VoucherEntry.SetRange("Entry Type", VoucherEntry."Entry Type"::Payment);
        _Assert.IsTrue(VoucherEntry.IsEmpty(), 'A refused order must not redeem the voucher.');

        CleanupGiftCardOrder(ShopifyId, AuthorizationId, GiftCardSaleId, GiftCardRefundId);
    end;

    [Test]
    procedure ClosedEntry_PartiallyInvoiced_NothingMoreToPost_KeepsSalesOrder()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        StoreCode: Code[20];
        Sku: Code[20];
        SalesOrderNo: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
        Expected: Decimal;
    begin
        // [SCENARIO] Part of an order was already invoiced (for example its virtual items) when Shopify closes it,
        // and nothing more was fulfilled. The run posts nothing, so the rest of the sales order has to stay and the
        // Ecommerce document must keep pointing at an existing sales order.
        ShopifyId := '926000000003';
        OrderLineId := '926000000103';
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        BindSubscription(SpfyOrderImportTests);

        // [GIVEN] the open order was imported and created a sales order
        SalesOrderNo := ImportOpenOrder(StoreCode, ShopifyId, OrderLineId, Sku, EcomSalesHeader);

        // [GIVEN] the Ecommerce document is partially invoiced
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        EcomSalesHeader."Posting Status" := EcomSalesHeader."Posting Status"::"Partially Invoiced";
        EcomSalesHeader.Modify();
        Commit();

        // [GIVEN] the closed entry of the same order, with no fulfillments
        InsertReplayableOrderEntry(ClosedEntry, StoreCode, ShopifyId, OrderLineId, Sku, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime() - 1000);
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] the closed entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);

        // [THEN] the entry completed, the sales order is still there and the Ecommerce document is still Created
        AssertEntryProcessedWithoutError(ClosedEntry."Entry No.");
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, SalesOrderNo), 'A partially invoiced order that posted nothing more must keep its sales order.');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'The Ecommerce document must stay Created when its sales order is kept.');

        // [THEN] and nothing on it is set to ship, because Shopify reported no fulfillment
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        _Assert.IsTrue(SalesLine.FindFirst(), 'The kept sales order must still have its item line.');
        Expected := 0;
        _Assert.AreEqual(Expected, SalesLine."Qty. to Ship", 'An unfulfilled line must have nothing to ship.');

        UnbindSubscription(SpfyOrderImportTests);
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    [Test]
    procedure ClosedEntry_UpdatePath_PartialPost_DeletesRemainder()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        ItemB: Record Item;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesInvoiceLine: Record "Sales Invoice Line";
        SalesReceivablesSetup: Record "Sales & Receivables Setup";
        LibraryECommerce: Codeunit "NPR Library - E-Commerce";
        LibraryInventory: Codeunit "Library - Inventory";
        LibrarySales: Codeunit "Library - Sales";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        StoreCode: Code[20];
        SkuA: Code[20];
        SkuB: Code[20];
        SalesOrderNo: Code[20];
        ShopifyId: Text[30];
        LineIdA: Text[30];
        LineIdB: Text[30];
        Expected: Decimal;
    begin
        // [SCENARIO] A two-line order already imported as a sales order is closed in Shopify with only line A
        // fulfilled. Line A is posted, and with "Delete After Final Post" on, the rest of the sales order is deleted.
        ShopifyId := '926000000004';
        LineIdA := '926000000104';
        LineIdB := '926000000204';
        LibrarySpfyImport.CleanupCommittedPostedOrderIds(ShopifyId);
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, SkuA);
        LibraryInventory.CreateItem(ItemB);
        SkuB := ItemB."No.";
        LibraryECommerce.IncreaseItemInventoryOnLocation(SkuA, 10, 'SPFYLOC');
        SalesReceivablesSetup.Get();
        if (SalesReceivablesSetup."Posted Invoice Nos." = '') or (SalesReceivablesSetup."Posted Shipment Nos." = '') then
            LibrarySales.SetPostedNoSeriesInSetup();
        BindSubscription(SpfyOrderImportTests);

        // [GIVEN] the open order with two unfulfilled lines was imported and created a sales order
        SalesOrderNo := ImportOpenOrder(StoreCode, ShopifyId, LibrarySpfyImport.BuildReplayableTwoLineOrderJson(ShopifyId, LineIdA, SkuA, LineIdB, SkuB, false), EcomSalesHeader);
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", SalesOrderNo);
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        _Assert.AreEqual(2, SalesLine.Count(), 'The open entry must have created both item lines.');

        // [GIVEN] the closed entry of the same order, with line A fulfilled and line B not
        InsertOrderEntryWithData(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime() - 1000, LibrarySpfyImport.BuildReplayableTwoLineOrderJson(ShopifyId, LineIdA, SkuA, LineIdB, SkuB, true));
        // The posting date comes from it, so keep it on the work date.
        ClosedEntry."Closed Date-Time" := CreateDateTime(WorkDate(), 120000T);
        ClosedEntry.Modify();
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] the closed entry is processed
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);

        // [THEN] the entry completed without an error
        ClosedEntry.Get(ClosedEntry."Entry No.");
        _Assert.AreEqual('', ClosedEntry."Last Error Message", 'The closed entry must not fail.');
        AssertEntryProcessedWithoutError(ClosedEntry."Entry No.");

        // [THEN] one invoice was posted from the sales order, carrying only line A
        SalesInvoiceHeader.SetRange("Order No.", SalesOrderNo);
        _Assert.AreEqual(1, SalesInvoiceHeader.Count(), 'The fulfilled line must have been invoiced once.');
        SalesInvoiceHeader.FindFirst();
        SalesInvoiceLine.SetRange("Document No.", SalesInvoiceHeader."No.");
        SalesInvoiceLine.SetRange(Type, SalesInvoiceLine.Type::Item);
        SalesInvoiceLine.SetFilter(Quantity, '<>0');
        _Assert.AreEqual(1, SalesInvoiceLine.Count(), 'Only the fulfilled line must be invoiced.');
        SalesInvoiceLine.FindFirst();
        _Assert.AreEqual(SkuA, SalesInvoiceLine."No.", 'The invoiced line must be the fulfilled one.');
        Expected := 1;
        _Assert.AreEqual(Expected, SalesInvoiceLine.Quantity, 'The fulfilled quantity must be invoiced.');
        // Posting can carry the unfulfilled line onto the invoice with zero quantity.
        SalesInvoiceLine.SetRange(Quantity);
        SalesInvoiceLine.SetRange("No.", SkuB);
        if SalesInvoiceLine.FindFirst() then begin
            Expected := 0;
            _Assert.AreEqual(Expected, SalesInvoiceLine.Quantity, 'The unfulfilled line must not be invoiced.');
        end;

        // [THEN] the sales order with the unfulfilled remainder is deleted, and the Ecommerce document stays Created
        _Assert.IsFalse(SalesHeader.Get(SalesHeader."Document Type"::Order, SalesOrderNo), 'A closed order that posted something must delete the rest of its sales order.');
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'The Ecommerce document must stay Created.');

        UnbindSubscription(SpfyOrderImportTests);
        LibrarySpfyImport.CleanupCommittedPostedOrderIds(ShopifyId);
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    [Test]
    procedure ClosedPostingFailureEmitsOnlyPostingWarning()
    var
        Header: Record "NPR Ecom Sales Header";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfy: Codeunit "NPR Library Spfy Import";
        Processor: Codeunit "NPR Spfy Event Log DocProcessr";
        Integration: Codeunit "NPR Spfy Integration Mgt.";
        PostingSubs: Codeunit "NPR Ecom Posting Test Subs";
        Subscribers: Codeunit "NPR Spfy Order Import Tests";
        Capture: Codeunit "NPR Library - Sentry Capture";
        ShopifyId: Text[30];
        StoreCode: Code[20];
        Sku: Code[20];
        OrderJson: JsonToken;
    begin
        // [Scenario] A Shopify posting retry reports the posting error once.
        // [Given] A closed order reaches its final retry and posting raises an error that resembles an HTTP failure.
        ShopifyId := '935730000002';
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        BindSubscription(Subscribers);
        OrderJson := LibrarySpfy.BuildReplayableTwoLineOrderJson(ShopifyId, '501', Sku, '502', Sku, false);
        ImportOpenOrder(StoreCode, ShopifyId, OrderJson, Header);
        OrderJson := LibrarySpfy.BuildReplayableTwoLineOrderJson(ShopifyId, '501', Sku, '502', Sku, true);
        InsertOrderEntryWithData(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime(), OrderJson);
        ClosedEntry."Closed Date-Time" := CreateDateTime(WorkDate(), 120000T);
        ClosedEntry."Process Retry Count" := Integration.GetMaxDocRetryCount();
        ClosedEntry.Modify();
        Commit();
        PostingSubs.FailBeforePost(Header.SystemId, '503: Reject\PRIVATE-POST');
        BindSubscription(PostingSubs);
        Capture.Start();

        // [When] Shopify processes the closed order.
        Processor.ProcessLogEntry(ClosedEntry);
        UnbindSubscription(PostingSubs);
        UnbindSubscription(Subscribers);
        Capture.Stop();

        // [Then] Only the posting stage reports the failure and the original diagnostic stays in BC.
        ClosedEntry.Get(ClosedEntry."Entry No.");
        _Assert.ExpectedMessage('503: Reject\PRIVATE-POST', ClosedEntry."Last Error Message");
        _Assert.AreEqual(1, Capture.ExceptionCount(), 'The Shopify retry must not report the posting failure twice.');
        _Assert.IsTrue(Capture.HasExceptionFrames('salesdoc.post sales_post_failed', 'CountAndFailBeforePost'), 'Keep the original posting throw site.');
        _Assert.IsFalse(Capture.Contains('PRIVATE-POST'), 'Exclude the stored posting error.');
        LibrarySpfy.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    /// <summary>Removes what an earlier run of the same test committed, then sets up the simple item order store
    /// with "Delete After Final Post" on.</summary>
    local procedure PrepareStoreThatDeletesAfterFinalPost(ShopifyId: Text[30]; var StoreCode: Code[20]; var Sku: Code[20])
    var
        SpfyStore: Record "NPR Spfy Store";
        NpEcStore: Record "NPR NpEc Store";
        Customer: Record Customer;
        Item: Record Item;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibrarySales: Codeunit "Library - Sales";
        LibraryInventory: Codeunit "Library - Inventory";
        ItemNo: Code[20];
    begin
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);

        // The import builds a real sales order, so the tests use library master data with complete posting setup,
        // as the legacy return tests do.
        LibrarySales.SetStockoutWarning(false);
        LibrarySales.SetCreditWarningsToNoWarnings();
        LibrarySales.CreateCustomer(Customer);
        LibraryInventory.CreateItem(Item);
        Sku := Item."No.";
        NpEcStore.SetRange("Shopify Store Code", StoreCode);
        NpEcStore.FindFirst();
        NpEcStore."Spfy Customer No." := Customer."No.";
        NpEcStore.Modify();

        SpfyStore.Get(StoreCode);
        SpfyStore."Delete After Final Post" := true;
        SpfyStore.Modify();
    end;

    /// <summary>Processes an open entry for the order and checks that it created the sales order the closed entry
    /// is then run against. Returns the sales order no.</summary>
    local procedure ImportOpenOrder(StoreCode: Code[20]; ShopifyId: Text[30]; OrderLineId: Text[30]; Sku: Code[20]; var EcomSalesHeader: Record "NPR Ecom Sales Header"): Code[20]
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
    begin
        exit(ImportOpenOrder(StoreCode, ShopifyId, LibrarySpfyImport.BuildReplayableItemOrderJson(ShopifyId, OrderLineId, Sku, 0), EcomSalesHeader));
    end;

    local procedure ImportOpenOrder(StoreCode: Code[20]; ShopifyId: Text[30]; OrderJson: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"): Code[20]
    var
        OpenEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
    begin
        InsertOrderEntryWithData(OpenEntry, StoreCode, ShopifyId, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime() - 2000, OrderJson);
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction
        // The import asks Shopify whether the order is canceled before it creates a document.
        SpfyOrderCancelStub.SetOrderOpen(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);
        SpfyEventLogDocProcessr.ProcessLogEntries(OpenEntry);
        UnbindSubscription(SpfyOrderCancelStub);

        AssertEntryProcessedWithoutError(OpenEntry."Entry No.");
        FindEcomOrder(ShopifyId, EcomSalesHeader);
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", 'The open entry must have created the sales order.');
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", 'The open entry must have created the sales order.');
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No."), 'The sales order the open entry created must exist.');
        exit(SalesHeader."No.");
    end;

    local procedure InsertReplayableOrderEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; ShopifyId: Text[30]; OrderLineId: Text[30]; Sku: Code[20]; DocStatus: Enum "NPR SpfyAPIDocumentStatus"; EventDateTime: DateTime)
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
    begin
        // A zero-value order needs no payment lines, and the subscribers below skip them because the test store has no payment mapping.
        InsertOrderEntryWithData(LogEntry, StoreCode, ShopifyId, DocStatus, EventDateTime, LibrarySpfyImport.BuildReplayableItemOrderJson(ShopifyId, OrderLineId, Sku, 0));
    end;

    local procedure InsertOrderEntryWithData(var LogEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; ShopifyId: Text[30]; DocStatus: Enum "NPR SpfyAPIDocumentStatus"; EventDateTime: DateTime; OrderJson: JsonToken)
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
    begin
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, DocStatus, EventDateTime);
        // The importer sets the posting date of a closed order from it.
        if DocStatus = DocStatus::Closed then
            LogEntry."Closed Date-Time" := EventDateTime;
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, OrderJson);
        LogEntry.SetRecFilter();
    end;

    local procedure ProcessFirstClosedEntryOnStoreThatReleasesOrders(ShopifyId: Text[30]; OrderLineId: Text[30]; LocationFromFulfillment: Boolean; var SalesHeader: Record "Sales Header")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyOrderCancelStub: Codeunit "NPR Spfy Order Cancel Stub";
        SpfyOrderImportTests: Codeunit "NPR Spfy Order Import Tests";
        AssignedLocations: JsonArray;
        OrderJson: JsonToken;
        StoreCode: Code[20];
        Sku: Code[20];
    begin
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        SetReleaseOrderOnImport(StoreCode, true);
        SetLocationFromFulfillment(StoreCode, LocationFromFulfillment);
        BindSubscription(SpfyOrderImportTests);

        OrderJson := LibrarySpfyImport.BuildReplayableItemOrderJson(ShopifyId, OrderLineId, Sku, 0);
        AddAssignedLocations(OrderJson, AssignedLocations);
        InsertOrderEntryWithData(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime() - 1000, OrderJson);
        Commit();

        SpfyOrderCancelStub.SetOrderOpen(ShopifyId);
        BindSubscription(SpfyOrderCancelStub);
        SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry);
        UnbindSubscription(SpfyOrderCancelStub);
        UnbindSubscription(SpfyOrderImportTests);
        SetReleaseOrderOnImport(StoreCode, false);
        SetLocationFromFulfillment(StoreCode, false);
        Commit();

        AssertEntryProcessedWithoutError(ClosedEntry."Entry No.");
        FindEcomOrder(ShopifyId, EcomSalesHeader);
        _Assert.IsTrue(SalesHeader.Get(SalesHeader."Document Type"::Order, EcomSalesHeader."Created Doc No."), 'A closed order that posted nothing must keep its sales order.');
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);
    end;

    local procedure SetReleaseOrderOnImport(StoreCode: Code[20]; Release: Boolean)
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        NpEcStore: Record "NPR NpEc Store";
    begin
        if not IncEcomSalesDocSetup.Get() then begin
            IncEcomSalesDocSetup.Init();
            IncEcomSalesDocSetup.Insert();
        end;
        IncEcomSalesDocSetup."Release Sale Ord After Prc" := Release;
        IncEcomSalesDocSetup.Modify();
        NpEcStore.SetRange("Shopify Store Code", StoreCode);
        NpEcStore.FindFirst();
        NpEcStore."Release Order on Import" := Release;
        NpEcStore.Modify();
    end;

    local procedure SetLocationFromFulfillment(StoreCode: Code[20]; Enabled: Boolean)
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        SpfyStore.Get(StoreCode);
        SpfyStore."Set Location from Fulfillment" := Enabled;
        SpfyStore.Modify();
        SpfyIntegrationMgt.SetRereadSetup();
    end;

    local procedure AddAssignedLocations(OrderJson: JsonToken; AssignedLocations: JsonArray)
    var
        OrderToken: JsonToken;
    begin
        OrderJson.SelectToken('data.order', OrderToken);
        OrderToken.AsObject().Add('assignedLocations', AssignedLocations);
    end;

    local procedure AssignedLocationJson(OrderLineId: Text; ShopifyLocationId: Text; RemainingQty: Decimal) AssignedLocation: JsonObject
    begin
        AssignedLocation.Add('orderLineId', OrderLineId);
        AssignedLocation.Add('locationId', ShopifyLocationId);
        AssignedLocation.Add('fulfilledQuantity', 0);
        AssignedLocation.Add('remainingQuantity', RemainingQty);
    end;

    local procedure SalesLineLocationCode(SalesOrderNo: Code[20]; ItemNo: Code[20]): Code[10]
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", SalesOrderNo);
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.SetRange("No.", ItemNo);
        _Assert.AreEqual(1, SalesLine.Count(), 'The sales order must have one line for the item.');
        SalesLine.FindFirst();
        exit(SalesLine."Location Code");
    end;

    local procedure FindEcomOrder(ShopifyId: Text[30]; var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Reset();
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetRange("External No.", ShopifyId);
        _Assert.IsTrue(EcomSalesHeader.FindFirst(), 'The import must have created an Ecommerce document.');
    end;

    local procedure AssertEntryProcessedWithoutError(EntryNo: BigInteger)
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
    begin
        LogEntry.Get(EntryNo);
        _Assert.AreEqual(LogEntry."Processing Status"::Processed, LogEntry."Processing Status", 'The entry must end as Processed.');
        _Assert.IsFalse(LogEntry.Postponed, 'The entry must not be postponed.');
        _Assert.AreEqual('', LogEntry."Last Error Message", 'The entry must not carry an error.');
    end;

    /// <summary>Removes what an earlier run of the same test committed, then sets up the store with "Delete After Final Post" on so
    /// that it posts real payment lines: stock for the shipped item, a payment mapping for the card and a Shopify gift card voucher
    /// with 300 on it.</summary>
    local procedure PrepareGiftCardOrderStore(ShopifyId: Text[30]; AuthorizationId: Text[30]; GiftCardSaleId: Text[30]; GiftCardRefundId: Text[30]; var StoreCode: Code[20]; var Sku: Code[20]; var RemovedSku: Code[20])
    var
        Item: Record Item;
        PaymentMapping: Record "NPR Magento Payment Mapping";
        PaymentMethod: Record "Payment Method";
        SalesReceivablesSetup: Record "Sales & Receivables Setup";
        SpfyStore: Record "NPR Spfy Store";
        Voucher: Record "NPR NpRv Voucher";
        VoucherType: Record "NPR NpRv Voucher Type";
        LibraryECommerce: Codeunit "NPR Library - E-Commerce";
        LibraryERM: Codeunit "Library - ERM";
        LibraryInventory: Codeunit "Library - Inventory";
        LibrarySales: Codeunit "Library - Sales";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        NpRvModulePayShopify: Codeunit "NPR NpRv Module Pay. - Shopify";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        ExternalPaymentType: Text;
        PaymentMethodTok: Label 'SPFYEDCARD', Locked = true;
        VoucherTypeTok: Label 'SPFYEDGC', Locked = true;
        VoucherReferenceNoTok: Label 'SPFYEDGCREF01', Locked = true;
        ExternalPaymentTypeTok: Label '%1_%2', Locked = true;
    begin
        CleanupGiftCardOrder(ShopifyId, AuthorizationId, GiftCardSaleId, GiftCardRefundId);
        PrepareStoreThatDeletesAfterFinalPost(ShopifyId, StoreCode, Sku);
        LibraryInventory.CreateItem(Item);
        RemovedSku := Item."No.";
        LibraryECommerce.IncreaseItemInventoryOnLocation(Sku, 10, 'SPFYLOC');
        SalesReceivablesSetup.Get();
        if (SalesReceivablesSetup."Posted Invoice Nos." = '') or (SalesReceivablesSetup."Posted Shipment Nos." = '') then
            LibrarySales.SetPostedNoSeriesInSetup();

        // The order is in the local currency, so the sales order carries no currency code.
        SpfyStore.Get(StoreCode);
        SpfyStore."Currency Blank for LCY" := true;
        SpfyStore.Modify();

        if not PaymentMethod.Get(PaymentMethodTok) then begin
            PaymentMethod.Init();
            PaymentMethod.Code := PaymentMethodTok;
            PaymentMethod.Description := 'Web shop card';
            PaymentMethod."Bal. Account Type" := PaymentMethod."Bal. Account Type"::"G/L Account";
            PaymentMethod."Bal. Account No." := LibraryERM.CreateGLAccountNoWithDirectPosting();
            PaymentMethod.Insert();
        end;
        ExternalPaymentType := LowerCase(StrSubstNo(ExternalPaymentTypeTok, StoreCode, _EditedOrderCardGatewayLbl));
        if not PaymentMapping.Get('Shopify', ExternalPaymentType) then begin
            PaymentMapping.Init();
            PaymentMapping."External Payment Method Code" := 'Shopify';
            PaymentMapping."External Payment Type" := CopyStr(ExternalPaymentType, 1, MaxStrLen(PaymentMapping."External Payment Type"));
            PaymentMapping."Payment Method Code" := PaymentMethod.Code;
            PaymentMapping.Insert();
        end;

        // A Shopify gift card pays only what the order needs and keeps the rest; the default module would take the whole voucher and issue a return voucher.
        LibrarySpfyVoucher.CreateVoucherType(VoucherTypeTok, StoreCode, VoucherType);
        VoucherType."Apply Payment Module" := NpRvModulePayShopify.ModuleCode();
        VoucherType.Modify();
        LibrarySpfyVoucher.CreateVoucher(_EditedOrderVoucherNoLbl, VoucherType.Code, VoucherReferenceNoTok, 300, Voucher);
        LibrarySpfyVoucher.SetVoucherSendFromShopify(Voucher, false);
        SpfyAssignedIDMgt.AssignShopifyID(Voucher.RecordId(), "NPR Spfy ID Type"::"Entry ID", _EditedOrderGiftCardIdLbl, false);
    end;

    /// <summary>Shopify's order as it is stored on the event log entry: a shipped line, a removed line, and a card authorization
    /// held open in full next to a gift card sale of 100 that Shopify partly refunded to the gift card.</summary>
    local procedure GiftCardEditedDownOrderJson(ShopifyId: Text; ShippedLineId: Text; ShippedSku: Code[20]; RemovedLineId: Text; RemovedSku: Code[20]; AuthorizationId: Text; GiftCardSaleId: Text; GiftCardRefundId: Text; GiftCardRefundAmount: Decimal) OrderResponse: JsonToken
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        OrderToken: JsonToken;
        Fulfillments: JsonArray;
        Transactions: JsonArray;
        ShippedLinePrice: Decimal;
        FulfillmentsTok: Label '[{"id":"gid://shopify/Fulfillment/1","status":"SUCCESS","displayStatus":"FULFILLED","createdAt":"2026-10-08T14:00:00Z","updatedAt":"2026-10-08T14:00:01Z","orderId":"gid://shopify/Order/%1","fulfillmentLineItems":[{"cursor":"a","node":{"id":"gid://shopify/FulfillmentLineItem/1","quantity":1,"lineItem":{"id":"gid://shopify/LineItem/%2","currentQuantity":1,"variant":{"price":"%3"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0,"isGiftCard":false,"originalUnitPriceSet":{"presentmentMoney":{"amount":"%3"}}}}}]}]', Locked = true;
        AuthorizationTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"AUTHORIZATION","status":"SUCCESS","gateway":"%2","paymentId":"pay-%1","processedAt":"2026-10-08T13:39:20Z","amountSet":%3,"totalUnsettledSet":%3,"receiptJson":"{}"}', Locked = true;
        GiftCardSaleTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"SALE","status":"SUCCESS","gateway":"gift_card","processedAt":"2026-10-08T13:39:19Z","amountSet":%2,"receiptJson":"{\"gift_card_id\":\"gid://shopify/GiftCard/%3\"}"}', Locked = true;
        GiftCardRefundTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"REFUND","status":"SUCCESS","gateway":"gift_card","processedAt":"2026-10-09T09:00:00Z","parentTransaction":{"id":"gid://shopify/OrderTransaction/%2","kind":"SALE"},"amountSet":%3,"receiptJson":"{}"}', Locked = true;
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        ShippedLinePrice := 16.5;
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId,
            '[' + LibrarySpfyImport.ItemLineNodeText(ShippedLineId, ShippedSku, ShippedLinePrice, 1, 0, '[]') + ',' + LibrarySpfyImport.RemovedLineNodeText(RemovedLineId, RemovedSku, 732.6, 1, false, 1, 0) + ']', '[]');
        OrderResponse.SelectToken('data.order', OrderToken);

        Fulfillments.ReadFrom(StrSubstNo(FulfillmentsTok, ShopifyId, ShippedLineId, Format(ShippedLinePrice, 0, 9)));
        OrderToken.AsObject().Add('fulfillments', Fulfillments);

        Transactions.ReadFrom(StrSubstNo(TransactionsTok,
            StrSubstNo(AuthorizationTok, AuthorizationId, _EditedOrderCardGatewayLbl, MoneySetJson(649.1)),
            StrSubstNo(GiftCardSaleTok, GiftCardSaleId, MoneySetJson(100), _EditedOrderGiftCardIdLbl),
            StrSubstNo(GiftCardRefundTok, GiftCardRefundId, GiftCardSaleId, MoneySetJson(GiftCardRefundAmount))));
        OrderToken.AsObject().Replace('transactions', Transactions);
    end;

    /// <summary>A Shopify money set in the local currency, so amounts post unconverted.</summary>
    local procedure MoneySetJson(Amount: Decimal): Text
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
        MoneySetTok: Label '{"presentmentMoney":{"amount":"%1","currencyCode":"%2"},"shopMoney":{"amount":"%1","currencyCode":"%2"}}', Locked = true;
    begin
        GeneralLedgerSetup.Get();
        exit(StrSubstNo(MoneySetTok, Format(Amount, 0, 9), GeneralLedgerSetup."LCY Code"));
    end;

    local procedure PaymentLinesAmount(DocumentTableNo: Integer; DocumentType: Enum "Sales Document Type"; DocumentNo: Code[20]; PaymentType: Enum "NPR Magento Payment Type"): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", DocumentTableNo);
        PaymentLine.SetRange("Document Type", DocumentType);
        PaymentLine.SetRange("Document No.", DocumentNo);
        PaymentLine.SetRange("Payment Type", PaymentType);
        PaymentLine.CalcSums(Amount);
        exit(PaymentLine.Amount);
    end;

    /// <summary>Removes what the gift card order tests commit: the order's sales documents, log entries and Ecommerce document, the
    /// links of its posted documents and of its transactions' payment lines, and the gift card voucher with its entries and
    /// reservations.</summary>
    local procedure CleanupGiftCardOrder(ShopifyId: Text[30]; AuthorizationId: Text[30]; GiftCardSaleId: Text[30]; GiftCardRefundId: Text[30])
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        Voucher: Record "NPR NpRv Voucher";
        VoucherEntry: Record "NPR NpRv Voucher Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        TransactionIds: List of [Text[30]];
        TransactionId: Text[30];
    begin
        LibrarySpfyImport.CleanupCommittedPostedOrderIds(ShopifyId);
        LibrarySpfyImport.CleanupCommittedSimpleItemOrder(ShopifyId);

        // The Ecommerce document goes without its payment lines, and the import refuses a payment line whose Shopify id already exists.
        EcomSalesPmtLine.SetFilter("Shopify ID", '%1|%2|%3', AuthorizationId, GiftCardSaleId, GiftCardRefundId);
        if not EcomSalesPmtLine.IsEmpty() then
            EcomSalesPmtLine.DeleteAll();

        // A transaction's line on an earlier run's invoice would count as already taken from it.
        TransactionIds.Add(AuthorizationId);
        TransactionIds.Add(GiftCardSaleId);
        TransactionIds.Add(GiftCardRefundId);
        foreach TransactionId in TransactionIds do begin
            SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR Magento Payment Line", "NPR Spfy ID Type"::"Entry ID", TransactionId, ShopifyAssignedID);
            if not ShopifyAssignedID.IsEmpty() then
                ShopifyAssignedID.DeleteAll();
        end;

        VoucherEntry.SetRange("Voucher No.", _EditedOrderVoucherNoLbl);
        if not VoucherEntry.IsEmpty() then
            VoucherEntry.DeleteAll();
        NpRvSalesLine.SetRange("Voucher No.", _EditedOrderVoucherNoLbl);
        if not NpRvSalesLine.IsEmpty() then
            NpRvSalesLine.DeleteAll();
        if Voucher.Get(_EditedOrderVoucherNoLbl) then
            Voucher.Delete();
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR NpRv Voucher", "NPR Spfy ID Type"::"Entry ID", _EditedOrderGiftCardIdLbl, ShopifyAssignedID);
        if not ShopifyAssignedID.IsEmpty() then
            ShopifyAssignedID.DeleteAll();
        Commit();
    end;

    // The test store has no payment mapping or gateway, and these tests are about the sales order, not its payments.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Spfy Integration Events", 'OnBeforeInsertEcommerceSalesPaymentLines', '', false, false)]
    local procedure SkipEcommercePaymentLines(ShopifyStoreCode: Code[20]; OrderJsonToken: JsonToken; var EcomSalesHeader: Record "NPR Ecom Sales Header"; var Handled: Boolean)
    begin
        Handled := true;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Spfy Integration Events", 'OnBeforeUpdatePaymentLines', '', false, false)]
    local procedure SkipPaymentLineUpdate(ShopifyStoreCode: Code[20]; PaymentLinesJsonToken: JsonToken; var SalesHeader: Record "Sales Header"; var Handled: Boolean)
    begin
        Handled := true;
    end;

    [Test]
    procedure VirtualItems_CaptureDisabledAndNotCapturedExternally_Refused()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        PaymentTok: Label 'SPFYCARD', Locked = true;
    begin
        // [SCENARIO] A virtual item must not be issued before the customer has paid for it. With capture requests
        // disabled for the store, the payment can only count as settled when the mapping says it is captured
        // outside Business Central. Neither holds here, so the import refuses instead of issuing a voucher that
        // nobody paid for.
        StoreCode := 'SPFYCAP1';
        ShopifyId := '917000000001';
        // The store is enabled and the integration is on, so the only thing switching capture requests off is the
        // store's own field. A bare CreateStore would leave the store disabled and the check would refuse for that
        // reason instead - passing without proving anything about the setting this test is named after.
        LibrarySpfyImport.EnableStoreWithCaptureRequestsOff(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.CreateEcomDocWithVirtualItemAndCardPayment(StoreCode, ShopifyId, PaymentTok, false, EcomSalesHeader);

        // [WHEN] the import checks whether the virtual items can be captured
        asserterror SpfyEcomSalesDocImport.CheckVirtualItemsCanBeCaptured(EcomSalesHeader, LogEntry);

        // [THEN] it refuses and names the setup that has to change
        Assert.ExpectedError('cannot be issued before the payment has been captured');
    end;

    [Test]
    procedure VirtualItems_CapturedExternally_Allowed()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        PaymentTok: Label 'SPFYEXTCARD', Locked = true;
    begin
        // [SCENARIO] Same setup, except the payment mapping declares the payment is captured outside Business
        // Central. Then there is nothing for the integration to capture and the virtual items may be issued.
        StoreCode := 'SPFYCAP2';
        ShopifyId := '917000000002';
        LibrarySpfyImport.EnableStoreWithCaptureRequestsOff(StoreCode); // same setup as the refusing test
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.CreateEcomDocWithVirtualItemAndCardPayment(StoreCode, ShopifyId, PaymentTok, true, EcomSalesHeader);

        // [GIVEN] the fixture really reaches the branch under test. The check exits early on three separate
        // conditions, so without these the test would be green on an emptied check body, on a document with no
        // virtual items, and on a payment-line filter that matches nothing.
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        Assert.IsTrue(EcomSalesHeader."Virtual Items Exist", 'The document must carry virtual items, or the check exits before it looks at any payment.');
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesPmtLine.SetRange("Payment Method Type", EcomSalesPmtLine."Payment Method Type"::"Payment Method");
        EcomSalesPmtLine.SetFilter(Amount, '<>%1', 0);
        Assert.AreEqual(1, EcomSalesPmtLine.Count(), 'Exactly one payment line must match the filters the check itself applies.');
        Assert.IsTrue(PaymentMapping.Get(PaymentTok, PaymentTok), 'The payment mapping the payment line resolves to must exist.');
        Assert.IsTrue(PaymentMapping."Captured Externally", 'The mapping must be marked as captured externally - that is the only thing that allows the issue here.');

        // [WHEN + THEN] the check passes without raising
        SpfyEcomSalesDocImport.CheckVirtualItemsCanBeCaptured(EcomSalesHeader, LogEntry);
    end;

    [Test]
    procedure Capture_EcommerceLineBlocked_RaisesTheReason()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        PaymentTok: Label 'SPFYPGCARD1', Locked = true;
    begin
        // [SCENARIO] A capture that cannot be sent has to be raised as an error when the payment line belongs to an
        // ecommerce document. The ecommerce pipeline never reads the gateway response - it only sees whether the
        // gateway errored - so returning quietly leaves the payment line uncaptured, the document without an error
        // message, and the import free to post a document nobody has paid for.
        StoreCode := 'SPFYPG1';
        ShopifyId := '919000000001';
        LibrarySpfyImport.EnableStoreWithCaptureRequestsOff(StoreCode);
        // The event log entry is the only thing that resolves the store code for an ecommerce document (that branch
        // never sets a RecordId for the assigned-id fallback to read). Without it the store code would be blank and
        // the capture would be refused because no store matched, not because of the store's own setting.
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.CreateEcomDocWithGatewayPaymentLine(StoreCode, ShopifyId, PaymentTok, false, 0D, false, EcomSalesHeader, PaymentLine);
        LibrarySpfyImport.InitEcomCaptureRequest(EcomSalesHeader, PaymentLine, TempRequest);

        // [GIVEN] the integration is on for this store and capture requests are the only thing switched off
        Assert.IsTrue(SpfyIntegrationMgt.IsEnabled("NPR Spfy Integration Area"::" ", StoreCode), 'The store must be integrated, or the block below would prove nothing about capture requests.');
        Assert.IsFalse(SpfyIntegrationMgt.IsEnabled("NPR Spfy Integration Area"::"Payment Capture Requests", StoreCode), 'Capture requests must be off for this store.');

        // [WHEN] the gateway is asked to capture that payment line
        asserterror SpfyPaymentGatewayHdlr.Capture(TempRequest, TempResponse);

        // [THEN] the reason reaches the caller as an error instead of only the interaction log
        Assert.ExpectedError('Either sending capture requests is disabled');
    end;

    [Test]
    procedure Capture_EcommerceLineAlreadyCaptured_IsNotBlocked()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        PaymentLine: Record "NPR Magento Payment Line";
        RequestedPaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        RequestedShopifyId: Text[30];
        CapturedTok: Label 'SPFYPGEXT2', Locked = true;
        RequestedTok: Label 'SPFYPGREQ2', Locked = true;
    begin
        // [SCENARIO] The block is only for a payment that still has to be captured. A line that is already captured -
        // which is how an externally captured mapping arrives, born with "Date Captured" stamped from the document's
        // received date - and a line whose capture is already in flight both have nothing left to capture, so the
        // disabled setting must not turn them into an import failure.
        StoreCode := 'SPFYPG2';
        ShopifyId := '919000000002';
        RequestedShopifyId := '919000000012';
        LibrarySpfyImport.EnableStoreWithCaptureRequestsOff(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.CreateEcomDocWithGatewayPaymentLine(StoreCode, ShopifyId, CapturedTok, true, WorkDate(), false, EcomSalesHeader, PaymentLine);
        LibrarySpfyImport.InitEcomCaptureRequest(EcomSalesHeader, PaymentLine, TempRequest);

        // [GIVEN] the line really is captured. A fixture that left this at 0D would be blocked by the guard, and the
        // test would report a failure for the one configuration the guard exists to protect.
        Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'An externally captured line must carry a capture date.');

        // [WHEN] the gateway is asked to capture that line
        SpfyPaymentGatewayHdlr.Capture(TempRequest, TempResponse);

        // [THEN] it returns without raising, and the refusal is still reported through the response. Both halves are
        // asserted: without the response check this test would also be green if the capture had gone through to
        // Shopify instead of being blocked, which is a different behaviour with the same silence.
        Assert.IsFalse(TempResponse."Response Success", 'The capture is still blocked - it must not be reported as accepted.');
        Assert.AreEqual(TempResponse."Reported Operation Status"::Failure, TempResponse."Reported Operation Status", 'The blocked capture must still report a failed operation.');

        // [WHEN] the same happens for a line whose capture was already requested
        Clear(TempResponse);
        LibrarySpfyImport.CreateEcomDocWithGatewayPaymentLine(StoreCode, RequestedShopifyId, RequestedTok, false, 0D, true, EcomSalesHeader, RequestedPaymentLine);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, RequestedShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InitEcomCaptureRequest(EcomSalesHeader, RequestedPaymentLine, TempRequest);
        Assert.IsTrue(RequestedPaymentLine."Capture Requested", 'The second line must carry a capture request, which is the other half of the guard.');

        // [THEN] that one is not blocked either, and reports the same way
        SpfyPaymentGatewayHdlr.Capture(TempRequest, TempResponse);
        Assert.IsFalse(TempResponse."Response Success", 'A capture already in flight must not be reported as accepted either.');
        Assert.AreEqual(TempResponse."Reported Operation Status"::Failure, TempResponse."Reported Operation Status", 'A capture already in flight must still report a failed operation.');
    end;

    [Test]
    procedure Capture_LegacyPaymentLineBlocked_ExitsSilently()
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The legacy flow reads the gateway response, and its own post-invoice route only reports a blocked
        // capture with a message. Its payment lines never carry an ecommerce sale id, and that is exactly what keeps
        // the ecommerce error off this path: the block must stay a failed response, not an error.
        StoreCode := 'SPFYPG3';
        ShopifyId := '919000000003';
        LibrarySpfyImport.EnableStoreWithCaptureRequestsOff(StoreCode);
        LibrarySpfyImport.CreateLegacySalesDocWithGatewayPaymentLine(StoreCode, 'SPFYPG-L03', ShopifyId, SalesHeader, PaymentLine);
        TempRequest.Init();
        TempRequest."Document Table No." := Database::"Sales Header";
        TempRequest."Document System Id" := SalesHeader.SystemId;
        TempRequest."Payment Line System Id" := PaymentLine.SystemId;

        // [GIVEN] the line is not linked to an ecommerce document
        Assert.IsTrue(IsNullGuid(PaymentLine."NPR Inc Ecom Sale Id"), 'A legacy payment line must not carry an ecommerce sale id.');

        // [WHEN] the gateway is asked to capture it
        SpfyPaymentGatewayHdlr.Capture(TempRequest, TempResponse);

        // [THEN] it does not raise, and reports the refusal through the response
        Assert.IsFalse(TempResponse."Response Success", 'A blocked capture must not be reported as accepted.');
        Assert.AreEqual(TempResponse."Reported Operation Status"::Failure, TempResponse."Reported Operation Status", 'A blocked capture must report a failed operation.');
    end;

    [Test]
    procedure UpdateSalesLines_VirtualItemQuantityChanged_Errors()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        OrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A virtual item was already provisioned - its voucher issued against the quantity on the line -
        // so a quantity that no longer matches cannot be followed silently. The import stops and hands it over,
        // the same answer the path for lines that do have a fulfillment gives.
        StoreCode := 'SPFYQTY4';
        ShopifyId := '916000000004';
        OrderLineId := '916000000401';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);
        // A ticket item, not a gift card: gift-card order lines are put into the fulfillment buffer by
        // CacheGiftCardOrderLine, so they are handled by the fulfilled path and never reach the guard tested here.
        LibrarySpfyImport.MakeItemATicketItem(SalesLine."No.");

        // [WHEN] the order comes back saying that virtual line now holds 5 units, with no fulfillment
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(OrderLineId, SalesLine."No.", 100, 5, '[]') + ']', '[]');
        asserterror SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] it stops. Nothing is read back afterwards on purpose: an error inside asserterror rolls the whole
        // transaction back, fixture included, so any assertion about the line would be asserting against data that
        // no longer exists - and the rollback itself already guarantees nothing was rewritten.
        Assert.ExpectedError('It is not possible to change virtual items');
    end;

    [Test]
    procedure UpdateSalesLines_CancelledFulfillment_QuantityFollowsTheOrder()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        UpdatedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExpectedQty: Decimal;
        OrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A fulfillment for 3 of the 5 ordered units left the line at quantity 3. The fulfillment is then
        // cancelled in Shopify, so the line comes back with no fulfillment at all. The quantity has to follow the
        // order (5), not the fulfillment that no longer exists - otherwise the document keeps reserving 3 units
        // nobody is shipping, and anyone posting the rest by hand ships them.
        StoreCode := 'SPFYQTY3';
        ShopifyId := '916000000003';
        OrderLineId := '916000000301';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 100, SalesHeader, SalesLine);
        SalesLine.Validate(Quantity, 3); // what the earlier fulfillment left behind
        SalesLine.Modify(true);

        // [WHEN] the order comes back with 5 units on that line and no fulfillments
        // The SKU is the item the fixture just created, not a literal: the line has to resolve back to that item or
        // the quantity correction is skipped and this test would pass or fail on what another test left behind.
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyId, '[' + LibrarySpfyImport.ItemLineNodeText(OrderLineId, SalesLine."No.", 100, 5, '[]') + ']', '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the line carries what the order says, and still has nothing to post
        UpdatedLine.Get(SalesLine."Document Type", SalesLine."Document No.", SalesLine."Line No.");
        ExpectedQty := 5;
        Assert.AreEqual(ExpectedQty, UpdatedLine.Quantity, 'The quantity must follow the order, not the cancelled fulfillment.');
        ExpectedQty := 0;
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Ship", 'Nothing is fulfilled, so nothing may be shipped.');
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Invoice", 'Nothing is fulfilled, so nothing may be invoiced.');
    end;

    [Test]
    procedure ExpandSelectionToSiblings_EmptySelection_ReturnsNothing()
    var
        ExistingEntry: Record "NPR Spfy Event Log Entry";
        ExpandedEntries: Record "NPR Spfy Event Log Entry";
        SelectedEntries: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
    begin
        // [SCENARIO] Nothing selected must expand to nothing. Returning an unfiltered record instead would hand the
        // page actions every log entry in the database - processing all of them, or discarding all their order data.
        StoreCode := 'SPFYLOGEX';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(ExistingEntry, StoreCode, '915000000001', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());

        // [WHEN] an empty selection is expanded
        SelectedEntries.SetRange("Entry No.", 0); // no entry can have number zero
        SpfyEventLogMgt.ExpandSelectionToSiblings(SelectedEntries, ExpandedEntries);

        // [THEN] the result is empty, not the whole table. Asserted through FindSet, which honours the marks the
        // expansion sets; IsEmpty answers on the filters alone and would not see them.
        Assert.IsFalse(ExpandedEntries.FindSet(), 'An empty selection must not expand to any entry.');
    end;

    [Test]
    procedure ExpandSelectionToSiblings_PullsOpenAndClosedSiblings()
    var
        CancelledEntry: Record "NPR Spfy Event Log Entry";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        ExpandedEntries: Record "NPR Spfy Event Log Entry";
        OpenEntry: Record "NPR Spfy Event Log Entry";
        OtherOrderEntry: Record "NPR Spfy Event Log Entry";
        SelectedEntries: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        ClosedFound: Boolean;
        OpenFound: Boolean;
        CancelledFound: Boolean;
        OtherOrderFound: Boolean;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Selecting the closed entry of an order pulls in its open sibling, because the closed one cannot
        // complete while the open one is pending. A cancelled sibling and another order stay out.
        StoreCode := 'SPFYLOGEY';
        ShopifyId := '915000000002';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(OpenEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(CancelledEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Cancelled, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(OtherOrderEntry, StoreCode, '915000000003', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());

        // [WHEN] only the closed entry is selected
        SelectedEntries.SetRange("Entry No.", ClosedEntry."Entry No.");
        SpfyEventLogMgt.ExpandSelectionToSiblings(SelectedEntries, ExpandedEntries);

        // [THEN] the open sibling comes along, the cancelled one and another order do not.
        // Membership is tested by iterating: Record.Get() reads by primary key and ignores both filters and marks,
        // so it answers "does this row exist" - not "is it in the expanded set" - and would pass for every entry.
        Assert.IsTrue(ExpandedEntries.FindSet(), 'The expansion must return something.');
        repeat
            case ExpandedEntries."Entry No." of
                ClosedEntry."Entry No.":
                    ClosedFound := true;
                OpenEntry."Entry No.":
                    OpenFound := true;
                CancelledEntry."Entry No.":
                    CancelledFound := true;
                OtherOrderEntry."Entry No.":
                    OtherOrderFound := true;
            end;
        until ExpandedEntries.Next() = 0;

        Assert.IsTrue(ClosedFound, 'The selected entry must be included.');
        Assert.IsTrue(OpenFound, 'The open sibling must be included.');
        Assert.IsFalse(CancelledFound, 'A cancelled sibling must not be pulled in.');
        Assert.IsFalse(OtherOrderFound, 'Another order must not be pulled in.');
    end;

    [Test]
    procedure ExpandSelectionToSiblings_ScopedByStoreAndDocType()
    var
        SelectedEntry: Record "NPR Spfy Event Log Entry";
        SameStoreSameTypeSibling: Record "NPR Spfy Event Log Entry";
        OtherStoreEntry: Record "NPR Spfy Event Log Entry";
        OtherDocTypeEntry: Record "NPR Spfy Event Log Entry";
        ExpandedEntries: Record "NPR Spfy Event Log Entry";
        SelectedEntries: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        SelectedFound: Boolean;
        SameStoreSameTypeFound: Boolean;
        OtherStoreFound: Boolean;
        OtherDocTypeFound: Boolean;
        StoreCode1: Code[20];
        StoreCode2: Code[20];
        ShopifyId: Text[30];
        ExpectedCount: Integer;
    begin
        // [SCENARIO] Thread 50 nit 11: ExpandSelectionToSiblings must scope by Store Code AND Document Type.
        // A same-Shopify-ID entry in another store, or of another Document Type, must not be pulled into the
        // expansion - otherwise selecting one store's order would drag in another store's log, or reprocessing
        // an Order would sweep in the paired Return Order and vice versa.
        StoreCode1 := 'SPFYLOGSC1';
        StoreCode2 := 'SPFYLOGSC2';
        ShopifyId := '930000000001';
        LibrarySpfyImport.CreateStore(StoreCode1);
        LibrarySpfyImport.CreateStore(StoreCode2);

        // [GIVEN] four entries sharing the same Shopify ID: the selected Open row in STORE1/Order, a closed
        // sibling in STORE1/Order (must expand), a same-ID Open row in STORE2 (must not expand - different
        // store), and a same-ID Open Return Order in STORE1 (must not expand - different doc type).
        LibrarySpfyImport.InsertOrderLogEntry(SelectedEntry, StoreCode1, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(SameStoreSameTypeSibling, StoreCode1, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(OtherStoreEntry, StoreCode2, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(OtherDocTypeEntry, StoreCode1, ShopifyId, "NPR SpfyEventLogDocType"::"Return Order", "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());

        // [WHEN] only the STORE1/Order/Open entry is selected
        SelectedEntries.SetRange("Entry No.", SelectedEntry."Entry No.");
        SpfyEventLogMgt.ExpandSelectionToSiblings(SelectedEntries, ExpandedEntries);

        // [THEN] only the selected entry and its same-store, same-doc-type sibling are in the expansion.
        // Membership is tested by iterating: Record.Get() reads by primary key and ignores both filters and
        // marks, so it answers "does this row exist" - not "is it in the expanded set" - and would pass for
        // every entry.
        Assert.IsTrue(ExpandedEntries.FindSet(), 'The expansion must return something.');
        repeat
            case ExpandedEntries."Entry No." of
                SelectedEntry."Entry No.":
                    SelectedFound := true;
                SameStoreSameTypeSibling."Entry No.":
                    SameStoreSameTypeFound := true;
                OtherStoreEntry."Entry No.":
                    OtherStoreFound := true;
                OtherDocTypeEntry."Entry No.":
                    OtherDocTypeFound := true;
            end;
        until ExpandedEntries.Next() = 0;

        ExpectedCount := 2;
        Assert.AreEqual(ExpectedCount, ExpandedEntries.Count(), 'Only the selected entry and its same-store, same-doc-type sibling belong in the expansion.');
        Assert.IsTrue(SelectedFound, 'The selected entry must be included.');
        Assert.IsTrue(SameStoreSameTypeFound, 'The same-store, same-doc-type sibling must be included.');
        Assert.IsFalse(OtherStoreFound, 'A same-Shopify-ID entry from another store must not be pulled in.');
        Assert.IsFalse(OtherDocTypeFound, 'A same-Shopify-ID entry of another Document Type must not be pulled in.');
    end;

    [Test]
    procedure DiscardStoredOrderData_Selection_DiscardsEveryEntry()
    var
        ErrorEntry: Record "NPR Spfy Event Log Entry";
        PostponedEntry: Record "NPR Spfy Event Log Entry";
        ProcessedEntry: Record "NPR Spfy Event Log Entry";
        ReadyEntry: Record "NPR Spfy Event Log Entry";
        SelectedEntries: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        DiscardedCount: Integer;
        ExpectedCount: Integer;
    begin
        // [SCENARIO] "Get Order from Shopify and Process" guarantees a fresh order, so every selected entry loses
        // its stored order data whatever its processing status - nothing stale may survive to be replayed.
        StoreCode := 'SPFYLOGDA';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(ErrorEntry, StoreCode, '911000000001', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetFailedWithOrderData(ErrorEntry, 3);
        LibrarySpfyImport.InsertOrderLogEntry(ReadyEntry, StoreCode, '911000000002', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetProcessingStateWithOrderData(ReadyEntry, ReadyEntry."Processing Status"::Ready, 3);
        LibrarySpfyImport.InsertOrderLogEntry(PostponedEntry, StoreCode, '911000000003', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetProcessingStateWithOrderData(PostponedEntry, PostponedEntry."Processing Status"::Postponed, 3);
        LibrarySpfyImport.InsertOrderLogEntry(ProcessedEntry, StoreCode, '911000000004', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetProcessingStateWithOrderData(ProcessedEntry, ProcessedEntry."Processing Status"::Processed, 3);

        // [WHEN] all four entries are selected for a fresh download
        SelectedEntries.SetRange("Store Code", StoreCode);
        DiscardedCount := SpfyEventLogMgt.DiscardStoredOrderData(SelectedEntries);

        // [THEN] all four lost their stored order data
        ExpectedCount := 4;
        Assert.AreEqual(ExpectedCount, DiscardedCount, 'Every selected entry must be counted.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(ErrorEntry."Entry No."), 'A failed entry must be downloaded again.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(ReadyEntry."Entry No."), 'A Ready entry must be downloaded again.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(PostponedEntry."Entry No."), 'A Postponed entry must be downloaded again.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(ProcessedEntry."Entry No."), 'A Processed entry must be downloaded again.');

        // [THEN] and each of them is restarted: retries back to zero and the wait lifted
        PostponedEntry.Find();
        ExpectedCount := 0;
        Assert.AreEqual(ExpectedCount, PostponedEntry."Process Retry Count", 'The retry count must be reset.');
        Assert.IsFalse(PostponedEntry.Postponed, 'The entry must no longer be postponed.');
        Assert.AreEqual(0DT, PostponedEntry."Not Before Date-Time", 'The wait must be lifted.');
    end;

    [Test]
    procedure DiscardStoredOrderData_MarkerRollback_OnlyAffectsFailedEntries()
    var
        ErrorEntry: Record "NPR Spfy Event Log Entry";
        PostponedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        DiscardedCount: Integer;
        ExpectedCount: Integer;
    begin
        // [SCENARIO] Moving an import marker back is an automatic, store-wide gesture, so unlike the page action it
        // only touches entries in Error. A Postponed entry is waiting on purpose and must keep its backoff.
        StoreCode := 'SPFYLOGDD';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(ErrorEntry, StoreCode, '911000000005', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetFailedWithOrderData(ErrorEntry, 3);
        LibrarySpfyImport.InsertOrderLogEntry(PostponedEntry, StoreCode, '911000000006', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetProcessingStateWithOrderData(PostponedEntry, PostponedEntry."Processing Status"::Postponed, 3);

        // [WHEN] the store's order marker is rewound
        DiscardedCount := SpfyEventLogMgt.DiscardStoredOrderData(StoreCode, "NPR SpfyEventLogDocType"::Order);

        // [THEN] only the failed entry is affected
        ExpectedCount := 1;
        Assert.AreEqual(ExpectedCount, DiscardedCount, 'Only the entry in Error may be counted.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(ErrorEntry."Entry No."), 'The failed entry must be downloaded again.');
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(PostponedEntry."Entry No."), 'A Postponed entry must keep waiting.');
        PostponedEntry.Find();
        ExpectedCount := 3;
        Assert.AreEqual(ExpectedCount, PostponedEntry."Process Retry Count", 'The backoff of a Postponed entry must not be cancelled.');
        Assert.IsTrue(PostponedEntry.Postponed, 'A Postponed entry must stay postponed.');
    end;

    [Test]
    procedure DiscardStoredOrderData_BoundedByStoreAndDocTypeOnly()
    var
        InScopeEntry: Record "NPR Spfy Event Log Entry";
        OtherDocTypeEntry: Record "NPR Spfy Event Log Entry";
        OtherStoreEntry: Record "NPR Spfy Event Log Entry";
        TooOldEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        AnHourAgo: DateTime;
        StoreCode: Code[20];
        OtherStoreCode: Code[20];
        DiscardedCount: Integer;
        ExpectedCount: Integer;
    begin
        // [SCENARIO] The store-wide variant is bounded by the store and by the document type, and by nothing else -
        // rewinding one store's order marker must reach every failed entry of that store and document type, and
        // nothing outside it.
        StoreCode := 'SPFYLOGDB';
        OtherStoreCode := 'SPFYLOGDC';
        AnHourAgo := CurrentDateTime() - 3600000;
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.CreateStore(OtherStoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(InScopeEntry, StoreCode, '912000000001', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetFailedWithOrderData(InScopeEntry, 3);
        LibrarySpfyImport.InsertOrderLogEntry(TooOldEntry, StoreCode, '912000000002', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, AnHourAgo - 3600000);
        LibrarySpfyImport.SetFailedWithOrderData(TooOldEntry, 3);
        LibrarySpfyImport.InsertOrderLogEntry(OtherDocTypeEntry, StoreCode, '912000000003', "NPR SpfyEventLogDocType"::"Return Order", "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetFailedWithOrderData(OtherDocTypeEntry, 3);
        LibrarySpfyImport.InsertOrderLogEntry(OtherStoreEntry, OtherStoreCode, '912000000004', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.SetFailedWithOrderData(OtherStoreEntry, 3);

        // [WHEN] the order marker of the first store is rewound
        DiscardedCount := SpfyEventLogMgt.DiscardStoredOrderData(StoreCode, "NPR SpfyEventLogDocType"::Order);

        // [THEN] every failed order entry of that store is discarded, whatever its creation time, and nothing else is.
        // The old entry is the point: the marker is an updated_at watermark while an entry only carries the order's
        // createdAt, so bounding the discard on creation time would keep the stale payload on exactly the orders a
        // rewind has to refresh - the ones created long ago but updated recently.
        ExpectedCount := 2;
        Assert.AreEqual(ExpectedCount, DiscardedCount, 'Both failed order entries of that store must be counted.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(InScopeEntry."Entry No."), 'The in-scope entry must be discarded.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(TooOldEntry."Entry No."), 'An entry created long ago must be discarded too - it may have been updated since.');
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(OtherDocTypeEntry."Entry No."), 'A return order entry must be left alone.');
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(OtherStoreEntry."Entry No."), 'Another store must be left alone.');
    end;

    [Test]
    procedure SetLastOrdersImportedAt_MovedBack_DiscardsEveryFailedEntry()
    var
        SpfyStore: Record "NPR Spfy Store";
        InScopeEntry: Record "NPR Spfy Event Log Entry";
        TooOldEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        NowDT: DateTime;
        NewMarker: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] Moving the orders import marker back makes the job queue re-read that period, so the stored order
        // data of the store's failed entries is discarded and downloaded again - regardless of when the order was
        // created. The marker is an updated_at watermark while an entry only carries the order's createdAt, so bounding
        // the discard on creation time would keep the stale payload on the orders a rewind has to refresh: the ones
        // created before the new marker but updated after it.
        StoreCode := 'SPFYLOGM1';
        // Whole seconds: a DateTime is stored with about 3 ms of granularity, so a value carrying milliseconds
        // does not read back exactly as written and a rewrite of "the same" marker looks like a rollback. Shopify's
        // own updatedAt has second resolution, so this also matches what production ever stores.
        NowDT := RoundDateTime(CurrentDateTime(), 1000);
        NewMarker := NowDT - 7200000; // two hours ago
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(NowDT);
        LibrarySpfyImport.InsertOrderLogEntry(InScopeEntry, StoreCode, '913000000001', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, NowDT - 3600000);
        LibrarySpfyImport.SetFailedWithOrderData(InScopeEntry, 3);
        LibrarySpfyImport.InsertOrderLogEntry(TooOldEntry, StoreCode, '913000000002', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, NowDT - 10800000);
        LibrarySpfyImport.SetFailedWithOrderData(TooOldEntry, 3);

        // [WHEN] the operator moves the marker back through the store card gesture: the page first calls the codeunit
        // to rewind (which discards the stored order data of the store's failed entries) and then writes the marker
        // via the setter as a pure store.
        SpfyEventLogMgt.RewindImportMarker(StoreCode, "NPR SpfyEventLogDocType"::Order, NewMarker);
        SpfyStore.SetLastOrdersImportedAt(NewMarker);

        // [THEN] the marker is stored and every failed entry of the store loses its stored order data
        Assert.AreEqual(NewMarker, LastOrdersImportedAt(StoreCode), 'The new marker must be stored.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(InScopeEntry."Entry No."), 'An entry from the re-read period must be downloaded again.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(TooOldEntry."Entry No."), 'An entry created before the new marker must be downloaded again too - its order may have been updated after the marker.');
    end;

    [Test]
    procedure SetLastOrdersImportedAt_MovedForwardOrUnchanged_KeepsStoredData()
    var
        SpfyStore: Record "NPR Spfy Store";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        Assert: Codeunit Assert;
        NowDT: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] Only a rollback discards. The normal forward movement of the marker (and rewriting the same
        // value) must leave the failed entries and their stored order data alone.
        StoreCode := 'SPFYLOGM2';
        // Whole seconds: a DateTime is stored with about 3 ms of granularity, so a value carrying milliseconds
        // does not read back exactly as written and a rewrite of "the same" marker looks like a rollback. Shopify's
        // own updatedAt has second resolution, so this also matches what production ever stores.
        NowDT := RoundDateTime(CurrentDateTime(), 1000);
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(NowDT - 7200000);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, '913000000003', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, NowDT - 3600000);
        LibrarySpfyImport.SetFailedWithOrderData(LogEntry, 3);
        // Asserted before the act, so a failure below can only mean the marker write discarded it - not that the
        // fixture never stored anything in the first place.
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(LogEntry."Entry No."), 'The fixture must start with stored order data.');

        // [WHEN] the marker is written again unchanged and then moved forward
        SpfyStore.SetLastOrdersImportedAt(NowDT - 7200000);
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(LogEntry."Entry No."), 'Rewriting the same marker must not discard anything.');
        SpfyStore.SetLastOrdersImportedAt(NowDT);

        // [THEN] the marker moved and the stored order data survived
        Assert.AreEqual(NowDT, LastOrdersImportedAt(StoreCode), 'The new marker must be stored.');
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(LogEntry."Entry No."), 'Moving the marker forward must not discard anything.');
    end;

    [Test]
    procedure SetLastReturnsImportedAt_MovedBack_DiscardsReturnEntriesOnly()
    var
        SpfyStore: Record "NPR Spfy Store";
        OrderEntry: Record "NPR Spfy Event Log Entry";
        ReturnEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        NowDT: DateTime;
        NewMarker: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] The returns marker owns the return order entries only - rewinding it must not touch the
        // store's order entries, which are driven by their own marker.
        StoreCode := 'SPFYLOGM3';
        // Whole seconds: a DateTime is stored with about 3 ms of granularity, so a value carrying milliseconds
        // does not read back exactly as written and a rewrite of "the same" marker looks like a rollback. Shopify's
        // own updatedAt has second resolution, so this also matches what production ever stores.
        NowDT := RoundDateTime(CurrentDateTime(), 1000);
        NewMarker := NowDT - 7200000; // two hours ago
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastReturnsImportedAt(NowDT);
        LibrarySpfyImport.InsertOrderLogEntry(ReturnEntry, StoreCode, '913000000004', "NPR SpfyEventLogDocType"::"Return Order", "NPR SpfyAPIDocumentStatus"::Open, NowDT - 3600000);
        LibrarySpfyImport.SetFailedWithOrderData(ReturnEntry, 3);
        LibrarySpfyImport.InsertOrderLogEntry(OrderEntry, StoreCode, '913000000005', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, NowDT - 3600000);
        LibrarySpfyImport.SetFailedWithOrderData(OrderEntry, 3);

        // [WHEN] the operator moves the returns marker back through the store card gesture: the page first calls the
        // codeunit to rewind (which discards the stored order data of the store's failed return entries) and then
        // writes the marker via the setter as a pure store.
        SpfyEventLogMgt.RewindImportMarker(StoreCode, "NPR SpfyEventLogDocType"::"Return Order", NewMarker);
        SpfyStore.SetLastReturnsImportedAt(NewMarker);

        // [THEN] the marker is stored and only the return order entry is discarded
        Assert.AreEqual(NewMarker, LastReturnsImportedAt(StoreCode), 'The new returns marker must be stored.');
        Assert.IsFalse(LibrarySpfyImport.HasOrderData(ReturnEntry."Entry No."), 'The return order entry must be downloaded again.');
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(OrderEntry."Entry No."), 'The order entry belongs to the orders marker and must be left alone.');
    end;

    [Test]
    procedure ClosedEntry_WaitsForUnprocessedOpenSibling()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        OpenEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The Closed entry of an order must not run before the Open entry that creates the document.
        StoreCode := 'SPFYLOGSB';
        ShopifyId := '914000000001';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(OpenEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());

        Assert.IsFalse(SpfyEventLogDocProcessr.TryCheckForUnprocessedEntry(ClosedEntry), 'The Closed entry must wait for its unprocessed Open sibling.');
    end;

    [Test]
    procedure ClosedEntry_NotBlockedByRetryExhaustedSibling()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        OpenEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] A sibling that has exhausted its retries never completes on its own, so waiting for it would
        // strand the Closed entry too. Letting it through is safe: the Closed path creates and posts on its own.
        StoreCode := 'SPFYLOGSB';
        ShopifyId := '914000000002';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(OpenEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        OpenEntry."Processing Status" := OpenEntry."Processing Status"::Error;
        OpenEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount() + 1;
        OpenEntry.Modify();
        LibrarySpfyImport.InsertOrderLogEntry(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());

        Assert.IsTrue(SpfyEventLogDocProcessr.TryCheckForUnprocessedEntry(ClosedEntry), 'A terminally failed sibling must not block the Closed entry.');
    end;

    [Test]
    procedure ClosedEntry_NotBlockedBySiblingOfOtherDocumentType()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        ReturnEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The wait is per document type: the return order entries of the same Shopify order are a
        // separate document flow and must not hold up the order's Closed entry.
        StoreCode := 'SPFYLOGSB';
        ShopifyId := '914000000003';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(ReturnEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::"Return Order", "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());

        Assert.IsTrue(SpfyEventLogDocProcessr.TryCheckForUnprocessedEntry(ClosedEntry), 'A sibling of another document type must not block the Closed entry.');
    end;

    [Test]
    procedure ProcessLogEntries_PostponedEntry_IsCountedSeparatelyNotAsSuccess()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        OpenEntry: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        NoErrors: Boolean;
        PostponedCount: Integer;
        ExpectedCount: Integer;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An entry that postponed itself imported nothing, so reporting the run as plainly completed tells
        // the operator the opposite of what happened. It is not an error either - the entry is waiting on purpose and
        // will be picked up again - so it is counted on its own. A Closed entry with an unprocessed Open sibling is the
        // production shape of that wait.
        StoreCode := 'SPFYPOSTP';
        ShopifyId := '920000000201';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(OpenEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());

        // [GIVEN] the entry is not postponed to begin with, or the count below would not be caused by this run
        Assert.AreEqual(ClosedEntry."Processing Status"::Ready, ClosedEntry."Processing Status", 'The entry must start out ready to be processed.');
        ClosedEntry.SetRecFilter();
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] only the Closed entry is processed
        NoErrors := SpfyEventLogDocProcessr.ProcessLogEntries(ClosedEntry, PostponedCount);

        // [THEN] the run reports no errors, but the postponement is reported separately
        UpdatedEntry.Get(ClosedEntry."Entry No.");
        Assert.AreEqual(UpdatedEntry."Processing Status"::Postponed, UpdatedEntry."Processing Status", 'The entry must have postponed itself waiting for its sibling.');
        Assert.IsTrue(NoErrors, 'A postponement is not an error.');
        ExpectedCount := 1;
        Assert.AreEqual(ExpectedCount, PostponedCount, 'A postponed entry must be counted, or the operator is told the import completed when nothing was imported.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    [Test]
    procedure ProcessLogEntries_FailedEntry_IsReportedAsAnError()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
        NoErrors: Boolean;
        PostponedCount: Integer;
        ExpectedCount: Integer;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] The other half of the classification, and the control for the test above: a failing entry still
        // has to come back as an error. Counting postponements separately must not have turned an error into one of
        // them. An open entry without stored order data has to go to Shopify, which the test store cannot reach (it
        // has no URL or token), and is the cheapest way to fail an entry.
        ShopifyId := '920000000202';
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyId);
        LogEntry.SetRecFilter();
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] the entry is processed
        NoErrors := SpfyEventLogDocProcessr.ProcessLogEntries(LogEntry, PostponedCount);

        // [THEN] the run reports the failure and counts no postponement
        UpdatedEntry.Get(LogEntry."Entry No.");
        Assert.AreEqual(UpdatedEntry."Processing Status"::Error, UpdatedEntry."Processing Status", 'The entry must have failed.');
        Assert.IsFalse(NoErrors, 'A failed entry must be reported as an error.');
        ExpectedCount := 0;
        Assert.AreEqual(ExpectedCount, PostponedCount, 'A failed entry must not be counted as postponed.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    [Test]
    [HandlerFunctions('CapturingMessageHandler')]
    procedure ProcessAndReport_PostponedEntry_ShowsPostponedMessage()
    var
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        OpenEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OperationPostponedMsg: Label 'Operation completed, but %1 of the selected entries could not be imported yet and were postponed. They are waiting for related processing to finish and will be picked up again automatically.', Locked = true;
    begin
        // [SCENARIO] Processing selected entries from the log page tells the operator how many were postponed,
        // instead of reporting a plain success when nothing was imported.
        _MessageCount := 0;
        _LastMessageText := '';
        StoreCode := 'SPFYPOSTR';
        ShopifyId := '920000000203';
        LibrarySpfyImport.CreateStore(StoreCode);

        // [GIVEN] a Closed entry with an unprocessed Open sibling, so the Closed entry postpones itself
        LibrarySpfyImport.InsertOrderLogEntry(OpenEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(ClosedEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        ClosedEntry.SetRecFilter();
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] only the Closed entry is processed and reported
        SpfyEventLogMgt.ProcessAndReport(ClosedEntry);

        // [THEN] exactly one message is shown, and it reports the postponement
        _Assert.AreEqual(1, _MessageCount, 'Exactly one message must be shown.');
        _Assert.AreEqual(StrSubstNo(OperationPostponedMsg, 1), _LastMessageText, 'A postponed entry must be reported as postponed, not as a plain success.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    [Test]
    [HandlerFunctions('CapturingMessageHandler')]
    procedure ProcessAndReport_FailedAndPostponedEntries_ShowsErrorMessage()
    var
        FailedEntry: Record "NPR Spfy Event Log Entry";
        ClosedEntry: Record "NPR Spfy Event Log Entry";
        OpenEntry: Record "NPR Spfy Event Log Entry";
        EntriesToProcess: Record "NPR Spfy Event Log Entry";
        UpdatedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        FailedStoreCode: Code[20];
        PostponedStoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        FailedShopifyId: Text[30];
        PostponedShopifyId: Text[30];
        OperationFinishedErrMsg: Label 'Operation completed with Errors.', Locked = true;
    begin
        // [SCENARIO] When one selected entry fails and another is postponed, the operator is told about the error.
        // A postponement must not hide a failure.
        _MessageCount := 0;
        _LastMessageText := '';

        // [GIVEN] an open entry without stored order data, which fails because the test store cannot reach Shopify
        FailedShopifyId := '920000000204';
        LibrarySpfyImport.SetupSimpleItemOrder(FailedStoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(FailedEntry, FailedStoreCode, FailedShopifyId);

        // [GIVEN] a Closed entry with an unprocessed Open sibling, which postpones itself
        PostponedStoreCode := 'SPFYPOSTE';
        PostponedShopifyId := '920000000205';
        LibrarySpfyImport.CreateStore(PostponedStoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(OpenEntry, PostponedStoreCode, PostponedShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LibrarySpfyImport.InsertOrderLogEntry(ClosedEntry, PostponedStoreCode, PostponedShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());

        EntriesToProcess.SetFilter("Entry No.", '%1|%2', FailedEntry."Entry No.", ClosedEntry."Entry No.");
        Commit(); // processing reads the result of Codeunit.Run, which the platform only allows outside a write transaction

        // [WHEN] the failed entry and the Closed entry are processed and reported together
        SpfyEventLogMgt.ProcessAndReport(EntriesToProcess);

        // [THEN] both outcomes happened: one entry failed and the other postponed itself
        UpdatedEntry.Get(FailedEntry."Entry No.");
        _Assert.AreEqual(UpdatedEntry."Processing Status"::Error, UpdatedEntry."Processing Status", 'The entry that cannot reach Shopify must have failed.');
        UpdatedEntry.Get(ClosedEntry."Entry No.");
        _Assert.AreEqual(UpdatedEntry."Processing Status"::Postponed, UpdatedEntry."Processing Status", 'The Closed entry must have postponed itself waiting for its sibling.');

        // [THEN] exactly one message is shown, and it reports the error
        _Assert.AreEqual(1, _MessageCount, 'Exactly one message must be shown.');
        _Assert.AreEqual(OperationFinishedErrMsg, _LastMessageText, 'An error must be reported even when another entry was postponed.');

        LibrarySpfyImport.CleanupCommittedLogEntries(FailedStoreCode, FailedShopifyId);
        LibrarySpfyImport.CleanupCommittedLogEntries(PostponedStoreCode, PostponedShopifyId);
    end;

    [Test]
    procedure IsShopifyDocument_DiscriminatesOnDocumentSource()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] Whether an Ecommerce document belongs to Shopify is read off the document itself, not looked
        // up in the event log - so it answers correctly even for a document that has no log entry.
        EcomSalesHeader.Init();
        EcomSalesHeader."External No." := '915000000001';

        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Shopify;
        Assert.IsTrue(SpfyEventLogDocProcessr.IsShopifyDocument(EcomSalesHeader), 'A document with the Shopify source is a Shopify document.');

        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Entria;
        Assert.IsFalse(SpfyEventLogDocProcessr.IsShopifyDocument(EcomSalesHeader), 'An Entria document is not a Shopify document.');

        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::API;
        Assert.IsFalse(SpfyEventLogDocProcessr.IsShopifyDocument(EcomSalesHeader), 'An API document is not a Shopify document.');
    end;

    [Test]
    procedure FulfilmentStatusFilter_AgreesWithWhatTheCacheCounts()
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        CancelledCache: Codeunit "NPR Spfy Fulfillment Cache";
        SuccessCache: Codeunit "NPR Spfy Fulfillment Cache";
        Assert: Codeunit Assert;
        CancelledFulfilments: JsonArray;
        SuccessFulfilments: JsonArray;
        CancelledLineId: Text[30];
        SuccessLineId: Text[30];
    begin
        // [SCENARIO] Two separate status filters decide the same thing on the fetch path: one picks the fulfillments
        // whose line items are worth paging, the other (inside the cache) picks the fulfillments whose quantities
        // count. They have to agree. If the first ever said no where the second says yes, the cache would be asked for
        // lines that were never fetched: every line would read as unfulfilled, nothing would be left to post, and the
        // closed order would stay unposted while its entry is marked Processed.
        SuccessLineId := '930000000001';
        CancelledLineId := '930000000002';
        SuccessFulfilments := SingleFulfilmentFixture('9301', SuccessLineId, 'SUCCESS');
        CancelledFulfilments := SingleFulfilmentFixture('9302', CancelledLineId, 'CANCELLED');
        SpfyOrderApiHelper.CacheFulfillment(SuccessFulfilments, SuccessCache);
        SpfyOrderApiHelper.CacheFulfillment(CancelledFulfilments, CancelledCache);

        // [THEN] the fulfillment whose quantities the cache counted is exactly the one whose lines are fetched
        Assert.IsTrue(SuccessCache.GetLineFromCache(SuccessLineId, TempSpfyFulfillmentBuffer), 'The successful fulfillment must reach the cache - otherwise the comparison below is meaningless.');
        Assert.IsTrue(SpfyOrderApiHelper.FulfilmentSucceeded(FirstFulfilmentOf(SuccessFulfilments)), 'The line items of a fulfillment the cache counts must be fetched.');

        // [THEN] and the one the cache ignores is skipped, which is where the request saving comes from
        Assert.IsFalse(CancelledCache.GetLineFromCache(CancelledLineId, TempSpfyFulfillmentBuffer), 'A cancelled fulfillment must not contribute quantities.');
        Assert.IsFalse(SpfyOrderApiHelper.FulfilmentSucceeded(FirstFulfilmentOf(CancelledFulfilments)), 'A cancelled fulfillment must not have its line items fetched.');
    end;

    /// <summary>One fulfillment carrying one line, in the shape SpfyOrderApiHelper.AddFulfilmentInfo produces.</summary>
    local procedure SingleFulfilmentFixture(FulfillmentId: Text; LineId: Text[30]; Status: Text) Fulfilments: JsonArray
    var
        Builder: TextBuilder;
    begin
        Builder.Append('[{"id":"gid://shopify/Fulfillment/' + FulfillmentId + '","status":"' + Status + '","displayStatus":"FULFILLED",');
        Builder.Append('"createdAt":"2026-06-23T11:58:31Z","updatedAt":"2026-06-23T11:58:32Z",');
        Builder.Append('"orderId":"gid://shopify/Order/18742205677613","email":"buyer@test.com",');
        Builder.Append('"fulfillmentLineItems":[{"cursor":"a","node":{"id":"gid://shopify/FulfillmentLineItem/' + FulfillmentId + '","quantity":1,');
        Builder.Append('"lineItem":{"id":"gid://shopify/LineItem/' + LineId + '","currentQuantity":1,"variant":{"price":"100.00"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0,"isGiftCard":false,"originalUnitPriceSet":{"presentmentMoney":{"amount":"100.0"}}}}}]}]');
        Fulfilments := ParseJson(Builder.ToText()).AsArray();
    end;

    local procedure FirstFulfilmentOf(Fulfilments: JsonArray) Fulfilment: JsonObject
    var
        Token: JsonToken;
    begin
        Fulfilments.Get(0, Token);
        Fulfilment := Token.AsObject();
    end;

    [Test]
    procedure FulfilmentCountGuard_RequiresTheCountButAcceptsZero()
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Assert: Codeunit Assert;
        MissingCount: JsonToken;
        ZeroCount: JsonToken;
        Expected: Integer;
    begin
        // [SCENARIO] Shopify's "fulfillments" is a plain list with a truncation argument, not a paginated connection,
        // so a short answer is invisible; the only way to detect it is to compare against the order's own
        // fulfillmentsCount. That guard has to distinguish an order with no fulfillments yet (count 0, a normal state
        // for a freshly closed order) from Shopify not answering at all - and it can only do so with the overload that
        // requires the value while accepting zero. With the plain required overload every order without a fulfillment
        // would fail; with an optional one a missing count silently reads as zero, the guard never fires, the cache
        // stays empty and the item lines have nothing to post. The closed order is left unposted while its entry is
        // marked Processed, or only its shipping fee is posted and the rest is deleted when "Delete After Final Post"
        // is on. The fetch itself is HTTP-bound and cannot be driven from a test, so this
        // pins the one thing about it that can be: the contract the guard rests on.
        ZeroCount := ParseJson('{"data":{"order":{"fulfillmentsCount":{"count":0}}}}');
        MissingCount := ParseJson('{"data":{"order":{}}}');

        // [THEN] a genuine zero is a valid answer
        Expected := 0;
        Assert.AreEqual(Expected, JsonHelper.GetJInteger(ZeroCount, 'data.order.fulfillmentsCount.count', true, true), 'An order with no fulfillments must be accepted.');

        // [THEN] but only for the overload that allows it - the plain required one rejects the same payload
        asserterror JsonHelper.GetJInteger(ZeroCount, 'data.order.fulfillmentsCount.count', true);
        Assert.ExpectedError('Required value missing');

        // [THEN] and a missing count is refused either way, which is what makes the guard able to fire
        asserterror JsonHelper.GetJInteger(MissingCount, 'data.order.fulfillmentsCount.count', true, true);
        Assert.ExpectedError('Required value missing');
    end;

    [Test]
    procedure CheckFulfilmentsNotTruncated_CountAboveArrayLength_Errors()
    var
        SpfyAPIOrderHelper: Codeunit "NPR Spfy Order ApiHelper";
        Assert: Codeunit Assert;
        ResponseBody: JsonToken;
        FulfilmentArr: JsonArray;
        OrderGIDLbl: Label 'gid://shopify/Order/1', Locked = true;
    begin
        // [SCENARIO] The truncation guard extracted from SpfyOrderApiHelper: when Shopify's reported count exceeds the
        // returned array length, the response was truncated and must be rejected.

        // [GIVEN] Shopify reports fulfillmentsCount=2 but the array carries only 1
        ResponseBody := ParseJson('{"data":{"order":{"fulfillmentsCount":{"count":2}}}}');
        Clear(FulfilmentArr);
        FulfilmentArr.Add(ParseJson('{"id":"x"}'));

        // [WHEN] the guard runs
        // [THEN] it errors with the truncation message
        asserterror SpfyAPIOrderHelper.CheckFulfilmentsNotTruncated(ResponseBody, FulfilmentArr, OrderGIDLbl);
        Assert.ExpectedError('fulfillments registered on the order');
    end;

    [Test]
    procedure CheckFulfilmentsNotTruncated_CountZeroEmptyArray_Passes()
    var
        SpfyAPIOrderHelper: Codeunit "NPR Spfy Order ApiHelper";
        ResponseBody: JsonToken;
        FulfilmentArr: JsonArray;
        OrderGIDLbl: Label 'gid://shopify/Order/1', Locked = true;
    begin
        // [SCENARIO] The truncation guard must accept an honest empty response - fulfillmentsCount=0 with an empty
        // array is the normal shape of a freshly closed order and must not error.

        // [GIVEN] Shopify reports fulfillmentsCount=0 and the array is empty
        ResponseBody := ParseJson('{"data":{"order":{"fulfillmentsCount":{"count":0}}}}');
        Clear(FulfilmentArr);

        // [WHEN] the guard runs
        // [THEN] it must not raise - reaching the next line is the assertion
        SpfyAPIOrderHelper.CheckFulfilmentsNotTruncated(ResponseBody, FulfilmentArr, OrderGIDLbl);
    end;

    [Test]
    procedure CheckFulfilmentsNotTruncated_MissingCount_Errors()
    var
        SpfyAPIOrderHelper: Codeunit "NPR Spfy Order ApiHelper";
        Assert: Codeunit Assert;
        ResponseBody: JsonToken;
        FulfilmentArr: JsonArray;
        OrderGIDLbl: Label 'gid://shopify/Order/1', Locked = true;
    begin
        // [SCENARIO] The truncation guard cannot silently treat a missing fulfillmentsCount as zero: the required-value
        // check underneath must raise so a malformed response is caught rather than accepted as empty.

        // [GIVEN] Shopify omits fulfillmentsCount entirely
        ResponseBody := ParseJson('{"data":{"order":{}}}');
        Clear(FulfilmentArr);

        // [WHEN] the guard runs
        // [THEN] the required-value check underneath raises
        asserterror SpfyAPIOrderHelper.CheckFulfilmentsNotTruncated(ResponseBody, FulfilmentArr, OrderGIDLbl);
        Assert.ExpectedError('Required value missing');
    end;

    [Test]
    procedure SafetyOverlapWindow_NeverCollapses()
    var
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] The order and return list queries start this far before the stored marker, to absorb Shopify
        // search-index lag. An order that is not yet in Shopify's search index is never listed, so it applies no
        // marker ceiling and never reaches the event log - this buffer is its only protection, and undershooting
        // it loses orders silently and permanently.
        // This guards the collapse case only. The exact value is a margin, not a measurement, so pinning it here
        // would just restate the literal it is meant to protect.
        Assert.IsTrue(SpfyOrderApiHelper.GetSafetyOverlapWindow() > 0, 'The buffer must never collapse to zero.');
        Assert.IsTrue(
            SpfyOrderApiHelper.GetSafetyOverlapWindow() >= 6 * 60 * 1000,
            'The buffer must stay at or above the 6 minutes this integration relied on before the marker was reworked. Polling more often does not compensate: the window is anchored to the stored marker, not to the time of the last poll.');
    end;

    [Test]
    procedure OrderListFilter_StartsAtTheBufferedLowerBound()
    var
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Assert: Codeunit Assert;
        FromDT: DateTime;
        ExpectedLowerBound: Text;
    begin
        // [SCENARIO] The list filter starts one buffer before the marker it is handed. The filter is built once per poll
        // cycle and reused for every page, because a Shopify cursor points into the result set of one specific query -
        // so this is also the only place the buffer is applied, and dropping the subtraction here would silently narrow
        // the window for both the order and the return query.
        FromDT := CreateDateTime(DMY2Date(17, 8, 2026), 120000T);
        ExpectedLowerBound := Format(FromDT - SpfyOrderApiHelper.GetSafetyOverlapWindow(), 0, 9);

        // [THEN] both list filters carry that lower bound, not the raw marker
        Assert.IsTrue(
            SpfyOrderApiHelper.OrderListFilter("NPR SpfyAPIDocumentStatus"::Open, FromDT).Contains(ExpectedLowerBound),
            'The order list filter must start one search-index-lag buffer before the marker.');
        Assert.IsTrue(
            SpfyOrderApiHelper.ReturnListFilter(FromDT).Contains(ExpectedLowerBound),
            'The return list filter must start one search-index-lag buffer before the marker.');
        Assert.IsFalse(
            SpfyOrderApiHelper.OrderListFilter("NPR SpfyAPIDocumentStatus"::Open, FromDT).Contains(Format(FromDT, 0, 9)),
            'The raw marker must not reach the filter - that would drop the buffer.');
    end;

    [Test]
    procedure PollInterval_BacksOffWhenLittleNewWorkWasFound()
    var
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        Assert: Codeunit Assert;
        OneSecond: Duration;
        FiveSeconds: Duration;
        TenSeconds: Duration;
        OneMinute: Duration;
    begin
        // [SCENARIO] The poller used to sleep a fixed second between cycles. The interval now scales to the number
        //            of orders/returns the previous cycle actually wrote to the event log, so a quiet store stops
        //            hammering the Shopify API once per second.
        // The expected values are Durations, not Integers: Assert.AreEqual compares the variant type as well, so an
        // integer literal fails against a Duration return value before it ever compares the number.
        OneSecond := 1000;
        FiveSeconds := 5 * 1000;
        TenSeconds := 10 * 1000;
        OneMinute := 60 * 1000;

        Assert.AreEqual(OneSecond, SpfyOrderImportJQ.PollInterval(101), 'More than 100 new documents keeps the one second cadence.');
        Assert.AreEqual(FiveSeconds, SpfyOrderImportJQ.PollInterval(100), '100 new documents falls in the 50-100 band.');
        Assert.AreEqual(FiveSeconds, SpfyOrderImportJQ.PollInterval(50), '50 new documents falls in the 50-100 band.');
        Assert.AreEqual(TenSeconds, SpfyOrderImportJQ.PollInterval(49), '49 new documents falls in the 10-50 band.');
        Assert.AreEqual(TenSeconds, SpfyOrderImportJQ.PollInterval(10), '10 new documents falls in the 10-50 band.');
        Assert.AreEqual(OneMinute, SpfyOrderImportJQ.PollInterval(9), 'Fewer than 10 new documents backs off to a minute.');
        Assert.AreEqual(OneMinute, SpfyOrderImportJQ.PollInterval(0), 'An idle cycle backs off to a minute.');
    end;

    [Test]
    procedure SentryThrottlePerStoreAndDocumentType()
    var
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        Assert: Codeunit Assert;
        BaseDT: DateTime;
    begin
        // [SCENARIO] A persistent import failure is polled every cycle. Sentry must receive at most one event per
        //            hour per store AND document type, so a broken order import does not mask a broken return import.
        BaseDT := CreateDateTime(DMY2Date(1, 1, 2024), 080000T);

        Assert.IsTrue(
            SpfyOrderImportJQ.ShouldEmitSentryError('ZZTEST', "NPR SpfyEventLogDocType"::Order, BaseDT),
            'The first order failure should emit.');
        Assert.IsFalse(
            SpfyOrderImportJQ.ShouldEmitSentryError('ZZTEST', "NPR SpfyEventLogDocType"::Order, BaseDT + (59 * 60 * 1000)),
            'A repeat within the hour should be suppressed.');

        // [THEN] the return-order throttle is tracked separately and still emits
        Assert.IsTrue(
            SpfyOrderImportJQ.ShouldEmitSentryError('ZZTEST', "NPR SpfyEventLogDocType"::"Return Order", BaseDT + (59 * 60 * 1000)),
            'A return failure has its own throttle key and should emit.');

        Assert.IsTrue(
            SpfyOrderImportJQ.ShouldEmitSentryError('ZZTEST', "NPR SpfyEventLogDocType"::Order, BaseDT + (61 * 60 * 1000)),
            'After the throttle window the order failure should re-emit.');
    end;

    [Test]
    procedure InsertShopifyLog_UnresolvableCurrency_StillLogsTheOrder()
    var
        Currency: Record Currency;
        LogEntry: Record "NPR Spfy Event Log Entry";
        LoggedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        OrderNode: JsonToken;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        UnknownCurrencyTok: Label 'XTS', Locked = true;
    begin
        // [SCENARIO] The currency Shopify sent has no Currency card in Business Central. That is a setup problem,
        // not a problem with the order, so the order must still reach the event log - otherwise it is invisible to
        // the operator and the import marker has to be held back at it until the setup is corrected.
        StoreCode := 'SPFYCUR1';
        ShopifyId := '914000000001';
        LibrarySpfyImport.CreateStore(StoreCode);
        Currency.SetRange("ISO Code", UnknownCurrencyTok);
        Assert.IsTrue(Currency.IsEmpty(), 'This test requires a currency that is not set up.');
        Assert.IsFalse(Currency.Get(UnknownCurrencyTok), 'This test requires a currency that is not set up.');

        LogEntry.Init();
        LogEntry."Store Code" := StoreCode;
        LogEntry."Document Type" := LogEntry."Document Type"::Order;
        LogEntry."Document Status" := LogEntry."Document Status"::Open;
        OrderResponse := LibrarySpfyImport.BuildOrderJsonWithCurrency(ShopifyId, UnknownCurrencyTok, 100);
        OrderResponse.SelectToken('data.order', OrderNode);

        // [WHEN] the poller logs the order
        Assert.IsTrue(SpfyEventLogMgt.InsertShopifyLog(OrderNode, LogEntry), 'The order must be logged even when its currency cannot be resolved.');

        // [THEN] the entry is there, its currency is left unresolved, and it says why
        LoggedEntry.SetRange(Type, LoggedEntry.Type::"Incoming Sales Order");
        LoggedEntry.SetRange("Store Code", StoreCode);
        LoggedEntry.SetRange("Shopify ID", ShopifyId);
        Assert.IsTrue(LoggedEntry.FindFirst(), 'The order must be present in the event log.');
        Assert.AreEqual('', LoggedEntry."Presentment Currency Code", 'The currency must be left unresolved for the processing to resolve.');
        Assert.AreNotEqual('', LoggedEntry."Last Error Message", 'The entry must state why the currency is missing.');
    end;

    [Test]
    procedure ResolveCurrencyIfPending_StampsCurrencyFromOrderDetails()
    var
        GLSetup: Record "General Ledger Setup";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        TotalAmount: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] An order logged without currency data resolves it from the order details fetched for
        // processing, so the Ecommerce header is built with the real currency instead of a blank one.
        StoreCode := 'SPFYCUR2';
        ShopifyId := '914000000002';
        TotalAmount := 250;
        GLSetup.Get();
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LogEntry."Presentment Currency Code" := '';
        LogEntry.Modify();
        OrderResponse := LibrarySpfyImport.BuildOrderJsonWithCurrency(ShopifyId, GLSetup."LCY Code", TotalAmount);

        // [WHEN] the order is processed
        SpfyEventLogMgt.ResolveCurrencyIfPending(LogEntry, OrderResponse);

        // [THEN] the entry carries the currency and the amounts of that order
        Assert.AreEqual(GLSetup."LCY Code", LogEntry."Presentment Currency Code", 'The presentment currency must be resolved.');
        Assert.AreEqual(TotalAmount, LogEntry."Amount (PCY)", 'The presentment amount must be stamped.');
        Assert.AreEqual(TotalAmount, LogEntry."Amount (SCY)", 'The store amount must be stamped.');
        Assert.AreEqual(TotalAmount, LogEntry."Amount (LCY)", 'The local amount must be stamped.');
    end;

    [Test]
    procedure ResolveCurrencyIfPending_ResolvedEntry_IsLeftAlone()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        LoggedAmount: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OtherCurrencyTok: Label 'XTS', Locked = true;
        ResolvedCurrencyTok: Label 'XTB', Locked = true;
    begin
        // [SCENARIO] An order whose currency was resolved when it was logged keeps those values. Re-reading them
        // from the details would replace the amounts the poller recorded, and would fail on a currency that is
        // still not set up even though this order never needed it.
        StoreCode := 'SPFYCUR3';
        ShopifyId := '914000000003';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        // Set explicitly rather than relying on the library default: that one takes the LCY code from the General
        // Ledger Setup, and a company without one would leave this blank - which is exactly what marks an entry as
        // still unresolved, so the test would exercise the opposite of what it claims.
        LogEntry."Presentment Currency Code" := ResolvedCurrencyTok;
        // Typed, not an integer literal: Assert.AreEqual compares the variant type as well, so comparing 10 against a
        // Decimal field fails on the type rather than on the value.
        LoggedAmount := 10;
        LogEntry."Amount (PCY)" := LoggedAmount;
        LogEntry.Modify();
        OrderResponse := LibrarySpfyImport.BuildOrderJsonWithCurrency(ShopifyId, OtherCurrencyTok, 999);

        // [WHEN] the order is processed
        SpfyEventLogMgt.ResolveCurrencyIfPending(LogEntry, OrderResponse);

        // [THEN] nothing was touched
        Assert.AreEqual(LoggedAmount, LogEntry."Amount (PCY)", 'A resolved entry must keep the amount recorded when it was logged.');
    end;

    [Test]
    procedure InsertShopifyLog_CurrencyFailsAfterStampingIt_KeepsTheEntryUnresolved()
    var
        Currency: Record Currency;
        GLSetup: Record "General Ledger Setup";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LoggedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        ExpectedAmount: Decimal;
        StoreCode: Code[20];
        ResolvableShopifyId: Text[30];
        FailingShopifyId: Text[30];
        UnknownCurrencyTok: Label 'XTS', Locked = true;
    begin
        // [SCENARIO] Currency resolution writes the presentment currency first and only then reads the store currency,
        // so it can fail with the presentment field already written. The failing attempt is a TryFunction, and that
        // rolls the database back but not the record it was handed - and this record is then inserted. A blank
        // "Presentment Currency Code" is the only marker of "not resolved yet" there is, so a half-written entry would
        // be logged as resolved with "Amount (LCY)" = 0: never picked up again, wrong in every reconciliation, and the
        // deferral note left on a row nothing will revisit.
        StoreCode := 'SPFYCUR4';
        ResolvableShopifyId := '914000000004';
        FailingShopifyId := '914000000005';
        GLSetup.Get();
        LibrarySpfyImport.CreateStore(StoreCode);
        Assert.AreNotEqual('', GLSetup."LCY Code", 'This test needs a local currency code - without one the presentment currency resolves to blank on its own.');
        Currency.SetRange("ISO Code", UnknownCurrencyTok);
        Assert.IsTrue(Currency.IsEmpty(), 'This test requires a store currency that is not set up.');
        Assert.IsFalse(Currency.Get(UnknownCurrencyTok), 'This test requires a store currency that is not set up.');

        // [GIVEN] the control: an order whose store currency also resolves is logged WITH the currency stamped. This is
        // what proves the field is written before the failure below - otherwise the test would be green on an order
        // that failed on its very first field, which is what the existing unresolvable-currency test already covers.
        InitCurrencyLogEntry(LogEntry, StoreCode);
        Assert.IsTrue(
            SpfyEventLogMgt.InsertShopifyLog(OrderNodeOf(LibrarySpfyImport.BuildOrderJsonWithCurrencies(ResolvableShopifyId, GLSetup."LCY Code", GLSetup."LCY Code", 100)), LogEntry),
            'The control order must be logged.');
        FindLoggedEntry(LoggedEntry, StoreCode, ResolvableShopifyId);
        Assert.AreNotEqual('', LoggedEntry."Presentment Currency Code", 'The control order must end up with its presentment currency stamped.');

        // [WHEN] the same order arrives with a store currency that has no Currency card, so resolution fails after the
        // presentment currency has already been written
        InitCurrencyLogEntry(LogEntry, StoreCode);
        Assert.IsTrue(
            SpfyEventLogMgt.InsertShopifyLog(OrderNodeOf(LibrarySpfyImport.BuildOrderJsonWithCurrencies(FailingShopifyId, GLSetup."LCY Code", UnknownCurrencyTok, 100)), LogEntry),
            'The order must still be logged - an unresolvable currency is a setup problem, not a reason to lose the order.');

        // [THEN] the entry reads as unresolved, so the processing gets another attempt, and no amount was kept from the
        // half-written state
        FindLoggedEntry(LoggedEntry, StoreCode, FailingShopifyId);
        Assert.AreEqual('', LoggedEntry."Presentment Currency Code", 'A failure after the currency was stamped must leave the entry unresolved.');
        Assert.AreEqual('', LoggedEntry."Store Currency Code", 'The store currency must be left unresolved as well.');
        ExpectedAmount := 0;
        Assert.AreEqual(ExpectedAmount, LoggedEntry."Amount (PCY)", 'No amount may survive a failed currency resolution.');
        Assert.AreEqual(ExpectedAmount, LoggedEntry."Amount (LCY)", 'No amount may survive a failed currency resolution.');
        Assert.AreNotEqual('', LoggedEntry."Last Error Message", 'The entry must state why the currency is missing.');
    end;

    [Test]
    procedure ResolveCurrencyIfPending_FailsAfterStampingIt_StaysRetryable()
    var
        Currency: Record Currency;
        GLSetup: Record "General Ledger Setup";
        LogEntry: Record "NPR Spfy Event Log Entry";
        StoredEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        RetriedAmount: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        UnknownCurrencyTok: Label 'XTS', Locked = true;
    begin
        // [SCENARIO] The same half-written state on the processing side. Here the resolution is raised rather than
        // deferred again, so what matters is that the entry the caller keeps still reads as unresolved: the next
        // attempt has to actually try again instead of accepting a stamped currency with no amounts behind it. The
        // retry at the end is the assertion that can fail - a leftover currency code makes the whole procedure a no-op
        // and the amounts stay at zero forever.
        StoreCode := 'SPFYCUR5';
        ShopifyId := '914000000006';
        GLSetup.Get();
        LibrarySpfyImport.CreateStore(StoreCode);
        Assert.AreNotEqual('', GLSetup."LCY Code", 'This test needs a local currency code - without one the presentment currency resolves to blank on its own.');
        Currency.SetRange("ISO Code", UnknownCurrencyTok);
        Assert.IsTrue(Currency.IsEmpty(), 'This test requires a store currency that is not set up.');
        Assert.IsFalse(Currency.Get(UnknownCurrencyTok), 'This test requires a store currency that is not set up.');
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());
        LogEntry."Presentment Currency Code" := '';
        LogEntry.Modify();
        // The fixture has to be committed: the failure below is raised, and the rollback that comes with it would
        // otherwise take the log entry with it, leaving the retry nothing to write to.
        Commit();

        // [WHEN] resolution fails on the store currency, after the presentment currency has been written
        asserterror SpfyEventLogMgt.ResolveCurrencyIfPending(LogEntry, LibrarySpfyImport.BuildOrderJsonWithCurrencies(ShopifyId, GLSetup."LCY Code", UnknownCurrencyTok, 250));
        // Only that something was reported, not what: the text comes from the platform's record-not-found error, whose
        // wording and whether it repeats the filter value are not part of any contract this test should depend on. The
        // retry at the end is what proves the failure was the store currency and nothing else about the fixture.
        Assert.AreNotEqual('', GetLastErrorText(), 'The failed currency resolution must be raised, not swallowed.');

        // [THEN] neither the entry the caller holds nor the stored row claims a currency
        Assert.AreEqual('', LogEntry."Presentment Currency Code", 'The entry the caller keeps must still read as unresolved.');
        StoredEntry.Get(LogEntry."Entry No.");
        Assert.AreEqual('', StoredEntry."Presentment Currency Code", 'The stored entry must still read as unresolved.');

        // [THEN] and the next attempt on that same record really resolves, which is what the blank code buys
        SpfyEventLogMgt.ResolveCurrencyIfPending(LogEntry, LibrarySpfyImport.BuildOrderJsonWithCurrency(ShopifyId, GLSetup."LCY Code", 250));
        Assert.AreEqual(GLSetup."LCY Code", LogEntry."Presentment Currency Code", 'A later attempt must be able to resolve the currency.');
        RetriedAmount := 250;
        Assert.AreEqual(RetriedAmount, LogEntry."Amount (PCY)", 'A later attempt must stamp the amounts.');

        LibrarySpfyImport.CleanupCommittedLogEntries(StoreCode, ShopifyId);
    end;

    [Test]
    procedure ResolveUnitPriceAndDiscount_ItemLine_NoCompareAt_KeepsActualPrice()
    var
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Assert: Codeunit Assert;
        ResolvedUnitPrice: Decimal;
        LineDiscountAmount: Decimal;
        ExpectedUnitPrice: Decimal;
        ExpectedDiscount: Decimal;
    begin
        // [SCENARIO] The Ecommerce-create path and the update-Sales path used to keep separate unit-price / discount
        // resolution branches for item lines. The M3 fix routes both paths through the shared resolver so they cannot
        // drift. Asserted directly on the resolver: it is the single point both paths now share.

        // [GIVEN] an item line without Compare-at pricing (CompareAtPrice = 0), unit price 100, quantity 1, discount 10
        LineDiscountAmount := 10;

        // [WHEN] the resolver runs
        ResolvedUnitPrice := SpfyOrderMgt.ResolveUnitPriceAndDiscount(true, 0, 100, 1, LineDiscountAmount);

        // [THEN] it keeps the actual Shopify price and leaves the discount as-passed
        ExpectedUnitPrice := 100;
        Assert.AreEqual(ExpectedUnitPrice, ResolvedUnitPrice, 'With no Compare-at price the resolver must return the actual Shopify unit price.');
        ExpectedDiscount := 10;
        Assert.AreEqual(ExpectedDiscount, LineDiscountAmount, 'With no Compare-at price the resolver must leave the discount amount untouched.');
    end;

    [Test]
    procedure ResolveUnitPriceAndDiscount_ItemLine_CompareAtAboveActual_FoldsDeltaIntoDiscount()
    var
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Assert: Codeunit Assert;
        ResolvedUnitPrice: Decimal;
        LineDiscountAmount: Decimal;
        ExpectedUnitPrice: Decimal;
        ExpectedDiscount: Decimal;
    begin
        // [SCENARIO] For an item line where Compare-at pricing exceeds the actual Shopify price, the resolver lifts the
        // unit price to Compare-at and books the delta as extra discount. This is the branch previously duplicated
        // between the two paths.

        // [GIVEN] an item line with Compare-at 120, actual 100, quantity 2, supplied discount 10
        LineDiscountAmount := 10;

        // [WHEN] the resolver runs
        ResolvedUnitPrice := SpfyOrderMgt.ResolveUnitPriceAndDiscount(true, 120, 100, 2, LineDiscountAmount);

        // [THEN] the unit price is lifted to Compare-at and the discount is widened: 10 + (120 - 100) * 2 = 50
        ExpectedUnitPrice := 120;
        Assert.AreEqual(ExpectedUnitPrice, ResolvedUnitPrice, 'For an item line with Compare-at pricing the resolver must return the Compare-at price.');
        ExpectedDiscount := 50;
        Assert.AreEqual(ExpectedDiscount, LineDiscountAmount, 'The Compare-at / actual delta must be added to the line discount amount.');
    end;

    [Test]
    procedure ResolveUnitPriceAndDiscount_NonItemLine_CompareAtIgnored()
    var
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Assert: Codeunit Assert;
        ResolvedUnitPrice: Decimal;
        LineDiscountAmount: Decimal;
        ExpectedUnitPrice: Decimal;
        ExpectedDiscount: Decimal;
    begin
        // [SCENARIO] The Compare-at math is confined to the IsItem branch so an update-path caller cannot accidentally
        // pull a shipping-line reprice through it. Non-item lines (charge, shipping) must keep the actual price and
        // untouched discount even when Compare-at is supplied.

        // [GIVEN] a non-item line with the same Compare-at inputs as the item-line case
        LineDiscountAmount := 10;

        // [WHEN] the resolver runs with IsItem = false
        ResolvedUnitPrice := SpfyOrderMgt.ResolveUnitPriceAndDiscount(false, 120, 100, 2, LineDiscountAmount);

        // [THEN] Compare-at is ignored - actual price and untouched discount survive
        ExpectedUnitPrice := 100;
        Assert.AreEqual(ExpectedUnitPrice, ResolvedUnitPrice, 'A non-item line must never take a Compare-at price.');
        ExpectedDiscount := 10;
        Assert.AreEqual(ExpectedDiscount, LineDiscountAmount, 'A non-item line must never have its discount amount widened by Compare-at math.');
    end;

    [Test]
    procedure UpdateSalesLinesFromJson_CreatePath_VirtualTicketLineDriftIgnored()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        TicketLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] The virtual-line drift check in ValidateAndUpdateExistingSalesLineFromShopify compares SalesLine
        // amounts against RAW JSON amounts. The Ecommerce->Sales conversion writes CompareAt-folded amounts to the
        // SalesLine (unit price = CompareAt, discount += fold delta), so the SalesLine amounts differ from raw JSON by
        // design. On the create path the SalesLine was just written this cycle, so the drift is not evidence of a
        // rewrite and the check would false-positive VirtualItemExtraErr on the very first CreateAndProcess pass. The
        // real M3 fix skips the check on the create path.

        // [GIVEN] a Sales Order with one ticket line - virtual by Item."NPR Ticket Type", which is what
        // OrderLineIsVirtualItem reads through DetermineItemSubtype. Using the same MakeItemATicketItem fixture the
        // sibling M4 test uses. SalesLine amounts are set to the CompareAt-folded shape (Unit Price 120, Line Discount
        // Amount 20), and the JSON that comes back reports the RAW amounts (originalUnitPriceSet.presentmentMoney.amount
        // 100, no discountAllocations). The two disagree by the CompareAt/discount fold, which is exactly what
        // IsVirtualLineChanged would trip on.
        StoreCode := 'SPFYM3C';
        ShopifyId := '922000000001';
        OrderLineId := '922000000101';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 120, SalesHeader, TicketLine);
        LibrarySpfyImport.MakeItemATicketItem(TicketLine."No.");
        TicketLine.Validate("Unit Price", 120);
        TicketLine."Line Discount Amount" := 20;
        TicketLine.Modify();

        // BuildUpdateOrderJson emits one line + a SUCCESS fulfillment for that line, so the fulfilled path resolves
        // through the snapshot and ProcessSaleLine reaches ValidateAndUpdateExistingSalesLineFromShopify. The JSON
        // unit price is 100 (raw), the SalesLine is stamped at 120 - the amount drift the check would trip on.
        OrderResponse := LibrarySpfyImport.BuildUpdateOrderJson(ShopifyId, OrderLineId, TicketLine."No.", 100, 1);

        // [WHEN] the call is made on the create path, the drift check is skipped and the run completes.
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry, true);

        // [THEN] the run did not raise, and the ticket line survived on the document (smoke check; the sibling test
        // UpdateSalesLinesFromJson_UpdatePath_VirtualTicketLineDriftRaises proves the check would otherwise fire on
        // this same shape, so the create-path skip is doing work rather than passing by coincidence).
        Assert.IsTrue(TicketLine.Get(TicketLine."Document Type", TicketLine."Document No.", TicketLine."Line No."), 'The ticket line must still be on the document after the create-path call.');
    end;

    [Test]
    procedure UpdateSalesLinesFromJson_UpdatePath_VirtualTicketLineDriftRaises()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        TicketLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        StoreCode: Code[20];
        ShopifyId: Text[30];
        OrderLineId: Text[30];
    begin
        // [SCENARIO] The complement of the create-path case: on the update path a virtual line may have been
        // provisioned earlier at a different amount, so the drift check still runs and must raise VirtualItemExtraErr
        // on the same CompareAt/discount fold. This half proves the create-path skip in the sibling test is doing work
        // and not passing because the check happened not to fire.

        // [GIVEN] a Sales Order with one ticket line stamped at the CompareAt-folded shape (Unit Price 120, Line
        // Discount Amount 20) - identical fixture to the create-path sibling test.
        StoreCode := 'SPFYM3U';
        ShopifyId := '922000000002';
        OrderLineId := '922000000102';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(OrderLineId, 120, SalesHeader, TicketLine);
        LibrarySpfyImport.MakeItemATicketItem(TicketLine."No.");
        TicketLine.Validate("Unit Price", 120);
        TicketLine."Line Discount Amount" := 20;
        TicketLine.Modify();
        OrderResponse := LibrarySpfyImport.BuildUpdateOrderJson(ShopifyId, OrderLineId, TicketLine."No.", 100, 1);

        // [WHEN] the call is made on the update path (parameterless overload = default IsCreatePath = false)
        asserterror SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the drift check runs and raises VirtualItemExtraErr
        Assert.ExpectedError('It is not possible to change virtual items');
    end;

    [Test]
    procedure SetQuantities_VirtualItemLines_QtyToShipPreserved()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        OrdinaryLine: Record "Sales Line";
        TicketLine: Record "Sales Line";
        VoucherLine: Record "Sales Line";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        UpdatedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibrarySales: Codeunit "Library - Sales";
        LibraryInventory: Codeunit "Library - Inventory";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        Assert: Codeunit Assert;
        VoucherItem: Record Item;
        TicketItem: Record Item;
        OrderResponse: JsonToken;
        ExistingLineId: Text[30];
        VoucherOrderLineId: Text[30];
        TicketOrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
        ExpectedQty: Decimal;
    begin
        // [SCENARIO] SetQuantities used to reset Qty. to Ship / Qty. to Invoice on every line of the order header. That
        // clobbered lines a virtual-item module had already provisioned (vouchers, tickets, memberships) - the ship /
        // invoice quantity is the state those modules read to know the line was posted. The M4 fix adds an
        // IsVirtualItemSalesLine guard that skips those lines. Driven here through the update path, which calls
        // SetQuantities as its first side effect on an Order header. Direct call would need SetQuantities to be
        // exposed; the update-path route observes the same behavior without touching the production access modifier.
        // [GIVEN] an Order header with three item lines, each with Qty. to Ship pre-set to non-zero:
        //   - an ordinary item line (control - SetQuantities must still zero this),
        //   - a voucher line linked through NPR NpRv Sales Line the same way MagentoSalesOrderMgt.IsRetailVoucherLine
        //     detects it (Document Source::"Sales Document" + Document Type/No./Line No.),
        //   - a ticket line whose item carries a non-blank NPR Ticket Type (mirrors MagentoSalesOrderMgt.IsTicketLine).
        StoreCode := 'SPFYVI1';
        ShopifyId := '921000000001';
        ExistingLineId := '921000000101';
        VoucherOrderLineId := '921000000102';
        TicketOrderLineId := '921000000103';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, OrdinaryLine);
        OrdinaryLine."Qty. to Ship" := OrdinaryLine.Quantity;
        OrdinaryLine."Qty. to Invoice" := OrdinaryLine.Quantity;
        OrdinaryLine.Modify();

        // Voucher line: create a Sales Line and link an NpRv row on the same document coordinates, without validating -
        // NotBlank fields on the retail-voucher table only fire on Validate, and the guard reads the link only through
        // SetRange filters, so a raw Insert with the four link fields plus the primary key is enough.
        LibraryInventory.CreateItem(VoucherItem);
        LibrarySales.CreateSalesLine(VoucherLine, SalesHeader, VoucherLine.Type::Item, VoucherItem."No.", 1);
        VoucherLine.Validate("Unit Price", 100);
        VoucherLine."Qty. to Ship" := VoucherLine.Quantity;
        VoucherLine."Qty. to Invoice" := VoucherLine.Quantity;
        VoucherLine.Modify();
        SpfyAssignedIDMgt.AssignShopifyID(VoucherLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", VoucherOrderLineId, false);
        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Sales Document";
        NpRvSalesLine."Document Type" := VoucherLine."Document Type";
        NpRvSalesLine."Document No." := VoucherLine."Document No.";
        NpRvSalesLine."Document Line No." := VoucherLine."Line No.";
        NpRvSalesLine."Voucher Type" := 'VT-TEST';
        NpRvSalesLine."Voucher No." := 'VN-TEST';
        NpRvSalesLine.Insert();

        // Ticket line: turn a fresh item into a ticket item using the same fixture MakeItemATicketItem uses in the
        // sibling virtual-line tests, so the guard's ticket branch resolves through Item."NPR Ticket Type".
        LibraryInventory.CreateItem(TicketItem);
        LibrarySpfyImport.MakeItemATicketItem(TicketItem."No.");
        LibrarySales.CreateSalesLine(TicketLine, SalesHeader, TicketLine.Type::Item, TicketItem."No.", 1);
        TicketLine.Validate("Unit Price", 100);
        TicketLine."Qty. to Ship" := TicketLine.Quantity;
        TicketLine."Qty. to Invoice" := TicketLine.Quantity;
        TicketLine.Modify();
        SpfyAssignedIDMgt.AssignShopifyID(TicketLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", TicketOrderLineId, false);

        // [WHEN] the update path runs on this Order header (its first side effect is SetQuantities). The response only
        // needs to name one existing line so the caller has something to iterate; the assertion is on the pre-existing
        // lines, not on anything reported here.
        OrderResponse := LibrarySpfyImport.WrapOrderText(
            ShopifyId,
            '[' +
                LibrarySpfyImport.ItemLineNodeText(ExistingLineId, OrdinaryLine."No.", 100, 1, '[]') + ',' +
                LibrarySpfyImport.ItemLineNodeText(VoucherOrderLineId, VoucherLine."No.", 50, 1, '[]') + ',' +
                LibrarySpfyImport.ItemLineNodeText(TicketOrderLineId, TicketLine."No.", 75, 1, '[]') +
            ']',
            '[]');
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the ordinary line's Qty. to Ship and Qty. to Invoice were zeroed (SetQuantities did its job), and both
        // virtual lines kept theirs - the IsVirtualItemSalesLine guard skipped them.
        UpdatedLine.Get(OrdinaryLine."Document Type", OrdinaryLine."Document No.", OrdinaryLine."Line No.");
        ExpectedQty := 0;
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Ship", 'The ordinary line must have Qty. to Ship cleared - SetQuantities must still run on non-virtual lines.');
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Invoice", 'The ordinary line must have Qty. to Invoice cleared - SetQuantities must still run on non-virtual lines.');

        UpdatedLine.Get(VoucherLine."Document Type", VoucherLine."Document No.", VoucherLine."Line No.");
        ExpectedQty := VoucherLine.Quantity;
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Ship", 'A voucher line must keep its Qty. to Ship - clearing it would strand the voucher module''s provisioning state.');
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Invoice", 'A voucher line must keep its Qty. to Invoice - clearing it would strand the voucher module''s provisioning state.');

        UpdatedLine.Get(TicketLine."Document Type", TicketLine."Document No.", TicketLine."Line No.");
        ExpectedQty := TicketLine.Quantity;
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Ship", 'A ticket line must keep its Qty. to Ship - clearing it would strand the ticket module''s provisioning state.');
        Assert.AreEqual(ExpectedQty, UpdatedLine."Qty. to Invoice", 'A ticket line must keep its Qty. to Invoice - clearing it would strand the ticket module''s provisioning state.');
    end;

    [Test]
    procedure SetQuantities_VirtualTicketLine_UpdatePath_ShopifyQtyDiverges_Errs()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        OrdinaryLine: Record "Sales Line";
        TicketLine: Record "Sales Line";
        TicketItem: Record Item;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibrarySales: Codeunit "Library - Sales";
        LibraryInventory: Codeunit "Library - Inventory";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExistingLineId: Text[30];
        TicketOrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] On the update path (IsCreatePath = false), a virtual ticket line whose Shopify quantity differs
        // from the BC Quantity and which carries no fulfillment must raise VirtualItemExtraErr. The Finding A fix
        // narrows the M5 IsVirtualItemSalesLine guard in ResetQuantitiesForLineWithoutFulfillment to the create path,
        // so the drift check at QuantityForLineWithoutFulfillment fires exactly as it did pre-M5.
        // [GIVEN] an Order header with one ordinary Shopify line + a virtual ticket line (Quantity 1, Unit Price 250)
        // stamped with a Shopify Assigned ID, and no fulfillments on either line.
        StoreCode := 'SPFYFAU';
        ShopifyId := '921000000201';
        ExistingLineId := '921000000102';
        TicketOrderLineId := '921000000103';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, OrdinaryLine);

        LibraryInventory.CreateItem(TicketItem);
        LibrarySpfyImport.MakeItemATicketItem(TicketItem."No.");
        LibrarySales.CreateSalesLine(TicketLine, SalesHeader, TicketLine.Type::Item, TicketItem."No.", 1);
        TicketLine.Validate("Unit Price", 250);
        TicketLine.Modify(true);
        SpfyAssignedIDMgt.AssignShopifyID(TicketLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", TicketOrderLineId, false);

        // JSON reports ticket quantity 2 (BC has 1) with '[]' fulfillments at both scopes - drift on an unfulfilled
        // virtual line, exactly the shape QuantityForLineWithoutFulfillment's virtual branch errors on.
        OrderResponse := LibrarySpfyImport.WrapOrderText(
            ShopifyId,
            '[' +
                LibrarySpfyImport.ItemLineNodeText(ExistingLineId, OrdinaryLine."No.", 100, 1, '[]') + ',' +
                LibrarySpfyImport.ItemLineNodeText(TicketOrderLineId, TicketLine."No.", 250, 2, '[]') +
            ']',
            '[]');

        // [WHEN] the update path runs (3-arg overload = IsCreatePath = false).
        asserterror SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] VirtualItemExtraErr fires from QuantityForLineWithoutFulfillment.
        Assert.ExpectedError('It is not possible to change virtual items');
    end;

    [Test]
    procedure SetQuantities_VirtualTicketLine_CreatePath_ShopifyQtyDiverges_Silent()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        OrdinaryLine: Record "Sales Line";
        TicketLine: Record "Sales Line";
        UpdatedLine: Record "Sales Line";
        TicketItem: Record Item;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibrarySales: Codeunit "Library - Sales";
        LibraryInventory: Codeunit "Library - Inventory";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExistingLineId: Text[30];
        TicketOrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] On the create path (IsCreatePath = true), the same virtual-line drift is silently accepted:
        // the M5 IsVirtualItemSalesLine guard keeps the BC Quantity / price and the sibling M2 branch already
        // silences its own drift check on this path. Combined with the M4 QtyToShip preservation, the ticket line
        // must survive with Quantity and Qty. to Ship intact.
        // [GIVEN] fresh Order header identical in shape to the update-path sibling.
        StoreCode := 'SPFYFAC';
        ShopifyId := '921000000202';
        ExistingLineId := '921000000104';
        TicketOrderLineId := '921000000105';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, OrdinaryLine);

        LibraryInventory.CreateItem(TicketItem);
        LibrarySpfyImport.MakeItemATicketItem(TicketItem."No.");
        LibrarySales.CreateSalesLine(TicketLine, SalesHeader, TicketLine.Type::Item, TicketItem."No.", 1);
        TicketLine.Validate("Unit Price", 250);
        TicketLine.Modify(true);
        SpfyAssignedIDMgt.AssignShopifyID(TicketLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", TicketOrderLineId, false);

        OrderResponse := LibrarySpfyImport.WrapOrderText(
            ShopifyId,
            '[' +
                LibrarySpfyImport.ItemLineNodeText(ExistingLineId, OrdinaryLine."No.", 100, 1, '[]') + ',' +
                LibrarySpfyImport.ItemLineNodeText(TicketOrderLineId, TicketLine."No.", 250, 2, '[]') +
            ']',
            '[]');

        // [WHEN] the create path runs (4-arg overload = IsCreatePath = true).
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry, true);

        // [THEN] no error was raised, the BC ticket quantity was preserved, and Qty. to Ship was preserved by M4.
        UpdatedLine.Get(TicketLine."Document Type", TicketLine."Document No.", TicketLine."Line No.");
        Assert.AreEqual(1, UpdatedLine.Quantity, 'Create path must preserve BC ticket quantity');
        Assert.AreEqual(UpdatedLine.Quantity, UpdatedLine."Qty. to Ship", 'Create path must preserve virtual line Qty. to Ship');

        // [THEN] The ordinary line IS reset to zero on the same call. This proves the M5 IsCreatePath narrowing
        // is doing work: the virtual-line early-exit is scoped to virtual lines only, so the ordinary line still
        // flows into ResetQuantitiesForLineWithoutFulfillment's qty-zeroing block. If a future revert of M5
        // widened the exit to all lines (unconditional IsVirtualItemSalesLine early-exit), the ordinary line
        // would also skip the reset and this assertion would fail.
        OrdinaryLine.Get(OrdinaryLine."Document Type", OrdinaryLine."Document No.", OrdinaryLine."Line No.");
        Assert.AreEqual(0, OrdinaryLine."Qty. to Ship", 'Ordinary line must still be reset to zero - proves M5 narrowing distinguishes virtual from ordinary.');
    end;

    [Test]
    procedure SetQuantities_VirtualTicketLine_UpdatePath_NoDrift_QtyToShipPreserved()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SalesHeader: Record "Sales Header";
        OrdinaryLine: Record "Sales Line";
        TicketLine: Record "Sales Line";
        UpdatedLine: Record "Sales Line";
        TicketItem: Record Item;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        LibrarySales: Codeunit "Library - Sales";
        LibraryInventory: Codeunit "Library - Inventory";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        ExistingLineId: Text[30];
        TicketOrderLineId: Text[30];
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] On the update path (IsCreatePath = false), a virtual ticket line whose Shopify currentQuantity
        // matches the BC Quantity (no drift) and which carries no fulfillment must retain its Qty. to Ship. This
        // guards R-1, the sibling of CONFIRMED-1 on the update path: without the wrap around the qty-zeroing block
        // in ResetQuantitiesForLineWithoutFulfillment, control would fall through and strand the ticket module's
        // provisioning state by clearing Qty. to Ship / Qty. to Invoice on a still-unfulfilled virtual line.
        // [GIVEN] an Order header with one ordinary Shopify line + a virtual ticket line (Quantity 1, Unit Price 250)
        // stamped with a Shopify Assigned ID, and no fulfillments on either line.
        StoreCode := 'SPFYFAM';
        ShopifyId := '921000000203';
        ExistingLineId := '921000000106';
        TicketOrderLineId := '921000000107';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine(ExistingLineId, 100, SalesHeader, OrdinaryLine);

        LibraryInventory.CreateItem(TicketItem);
        LibrarySpfyImport.MakeItemATicketItem(TicketItem."No.");
        LibrarySales.CreateSalesLine(TicketLine, SalesHeader, TicketLine.Type::Item, TicketItem."No.", 1);
        TicketLine.Validate("Unit Price", 250);
        TicketLine.Modify(true);
        SpfyAssignedIDMgt.AssignShopifyID(TicketLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", TicketOrderLineId, false);

        // JSON reports ticket quantity 1 (matches BC) with '[]' fulfillments at both scopes - no drift, no fulfillment.
        OrderResponse := LibrarySpfyImport.WrapOrderText(
            ShopifyId,
            '[' +
                LibrarySpfyImport.ItemLineNodeText(ExistingLineId, OrdinaryLine."No.", 100, 1, '[]') + ',' +
                LibrarySpfyImport.ItemLineNodeText(TicketOrderLineId, TicketLine."No.", 250, 1, '[]') +
            ']',
            '[]');

        // [WHEN] the update path runs (3-arg overload = IsCreatePath = false).
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader, OrderResponse, LogEntry);

        // [THEN] the virtual line's BC quantity was preserved and Qty. to Ship / Qty. to Invoice were NOT zeroed.
        UpdatedLine.Get(TicketLine."Document Type", TicketLine."Document No.", TicketLine."Line No.");
        Assert.AreEqual(1, UpdatedLine.Quantity, 'Update path must preserve BC ticket quantity when no drift');
        Assert.AreEqual(UpdatedLine.Quantity, UpdatedLine."Qty. to Ship", 'Update path virtual line must retain Qty. to Ship');
        Assert.AreEqual(UpdatedLine.Quantity, UpdatedLine."Qty. to Invoice", 'Update path virtual line must retain Qty. to Invoice');
    end;

    [Test]
    procedure ClosedEntry_PendingCurrency_UpdatePath_Resolves()
    var
        GLSetup: Record "General Ledger Setup";
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
        Assert: Codeunit Assert;
        OrderResponse: JsonToken;
        TotalAmount: Decimal;
        StoreCode: Code[20];
        ShopifyId: Text[30];
    begin
        // [SCENARIO] Md3 - A Closed log entry logged when currency was pending (empty Presentment Currency Code,
        // zero amounts) has its currency resolved on the update path. UpdateSalesHeader now invokes
        // ResolveCurrencyIfPending as its first side-effect on the LogEntry, mirroring the create path's
        // ProcessEcommerceHeader. This test pins that helper's behavior on the exact LogEntry shape the update
        // path feeds it: Document Status::Closed with cleared currency fields.
        StoreCode := 'SPFYCUR7';
        ShopifyId := '914000000007';
        TotalAmount := 250;
        GLSetup.Get();
        LibrarySpfyImport.CreateStore(StoreCode);
        // [GIVEN] a Closed order log entry whose currency was deferred at logging time (all currency fields cleared).
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, ShopifyId, "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Closed, CurrentDateTime());
        LogEntry."Presentment Currency Code" := '';
        LogEntry."Store Currency Code" := '';
        LogEntry."Amount (PCY)" := 0;
        LogEntry."Amount (SCY)" := 0;
        LogEntry."Amount (LCY)" := 0;
        LogEntry.Modify();
        // [GIVEN] the Shopify order details response carrying a resolvable currency.
        OrderResponse := LibrarySpfyImport.BuildOrderJsonWithCurrency(ShopifyId, GLSetup."LCY Code", TotalAmount);

        // [WHEN] the update path resolves the currency (UpdateSalesHeader's first call).
        SpfyEventLogMgt.ResolveCurrencyIfPending(LogEntry, OrderResponse);

        // [THEN] the previously pending Closed entry now carries the currency and the amounts of that order.
        Assert.AreNotEqual('', LogEntry."Presentment Currency Code", 'ResolveCurrencyIfPending must populate Presentment Currency Code for a pending Closed entry on the update path.');
        Assert.AreEqual(GLSetup."LCY Code", LogEntry."Presentment Currency Code", 'The presentment currency must be resolved from the order details.');
        Assert.AreNotEqual(0, LogEntry."Amount (PCY)", 'Amount (PCY) must be non-zero after currency resolution on the update path.');
        Assert.AreEqual(TotalAmount, LogEntry."Amount (PCY)", 'The presentment amount must be stamped from the order details.');
        Assert.AreEqual(TotalAmount, LogEntry."Amount (SCY)", 'The store amount must be stamped from the order details.');
        Assert.AreEqual(TotalAmount, LogEntry."Amount (LCY)", 'The local amount must be stamped from the order details.');
    end;

    [Test]
    procedure PrepareFulfillmentBufferSnapshot_TwiceWithSameVar_CacheSurvives()
    var
        FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        Line1: Record "NPR Spfy Fulfillment Buffer" temporary;
        Line2: Record "NPR Spfy Fulfillment Buffer" temporary;
        TempBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        ProbeBuffer1: Record "NPR Spfy Fulfillment Buffer" temporary;
        ProbeBuffer2: Record "NPR Spfy Fulfillment Buffer" temporary;
        Assert: Codeunit Assert;
        OrderLineId1: Text[30];
        OrderLineId2: Text[30];
    begin
        // [SCENARIO] Md6 - calling PrepareFulfillmentBufferSnapshot twice with the same TempBuffer variable must
        // not wipe the underlying FulfillmentCache. Pre-Md6, the second call's TempBuffer.DeleteAll() ran against
        // a variable that Copy(..., true) had aliased to Temp_SpfyFulfillmentBuffer on the first call - so
        // DeleteAll cleared the cache itself. Post-Md6, both DeleteAll calls are gone and the cache survives.
        OrderLineId1 := '924000000001';
        OrderLineId2 := '924000000002';
        FulfillmentCache.ClearCache();

        // [GIVEN] two lines cached in the FulfillmentCache with distinct Entry No. and Order Line ID.
        Line1.Init();
        Line1."Entry No." := 24000001;
        Line1."Order Line ID" := OrderLineId1;
        Line1."Fulfilled Quantity" := 1;
        FulfillmentCache.CacheLine(Line1);

        Line2.Init();
        Line2."Entry No." := 24000002;
        Line2."Order Line ID" := OrderLineId2;
        Line2."Fulfilled Quantity" := 1;
        FulfillmentCache.CacheLine(Line2);

        // [WHEN] PrepareFulfillmentBufferSnapshot is called twice with the same caller-owned TempBuffer variable.
        FulfillmentCache.PrepareFulfillmentBufferSnapshot(TempBuffer);
        FulfillmentCache.PrepareFulfillmentBufferSnapshot(TempBuffer);

        // [THEN] both cached lines are still retrievable - the second call did not wipe the cache.
        Assert.IsTrue(FulfillmentCache.GetLineFromCache(OrderLineId1, ProbeBuffer1), 'Line 1 must survive second Snapshot call - Md6 defused DeleteAll landmine');
        Assert.IsTrue(FulfillmentCache.GetLineFromCache(OrderLineId2, ProbeBuffer2), 'Line 2 must survive second Snapshot call - Md6 defused DeleteAll landmine');
    end;

    [Test]
    procedure SystemSetterWrite_DoesNotDiscardOrderData()
    var
        SpfyStore: Record "NPR Spfy Store";
        FailedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        Assert: Codeunit Assert;
        NowDT: DateTime;
        NewMarker: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] Md5 - system callers of the table setter (JQ, upgrade codeunit, legacy paths) that write the
        // Last Orders Imported At marker directly must NOT trigger a mass Discard of Order Data on the store's
        // failed log entries. Only the store card page's operator gesture invokes the rewind side effect - and it
        // does so explicitly via SpfyEventLogMgt.RewindImportMarker before calling the setter. The setter itself
        // is a pure write. This test locks that structural guarantee.
        StoreCode := 'SPFYMD5';
        // Whole seconds: a DateTime is stored with about 3 ms of granularity, so a value carrying milliseconds
        // does not read back exactly as written. Shopify's own updatedAt has second resolution too.
        NowDT := RoundDateTime(CurrentDateTime(), 1000);
        NewMarker := NowDT - 7200000; // two hours ago - a real backward step, well outside the 1s tolerance

        // [GIVEN] a store with the orders marker set to "now" (pre-seeded via the pure-write setter) and a failed
        // order log entry with stored Order Data.
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastOrdersImportedAt(NowDT);
        LibrarySpfyImport.InsertOrderLogEntry(FailedEntry, StoreCode, '925000000001', "NPR SpfyEventLogDocType"::Order, "NPR SpfyAPIDocumentStatus"::Open, NowDT - 3600000);
        LibrarySpfyImport.SetFailedWithOrderData(FailedEntry, 3);
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(FailedEntry."Entry No."), 'The fixture must start with stored order data.');

        // [WHEN] a system caller writes the marker backwards through the table setter directly (this mirrors what
        // SpfyOrderImportJQ / legacy upgrade paths / SpfyAppUpgrade do - no page, no operator).
        SpfyStore.SetLastOrdersImportedAt(NewMarker);

        // [THEN] the setter did its pure write - the marker is stored - but the failed entry's Order Data survives.
        // Direct setter calls must not trigger the rewind side effect; that behaviour belongs on the store card
        // OnValidate only. If a future edit re-couples the setter to DiscardStoredOrderData, this test will fail
        // and no [MessageHandler] here catches the accompanying "fresh start" Message either.
        Assert.AreEqual(NewMarker, LastOrdersImportedAt(StoreCode), 'The new marker must be stored - the setter is a pure write.');
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(FailedEntry."Entry No."), 'Direct setter call must not discard Order Data on failed entries - that side effect belongs on the store card OnValidate only.');
    end;

    [Test]
    procedure SystemSetterWrite_ReturnsMarker_DoesNotDiscardOrderData()
    var
        SpfyStore: Record "NPR Spfy Store";
        FailedEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        Assert: Codeunit Assert;
        NowDT: DateTime;
        NewMarker: DateTime;
        StoreCode: Code[20];
    begin
        // [SCENARIO] Md5 (Returns sibling) - system callers of the returns table setter (JQ, upgrade codeunit,
        // legacy paths) that write the Last Returns Imported At marker directly must NOT trigger a mass Discard
        // of Order Data on the store's failed return log entries. Only the store card page's operator gesture
        // invokes the rewind side effect - and it does so explicitly via SpfyEventLogMgt.RewindImportMarker
        // before calling the setter. The setter itself is a pure write. This test locks that structural
        // guarantee for the Returns side, mirroring the Orders sibling above.
        StoreCode := 'SPFYMD5R';
        // Whole seconds: a DateTime is stored with about 3 ms of granularity, so a value carrying milliseconds
        // does not read back exactly as written. Shopify's own updatedAt has second resolution too.
        NowDT := RoundDateTime(CurrentDateTime(), 1000);
        NewMarker := NowDT - 7200000; // two hours ago - a real backward step, well outside the 1s tolerance

        // [GIVEN] a store with the returns marker set to "now" (pre-seeded via the pure-write setter) and a
        // failed Return-Order log entry with stored Order Data.
        LibrarySpfyImport.CreateStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore.SetLastReturnsImportedAt(NowDT);
        LibrarySpfyImport.InsertOrderLogEntry(FailedEntry, StoreCode, '925000000002', "NPR SpfyEventLogDocType"::"Return Order", "NPR SpfyAPIDocumentStatus"::Open, NowDT - 3600000);
        LibrarySpfyImport.SetFailedWithOrderData(FailedEntry, 3);
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(FailedEntry."Entry No."), 'The fixture must start with stored order data.');

        // [WHEN] a system caller writes the returns marker backwards through the table setter directly (this
        // mirrors what SpfyOrderImportJQ / legacy upgrade paths / SpfyAppUpgrade do - no page, no operator).
        SpfyStore.SetLastReturnsImportedAt(NewMarker);

        // [THEN] the setter did its pure write - the marker is stored - but the failed entry's Order Data survives.
        // Direct setter calls must not trigger the rewind side effect; that behaviour belongs on the store card
        // OnValidate only. If a future edit re-couples the setter to DiscardStoredOrderData, this test will fail
        // and no [MessageHandler] here catches the accompanying "fresh start" Message either.
        Assert.AreEqual(NewMarker, LastReturnsImportedAt(StoreCode), 'The new marker must be stored - the setter is a pure write.');
        Assert.IsTrue(LibrarySpfyImport.HasOrderData(FailedEntry."Entry No."), 'Direct setter call must not discard Order Data on failed return entries - that side effect belongs on the store card OnValidate only.');
    end;

    // [Feature] Shopify order import - membership lines
    // Line subtype classification, the membership/alteration id contract, and the member creation attributes read
    // from the Shopify line customAttributes. This block stays at the end of the codeunit: CreateAlterationItem runs
    // LibraryMemberModule.Initialize(), which changes WorkDate and posting setup for every later test in the codeunit.

    #region Subtype classification

    [Test]
    procedure DetermineItemSubtype_MembershipItem_IsMembership()
    var
        Item: Record Item;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Subtype: Enum "NPR Ecom Sales Line Subtype";
    begin
        // [Scenario] A membership item is classified for membership provisioning.

        // [Given] An item with a membership sales setup
        CreateMembershipItem(Item);

        // [When] The importer classifies the line
        Subtype := SpfyEcomSalesDocImport.DetermineItemSubtype(Item);

        // [Then] The line is a membership line
        _Assert.AreEqual(Subtype::Membership, Subtype, 'A membership item must be classified as a membership line.');
    end;

    [Test]
    procedure DetermineItemSubtype_AlterationItem_IsMembership()
    var
        Item: Record Item;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Subtype: Enum "NPR Ecom Sales Line Subtype";
    begin
        // [Scenario] An item is also a membership item when only an alteration setup points at it.

        // [Given] An item with no membership sales setup, but with an alteration setup
        CreateAlterationItem(Item);

        // [When] The importer classifies the line
        Subtype := SpfyEcomSalesDocImport.DetermineItemSubtype(Item);

        // [Then] The line is a membership line
        _Assert.AreEqual(Subtype::Membership, Subtype, 'An alteration item must be classified as a membership line.');
    end;

    [Test]
    procedure DetermineItemSubtype_StockItem_IsPlainItem()
    var
        Item: Record Item;
        LibraryInventory: Codeunit "NPR Library - Inventory";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Subtype: Enum "NPR Ecom Sales Line Subtype";
    begin
        // [Scenario] An item with no ticket, membership sales or alteration setup is not routed into virtual item processing.

        // [Given] A new item with none of that setup
        LibraryInventory.CreateItem(Item);

        // [When] The importer classifies the line
        Subtype := SpfyEcomSalesDocImport.DetermineItemSubtype(Item);

        // [Then] The line is an ordinary item line
        _Assert.AreEqual(Subtype::Item, Subtype, 'An item without virtual item setup must stay an ordinary item line.');
    end;

    [Test]
    procedure DetermineItemSubtype_TicketAndMembershipItem_IsTicket()
    var
        Item: Record Item;
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Subtype: Enum "NPR Ecom Sales Line Subtype";
        TicketMembershipItemNoLbl: Label 'T-SPFY-TKMM', Locked = true;
    begin
        // [Scenario] An item set up both as a ticket and as a membership sale is classified as a ticket.

        // [Given] An item with a membership sales setup and a ticket type
        CreateMembershipItem(TicketMembershipItemNoLbl, 'Shopify ticket and membership item', Item);
        LibrarySpfyImport.MakeItemATicketItem(Item."No.");
        // MakeItemATicketItem modifies its own copy of the item, so the ticket type is only visible after a re-read.
        Item.Get(Item."No.");

        // [When] The importer classifies the line
        Subtype := SpfyEcomSalesDocImport.DetermineItemSubtype(Item);

        // [Then] The ticket setup takes precedence
        _Assert.AreEqual(Subtype::Ticket, Subtype, 'An item that is both a ticket and a membership item must be classified as a ticket line.');
    end;

    [Test]
    procedure EcomImport_ReturnOrderEntryInOrderImport_IsAProgrammingBug()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
    begin
        // [SCENARIO] A Return Order entry handed to the order importer fails as a programming bug, because returns go through the shared refund engine.

        // [GIVEN] An open Return Order log entry
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InsertOrderLogEntry(LogEntry, StoreCode, '939000000002', "NPR SpfyEventLogDocType"::"Return Order", "NPR SpfyAPIDocumentStatus"::Open, CurrentDateTime());

        // [WHEN] The order importer runs on it
        asserterror SpfyEcomSalesDocImport.Run(LogEntry);

        // [THEN] The error is a programming bug
        _Assert.ExpectedError('A Return Order log entry reached the order importer');
    end;

    #endregion

    #region Membership and alteration ids

    [Test]
    procedure AlterationFields_OptionWithoutMembership_Errors()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] An alteration option without a membership is a contract violation, not absent data - most
        // likely the storefront misspelled the key. Exiting quietly would classify the line as CreateMembership
        // and the failure would surface at capture as 'Item %1 is not set up as a membership sale item.', which
        // points at item setup where nothing is wrong. Fail here, while the real cause is still visible.

        // [Given] Line custom attributes holding only the alteration option
        EcomSalesLine."Shopify ID" := '917000000701';
        PropertyDict.Add('optionid', _OptionIdLbl);

        // [When] The importer parses the alteration fields
        asserterror SpfyEcomSalesDocImport.ParseMembershipAlterationFields(PropertyDict, EcomSalesLine);

        // [Then] The line is rejected, naming the Shopify line and both attribute keys
        _Assert.ExpectedError('917000000701');
        _Assert.ExpectedError('optionid');
        _Assert.ExpectedError('membershipid');
    end;

    [Test]
    procedure AlterationFields_OptionWithBlankMembership_Errors()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] An empty membershipid is the same contract violation as a missing one.
        // This pins the defensive contract of the internal procedure, not a reachable payload: GetOrderLineProperties
        // never yields an empty value, because AddPropertyToDict returns early on one. The production equivalent is
        // the key being absent, covered by AlterationFields_OptionWithoutMembership_Errors.

        // [Given] An empty membership id together with an alteration option
        EcomSalesLine."Shopify ID" := '917000000701';
        PropertyDict.Add('membershipid', '');
        PropertyDict.Add('optionid', _OptionIdLbl);

        // [When] The importer parses the alteration fields
        asserterror SpfyEcomSalesDocImport.ParseMembershipAlterationFields(PropertyDict, EcomSalesLine);

        // [Then] The line is rejected, naming the Shopify line and the missing key
        _Assert.ExpectedError('917000000701');
        _Assert.ExpectedError('membershipid');
    end;

    [Test]
    procedure AlterationFields_SurroundingWhitespace_IsTrimmed()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
        ExpectedMembershipId: Guid;
        ExpectedOptionId: Guid;
    begin
        // [Scenario] Custom attributes are free text from the storefront, so stray whitespace must not fail the order.

        // [Given] Both ids padded with spaces, as a theme template easily produces
        PropertyDict.Add('membershipid', '  ' + _MembershipIdLbl + ' ');
        PropertyDict.Add('optionid', ' ' + _OptionIdLbl + '  ');
        Evaluate(ExpectedMembershipId, _MembershipIdLbl);
        Evaluate(ExpectedOptionId, _OptionIdLbl);

        // [When] The importer parses the alteration fields
        SpfyEcomSalesDocImport.ParseMembershipAlterationFields(PropertyDict, EcomSalesLine);

        // [Then] Both ids are read correctly
        _Assert.AreEqual(ExpectedMembershipId, EcomSalesLine."Membership Id", 'A padded membership id must be trimmed before it is evaluated.');
        _Assert.AreEqual(ExpectedOptionId, EcomSalesLine."Alteration Option System Id", 'A padded alteration option id must be trimmed before it is evaluated.');
    end;

    [Test]
    procedure AlterationFields_WhitespaceOnlyMembershipId_IsIgnored()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] A membershipid holding nothing but spaces counts as "not supplied", not as a malformed id -
        // it must not be pushed into Evaluate and reported as an invalid GUID. No alteration option is supplied
        // here, so this isolates the trimming rule from the option-without-membership contract violation.

        // [Given] A whitespace-only membership id, and nothing else
        PropertyDict.Add('membershipid', '   ');

        // [When] The importer parses the alteration fields
        SpfyEcomSalesDocImport.ParseMembershipAlterationFields(PropertyDict, EcomSalesLine);

        // [Then] Nothing is stored and no error is raised
        _Assert.IsTrue(IsNullGuid(EcomSalesLine."Membership Id"), 'A whitespace-only membershipid must be treated as absent, not as a malformed id.');
    end;

    [Test]
    procedure AlterationFields_InvalidMembershipId_Errors()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] A membership id that is not a GUID fails the import instead of being silently dropped.

        // [Given] A malformed membership id
        EcomSalesLine."Shopify ID" := '917000000701';
        PropertyDict.Add('membershipid', 'not-a-guid');

        // [When] The importer parses the alteration fields
        asserterror SpfyEcomSalesDocImport.ParseMembershipAlterationFields(PropertyDict, EcomSalesLine);

        // [Then] The line is rejected, naming the Shopify line, the field and the offending value
        _Assert.ExpectedError('917000000701');
        _Assert.ExpectedError(EcomSalesLine.FieldCaption("Membership Id"));
        _Assert.ExpectedError('not-a-guid');
    end;

    [Test]
    procedure AlterationFields_InvalidOptionId_Errors()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] An alteration option id that is not a GUID fails the import.

        // [Given] A valid membership id and a malformed alteration option id
        EcomSalesLine."Shopify ID" := '917000000701';
        PropertyDict.Add('membershipid', _MembershipIdLbl);
        PropertyDict.Add('optionid', 'not-a-guid-either');

        // [When] The importer parses the alteration fields
        asserterror SpfyEcomSalesDocImport.ParseMembershipAlterationFields(PropertyDict, EcomSalesLine);

        // [Then] The order is rejected, naming the Shopify line and the offending value
        _Assert.ExpectedError('917000000701');
        _Assert.ExpectedError('not-a-guid-either');
    end;

    #endregion

    #region Member creation attributes

    [Test]
    procedure MemberFields_AllSupportedKeys_AreMapped()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
        ExpectedBirthday: Date;
    begin
        // [Scenario] The documented Shopify member attribute contract maps onto the ecom sales line.

        // [Given] Line custom attributes holding every supported member key
        PropertyDict.Add('first_name', 'Ada');
        PropertyDict.Add('last_name', 'Lovelace');
        PropertyDict.Add('email', 'ada@example.com');
        PropertyDict.Add('phone', '+4512345678');
        PropertyDict.Add('city', 'Copenhagen');
        PropertyDict.Add('zip_code', '1050');
        PropertyDict.Add('country', 'DK');
        PropertyDict.Add('date_of_birth', '1815-12-10');
        ExpectedBirthday := DMY2Date(10, 12, 1815);

        // [When] The importer parses the member creation fields
        SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] Every value lands on its field
        _Assert.AreEqual('Ada', EcomSalesLine."Member First Name", 'first_name must map to Member First Name.');
        _Assert.AreEqual('Lovelace', EcomSalesLine."Member Last Name", 'last_name must map to Member Last Name.');
        _Assert.AreEqual('ada@example.com', EcomSalesLine."Member Email", 'email must map to Member Email.');
        _Assert.AreEqual('+4512345678', EcomSalesLine."Member Phone No.", 'phone must map to Member Phone No.');
        _Assert.AreEqual('Copenhagen', EcomSalesLine."Member City", 'city must map to Member City.');
        _Assert.AreEqual('1050', EcomSalesLine."Member Post Code", 'zip_code must map to Member Post Code.');
        _Assert.AreEqual('DK', EcomSalesLine."Member Country", 'country must map to Member Country.');
        _Assert.AreEqual(ExpectedBirthday, EcomSalesLine."Member Birthday", 'date_of_birth must be read as an XML format date.');
    end;

    [Test]
    procedure MemberFields_UnknownKey_IsIgnored()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] Attribute keys outside the agreed contract are dropped without failing the import.
        // GetOrderLineProperties lowercases keys, so a camelCase 'firstName' arrives as 'firstname' and
        // matches nothing. This test pins that behaviour: a key mismatch is silent, which is why the
        // storefront contract has to be kept in sync by hand.

        // [Given] A camelCase-derived key alongside a supported one
        PropertyDict.Add('firstname', 'Ada');
        PropertyDict.Add('last_name', 'Lovelace');

        // [When] The importer parses the member creation fields
        SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] Only the supported key is mapped
        _Assert.AreEqual('', EcomSalesLine."Member First Name", 'An unsupported attribute key must not populate a member field.');
        _Assert.AreEqual('Lovelace', EcomSalesLine."Member Last Name", 'A supported attribute key must still be mapped.');
    end;

    [Test]
    procedure MemberFields_EmptyValue_IsSkipped()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
        ExistingBirthday: Date;
    begin
        // [Scenario] An empty attribute value does not blank out or fail anything, in particular the date.
        // Like the blank membership id above, this pins the defensive contract of the internal procedure rather than
        // a reachable payload - AddPropertyToDict drops empty values before they ever reach the dictionary, so from
        // production's point of view an empty value is indistinguishable from an absent key.

        // [Given] A line that already holds a first name and a birthday
        ExistingBirthday := DMY2Date(10, 12, 1815);
        EcomSalesLine."Member First Name" := 'Ada';
        EcomSalesLine."Member Birthday" := ExistingBirthday;

        // [Given] Supported keys carrying empty values
        PropertyDict.Add('first_name', '');
        PropertyDict.Add('date_of_birth', '');

        // [When] The importer parses the member creation fields
        SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] The line is untouched and no error is raised
        _Assert.AreEqual('Ada', EcomSalesLine."Member First Name", 'An empty attribute value must not overwrite the field.');
        _Assert.AreEqual(ExistingBirthday, EcomSalesLine."Member Birthday", 'An empty date_of_birth must not overwrite the birthday.');
    end;

    [Test]
    procedure MemberFields_SurroundingWhitespace_IsTrimmed()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] Member attributes are free text from the storefront. Padding is removed, and a value that is
        // only whitespace counts as not supplied.

        // [Given] A line that already holds a last name
        EcomSalesLine."Member Last Name" := 'Lovelace';

        // [Given] Padded values and a whitespace-only last name
        PropertyDict.Add('first_name', ' Ada ');
        PropertyDict.Add('email', ' ada@example.com ');
        PropertyDict.Add('last_name', '   ');

        // [When] The importer parses the member creation fields
        SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] The padded values are stored trimmed and the last name is kept
        _Assert.AreEqual('Ada', EcomSalesLine."Member First Name", 'A padded first_name must be stored trimmed.');
        _Assert.AreEqual('ada@example.com', EcomSalesLine."Member Email", 'A padded email must be stored trimmed.');
        _Assert.AreEqual('Lovelace', EcomSalesLine."Member Last Name", 'A whitespace-only last_name must not overwrite the field.');
    end;

    [Test]
    procedure MemberFields_DateOfBirthWithTimePart_IsAccepted()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] A Shopify date picker commonly appends a time component. That must not abort the order:
        // the failure rolls back the whole document, and the log entry burns a retry (bounded by
        // "Max Doc Process Retry Count", default 5) before parking in Error for manual intervention.

        // [Given] A date of birth carrying a time component and stray whitespace
        PropertyDict.Add('date_of_birth', ' 1815-12-10T00:00:00Z ');

        // [When] The importer parses the member creation fields
        SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] The date part is read and the order survives
        _Assert.AreEqual(DMY2Date(10, 12, 1815), EcomSalesLine."Member Birthday", 'A date of birth with a time component must be reduced to its date part.');
    end;

    [Test]
    procedure MemberFields_DateOfBirthWithTrailingDigit_Errors()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] Only a real time component may be dropped. A value that is too long for any other reason
        // must fail, not be truncated into a date the member never entered - the birthday decides eligibility
        // in ValidateMemberDataForDirectCreation, and a fabricated one is undetectable afterwards.

        // [Given] A date of birth with a stray extra digit, as a mistyped hidden theme field produces
        EcomSalesLine."Shopify ID" := '917000000701';
        PropertyDict.Add('date_of_birth', '1990-01-023');

        // [When] The importer parses the member creation fields
        asserterror SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] The line is rejected instead of being read as 1990-01-02, naming the Shopify line and the value
        _Assert.ExpectedError('917000000701');
        _Assert.ExpectedError('1990-01-023');
    end;

    [Test]
    procedure MemberFields_DateOfBirthWithSpaceSeparator_IsAccepted()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] A space is as common a date/time separator as 'T' and must be handled the same way.

        // [Given] A date of birth whose time component is separated by a space
        PropertyDict.Add('date_of_birth', '1815-12-10 00:00:00');

        // [When] The importer parses the member creation fields
        SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] The date part is read
        _Assert.AreEqual(DMY2Date(10, 12, 1815), EcomSalesLine."Member Birthday", 'A space-separated time component must be dropped like a T-separated one.');
    end;

    [Test]
    procedure MemberFields_InvalidDateOfBirth_ErrorsNamingTheValue()
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        PropertyDict: Dictionary of [Text, Text];
    begin
        // [Scenario] A genuinely unparseable date still fails, but the message names the offending value so the
        // operator can tell which line and which attribute to fix on a multi-line order.

        // [Given] A date of birth in a format the contract does not allow
        EcomSalesLine."Shopify ID" := '917000000701';
        PropertyDict.Add('date_of_birth', '10/12/1815');

        // [When] The importer parses the member creation fields
        asserterror SpfyEcomSalesDocImport.ParseMemberCreationFields(PropertyDict, EcomSalesLine);

        // [Then] The line is rejected, naming the Shopify line, the field and the received value
        _Assert.ExpectedError('917000000701');
        _Assert.ExpectedError(EcomSalesLine.FieldCaption("Member Birthday"));
        _Assert.ExpectedError('10/12/1815');
    end;

    #endregion

    #region Legacy Post step sizing

    [Test]
    procedure LegacyPostStep_LineRefundedBeforeShipping_IsSizedToZero()
    var
        SalesHeader: Record "Sales Header";
        RefundedLine: Record "Sales Line";
        ShippedLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a line Shopify refunded before it shipped is sized to nothing on the Sales Order, while the shipped line is still shipped.
        // [GIVEN] A store and a Sales Order with line A, which Shopify refunded unshipped, and line B, which Shopify shipped
        StoreCode := 'SPFYLEG1';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300000101', 100, SalesHeader, RefundedLine);
        LibrarySpfyImport.AddShopifyLineToSalesOrder(SalesHeader, '936300000102', 100, 1, ShippedLine);

        // [GIVEN] The closed order as Shopify sends it: A with nothing left to fulfil, B fulfilled
        Order := LibrarySpfyImport.LegacyOrderJson('936300000100',
            LibrarySpfyImport.LegacyOrderLineText('936300000101', RefundedLine."No.", 100, 1, 0, '', false) + ',' +
            LibrarySpfyImport.LegacyOrderLineText('936300000102', ShippedLine."No.", 100, 1, 0, 'fulfilled', false),
            LibrarySpfyImport.LegacyFulfillmentText('936300000102', 1));

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] Line A keeps no quantity
        RefundedLine.Find();
        Expected := 0;
        _Assert.AreEqual(Expected, RefundedLine.Quantity, 'A line refunded before shipping must not keep its quantity.');
        // [THEN] Line A has nothing outstanding
        _Assert.AreEqual(Expected, RefundedLine."Outstanding Quantity", 'A line refunded before shipping must have nothing outstanding.');
        // [THEN] Line B ships its fulfilled unit
        ShippedLine.Find();
        Expected := 1;
        _Assert.AreEqual(Expected, ShippedLine."Qty. to Ship", 'The fulfilled line must still be shipped.');
    end;

    [Test]
    procedure LegacyPostStep_PartlyShippedLineWithTheRestRefunded_ShipsTheShippedUnits()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a line Shopify shipped in part and refunded for the rest is sized to the shipped units, and those units are shipped.
        // [GIVEN] A store and a Sales Order line of 2 units
        StoreCode := 'SPFYLEG2';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300000201', 100, SalesHeader, SalesLine);
        SalesLine.Validate(Quantity, 2);
        SalesLine.Modify(true);

        // [GIVEN] Shopify fulfilled 1 unit and refunded the other: status partial, nothing left to fulfil
        Order := LibrarySpfyImport.LegacyOrderJson('936300000200',
            LibrarySpfyImport.LegacyOrderLineText('936300000201', SalesLine."No.", 100, 2, 0, 'partial', false),
            LibrarySpfyImport.LegacyFulfillmentText('936300000201', 1));

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] The line is sized to the shipped unit
        SalesLine.Find();
        Expected := 1;
        _Assert.AreEqual(Expected, SalesLine.Quantity, 'The line must keep only the unit Shopify shipped.');
        // [THEN] That unit is shipped
        _Assert.AreEqual(Expected, SalesLine."Qty. to Ship", 'The unit Shopify shipped must be shipped.');
    end;

    [Test]
    procedure LegacyPostStep_LineShippedThenRefunded_KeepsItsShippedUnits()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a line Shopify shipped and then refunded keeps its shipped units although current_quantity is 0.
        // [GIVEN] A store and a Sales Order line of 1 unit
        StoreCode := 'SPFYLEG9';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300001501', 100, SalesHeader, SalesLine);

        // [GIVEN] Shopify fulfilled the unit and refunded it afterwards: current_quantity 0
        Order := LibrarySpfyImport.LegacyOrderJson('936300001500',
            LibrarySpfyImport.LegacyOrderLineWithCurrentQtyText('936300001501', SalesLine."No.", 100, 1, 0, 'fulfilled', false, 0),
            LibrarySpfyImport.LegacyFulfillmentText('936300001501', 1));

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] The line keeps the shipped unit
        SalesLine.Find();
        Expected := 1;
        _Assert.AreEqual(Expected, SalesLine.Quantity, 'The cap must not go below what Shopify fulfilled.');
        // [THEN] That unit is shipped
        _Assert.AreEqual(Expected, SalesLine."Qty. to Ship", 'The unit Shopify shipped must be shipped.');
    end;

    [Test]
    procedure LegacyPostStep_RefundedLineNotOnTheOrder_IsNotCreated()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        CountLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a line Shopify refunded before it shipped that is not on the Sales Order is not created.
        // [GIVEN] A store and a Sales Order with one line still to ship
        StoreCode := 'SPFYLEG3';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300000301', 100, SalesHeader, SalesLine);

        // [GIVEN] The order also holds a second line, refunded before it shipped, that the Sales Order never got
        Order := LibrarySpfyImport.LegacyOrderJson('936300000300',
            LibrarySpfyImport.LegacyOrderLineText('936300000301', SalesLine."No.", 100, 1, 1, '', false) + ',' +
            LibrarySpfyImport.LegacyOrderLineText('936300000302', SalesLine."No.", 100, 1, 0, '', false),
            '');

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] The Sales Order still has one line
        CountLine.SetRange("Document Type", SalesHeader."Document Type");
        CountLine.SetRange("Document No.", SalesHeader."No.");
        _Assert.AreEqual(1, CountLine.Count(), 'A refunded line that is not on the order must not be created.');
    end;

    [Test]
    procedure LegacyPostStep_ShippedLineRefundedUnfulfilled_KeepsItsShippedQuantity()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a line Business Central already shipped that Shopify refunded without a fulfillment keeps its shipped quantity instead of failing the import.
        // [GIVEN] A store and a Sales Order line Business Central already shipped
        StoreCode := 'SPFYLEG4';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300000401', 100, SalesHeader, SalesLine);
        LibrarySales.PostSalesDocument(SalesHeader, true, false);
        SalesHeader.Find();

        // [GIVEN] Shopify refunded the line with nothing fulfilled
        Order := LibrarySpfyImport.LegacyOrderJson('936300000400',
            LibrarySpfyImport.LegacyOrderLineText('936300000401', SalesLine."No.", 100, 1, 0, '', false),
            '');

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] The line keeps the quantity Business Central shipped
        SalesLine.Find();
        Expected := 1;
        _Assert.AreEqual(Expected, SalesLine.Quantity, 'A shipped line must not be sized below its shipped quantity.');
    end;

    [Test]
    procedure LegacyPostStep_SkippedLineInAnOpenFulfillment_KeepsItsQuantity()
    var
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a line whose units sit in an open fulfillment is not sized down, because the goods are still in transit.
        // [GIVEN] A store and a Sales Order line of 1 unit
        StoreCode := 'SPFYLEG5';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300000501', 100, SalesHeader, SalesLine);

        // [GIVEN] Shopify has nothing left to fulfil on the line because its unit is in an open fulfillment
        Order := LibrarySpfyImport.LegacyOrderJson('936300000500',
            LibrarySpfyImport.LegacyOrderLineText('936300000501', SalesLine."No.", 100, 1, 0, '', false),
            LibrarySpfyImport.LegacyFulfillmentWithStatusText('936300000501', 1, 'open'));

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] The line keeps its quantity
        SalesLine.Find();
        Expected := 1;
        _Assert.AreEqual(Expected, SalesLine.Quantity, 'A line in an open fulfillment must keep its quantity.');
    end;

    [Test]
    procedure LegacyPostStep_GiftCardLineRefundedBeforeFulfillment_DropsItsVoucherLine()
    var
        SalesHeader: Record "Sales Header";
        ItemLine: Record "Sales Line";
        GiftCardLine: Record "Sales Line";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        Expected: Decimal;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a gift card line Shopify refunded before fulfilling it is sized to nothing and loses the voucher line it would have issued.
        // [GIVEN] A store selling gift cards and a Sales Order with a gift card line that carries an unposted voucher line
        StoreCode := 'SPFYLEG7';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300001301', 100, SalesHeader, ItemLine);
        AddGiftCardLineWithVoucherLine(StoreCode, SalesHeader, '936300001302', GiftCardLine);

        // [GIVEN] Shopify refunded the gift card with nothing fulfilled
        Order := LibrarySpfyImport.LegacyOrderJson('936300001300',
            LibrarySpfyImport.LegacyOrderLineText('936300001302', '', 50, 1, 0, '', true),
            '');

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] The gift card line keeps no quantity
        GiftCardLine.Find();
        Expected := 0;
        _Assert.AreEqual(Expected, GiftCardLine.Quantity, 'A gift card refunded before fulfillment must not keep its quantity.');
        // [THEN] No unposted voucher line is left on it
        FilterUnpostedVoucherLines(GiftCardLine, NpRvSalesLine);
        _Assert.IsTrue(NpRvSalesLine.IsEmpty(), 'A gift card line with no quantity must not keep a voucher line to issue.');
    end;

    [Test]
    procedure LegacyPostStep_ShippedGiftCardLine_KeepsItsVoucherLine()
    var
        SalesHeader: Record "Sales Header";
        ItemLine: Record "Sales Line";
        GiftCardLine: Record "Sales Line";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderMgt: Codeunit "NPR Spfy Order Mgt.";
        Order: JsonToken;
        StoreCode: Code[20];
    begin
        // [SCENARIO] In the legacy Post step, a gift card line Shopify fulfilled keeps its unposted voucher line, because the voucher is still to be issued when the line is invoiced.
        // [GIVEN] A store selling gift cards and a Sales Order with a gift card line that carries an unposted voucher line
        StoreCode := 'SPFYLEG6';
        LibrarySpfyImport.CreateStore(StoreCode);
        LibrarySpfyImport.SetupSalesOrderWithShopifyLine('936300000601', 100, SalesHeader, ItemLine);
        AddGiftCardLineWithVoucherLine(StoreCode, SalesHeader, '936300000602', GiftCardLine);

        // [GIVEN] Shopify fulfilled the gift card
        Order := LibrarySpfyImport.LegacyOrderJson('936300000600',
            LibrarySpfyImport.LegacyOrderLineText('936300000602', '', 50, 1, 0, 'fulfilled', true),
            '{"status":"success","line_items":[{"id":936300000602,"fulfillment_status":"fulfilled","quantity":1}],' +
            '"receipt":{"gift_cards":[{"line_item_id":936300000602,"id":"936300000699","masked_code":"**** **** **** 1234"}]}}');

        // [WHEN] The Post step updates the lines
        SpfyOrderMgt.UpsertSalesLines(StoreCode, Order, SalesHeader, true);

        // [THEN] The gift card line still has a voucher line to issue
        GiftCardLine.Find();
        FilterUnpostedVoucherLines(GiftCardLine, NpRvSalesLine);
        _Assert.IsFalse(NpRvSalesLine.IsEmpty(), 'A fulfilled gift card line must keep its voucher line.');
    end;

    local procedure AddGiftCardLineWithVoucherLine(StoreCode: Code[20]; SalesHeader: Record "Sales Header"; OrderLineId: Text[30]; var GiftCardLine: Record "Sales Line")
    var
        ShopifyStore: Record "NPR Spfy Store";
        VoucherType: Record "NPR NpRv Voucher Type";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        LibraryERM: Codeunit "Library - ERM";
        LibrarySales: Codeunit "Library - Sales";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        VoucherType.Init();
        VoucherType.Code := CopyStr('GC' + StoreCode, 1, MaxStrLen(VoucherType.Code));
        VoucherType."Account No." := LibraryERM.CreateGLAccountWithSalesSetup();
        VoucherType."No. Series" := LibraryERM.CreateNoSeriesCode('GC');
        VoucherType."Arch. No. Series" := LibraryERM.CreateNoSeriesCode('GCA');
        VoucherType."Reference No. Type" := VoucherType."Reference No. Type"::Pattern;
        VoucherType."Reference No. Pattern" := '18[N][S][N*2]';
        if not VoucherType.Insert() then
            VoucherType.Modify();
        ShopifyStore.Get(StoreCode);
        ShopifyStore."Voucher Type (Sold at Shopify)" := VoucherType.Code;
        ShopifyStore.Modify();

        LibrarySales.CreateSalesLine(GiftCardLine, SalesHeader, GiftCardLine.Type::"G/L Account", VoucherType."Account No.", 1);
        GiftCardLine.Validate("Unit Price", 50);
        GiftCardLine.Modify(true);
        SpfyAssignedIDMgt.AssignShopifyID(GiftCardLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", OrderLineId, false);

        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Sales Document";
        NpRvSalesLine."Document Type" := GiftCardLine."Document Type";
        NpRvSalesLine."Document No." := GiftCardLine."Document No.";
        NpRvSalesLine."Document Line No." := GiftCardLine."Line No.";
        NpRvSalesLine."Voucher Type" := VoucherType.Code;
        NpRvSalesLine.Type := NpRvSalesLine.Type::"Top-up";
        NpRvSalesLine.Insert();
    end;

    local procedure FilterUnpostedVoucherLines(SalesLine: Record "Sales Line"; var NpRvSalesLine: Record "NPR NpRv Sales Line")
    begin
        NpRvSalesLine.SetRange("Document Type", SalesLine."Document Type");
        NpRvSalesLine.SetRange("Document No.", SalesLine."Document No.");
        NpRvSalesLine.SetRange("Document Line No.", SalesLine."Line No.");
        NpRvSalesLine.SetRange(Posted, false);
    end;

    #endregion

    #region Membership setup helpers

    local procedure CreateMembershipItem(var Item: Record Item)
    begin
        CreateMembershipItem(_MembershipItemNoLbl, 'Shopify membership item', Item);
    end;

    local procedure CreateMembershipItem(ItemNo: Code[20]; Description: Text[50]; var Item: Record Item)
    var
        MembershipSalesSetup: Record "NPR MM Members. Sales Setup";
    begin
        _MemberModuleLib.CreateItem(ItemNo, '', Description, 100);
        Item.Get(ItemNo);

        if MembershipSalesSetup.Get(MembershipSalesSetup.Type::ITEM, Item."No.") then
            exit;
        MembershipSalesSetup.Init();
        MembershipSalesSetup.Type := MembershipSalesSetup.Type::ITEM;
        MembershipSalesSetup."No." := Item."No.";
        MembershipSalesSetup.Insert();
    end;

    local procedure CreateAlterationItem(var Item: Record Item)
    var
        CommunityCode: Code[20];
        MembershipCodeTok: Label 'T-SPFY-MC', Locked = true;
    begin
        // Initialize creates the number series the community and membership setup draw from.
        _MemberModuleLib.Initialize();
        CommunityCode := _MemberModuleLib.SetupCommunity_Simple();
        _MemberModuleLib.SetupMembership_Simple(CommunityCode, MembershipCodeTok, '', 'Shopify membership');
        _MemberModuleLib.CreateItem(_AlterationItemNoLbl, '', 'Shopify membership alteration item', 50);
        _MemberModuleLib.SetupRenew_NoGraceNotStackable(MembershipCodeTok, _AlterationItemNoLbl, '', 'Shopify membership renewal');
        Item.Get(_AlterationItemNoLbl);
    end;

    #endregion

    /// <summary>The unsaved Event Log Entry shape InsertShopifyLog is handed by the poller: store, document type and
    /// document status only - everything else is read off the order JSON.</summary>
    local procedure InitCurrencyLogEntry(var LogEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20])
    begin
        LogEntry.Init();
        LogEntry."Store Code" := StoreCode;
        LogEntry."Document Type" := LogEntry."Document Type"::Order;
        LogEntry."Document Status" := LogEntry."Document Status"::Open;
    end;

    local procedure FindLoggedEntry(var LoggedEntry: Record "NPR Spfy Event Log Entry"; StoreCode: Code[20]; ShopifyId: Text[30])
    var
        Assert: Codeunit Assert;
    begin
        LoggedEntry.Reset();
        LoggedEntry.SetRange(Type, LoggedEntry.Type::"Incoming Sales Order");
        LoggedEntry.SetRange("Store Code", StoreCode);
        LoggedEntry.SetRange("Shopify ID", ShopifyId);
        Assert.IsTrue(LoggedEntry.FindFirst(), 'The order must be present in the event log.');
    end;

    local procedure OrderNodeOf(OrderResponse: JsonToken) OrderNode: JsonToken
    var
        MissingOrderNodeErr: Label 'Test fixture JSON has no data.order node.', Locked = true;
    begin
        if not OrderResponse.SelectToken('data.order', OrderNode) then
            Error(MissingOrderNodeErr);
    end;

    [MessageHandler]
    procedure FreshStartMessageHandler(Msg: Text[1024])
    begin
        // Swallows the "N failed log entries were given a fresh start" message. Rewinding the import marker discards
        // the stored order data of the store's failed entries, and telling the operator how many were touched is
        // deliberate - so every test that rewinds a marker over failed entries has to handle the message.
    end;

    [MessageHandler]
    procedure CapturingMessageHandler(Msg: Text[1024])
    begin
        _MessageCount += 1;
        _LastMessageText := Msg;
    end;

    local procedure LastOrdersImportedAt(StoreCode: Code[20]): DateTime
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        SpfyStore.Get(StoreCode);
        SpfyStore.CalcFields("Last Orders Imported At (FF)");
        exit(SpfyStore."Last Orders Imported At (FF)");
    end;

    local procedure LastReturnsImportedAt(StoreCode: Code[20]): DateTime
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        SpfyStore.Get(StoreCode);
        SpfyStore.CalcFields("Last Returns Imported At (FF)");
        exit(SpfyStore."Last Returns Imported At (FF)");
    end;
}
#endif
