codeunit 85712 "NPR Spfy Card Details Tests"
{
    // [FEATURE] Shopify card details looked up at the payment provider
    // Shopify sends no card company for some payment gateways (Vibrant payments arrive on Quickpay gateway names), so every such
    // payment fell through to the gateway's payment mapping. With a card details source set up for the gateway, the card is looked up
    // at the provider before the mapping is chosen. The provider is replaced by a mock, or Vibrant's answer by an HTTP handler, so no
    // test calls Vibrant.
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _VibrantResponseBody: Text;
        _VibrantRequestPath: Text;
        _ShopifyResponseBody: Text;
        _VibrantStatusCode: Integer;
        _VibrantRequestCount: Integer;
        _VibrantRequestWasGet: Boolean;
        _LibrarySpfyLegacyReturn: Codeunit "NPR Library Spfy Legacy Return";
        _StoreCodeLbl: Label 'SPFYCARD', Locked = true;
        _GatewayLbl: Label 'Quickpay', Locked = true;
        _GatewayMethodLbl: Label 'SPFYCDGEN', Locked = true;
        _DankortMethodLbl: Label 'SPFYCDDK', Locked = true;
        _VisaMethodLbl: Label 'SPFYCDVISA', Locked = true;
        _AuthorizationTxnId: Text[30];
        _TestSeed: Integer;

    [Test]
    procedure VibrantCharges_SucceededChargeGivesTheCardInShopifySpelling()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
        Found: Boolean;
    begin
        // [SCENARIO] Vibrant's succeeded charge is read into Shopify's card fields, with the brand spelled as Shopify spells the card company.
        Initialize();

        // [GIVEN] Vibrant's answer with one succeeded Dankort charge paid through MobilePay
        // [WHEN] The answer is read
        Found := SpfyVibrantCardDetails.ParseCharges(ChargesJson(ChargeJson('succeeded', '1795785985000', 'dankort', '4495', 10, 2028, '{"type":"mobilepay_online"}')), 'pay-test', PaymentDetails);

        // [THEN] The card is found with company Dankort, the last four digits and the expiry
        _Assert.IsTrue(Found, 'A succeeded charge must give a card.');
        _Assert.AreEqual('Dankort', JsonText(PaymentDetails, 'company'), 'The brand must be spelled as Shopify spells the card company.');
        _Assert.AreEqual('4495', JsonText(PaymentDetails, 'number'), 'The last four digits must be kept.');
        _Assert.AreEqual(10, JsonInteger(PaymentDetails, 'expirationMonth'), 'The expiry month must be kept.');
        _Assert.AreEqual(2028, JsonInteger(PaymentDetails, 'expirationYear'), 'The expiry year must be kept.');
    end;

    [Test]
    procedure VibrantCharges_FailedAttemptIsSkipped()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
    begin
        // [SCENARIO] A failed attempt is not taken for the payment, even when it is Vibrant's newest charge for the Shopify payment.
        Initialize();

        // [GIVEN] Vibrant's answer with a succeeded Visa charge and a newer failed Dankort charge, without a wallet object
        // [WHEN] The answer is read
        SpfyVibrantCardDetails.ParseCharges(
            ChargesJson(ChargeJson('succeeded', '1795785939000', 'visa', '1111', 4, 2030, 'null') + ',' + ChargeJson('failed', '1795785985000', 'dankort', '4495', 10, 2028, '')),
            'pay-test', PaymentDetails);

        // [THEN] The card is the Visa of the succeeded charge
        _Assert.AreEqual('Visa', JsonText(PaymentDetails, 'company'), 'The card must come from the succeeded charge.');
        _Assert.AreEqual('1111', JsonText(PaymentDetails, 'number'), 'The last four digits must come from the succeeded charge.');
    end;

    [Test]
    procedure VibrantCharges_NoSucceededCharge_NoCard()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
        Found: Boolean;
    begin
        // [SCENARIO] A Shopify payment whose only Vibrant charge failed gives no card, so the gateway's payment mapping stays in use.
        Initialize();

        // [GIVEN] Vibrant's answer with one failed charge
        // [WHEN] The answer is read
        Found := SpfyVibrantCardDetails.ParseCharges(ChargesJson(ChargeJson('failed', '1795785985000', 'dankort', '4495', 10, 2028, '')), 'pay-test', PaymentDetails);

        // [THEN] No card is found
        _Assert.IsFalse(Found, 'A failed charge must not give a card.');
        _Assert.AreEqual(0, PaymentDetails.Keys().Count(), 'No card field may be set.');
    end;

    [Test]
    procedure VibrantCharges_UnknownBrand_NoCardCompany()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
    begin
        // [SCENARIO] A card Vibrant reports as brand unknown gives no card company, so the gateway's payment mapping stays in use.
        Initialize();

        // [GIVEN] Vibrant's answer with a succeeded charge of brand unknown
        // [WHEN] The answer is read
        SpfyVibrantCardDetails.ParseCharges(ChargesJson(ChargeJson('succeeded', '1795785985000', 'unknown', '0803', 4, 2030, 'null')), 'pay-test', PaymentDetails);

        // [THEN] The card company is left out and the last four digits are kept
        _Assert.IsFalse(PaymentDetails.Contains('company'), 'An unknown brand must not become a card company.');
        _Assert.AreEqual('0803', JsonText(PaymentDetails, 'number'), 'The last four digits must still be kept.');
    end;

    [Test]
    procedure VibrantPayment_NcQueue_GetsTheMappingOfItsCardCompany()
    var
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the NC task queue, a payment on a gateway with a card details source gets the payment mapping of the card the provider reports.
        Initialize();

        // [GIVEN] An invoice of 100, a card details source for the Quickpay gateway and a provider reporting a Dankort card
        InvoiceNo := 'SPFYCD-NC1';
        InsertInvoice(InvoiceNo, 100);
        Mock.SetCard('Dankort', '4495', 10, 2028);

        // [WHEN] The payment lines are built from a Quickpay authorization of 100 that carries no card details
        UpdatePaymentLines(false, InvoiceNo, AuthorizationsJson(100), Mock);

        // [THEN] The card line uses the Dankort payment method and its account, and carries the card
        AssertCardLine(InvoiceNo, _DankortMethodLbl, 'Dankort', '4495', '10/2028');
        _Assert.AreEqual(1, Mock.RequestCount(), 'The provider must be asked once.');
        _Assert.AreEqual('pay-' + _AuthorizationTxnId, Mock.RequestedPaymentId(1), 'The provider must be asked by the Shopify payment id.');
    end;

    [Test]
    procedure VibrantPayment_TaskList_GetsTheMappingOfItsCardCompany()
    var
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] On the Shopify Task List, a payment on a gateway with a card details source gets the payment mapping of the card the provider reports.
        Initialize();

        // [GIVEN] An invoice of 100, a card details source for the Quickpay gateway and a provider reporting a Visa card
        InvoiceNo := 'SPFYCD-TL1';
        InsertInvoice(InvoiceNo, 100);
        Mock.SetCard('Visa', '1111', 4, 2030);

        // [WHEN] The payment lines are built from a Quickpay authorization of 100 that carries no card details
        UpdatePaymentLines(true, InvoiceNo, AuthorizationsJson(100), Mock);

        // [THEN] The card line uses the Visa payment method and its account, and carries the card
        AssertCardLine(InvoiceNo, _VisaMethodLbl, 'Visa', '1111', '04/2030');
    end;

    [Test]
    procedure GatewayWithoutCardDetailsSource_IsNotLookedUp()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A gateway with no card details source is not looked up, and its payment keeps the gateway's payment mapping as before.
        Initialize();

        // [GIVEN] An invoice of 100, no card details source for the Quickpay gateway and a provider that would report a Dankort card
        InvoiceNo := 'SPFYCD-NC2';
        InsertInvoice(InvoiceNo, 100);
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        CardDetailsSource.Delete(true);
        Mock.SetCard('Dankort', '4495', 10, 2028);

        // [WHEN] The payment lines are built from a Quickpay authorization of 100
        UpdatePaymentLines(false, InvoiceNo, AuthorizationsJson(100), Mock);

        // [THEN] The provider is not asked and the card line uses the gateway's payment method
        _Assert.AreEqual(0, Mock.RequestCount(), 'A gateway without a card details source must not be looked up.');
        AssertCardLine(InvoiceNo, _GatewayMethodLbl, '', '', '');
    end;

    [Test]
    procedure DisabledCardDetailsSource_IsNotLookedUp()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] A disabled card details source is not used, and the payment keeps the gateway's payment mapping.
        Initialize();

        // [GIVEN] An invoice of 100, the Quickpay card details source disabled and a provider that would report a Dankort card
        InvoiceNo := 'SPFYCD-NC3';
        InsertInvoice(InvoiceNo, 100);
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        CardDetailsSource.Validate(Enabled, false);
        CardDetailsSource.Modify();
        Mock.SetCard('Dankort', '4495', 10, 2028);

        // [WHEN] The payment lines are built from a Quickpay authorization of 100
        UpdatePaymentLines(false, InvoiceNo, AuthorizationsJson(100), Mock);

        // [THEN] The provider is not asked and the card line uses the gateway's payment method
        _Assert.AreEqual(0, Mock.RequestCount(), 'A disabled card details source must not be looked up.');
        AssertCardLine(InvoiceNo, _GatewayMethodLbl, '', '', '');
    end;

    [Test]
    procedure CardCompanyFromShopify_IsNotLookedUp()
    var
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] When Shopify sends the card company itself, the provider is not asked and Shopify's card picks the payment mapping.
        Initialize();

        // [GIVEN] An invoice of 100 and a provider that would report a Dankort card
        InvoiceNo := 'SPFYCD-NC4';
        InsertInvoice(InvoiceNo, 100);
        Mock.SetCard('Dankort', '4495', 10, 2028);

        // [WHEN] The payment lines are built from a Quickpay authorization of 100 for which Shopify reports a Visa card
        UpdatePaymentLines(false, InvoiceNo, '[' + AuthorizationJson(_AuthorizationTxnId, 100, '{"company":"Visa","number":"•••• •••• •••• 1111","expirationMonth":4,"expirationYear":2030}') + ']', Mock);

        // [THEN] The provider is not asked and the card line uses the Visa payment method
        _Assert.AreEqual(0, Mock.RequestCount(), 'A card company sent by Shopify must not be looked up.');
        AssertCardLine(InvoiceNo, _VisaMethodLbl, 'Visa', '1111', '04/2030');
    end;

    [Test]
    procedure ProviderWithoutCard_GatewayMappingIsUsed()
    var
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] When the provider has no usable charge for the payment, the payment keeps the gateway's payment mapping and the import goes on.
        Initialize();

        // [GIVEN] An invoice of 100 and a provider that knows no card for the payment
        InvoiceNo := 'SPFYCD-NC5';
        InsertInvoice(InvoiceNo, 100);
        Mock.SetNoCard();

        // [WHEN] The payment lines are built from a Quickpay authorization of 100
        UpdatePaymentLines(false, InvoiceNo, AuthorizationsJson(100), Mock);

        // [THEN] The provider was asked and the card line uses the gateway's payment method
        _Assert.AreEqual(1, Mock.RequestCount(), 'The provider must be asked.');
        AssertCardLine(InvoiceNo, _GatewayMethodLbl, '', '', '');
    end;

    [Test]
    procedure ProviderFails_NoPaymentLineIsCreated()
    var
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
        ProviderDownErr: Label 'Vibrant could not be reached.', Locked = true;
    begin
        // [SCENARIO] When the provider cannot be asked, the payment lines are not built, so no payment goes to the gateway's account and the task is retried.
        Initialize();

        // [GIVEN] An invoice of 100 and a provider that fails
        InvoiceNo := 'SPFYCD-NC6';
        InsertInvoice(InvoiceNo, 100);
        Mock.SetError(ProviderDownErr);

        // [WHEN] The payment lines are built from a Quickpay authorization of 100
        asserterror UpdatePaymentLines(false, InvoiceNo, AuthorizationsJson(100), Mock);

        // [THEN] The provider's error stops the build and the invoice has no card line
        _Assert.ExpectedError(ProviderDownErr);
        _Assert.AreEqual(0, CardLineCount(InvoiceNo), 'No card line may be created when the provider fails.');
    end;

    [Test]
    [CommitBehavior(CommitBehavior::Ignore)]
    procedure CaptureRefresh_TaskList_KeepsTheCardFromTheProvider()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        SpfyTask: Record "NPR Spfy Task";
        SpfyTaskCapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        GraphQLMock: Codeunit "NPR Spfy Mock GraphQL Client";
        CardMock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] When the capture task finds the payment already captured in Shopify, the card line keeps the card the provider reported, although Shopify sends no card details.
        Initialize();

        // [GIVEN] An invoice whose card line was built from a Quickpay authorization of 100 and carries the Dankort card the provider reported
        InvoiceNo := 'SPFYCD-TL2';
        InsertInvoice(InvoiceNo, 100);
        CardMock.SetCard('Dankort', '4495', 10, 2028);
        UpdatePaymentLines(true, InvoiceNo, AuthorizationsJson(100), CardMock);
        FilterCardLines(InvoiceNo, PaymentLine);
        PaymentLine.FindFirst();

        // [GIVEN] Shopify reporting the authorization as captured in full, still with no card details, and a capture task for the card line
        GraphQLMock.AddResponse('OrderTransactions', CapturedAuthorizationResponseJson(100));
        SpfyTaskCapturePayment.SetGraphQLClient(GraphQLMock);
        InsertCaptureTask(PaymentLine, SpfyTask);

        // [WHEN] The capture task runs
        SpfyTaskCapturePayment.Run(SpfyTask);

        // [THEN] The card line is marked captured and still carries the provider's card
        PaymentLine.GetBySystemId(PaymentLine.SystemId);
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'The capture task must find the payment captured in Shopify.');
        _Assert.AreEqual('Dankort', PaymentLine.Brand, 'The capture must not wipe the card company.');
        _Assert.AreEqual('4495', PaymentLine."Card Summary", 'The capture must not wipe the last four digits.');
        _Assert.AreEqual('10/2028', PaymentLine."Expiry Date Text", 'The capture must not wipe the expiry.');
    end;

    [Test]
    [HandlerFunctions('VibrantAnswers')]
    procedure VibrantLookup_AsksForTheShopifyPaymentAndReadsTheCard()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
        Found: Boolean;
    begin
        // [SCENARIO] The Vibrant lookup asks Vibrant's charges endpoint for the Shopify payment id and reads the card from the answer.
        Initialize();

        // [GIVEN] The Quickpay card details source and Vibrant answering with a succeeded Visa charge
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        SetVibrantAnswer(200, ChargesJson(ChargeJson('succeeded', '1795785985000', 'visa', '1111', 4, 2030, 'null')));

        // [WHEN] The card of Shopify payment pay-abc is looked up
        Found := SpfyVibrantCardDetails.GetPaymentDetails(CardDetailsSource, 'pay-abc', PaymentDetails);

        // [THEN] One GET for that payment id reached Vibrant's charges endpoint and the card is the Visa
        _Assert.AreEqual(1, _VibrantRequestCount, 'Vibrant must be asked once.');
        _Assert.IsTrue(_VibrantRequestWasGet, 'The lookup must be a GET.');
        _Assert.IsTrue(_VibrantRequestPath.Contains('/pos/v1/charges/shopify/pay-abc'), 'The lookup must ask for the charges of the Shopify payment id.');
        _Assert.IsTrue(Found, 'The card must be found.');
        _Assert.AreEqual('Visa', JsonText(PaymentDetails, 'company'), 'The card company must come from Vibrant''s answer.');
    end;

    [Test]
    [HandlerFunctions('VibrantAnswers')]
    procedure VibrantRejectsTheKey_LookupStopsWithTheKeyError()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
    begin
        // [SCENARIO] When Vibrant rejects the API key, the lookup stops with an error that points at the card details source to fix.
        Initialize();

        // [GIVEN] The Quickpay card details source and Vibrant answering 401
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        SetVibrantAnswer(401, '{"message":"Unauthorized"}');

        // [WHEN] The card of a Shopify payment is looked up
        asserterror SpfyVibrantCardDetails.GetPaymentDetails(CardDetailsSource, 'pay-abc', PaymentDetails);

        // [THEN] The lookup stops with the rejected-key error
        _Assert.ExpectedError('Vibrant rejected the API key');
    end;

    [Test]
    [HandlerFunctions('VibrantAnswers')]
    procedure VibrantServerError_NoPaymentLineIsCreated()
    var
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] When Vibrant answers with a server error, the payment lines are not built, so no payment goes to the gateway's account and the task is retried.
        Initialize();

        // [GIVEN] An invoice of 100 and Vibrant answering 500
        InvoiceNo := 'SPFYCD-NC7';
        InsertInvoice(InvoiceNo, 100);
        SetVibrantAnswer(500, 'Internal Server Error');

        // [WHEN] The payment lines are built from a Quickpay authorization of 100, with the lookup going through the Vibrant client
        asserterror UpdatePaymentLinesThroughVibrant(InvoiceNo, AuthorizationsJson(100));

        // [THEN] Vibrant's error stops the build and the invoice has no card line
        _Assert.ExpectedError('Vibrant answered HTTP 500');
        _Assert.AreEqual(0, CardLineCount(InvoiceNo), 'No card line may be created when Vibrant fails.');
    end;

    [Test]
    procedure VibrantCharges_NewestOfTwoSucceededChargesGivesTheCard()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
    begin
        // [SCENARIO] When Vibrant holds two succeeded charges for one Shopify payment, the card comes from the newest, wherever it is listed.
        Initialize();

        // [GIVEN] Vibrant's answer listing an older succeeded Dankort charge before a newer succeeded Visa charge
        // [WHEN] The answer is read
        SpfyVibrantCardDetails.ParseCharges(
            ChargesJson(ChargeJson('succeeded', '1795785939000', 'dankort', '4495', 10, 2028, 'null') + ',' + ChargeJson('succeeded', '1795785985000', 'visa', '1111', 4, 2030, 'null')),
            'pay-test', PaymentDetails);

        // [THEN] The card is the Visa of the newer charge
        _Assert.AreEqual('Visa', JsonText(PaymentDetails, 'company'), 'The card must come from the newest succeeded charge.');
    end;

    [Test]
    procedure VibrantCharges_CardPresentChargeGivesTheCard()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
        CardPresentChargesTok: Label '{"object":"list","data":[{"id":"ch_test","created":1,"status":"succeeded","paymentMethodDetails":{"cardPresent":{"brand":"mastercard","last4":"0803","expMonth":4,"expYear":2030},"type":"card_present"}}]}', Locked = true;
    begin
        // [SCENARIO] A charge Vibrant reports with card-present details gives the card as well.
        Initialize();

        // [GIVEN] Vibrant's answer with one succeeded card-present Mastercard charge
        // [WHEN] The answer is read
        SpfyVibrantCardDetails.ParseCharges(CardPresentChargesTok, 'pay-test', PaymentDetails);

        // [THEN] The card company is Mastercard
        _Assert.AreEqual('Mastercard', JsonText(PaymentDetails, 'company'), 'A card-present charge must give the card company.');
    end;

    [Test]
    procedure ExistingPaymentDetails_KeepShopifysFieldsAndGetTheCardCompany()
    var
        SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        Transactions: JsonArray;
        Transaction: JsonToken;
    begin
        // [SCENARIO] When Shopify sends payment details without a card company, the card company is added and the fields Shopify did send are kept.
        Initialize();

        // [GIVEN] A Quickpay authorization whose payment details carry a payment method name and a blank card company, and a provider reporting a Dankort card
        Transactions.ReadFrom('[' + AuthorizationJson(_AuthorizationTxnId, 100, '{"paymentMethodName":"card","company":""}') + ']');
        Transactions.Get(0, Transaction);
        Mock.SetCard('Dankort', '4495', 10, 2028);
        SpfyCardDetailsMgt.SetProvider(Mock);

        // [WHEN] The authorization is enriched
        SpfyCardDetailsMgt.EnrichTransaction(Transaction, Transactions, _StoreCodeLbl);

        // [THEN] The payment details carry the card company and still carry Shopify's payment method name
        _Assert.AreEqual('Dankort', JsonTokenText(Transaction, 'paymentDetails.company'), 'The card company must be added.');
        _Assert.AreEqual('card', JsonTokenText(Transaction, 'paymentDetails.paymentMethodName'), 'Shopify''s own payment details must be kept.');
    end;

    [Test]
    procedure RefundWithoutItsParent_IsNotLookedUp()
    var
        SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        Transactions: JsonArray;
        Refund: JsonToken;
        TransactionsTok: Label '[%1]', Locked = true;
    begin
        // [SCENARIO] A refund whose parent is not among the order's transactions is not looked up, since the provider only knows authorizations and sales.
        Initialize();

        // [GIVEN] A refund of a capture that is missing from the order's transactions, and a provider that would report a Dankort card
        Transactions.ReadFrom(StrSubstNo(TransactionsTok, ChildJson(TransactionId(3), 'REFUND', TransactionId(2), 'CAPTURE', 40)));
        Transactions.Get(0, Refund);
        Mock.SetCard('Dankort', '4495', 10, 2028);
        SpfyCardDetailsMgt.SetProvider(Mock);

        // [WHEN] The refund is enriched
        SpfyCardDetailsMgt.EnrichTransaction(Refund, Transactions, _StoreCodeLbl);

        // [THEN] The provider is not asked and the refund carries no card company
        _Assert.AreEqual(0, Mock.RequestCount(), 'A refund without its parent must not be looked up.');
        _Assert.AreEqual('', JsonTokenText(Refund, 'paymentDetails.company'), 'The refund must not get a card company.');
    end;

    [Test]
    [CommitBehavior(CommitBehavior::Ignore)]
    [HandlerFunctions('ShopifyAnswers')]
    procedure CaptureRefresh_NcQueue_KeepsTheCardFromTheProvider()
    var
        NcTask: Record "NPR Nc Task";
        PaymentLine: Record "NPR Magento Payment Line";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        CardMock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
    begin
        // [SCENARIO] When the NC capture task finds the payment already captured in Shopify, the card line keeps the card the provider reported, although Shopify sends no card details.
        Initialize();

        // [GIVEN] An invoice whose card line was built on the NC queue from a Quickpay authorization of 100 and carries the Dankort card the provider reported
        InvoiceNo := 'SPFYCD-NC8';
        InsertInvoice(InvoiceNo, 100);
        CardMock.SetCard('Dankort', '4495', 10, 2028);
        UpdatePaymentLines(false, InvoiceNo, AuthorizationsJson(100), CardMock);
        FilterCardLines(InvoiceNo, PaymentLine);
        PaymentLine.FindFirst();

        // [GIVEN] Shopify answering the transactions query with the authorization captured in full, still with no card details, and a capture task for the card line
        AllowHttpRequests();
        SetStoreAccessToken();
        _ShopifyResponseBody := CapturedAuthorizationResponseJson(100);
        InsertLegacyCaptureTask(PaymentLine, NcTask);

        // [WHEN] The capture task runs
        SpfyCapturePayment.Run(NcTask);

        // [THEN] The card line is marked captured and still carries the provider's card
        PaymentLine.GetBySystemId(PaymentLine.SystemId);
        _Assert.AreNotEqual(0D, PaymentLine."Date Captured", 'The capture task must find the payment captured in Shopify.');
        _Assert.AreEqual('Dankort', PaymentLine.Brand, 'The capture must not wipe the card company.');
        _Assert.AreEqual('4495', PaymentLine."Card Summary", 'The capture must not wipe the last four digits.');
        _Assert.AreEqual('10/2028', PaymentLine."Expiry Date Text", 'The capture must not wipe the expiry.');
    end;

    [Test]
    procedure DeletedStore_TakesItsCardDetailsSourcesAndKeysWithIt()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        DeletedSource: Record "NPR Spfy Card Details Source";
        SpfyStore: Record "NPR Spfy Store";
        StoreCodeTok: Label 'SPFYCDDEL', Locked = true;
    begin
        // [SCENARIO] Deleting a Shopify store deletes its card details sources and their API keys, so a store created later under the same code does not inherit them.
        Initialize();

        // [GIVEN] A second store with a Quickpay card details source holding an API key
        SetupStorePayments(StoreCodeTok);
        DeletedSource.Get(StoreCodeTok, _GatewayLbl);
        _Assert.IsTrue(DeletedSource.HasApiKey(), 'The source must hold an API key before the store is deleted.');
        SpfyStore.Get(StoreCodeTok);

        // [WHEN] The store is deleted
        SpfyStore.Delete(true);

        // [THEN] The store's card details source and its API key are gone
        CardDetailsSource.SetRange("Store Code", StoreCodeTok);
        _Assert.RecordIsEmpty(CardDetailsSource);
        _Assert.IsFalse(DeletedSource.HasApiKey(), 'The API key must be removed with its source.');
    end;

    [Test]
    procedure EnablingASourceWithoutApiKey_IsRefused()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        GatewayTok: Label 'Quickpay without key', Locked = true;
    begin
        // [SCENARIO] A card details source cannot be enabled before its API key is set, so an enabled source never fails on a missing key during import.
        Initialize();

        // [GIVEN] A card details source with no API key
        CardDetailsSource.Init();
        CardDetailsSource."Store Code" := _StoreCodeLbl;
        CardDetailsSource."Payment Gateway" := GatewayTok;
        CardDetailsSource.Insert(true);

        // [WHEN] The source is enabled
        asserterror CardDetailsSource.Validate(Enabled, true);

        // [THEN] Enabling is refused with the missing-key error
        _Assert.ExpectedError('Set the API key before you enable');
    end;

    [Test]
    procedure VibrantCharges_NewestSucceededChargeListedFirstGivesTheCard()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
    begin
        // [SCENARIO] When Vibrant lists the newest of two succeeded charges first, the card still comes from that newest charge.
        Initialize();

        // [GIVEN] Vibrant's answer listing a newer succeeded Visa charge before an older succeeded Dankort charge
        // [WHEN] The answer is read
        SpfyVibrantCardDetails.ParseCharges(
            ChargesJson(ChargeJson('succeeded', '1795785985000', 'visa', '1111', 4, 2030, 'null') + ',' + ChargeJson('succeeded', '1795785939000', 'dankort', '4495', 10, 2028, 'null')),
            'pay-test', PaymentDetails);

        // [THEN] The card is the Visa of the newer charge
        _Assert.AreEqual('Visa', JsonText(PaymentDetails, 'company'), 'The card must come from the newest succeeded charge.');
    end;

    [Test]
    procedure RefundOfACardSale_IsLookedUpByTheSale()
    var
        SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        Transactions: JsonArray;
        Refund: JsonToken;
        TransactionsTok: Label '[%1,%2]', Locked = true;
        SaleTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"SALE","status":"SUCCESS","gateway":"%2","paymentId":"pay-%1","paymentDetails":null}', Locked = true;
    begin
        // [SCENARIO] A refund of a card sale is looked up by the sale, which the provider knows under its Shopify payment id.
        Initialize();

        // [GIVEN] A Quickpay card sale and a refund of it, and a provider reporting a Visa card
        Transactions.ReadFrom(StrSubstNo(TransactionsTok, StrSubstNo(SaleTok, TransactionId(4), _GatewayLbl), ChildJson(TransactionId(5), 'REFUND', TransactionId(4), 'SALE', 60)));
        Transactions.Get(1, Refund);
        Mock.SetCard('Visa', '1111', 4, 2030);
        SpfyCardDetailsMgt.SetProvider(Mock);

        // [WHEN] The refund is enriched
        SpfyCardDetailsMgt.EnrichTransaction(Refund, Transactions, _StoreCodeLbl);

        // [THEN] The provider is asked by the sale's payment id and the refund gets the card company
        _Assert.AreEqual('pay-' + TransactionId(4), Mock.RequestedPaymentId(1), 'A refund of a sale must be looked up by the sale.');
        _Assert.AreEqual('Visa', JsonTokenText(Refund, 'paymentDetails.company'), 'The refund must get the card company of the sale.');
    end;

    [Test]
    procedure OrderTransactions_OnlyTheAuthorizationIsLookedUp()
    var
        SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        Response: JsonToken;
        NewDocument: RecordId;
        ResponseTok: Label '{"data":{"order":{"transactions":[%1,%2,%3,%4]}}}', Locked = true;
    begin
        // [SCENARIO] Reading a Shopify order looks its authorization up once, and does not look up failed attempts, captures or refunds, which get no payment line of their own.
        Initialize();

        // [GIVEN] A new order with a Quickpay authorization, a failed authorization attempt, a capture of the authorization and a refund of the capture, and a provider reporting a Dankort card
        Response.ReadFrom(StrSubstNo(ResponseTok,
            AuthorizationJson(_AuthorizationTxnId, 100, 'null'),
            AuthorizationJson(TransactionId(6), 100, 'null').Replace('"status":"SUCCESS"', '"status":"FAILURE"'),
            ChildJson(TransactionId(2), 'CAPTURE', _AuthorizationTxnId, 'AUTHORIZATION', 100),
            ChildJson(TransactionId(3), 'REFUND', TransactionId(2), 'CAPTURE', 40)));
        Mock.SetCard('Dankort', '4495', 10, 2028);
        SpfyCardDetailsMgt.SetProvider(Mock);

        // [WHEN] The document's transactions are enriched
        SpfyCardDetailsMgt.EnrichDocumentTransactions(Response, _StoreCodeLbl, NewDocument);

        // [THEN] The provider was asked once, and only the authorization carries the card company
        _Assert.AreEqual(1, Mock.RequestCount(), 'Each payment must be looked up once.');
        _Assert.AreEqual('Dankort', JsonTokenText(Response, 'data.order.transactions[0].paymentDetails.company'), 'The authorization must carry the card company.');
        _Assert.AreEqual('', JsonTokenText(Response, 'data.order.transactions[1].paymentDetails.company'), 'A failed attempt must not be looked up.');
        _Assert.AreEqual('', JsonTokenText(Response, 'data.order.transactions[2].paymentDetails.company'), 'A capture must not be looked up.');
        _Assert.AreEqual('', JsonTokenText(Response, 'data.order.transactions[3].paymentDetails.company'), 'A refund must not be looked up.');
    end;

    [Test]
    procedure EcommerceOrder_StoredOrderData_IsLookedUpWhileRead()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        OrderJson: JsonToken;
        OrderToken: JsonToken;
        Response: JsonToken;
        Transactions: JsonArray;
        StoreCode: Code[20];
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyOrderId: Text[30];
    begin
        // [SCENARIO] An Ecommerce order read from the order data stored on its entry is looked up while it is read, before the document is created.
        Initialize();

        // [GIVEN] An order entry whose stored order data holds a Quickpay authorization with no card details, and a provider reporting a Dankort card
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        SetupStorePayments(StoreCode);
        ShopifyOrderId := TransactionId(94);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyOrderId);
        OrderJson := LibrarySpfyImport.BuildReplayableItemOrderJson(ShopifyOrderId, Sku, 100);
        OrderJson.SelectToken('data.order', OrderToken);
        Transactions.ReadFrom(AuthorizationsJson(100));
        OrderToken.AsObject().Replace('transactions', Transactions);
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, OrderJson);
        Mock.SetCard('Dankort', '4495', 10, 2028);
        SpfyOrderApiHelper.SetCardDetailsProvider(Mock);

        // [WHEN] The order is read for the import
        SpfyOrderApiHelper.GetOrderDetails(LogEntry, Response);

        // [THEN] The provider was asked once and the authorization in the document carries the card company
        _Assert.AreEqual(1, Mock.RequestCount(), 'The card must be looked up while the order is read.');
        _Assert.AreEqual('Dankort', JsonTokenText(Response, 'data.order.transactions[0].paymentDetails.company'), 'The authorization must carry the card company.');
    end;

    [Test]
    procedure RefundTransaction_IsLookedUpByItsAuthorization()
    var
        SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        Transactions: JsonArray;
        Refund: JsonToken;
        OriginalRefund: JsonToken;
        RefundJsonBefore: Text;
        RefundJsonAfter: Text;
        TransactionsTok: Label '[%1,%2,%3]', Locked = true;
    begin
        // [SCENARIO] A refund is looked up by the authorization it belongs to, two parents up, because the provider does not know the ids of refunds and captures.
        Initialize();

        // [GIVEN] An authorization, its capture and a refund of the capture, and a provider reporting a Dankort card
        Transactions.ReadFrom(StrSubstNo(TransactionsTok,
            AuthorizationJson(_AuthorizationTxnId, 100, 'null'),
            ChildJson(TransactionId(2), 'CAPTURE', _AuthorizationTxnId, 'AUTHORIZATION', 100),
            ChildJson(TransactionId(3), 'REFUND', TransactionId(2), 'CAPTURE', 40)));
        Transactions.Get(2, Refund);
        Refund.WriteTo(RefundJsonBefore);
        OriginalRefund := Refund;
        Mock.SetCard('Dankort', '4495', 10, 2028);
        SpfyCardDetailsMgt.SetProvider(Mock);

        // [WHEN] The refund transaction is enriched
        SpfyCardDetailsMgt.EnrichTransaction(Refund, Transactions, _StoreCodeLbl);

        // [THEN] The provider is asked by the authorization's payment id and the refund gets the card company
        _Assert.AreEqual('pay-' + _AuthorizationTxnId, Mock.RequestedPaymentId(1), 'A refund must be looked up by its authorization.');
        _Assert.AreEqual('Dankort', JsonTokenText(Refund, 'paymentDetails.company'), 'The refund must get the card company of its authorization.');
        // [THEN] The order's own copy of the refund is left as Shopify sent it
        OriginalRefund.WriteTo(RefundJsonAfter);
        _Assert.AreEqual(RefundJsonBefore, RefundJsonAfter, 'The transactions array must not be changed.');
    end;

    [Test]
    procedure EcommerceImport_VibrantPaymentGetsTheMappingOfItsCardCompany()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        OrderResponse: JsonToken;
        StoreCode: Code[20];
    begin
        // [SCENARIO] The Ecommerce import gives a payment on a gateway with a card details source the payment mapping of the card the provider reports.
        Initialize();

        // [GIVEN] A Shopify order of 100 paid by a Quickpay authorization with no card details, a card details source for its store and a provider reporting a Dankort card
        PrepareEcommerceOrder(LogEntry, StoreCode, OrderResponse);
        Mock.SetCard('Dankort', '4495', 10, 2028);
        SpfyEcomSalesDocImport.SetCardDetailsProvider(Mock);

        // [WHEN] The order is imported
        _Assert.IsTrue(SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader), 'The Shopify order must import.');

        // [THEN] The Ecommerce payment line uses the Dankort payment mapping and carries the card
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesPmtLine.SetRange("Payment Method Type", EcomSalesPmtLine."Payment Method Type"::"Payment Method");
        _Assert.IsTrue(EcomSalesPmtLine.FindFirst(), 'The order must have a card payment line.');
        _Assert.AreEqual(BrandMappingId(StoreCode, _DankortMethodLbl), EcomSalesPmtLine."External Payment Type", 'The payment line must use the Dankort payment mapping.');
        _Assert.AreEqual('Dankort', EcomSalesPmtLine."Card Brand", 'The payment line must carry the card company.');
        _Assert.AreEqual('4495', EcomSalesPmtLine."Masked Card Number", 'The payment line must carry the last four digits.');
    end;

    [Test]
    procedure EcommerceImport_ProviderFails_NoDocumentIsCreated()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        OrderResponse: JsonToken;
        StoreCode: Code[20];
        ProviderDownErr: Label 'Vibrant could not be reached.', Locked = true;
    begin
        // [SCENARIO] When the provider cannot be asked during the Ecommerce import, the import stops, so no document is created on the gateway's account and the entry is retried.
        Initialize();

        // [GIVEN] A Shopify order of 100 paid by a Quickpay authorization with no card details, a card details source for its store and a provider that fails
        PrepareEcommerceOrder(LogEntry, StoreCode, OrderResponse);
        Mock.SetError(ProviderDownErr);
        SpfyEcomSalesDocImport.SetCardDetailsProvider(Mock);

        // [WHEN] The order is imported
        asserterror SpfyEcomSalesDocImport.CreateEcommerceDocumentFromJson(LogEntry, OrderResponse, EcomSalesHeader);

        // [THEN] The provider's error stops the import and no Ecommerce document exists for the order
        _Assert.ExpectedError(ProviderDownErr);
        EcomSalesHeader.Reset();
        EcomSalesHeader.SetRange("External No.", LogEntry."Shopify ID");
        _Assert.RecordIsEmpty(EcomSalesHeader);
    end;

    [Test]
    procedure EcommerceOrderDetails_ExistingSalesOrder_OnlyThePaymentWithoutALineIsLookedUp()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        OrderJson: JsonToken;
        OrderToken: JsonToken;
        Response: JsonToken;
        Transactions: JsonArray;
        NewPaymentTxnId: Text[30];
        ShopifyOrderId: Text[30];
        StoreCodeTok: Label 'SPFYCDUPD', Locked = true;
        SalesOrderNoTok: Label 'SPFYCD-UPD1', Locked = true;
    begin
        // [SCENARIO] An order read for an Ecommerce document whose sales order exists looks up only the payment that has no payment line on that sales order yet, before anything is written.
        Initialize();

        // [GIVEN] An order whose Ecommerce document created a sales order that has a payment line for its first Quickpay authorization, a second authorization without a line, both without card details in the stored order data, and a provider reporting a Dankort card
        SetupStorePayments(StoreCodeTok);
        ShopifyOrderId := TransactionId(96);
        NewPaymentTxnId := TransactionId(97);
        InsertSalesOrderOfEcomDocument(ShopifyOrderId, SalesOrderNoTok);
        InsertSalesOrderPaymentLine(SalesOrderNoTok, _AuthorizationTxnId);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCodeTok, ShopifyOrderId);
        OrderJson := LibrarySpfyImport.BuildReplayableItemOrderJson(ShopifyOrderId, 'SPFYCDITEM', 100);
        OrderJson.SelectToken('data.order', OrderToken);
        Transactions.ReadFrom('[' + AuthorizationJson(_AuthorizationTxnId, 60, 'null') + ',' + AuthorizationJson(NewPaymentTxnId, 40, 'null') + ']');
        OrderToken.AsObject().Replace('transactions', Transactions);
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, OrderJson);
        Mock.SetCard('Dankort', '4495', 10, 2028);
        SpfyOrderApiHelper.SetCardDetailsProvider(Mock);

        // [WHEN] The order is read for the update
        SpfyOrderApiHelper.GetOrderDetails(LogEntry, Response);

        // [THEN] The provider was asked once, for the second authorization, which carries the card company, while the first stays as Shopify sent it
        _Assert.AreEqual(1, Mock.RequestCount(), 'Only the payment without a payment line must be looked up.');
        _Assert.AreEqual('pay-' + NewPaymentTxnId, Mock.RequestedPaymentId(1), 'The payment without a payment line must be the one looked up.');
        _Assert.AreEqual('', JsonTokenText(Response, 'data.order.transactions[0].paymentDetails.company'), 'The payment with a line must stay as Shopify sent it.');
        _Assert.AreEqual('Dankort', JsonTokenText(Response, 'data.order.transactions[1].paymentDetails.company'), 'The new payment must carry the card company.');
    end;

    [Test]
    procedure EcommerceOrderDetails_PostponedRead_IsNotLookedUp()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        OrderJson: JsonToken;
        OrderToken: JsonToken;
        Response: JsonToken;
        Transactions: JsonArray;
        ShopifyOrderId: Text[30];
        StoreCodeTok: Label 'SPFYCDPOST', Locked = true;
    begin
        // [SCENARIO] An Ecommerce order read that ends up postponed (gift cards not ready yet) does not look the card up, so a provider failure cannot turn the postponement into an error.
        Initialize();

        // [GIVEN] An order entry already marked postponed in this run, whose stored order data holds a Quickpay authorization with no card details, and a provider that fails
        SetupStorePayments(StoreCodeTok);
        ShopifyOrderId := TransactionId(95);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCodeTok, ShopifyOrderId);
        OrderJson := LibrarySpfyImport.BuildReplayableItemOrderJson(ShopifyOrderId, 'SPFYCDITEM', 100);
        OrderJson.SelectToken('data.order', OrderToken);
        Transactions.ReadFrom(AuthorizationsJson(100));
        OrderToken.AsObject().Replace('transactions', Transactions);
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, OrderJson);
        LogEntry.Postponed := true;
        Mock.SetError('Vibrant could not be reached.');
        SpfyOrderApiHelper.SetCardDetailsProvider(Mock);

        // [WHEN] The order is read
        SpfyOrderApiHelper.GetOrderDetails(LogEntry, Response);

        // [THEN] The provider was not asked and the authorization stays as Shopify sent it
        _Assert.AreEqual(0, Mock.RequestCount(), 'A postponed read must not look the card up.');
        _Assert.AreEqual('', JsonTokenText(Response, 'data.order.transactions[0].paymentDetails.company'), 'The authorization must stay as Shopify sent it.');
    end;

    [Test]
    procedure NewPayments_PaymentWithALineOnTheDocument_IsNotLookedUp()
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        SetupMock: Codeunit "NPR Spfy Card Details Mock";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        Transactions: JsonArray;
        InvoiceNo: Code[20];
        NewPaymentTxnId: Text[30];
    begin
        // [SCENARIO] Looking up an order's new payments for a document skips the payment that already has its payment line there, so a capture refresh does not ask the provider again.
        Initialize();

        // [GIVEN] An invoice whose card line was built from a Quickpay authorization, the order's transactions holding that authorization and a second one without a line, and a provider reporting a Visa card
        InvoiceNo := 'SPFYCD-NEW1';
        InsertInvoice(InvoiceNo, 100);
        SetupMock.SetCard('Dankort', '4495', 10, 2028);
        UpdatePaymentLines(false, InvoiceNo, AuthorizationsJson(60), SetupMock);
        NewPaymentTxnId := TransactionId(98);
        Transactions.ReadFrom('[' + AuthorizationJson(_AuthorizationTxnId, 60, 'null') + ',' + AuthorizationJson(NewPaymentTxnId, 40, 'null') + ']');
        Mock.SetCard('Visa', '1111', 1, 2030);
        SpfyCardDetailsMgt.SetProvider(Mock);
        SalesInvoiceHeader.Get(InvoiceNo);

        // [WHEN] The order's new payments are looked up for the invoice
        SpfyCardDetailsMgt.EnrichNewPayments(Transactions, _StoreCodeLbl, SalesInvoiceHeader.RecordId());

        // [THEN] Only the second authorization was looked up
        _Assert.AreEqual(1, Mock.RequestCount(), 'Only the payment without a payment line must be looked up.');
        _Assert.AreEqual('pay-' + NewPaymentTxnId, Mock.RequestedPaymentId(1), 'The payment without a payment line must be the one looked up.');
    end;

    [Test]
    [CommitBehavior(CommitBehavior::Ignore)]
    [HandlerFunctions('ShopifyAnswers')]
    procedure NewPayments_NcQueue_AreLookedUpBeforeAnyPaymentLineIsWritten()
    var
        NcTask: Record "NPR Nc Task";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
        StoreCodeTok: Label 'SPFYCDPRE', Locked = true;
    begin
        // [SCENARIO] The NC queue, building an invoice's payment lines from Shopify, looks up the cards of all new payments before it writes the first line, so no lock is held while the provider answers.
        Initialize();

        // [GIVEN] An invoice of 100, Shopify answering with two Quickpay authorizations of 60 and 40 without card details, and a provider reporting a Dankort card that watches the invoice's payment lines
        SetupStorePayments(StoreCodeTok);
        SetShopifyAccessToken(StoreCodeTok);
        InvoiceNo := 'SPFYCD-PRE1';
        InsertInvoice(InvoiceNo, 100);
        AllowHttpRequests();
        _ShopifyResponseBody := TwoAuthorizationsResponseJson();
        Mock.SetCard('Dankort', '4495', 10, 2028);
        Mock.WatchPaymentLines(Database::"Sales Invoice Header", InvoiceNo);
        SpfyCapturePayment.SetCardDetailsProvider(Mock);
        SalesInvoiceHeader.Get(InvoiceNo);
        NcTask."Table No." := Database::"Sales Invoice Header";
        NcTask."Record ID" := SalesInvoiceHeader.RecordId();
        NcTask."Record Value" := TransactionId(90);
        NcTask."Store Code" := StoreCodeTok;

        // [WHEN] The invoice's payment lines are built from Shopify's transactions
        SpfyCapturePayment.GetTransactionsAndUpdatePmtLines(NcTask, true);

        // [THEN] Both authorizations were looked up while the invoice had no payment line, and both card lines carry the card company
        _Assert.AreEqual(2, Mock.RequestCount(), 'Each new payment must be looked up once.');
        _Assert.AreEqual(0, Mock.MostPaymentLinesAtLookup(), 'No payment line may be written before the lookups.');
        AssertDankortCardLines(InvoiceNo, 2);
    end;

    [Test]
    [CommitBehavior(CommitBehavior::Ignore)]
    procedure NewPayments_TaskList_AreLookedUpBeforeAnyPaymentLineIsWritten()
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SpfyTask: Record "NPR Spfy Task";
        SpfyTaskCapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        GraphQLMock: Codeunit "NPR Spfy Mock GraphQL Client";
        Mock: Codeunit "NPR Spfy Card Details Mock";
        InvoiceNo: Code[20];
        StoreCodeTok: Label 'SPFYCDPRE', Locked = true;
    begin
        // [SCENARIO] The Task List, building an invoice's payment lines from Shopify, looks up the cards of all new payments before it writes the first line, so no lock is held while the provider answers.
        Initialize();

        // [GIVEN] An invoice of 100, Shopify answering with two Quickpay authorizations of 60 and 40 without card details, and a provider reporting a Dankort card that watches the invoice's payment lines
        SetupStorePayments(StoreCodeTok);
        InvoiceNo := 'SPFYCD-PRE2';
        InsertInvoice(InvoiceNo, 100);
        GraphQLMock.AddResponse('OrderTransactions', TwoAuthorizationsResponseJson());
        SpfyTaskCapturePayment.SetGraphQLClient(GraphQLMock);
        Mock.SetCard('Dankort', '4495', 10, 2028);
        Mock.WatchPaymentLines(Database::"Sales Invoice Header", InvoiceNo);
        SpfyTaskCapturePayment.SetCardDetailsProvider(Mock);
        SalesInvoiceHeader.Get(InvoiceNo);
        SpfyTask."Table No." := Database::"Sales Invoice Header";
        SpfyTask."Record ID" := SalesInvoiceHeader.RecordId();
        SpfyTask."Record Value" := TransactionId(90);
        SpfyTask."Store Code" := StoreCodeTok;

        // [WHEN] The invoice's payment lines are built from Shopify's transactions
        SpfyTaskCapturePayment.GetTransactionsAndUpdatePmtLines(SpfyTask, true);

        // [THEN] Both authorizations were looked up while the invoice had no payment line, and both card lines carry the card company
        _Assert.AreEqual(2, Mock.RequestCount(), 'Each new payment must be looked up once.');
        _Assert.AreEqual(0, Mock.MostPaymentLinesAtLookup(), 'No payment line may be written before the lookups.');
        AssertDankortCardLines(InvoiceNo, 2);
    end;

    [Test]
    procedure VibrantCharges_OnlyAPendingCharge_StopsSoThePaymentIsRetried()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
    begin
        // [SCENARIO] A Shopify payment whose only Vibrant charge is still pending stops the lookup, so the payment is retried rather than settled as one without a card on the gateway's account.
        Initialize();

        // [GIVEN] Vibrant's answer with one pending charge
        // [WHEN] The answer is read
        asserterror SpfyVibrantCardDetails.ParseCharges(ChargesJson(ChargeJson('pending', '1795785985000', 'dankort', '4495', 10, 2028, '')), 'pay-test', PaymentDetails);

        // [THEN] The lookup stops with the pending-charge error, naming the Shopify payment
        _Assert.ExpectedError('Shopify payment pay-test yet (status pending)');
    end;

    [Test]
    procedure VibrantCharges_ResponseWithoutCharges_StopsWithAProgrammingBugError()
    var
        SpfyVibrantCardDetails: Codeunit "NPR Spfy Vibrant Card Details";
        PaymentDetails: JsonObject;
        NoChargesTok: Label '{"message":"Service is under maintenance"}', Locked = true;
    begin
        // [SCENARIO] A Vibrant answer without the data array of charges stops the lookup with a programming-bug error, rather than reading as a payment with no card that falls back to the gateway mapping.
        Initialize();

        // [GIVEN] Vibrant's answer holding no data array
        // [WHEN] The answer is read
        asserterror SpfyVibrantCardDetails.ParseCharges(NoChargesTok, 'pay-test', PaymentDetails);

        // [THEN] The lookup stops with an error marked as a programming bug
        _Assert.ExpectedError('This is a programming bug');
    end;

    [Test]
    procedure SourcesPage_ApiKeyOnANewLine_IsStoredWhenTheLineIsSaved()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        SourcesPage: TestPage "NPR Spfy Card Details Sources";
        GatewayTok: Label 'Quickpay new line', Locked = true;
    begin
        // [SCENARIO] A new line takes its API key and can be enabled before it is saved; saving the line stores the key with it.
        Initialize();

        // [GIVEN] A new line on the sources page for a gateway without a card details source, with an API key entered and the line enabled
        SetupStorePayments(_StoreCodeLbl);
        SourcesPage.OpenEdit();
        SourcesPage.New();
        SourcesPage."Store Code".SetValue(_StoreCodeLbl);
        SourcesPage."Payment Gateway".SetValue(GatewayTok);
        SourcesPage.ApiKey.SetValue('new-line-api-key');
        SourcesPage.Enabled.SetValue(true);

        // [WHEN] The page is closed, which saves the line
        SourcesPage.Close();

        // [THEN] The source is saved enabled and holds the key
        _Assert.IsTrue(CardDetailsSource.Get(_StoreCodeLbl, GatewayTok), 'The new line must be saved.');
        _Assert.IsTrue(CardDetailsSource.Enabled, 'The new line must be saved enabled.');
        _Assert.IsTrue(CardDetailsSource.HasApiKey(), 'The key must be stored for the new line.');
    end;

    [Test]
    procedure SourcesPage_ApiKeyOnANewLineRepeatingASource_LeavesTheSourceAlone()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        SourcesPage: TestPage "NPR Spfy Card Details Sources";
        StorageKey: Guid;
    begin
        // [SCENARIO] A new line that repeats an existing card details source, with an API key entered, fails when it is saved and leaves the existing source enabled with its own key.
        Initialize();

        // [GIVEN] An enabled Quickpay card details source holding an API key, and a new line on the sources page for the same store and gateway with another API key
        SetupStorePayments(_StoreCodeLbl);
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        StorageKey := CardDetailsSource."API Key Storage Key";
        SourcesPage.OpenEdit();
        SourcesPage.New();
        SourcesPage."Store Code".SetValue(_StoreCodeLbl);
        SourcesPage."Payment Gateway".SetValue(_GatewayLbl);
        SourcesPage.ApiKey.SetValue('other-api-key');

        // [WHEN] The page is closed, which saves the line
        asserterror SourcesPage.Close();

        // [THEN] Saving fails because the source already exists, and the existing source is still enabled with its own key
        _Assert.ExpectedError('already exists');
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        _Assert.IsTrue(CardDetailsSource.Enabled, 'The existing source must stay enabled.');
        _Assert.AreEqual(StorageKey, CardDetailsSource."API Key Storage Key", 'The existing source must keep its key.');
        _Assert.IsTrue(CardDetailsSource.HasApiKey(), 'The existing source''s key must still be stored.');
    end;

    [Test]
    procedure CardDetailsSource_KeySetBeforeInsert_IsStoredOnInsert()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        SavedSource: Record "NPR Spfy Card Details Source";
        GatewayTok: Label 'Quickpay key before insert', Locked = true;
    begin
        // [SCENARIO] A card details source given its API key and enabled before it is inserted stores the key when it is inserted.
        Initialize();

        // [GIVEN] A card details source not inserted yet, with an API key set and enabled
        SetupStorePayments(_StoreCodeLbl);
        CardDetailsSource.Init();
        CardDetailsSource."Store Code" := _StoreCodeLbl;
        CardDetailsSource."Payment Gateway" := GatewayTok;
        CardDetailsSource.SetApiKey(SecretStrSubstNo('key-before-insert'));
        CardDetailsSource.Validate(Enabled, true);

        // [WHEN] The source is inserted
        CardDetailsSource.Insert(true);

        // [THEN] The saved source is enabled and its key is stored
        SavedSource.Get(_StoreCodeLbl, GatewayTok);
        _Assert.IsTrue(SavedSource.Enabled, 'The source must be saved enabled.');
        _Assert.IsTrue(SavedSource.HasApiKey(), 'The key must be stored on insert.');
    end;

    [Test]
    procedure CardDetailsSource_RepeatedSourceWithAKey_LeavesTheExistingSourceAlone()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        ExistingSource: Record "NPR Spfy Card Details Source";
        StorageKey: Guid;
    begin
        // [SCENARIO] Inserting a card details source that repeats an existing one fails and leaves the existing source with its own key.
        Initialize();

        // [GIVEN] An enabled Quickpay card details source holding an API key, and a second source record for the same store and gateway with another API key
        SetupStorePayments(_StoreCodeLbl);
        ExistingSource.Get(_StoreCodeLbl, _GatewayLbl);
        StorageKey := ExistingSource."API Key Storage Key";
        CardDetailsSource.Init();
        CardDetailsSource."Store Code" := _StoreCodeLbl;
        CardDetailsSource."Payment Gateway" := _GatewayLbl;
        CardDetailsSource.SetApiKey(SecretStrSubstNo('other-api-key'));

        // [WHEN] The second source is inserted
        asserterror InsertSource(CardDetailsSource);

        // [THEN] The insert fails because the source already exists, and the existing source keeps its key
        _Assert.ExpectedError('already exists');
        ExistingSource.Get(_StoreCodeLbl, _GatewayLbl);
        _Assert.IsTrue(ExistingSource.Enabled, 'The existing source must stay enabled.');
        _Assert.AreEqual(StorageKey, ExistingSource."API Key Storage Key", 'The existing source must keep its key.');
        _Assert.IsTrue(ExistingSource.HasApiKey(), 'The existing source''s key must still be stored.');
    end;

    [Test]
    procedure CardDetailsSource_InsertedEnabledWithoutKey_IsRefused()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        GatewayTok: Label 'Quickpay enabled without key', Locked = true;
    begin
        // [SCENARIO] A new card details source cannot be saved enabled without an API key, so an enabled source never fails on a missing key during import.
        Initialize();

        // [GIVEN] A card details source not inserted yet, enabled and with no API key
        SetupStorePayments(_StoreCodeLbl);
        CardDetailsSource.Init();
        CardDetailsSource."Store Code" := _StoreCodeLbl;
        CardDetailsSource."Payment Gateway" := GatewayTok;
        CardDetailsSource.Validate(Enabled, true);

        // [WHEN] The source is inserted
        asserterror InsertSource(CardDetailsSource);

        // [THEN] The insert is refused with the missing-key error
        _Assert.ExpectedError('Set the API key before you enable');
    end;

    [Test]
    procedure SourcesPage_ApiKeyOnASavedLine_IsStored()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        SourcesPage: TestPage "NPR Spfy Card Details Sources";
        GatewayTok: Label 'Quickpay saved line', Locked = true;
    begin
        // [SCENARIO] An API key entered on a saved card details source line is stored for that source.
        Initialize();

        // [GIVEN] A saved card details source with no API key, shown on the sources page
        SetupStorePayments(_StoreCodeLbl);
        if not CardDetailsSource.Get(_StoreCodeLbl, GatewayTok) then begin
            CardDetailsSource.Init();
            CardDetailsSource."Store Code" := _StoreCodeLbl;
            CardDetailsSource."Payment Gateway" := GatewayTok;
            CardDetailsSource.Insert(true);
        end;
        SourcesPage.OpenEdit();
        SourcesPage.GoToRecord(CardDetailsSource);

        // [WHEN] An API key is entered on the line
        SourcesPage.ApiKey.SetValue('saved-line-api-key');

        // [THEN] The source holds an API key
        SourcesPage.Close();
        CardDetailsSource.Get(_StoreCodeLbl, GatewayTok);
        _Assert.IsTrue(CardDetailsSource.HasApiKey(), 'The key must be stored for the saved line.');
    end;

    [Test]
    procedure SourcesPage_ClearingTheKeyOfAnEnabledLine_IsRefused()
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        SourcesPage: TestPage "NPR Spfy Card Details Sources";
    begin
        // [SCENARIO] The API key of an enabled card details source cannot be cleared, so an enabled source never fails on a missing key during import.
        Initialize();

        // [GIVEN] An enabled Quickpay card details source holding an API key, shown on the sources page
        SetupStorePayments(_StoreCodeLbl);
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        SourcesPage.OpenEdit();
        SourcesPage.GoToRecord(CardDetailsSource);

        // [WHEN] The API key field is cleared
        asserterror SourcesPage.ApiKey.SetValue('');

        // [THEN] Clearing is refused and the source still holds its key
        _Assert.ExpectedError('Disable the line before you remove its API key.');
        CardDetailsSource.Get(_StoreCodeLbl, _GatewayLbl);
        _Assert.IsTrue(CardDetailsSource.HasApiKey(), 'The enabled source must keep its key.');
        SourcesPage.Close();
    end;

    /// <summary>
    /// A Shopify order of 100 for the library's simple item, paid by one Quickpay authorization with no card details, on a store whose
    /// payments are set up as in SetupStorePayments, with its event log entry.
    /// </summary>
    local procedure PrepareEcommerceOrder(var LogEntry: Record "NPR Spfy Event Log Entry"; var StoreCode: Code[20]; var OrderResponse: JsonToken)
    var
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        OrderToken: JsonToken;
        Transactions: JsonArray;
        Sku: Code[20];
        ItemNo: Code[20];
        ShopifyOrderId: Text[30];
    begin
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        SetupStorePayments(StoreCode);
        ShopifyOrderId := CopyStr(TransactionId(90), 1, MaxStrLen(ShopifyOrderId));
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, ShopifyOrderId);
        OrderResponse := LibrarySpfyImport.WrapOrderText(ShopifyOrderId, '[' + LibrarySpfyImport.ItemLineNodeText(ShopifyOrderId, Sku, 100, 1, '[]') + ']', '[]');
        OrderResponse.SelectToken('data.order', OrderToken);
        Transactions.ReadFrom(AuthorizationsJson(100));
        OrderToken.AsObject().Replace('transactions', Transactions);
    end;

    local procedure InsertSalesOrderOfEcomDocument(ShopifyOrderId: Text[30]; SalesOrderNo: Code[20])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
    begin
        SalesHeader.Init();
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."No." := SalesOrderNo;
        SalesHeader.Insert();
        EcomSalesHeader.Init();
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader."External No." := ShopifyOrderId;
        EcomSalesHeader."Document Source" := EcomSalesHeader."Document Source"::Shopify;
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader."Created Doc No." := SalesOrderNo;
        EcomSalesHeader.Insert();
    end;

    local procedure InsertSalesOrderPaymentLine(SalesOrderNo: Code[20]; TxnId: Text[30])
    var
        PaymentLine: Record "NPR Magento Payment Line";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        PaymentLine.Init();
        PaymentLine."Document Table No." := Database::"Sales Header";
        PaymentLine."Document Type" := PaymentLine."Document Type"::Order;
        PaymentLine."Document No." := SalesOrderNo;
        PaymentLine."Line No." := 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine.Insert();
        SpfyAssignedIDMgt.AssignShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", TxnId, false);
    end;

    local procedure SetShopifyAccessToken(StoreCode: Code[20])
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        SpfyStore.Get(StoreCode);
        SpfyStore."Shopify Access Token" := 'test-token';
        SpfyStore.Modify();
    end;

    /// <summary>
    /// Shopify's answer to the order transactions query with two open Quickpay authorizations of 60 and 40, without card details.
    /// </summary>
    local procedure TwoAuthorizationsResponseJson(): Text
    var
        ResponseTok: Label '{"data":{"order":{"transactions":[%1,%2]}}}', Locked = true;
    begin
        exit(StrSubstNo(ResponseTok, AuthorizationJson(TransactionId(81), 60, 'null'), AuthorizationJson(TransactionId(82), 40, 'null')));
    end;

    local procedure AssertDankortCardLines(InvoiceNo: Code[20]; ExpectedCount: Integer)
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        FilterCardLines(InvoiceNo, PaymentLine);
        _Assert.AreEqual(ExpectedCount, PaymentLine.Count(), 'Each new payment must get its card line.');
        PaymentLine.SetFilter(Brand, '<>%1', 'Dankort');
        _Assert.RecordIsEmpty(PaymentLine);
    end;

    local procedure InsertSource(var CardDetailsSource: Record "NPR Spfy Card Details Source")
    var
        AlreadyExistsErr: Label 'The %1 already exists.', Locked = true;
    begin
        // The return value is read so the insert is not buffered: a buffered insert reports a duplicate only when it is flushed.
        if not CardDetailsSource.Insert(true) then
            Error(AlreadyExistsErr, CardDetailsSource.TableCaption());
    end;

    local procedure Initialize()
    begin
        // Every test gets its own Shopify transaction ids, since payment lines of earlier tests in the codeunit stay in the database.
        _TestSeed += 1;
        _AuthorizationTxnId := TransactionId(1);
        SetupStorePayments(_StoreCodeLbl);
    end;

    /// <summary>
    /// A store whose Quickpay payments map to a generic card method, to a Dankort method for card company Dankort and to a Visa method
    /// for card company Visa, with an enabled card details source for the Quickpay gateway.
    /// </summary>
    local procedure SetupStorePayments(StoreCode: Code[20])
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        Currency: Record Currency;
        PaymentMapping: Record "NPR Magento Payment Mapping";
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        LcyCode: Code[10];
        [NonDebuggable]
        ApiKey: Text;
        MappingKeyTok: Label '%1_%2', Locked = true;
    begin
        if not SpfyStore.Get(StoreCode) then
            LibrarySpfyVoucher.CreateShopifyStore(StoreCode);

        LcyCode := _LibrarySpfyLegacyReturn.Lcy();
        if not Currency.Get(LcyCode) then begin
            Currency.Init();
            Currency.Code := LcyCode;
            Currency."Amount Rounding Precision" := 0.01;
            Currency.Insert();
        end;

        CreatePaymentMethod(_GatewayMethodLbl);
        CreatePaymentMethod(_DankortMethodLbl);
        CreatePaymentMethod(_VisaMethodLbl);
        if not PaymentMapping.Get('Shopify', LowerCase(StrSubstNo(MappingKeyTok, StoreCode, _GatewayLbl))) then
            CreatePaymentMapping(LowerCase(StrSubstNo(MappingKeyTok, StoreCode, _GatewayLbl)), _GatewayMethodLbl);
        CreateCardCompanyMapping(StoreCode, 'Dankort', _DankortMethodLbl);
        CreateCardCompanyMapping(StoreCode, 'Visa', _VisaMethodLbl);

        if not CardDetailsSource.Get(StoreCode, _GatewayLbl) then begin
            CardDetailsSource.Init();
            CardDetailsSource."Store Code" := StoreCode;
            CardDetailsSource."Payment Gateway" := _GatewayLbl;
            CardDetailsSource.Provider := CardDetailsSource.Provider::Vibrant;
            CardDetailsSource.Insert(true);
        end;
        ApiKey := 'test-api-key';
        CardDetailsSource.SetApiKey(ApiKey);
        CardDetailsSource.Validate(Enabled, true);
        CardDetailsSource.Modify(true);
    end;

    local procedure CreatePaymentMethod(PaymentMethodCode: Code[10])
    var
        PaymentMethod: Record "Payment Method";
        LibraryERM: Codeunit "Library - ERM";
    begin
        if PaymentMethod.Get(PaymentMethodCode) then
            exit;
        PaymentMethod.Init();
        PaymentMethod.Code := PaymentMethodCode;
        PaymentMethod.Description := PaymentMethodCode;
        PaymentMethod."Bal. Account Type" := PaymentMethod."Bal. Account Type"::"G/L Account";
        PaymentMethod."Bal. Account No." := LibraryERM.CreateGLAccountNoWithDirectPosting();
        PaymentMethod.Insert();
    end;

    local procedure CreatePaymentMapping(ExternalPaymentType: Text; PaymentMethodCode: Code[10])
    var
        PaymentMapping: Record "NPR Magento Payment Mapping";
    begin
        PaymentMapping.Init();
        PaymentMapping."External Payment Method Code" := 'Shopify';
        PaymentMapping."External Payment Type" := CopyStr(ExternalPaymentType, 1, MaxStrLen(PaymentMapping."External Payment Type"));
        PaymentMapping."Payment Method Code" := PaymentMethodCode;
        PaymentMapping.Insert();
    end;

    local procedure CreateCardCompanyMapping(StoreCode: Code[20]; CardCompany: Text; PaymentMethodCode: Code[10])
    var
        ExternalPaymentTypeID: Record "NPR External Payment Type ID";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        MappingId: Text[50];
    begin
        MappingId := BrandMappingId(StoreCode, PaymentMethodCode);
        if not PaymentMapping.Get('Shopify', MappingId) then
            CreatePaymentMapping(MappingId, PaymentMethodCode);
        if ExternalPaymentTypeID.Get(MappingId) then
            exit;
        ExternalPaymentTypeID.Init();
        ExternalPaymentTypeID."External Payment Type ID" := MappingId;
        ExternalPaymentTypeID."Store Code" := StoreCode;
        ExternalPaymentTypeID."Payment Gateway" := _GatewayLbl;
        ExternalPaymentTypeID."Credit Card Company" := CopyStr(CardCompany, 1, MaxStrLen(ExternalPaymentTypeID."Credit Card Company"));
        ExternalPaymentTypeID.Insert(true);
    end;

    local procedure BrandMappingId(StoreCode: Code[20]; PaymentMethodCode: Code[10]): Text[50]
    begin
        exit(CopyStr(PaymentMethodCode + '-' + StoreCode, 1, 50));
    end;

    local procedure TransactionId(Offset: Integer): Text[30]
    begin
        exit(Format(235200000 + _TestSeed * 100 + Offset, 0, 9));
    end;

    local procedure InsertInvoice(InvoiceNo: Code[20]; AmountInclVAT: Decimal)
    var
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesInvoiceLine: Record "Sales Invoice Line";
    begin
        SalesInvoiceHeader.Init();
        SalesInvoiceHeader."No." := InvoiceNo;
        SalesInvoiceHeader."Posting Date" := WorkDate();
        SalesInvoiceHeader."NPR External Order No." := InvoiceNo;
        SalesInvoiceHeader.Insert();

        SalesInvoiceLine.Init();
        SalesInvoiceLine."Document No." := InvoiceNo;
        SalesInvoiceLine."Line No." := 10000;
        SalesInvoiceLine.Quantity := 1;
        SalesInvoiceLine.Amount := AmountInclVAT;
        SalesInvoiceLine."Amount Including VAT" := AmountInclVAT;
        SalesInvoiceLine.Insert();
    end;

    /// <summary>
    /// Builds the invoice's payment lines from the order's Shopify transactions on the NC task queue or on the Shopify Task List,
    /// with the card details provider replaced by the mock.
    /// </summary>
    local procedure UpdatePaymentLines(TaskList: Boolean; InvoiceNo: Code[20]; TransactionsJson: Text; var Mock: Codeunit "NPR Spfy Card Details Mock")
    begin
        BuildPaymentLines(TaskList, InvoiceNo, TransactionsJson, Mock, true);
    end;

    /// <summary>
    /// Builds the invoice's payment lines on the NC task queue with the provider the card details source names, so the lookup goes
    /// through the real Vibrant client and reaches the test's HTTP handler.
    /// </summary>
    local procedure UpdatePaymentLinesThroughVibrant(InvoiceNo: Code[20]; TransactionsJson: Text)
    var
        UnusedMock: Codeunit "NPR Spfy Card Details Mock";
    begin
        BuildPaymentLines(false, InvoiceNo, TransactionsJson, UnusedMock, false);
    end;

    local procedure BuildPaymentLines(TaskList: Boolean; InvoiceNo: Code[20]; TransactionsJson: Text; var Mock: Codeunit "NPR Spfy Card Details Mock"; UseMock: Boolean)
    var
        NcTask: Record "NPR Nc Task";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SpfyTask: Record "NPR Spfy Task";
        TempSpfyTransactionBuffer: Record "NPR Spfy Transaction Buffer" temporary;
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        SpfyTaskCapturePayment: Codeunit "NPR Spfy Task Capture Payment";
        Transactions: JsonArray;
        Transaction: JsonToken;
    begin
        SalesInvoiceHeader.Get(InvoiceNo);
        Transactions.ReadFrom(TransactionsJson);
        if TaskList then begin
            SpfyTask."Record ID" := SalesInvoiceHeader.RecordId();
            SpfyTask."Store Code" := CopyStr(_StoreCodeLbl, 1, MaxStrLen(SpfyTask."Store Code"));
            if UseMock then
                SpfyTaskCapturePayment.SetCardDetailsProvider(Mock);
            foreach Transaction in Transactions do
                SpfyTaskCapturePayment.ProcessTransaction(Transaction, SpfyTask, TempSpfyTransactionBuffer);
            SpfyTaskCapturePayment.UpdatePmtLines(SpfyTask, Transactions, TempSpfyTransactionBuffer);
        end else begin
            NcTask."Record ID" := SalesInvoiceHeader.RecordId();
            NcTask."Store Code" := CopyStr(_StoreCodeLbl, 1, MaxStrLen(NcTask."Store Code"));
            if UseMock then
                SpfyCapturePayment.SetCardDetailsProvider(Mock);
            foreach Transaction in Transactions do
                SpfyCapturePayment.ProcessTransaction(Transaction, NcTask, TempSpfyTransactionBuffer);
            SpfyCapturePayment.UpdatePmtLines(NcTask, Transactions, TempSpfyTransactionBuffer);
        end;
    end;

    [HttpClientHandler]
    procedure VibrantAnswers(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    begin
        _VibrantRequestCount += 1;
        _VibrantRequestPath := Request.Path;
        _VibrantRequestWasGet := Request.RequestType = HttpRequestType::Get;
        Response.HttpStatusCode := _VibrantStatusCode;
        Response.Content.WriteFrom(_VibrantResponseBody);
        exit(false);
    end;

    [HttpClientHandler]
    procedure ShopifyAnswers(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    begin
        Response.HttpStatusCode := 200;
        Response.Content.WriteFrom(_ShopifyResponseBody);
        exit(false);
    end;

    local procedure AllowHttpRequests()
    var
        LibraryEntria: Codeunit "NPR Library - Entria";
    begin
        LibraryEntria.SetHttpClientRequestsAllowed(true);
    end;

    local procedure SetVibrantAnswer(StatusCode: Integer; ResponseBody: Text)
    begin
        AllowHttpRequests();
        _VibrantStatusCode := StatusCode;
        _VibrantResponseBody := ResponseBody;
        _VibrantRequestCount := 0;
        _VibrantRequestPath := '';
        _VibrantRequestWasGet := false;
    end;

    local procedure InsertLegacyCaptureTask(PaymentLine: Record "NPR Magento Payment Line"; var NcTask: Record "NPR Nc Task")
    begin
        NcTask.Init();
        NcTask."Entry No." := 0;
        NcTask.Type := NcTask.Type::Insert;
        NcTask."Table No." := Database::"NPR Magento Payment Line";
        NcTask."Record ID" := PaymentLine.RecordId();
        NcTask."Record Value" := TransactionId(90);
        NcTask."Store Code" := _StoreCodeLbl;
        NcTask.Insert();
    end;

    local procedure SetStoreAccessToken()
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Shopify Access Token" := 'test-token';
        SpfyStore.Modify();
    end;

    local procedure AssertCardLine(InvoiceNo: Code[20]; PaymentMethodCode: Code[10]; Brand: Text; CardSummary: Text; ExpiryDate: Text)
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentMethod: Record "Payment Method";
    begin
        PaymentMethod.Get(PaymentMethodCode);
        FilterCardLines(InvoiceNo, PaymentLine);
        _Assert.AreEqual(1, PaymentLine.Count(), 'The invoice must have one card line.');
        PaymentLine.FindFirst();
        _Assert.AreEqual(PaymentMethodCode, PaymentLine."Source No.", 'The card line must use the payment method of the mapping.');
        _Assert.AreEqual(PaymentMethod."Bal. Account No.", PaymentLine."Account No.", 'The card line must post to the account of the mapping''s payment method.');
        _Assert.AreEqual(Brand, PaymentLine.Brand, 'The card line must carry the card company.');
        _Assert.AreEqual(CardSummary, PaymentLine."Card Summary", 'The card line must carry the last four digits.');
        _Assert.AreEqual(ExpiryDate, PaymentLine."Expiry Date Text", 'The card line must carry the expiry.');
    end;

    local procedure CardLineCount(InvoiceNo: Code[20]): Integer
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        FilterCardLines(InvoiceNo, PaymentLine);
        exit(PaymentLine.Count());
    end;

    local procedure FilterCardLines(InvoiceNo: Code[20]; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", InvoiceNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
    end;

    local procedure AuthorizationsJson(Amount: Decimal): Text
    begin
        exit('[' + AuthorizationJson(_AuthorizationTxnId, Amount, 'null') + ']');
    end;

    /// <summary>
    /// A Quickpay authorization as Shopify sends it for a Vibrant payment, with paymentDetails as given (null when Shopify sends none).
    /// </summary>
    local procedure AuthorizationJson(TxnId: Text; Amount: Decimal; PaymentDetailsJson: Text): Text
    begin
        exit(AuthorizationJson(TxnId, Amount, Amount, PaymentDetailsJson));
    end;

    local procedure AuthorizationJson(TxnId: Text; Amount: Decimal; UnsettledAmount: Decimal; PaymentDetailsJson: Text): Text
    var
        AuthorizationTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"AUTHORIZATION","status":"SUCCESS","gateway":"%2","paymentId":"pay-%1","processedAt":"2026-11-27T13:26:25Z","amountSet":{"presentmentMoney":{"amount":"%3","currencyCode":"%4"},"shopMoney":{"amount":"%3","currencyCode":"%4"}},"totalUnsettledSet":{"presentmentMoney":{"amount":"%6","currencyCode":"%4"},"shopMoney":{"amount":"%6","currencyCode":"%4"}},"paymentDetails":%5,"receiptJson":"{}"}', Locked = true;
    begin
        exit(StrSubstNo(AuthorizationTok, TxnId, _GatewayLbl, Format(Amount, 0, 9), _LibrarySpfyLegacyReturn.Lcy(), PaymentDetailsJson, Format(UnsettledAmount, 0, 9)));
    end;

    /// <summary>
    /// Shopify's answer to the order transactions query when the authorization was captured in full, with no card details, as for a Vibrant payment.
    /// </summary>
    local procedure CapturedAuthorizationResponseJson(Amount: Decimal): Text
    var
        ResponseTok: Label '{"data":{"order":{"transactions":[%1,%2]}}}', Locked = true;
    begin
        exit(StrSubstNo(ResponseTok,
            AuthorizationJson(_AuthorizationTxnId, Amount, 0, 'null'),
            ChildJson(TransactionId(2), 'CAPTURE', _AuthorizationTxnId, 'AUTHORIZATION', Amount)));
    end;

    local procedure InsertCaptureTask(PaymentLine: Record "NPR Magento Payment Line"; var SpfyTask: Record "NPR Spfy Task")
    begin
        SpfyTask.Init();
        SpfyTask."Entry No." := 0;
        SpfyTask.Type := SpfyTask.Type::Insert;
        SpfyTask."Table No." := Database::"NPR Magento Payment Line";
        SpfyTask."Record ID" := PaymentLine.RecordId();
        SpfyTask."Record Value" := TransactionId(90);
        SpfyTask."Store Code" := _StoreCodeLbl;
        SpfyTask.Insert();
    end;

    /// <summary>
    /// A capture or refund with its own payment id, which the provider does not know, and its parent transaction.
    /// </summary>
    local procedure ChildJson(TxnId: Text; Kind: Text; ParentTxnId: Text; ParentKind: Text; Amount: Decimal): Text
    var
        ChildTok: Label '{"id":"gid://shopify/OrderTransaction/%1","kind":"%2","status":"SUCCESS","gateway":"%3","paymentId":"child-%1","parentTransaction":{"id":"gid://shopify/OrderTransaction/%4","kind":"%5"},"amountSet":{"presentmentMoney":{"amount":"%6","currencyCode":"%7"},"shopMoney":{"amount":"%6","currencyCode":"%7"}},"paymentDetails":null,"receiptJson":"{}"}', Locked = true;
    begin
        exit(StrSubstNo(ChildTok, TxnId, Kind, _GatewayLbl, ParentTxnId, ParentKind, Format(Amount, 0, 9), _LibrarySpfyLegacyReturn.Lcy()));
    end;

    local procedure ChargesJson(ChargesArrayContent: Text): Text
    begin
        exit('{"object":"list","has_more":false,"total":1,"data":[' + ChargesArrayContent + ']}');
    end;

    /// <summary>
    /// A Vibrant charge. WalletJson is the wallet value to write, or empty to leave the wallet out, as Vibrant does on failed charges.
    /// </summary>
    local procedure ChargeJson(Status: Text; Created: Text; Brand: Text; Last4: Text; ExpMonth: Integer; ExpYear: Integer; WalletJson: Text): Text
    var
        Wallet: Text;
        ChargeTok: Label '{"id":"ch_test","amount":10000,"created":%1,"currency":"DKK","metadata":{"shopify_id":"pay-test"},"status":"%2","refunded":false,"paymentMethodDetails":{"cardNotPresent":{"amountAuthorized":10000,"brand":"%3","country":"DK","expMonth":%4,"expYear":%5,"last4":"%6","network":"nets"%7},"type":"card_not_present"}}', Locked = true;
    begin
        if WalletJson <> '' then
            Wallet := ',"wallet":' + WalletJson;
        exit(StrSubstNo(ChargeTok, Created, Status, Brand, ExpMonth, ExpYear, Last4, Wallet));
    end;

    local procedure JsonText(Object: JsonObject; KeyName: Text): Text
    var
        Token: JsonToken;
    begin
        if not Object.Get(KeyName, Token) then
            exit('');
        exit(Token.AsValue().AsText());
    end;

    local procedure JsonInteger(Object: JsonObject; KeyName: Text): Integer
    var
        Token: JsonToken;
    begin
        if not Object.Get(KeyName, Token) then
            exit(0);
        exit(Token.AsValue().AsInteger());
    end;

    local procedure JsonTokenText(Token: JsonToken; Path: Text): Text
    var
        JsonHelper: Codeunit "NPR Json Helper";
    begin
        exit(JsonHelper.GetJText(Token, Path, false));
    end;
}
