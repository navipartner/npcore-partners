#if not BC17
codeunit 85749 "NPR Spfy WH Service Tests"
{
    // [FEATURE] Shopify webhook subscriptions that deliver through the Shopify webhook service: where the address comes from, how its destination is found,
    // what happens when the service cannot be asked, moving existing subscriptions to the service in place, the test notification that must get through first,
    // the signature check of a store and the notifications that Business Central refuses for it, Business Central on-prem, and deliveries that Shopify sends twice
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit "Assert";
        _StoreCodeLbl: Label 'SPFYWHSVC', Locked = true;
        _SecondStoreCodeLbl: Label 'SPFYWHSVC2', Locked = true;
        _UnusedStoreCodeLbl: Label 'SPFYWHNONE', Locked = true;
        _TenantIdLbl: Label '11111111-2222-3333-4444-555555555555', Locked = true;
        _ThisEnvironmentLbl: Label 'Production', Locked = true;
        _OtherEnvironmentLbl: Label 'Sandbox', Locked = true;
        _ThisCompanyLbl: Label 'CRONUS Golf', Locked = true;
        _FirstWebhookIdLbl: Label '{b54557e4-bdd9-4b37-8a5f-bf7d70bcd043}', Locked = true;
        _SecondWebhookIdLbl: Label '{0f1ed0a4-5b0c-4f52-9c0c-2f5d9d1c7a11}', Locked = true;
        _ShopifyClientIdLbl: Label '0123456789abcdef0123456789abcdef', Locked = true;
        _ServerAddressLbl: Label 'https://bc.npr-test.example/BC', Locked = true;
        _SignInPasswordLbl: Label 'made-up-password', Locked = true;
        _FunctionKeyNameLbl: Label 'NPShopifyAFCode', Locked = true;
        _FunctionKeyLbl: Label 'made-up-function-key', Locked = true;
        _FunctionAppIdLbl: Label '{cc658235-645e-4fd3-a254-2f777077579a}', Locked = true;
        _SandboxAppIdLbl: Label '{22c45268-dc48-4a83-8971-129499546bd9}', Locked = true;

    [Test]
    procedure Enable_RegistersTheAddressTheServiceGives()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        CreateRequest: Text;
    begin
        // [SCENARIO] A webhook is registered at Shopify with the address that the service gives for this tenant, environment and company.
        Initialize();

        // [GIVEN] Shopify holds no subscription for the topic, and refuses the new one, so that the test ends before anything is committed
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', '{"data":{"webhookSubscriptionCreate":{"webhookSubscription":null,"userErrors":[{"field":["webhookSubscription"],"message":"Refused by the test."}]}}}');
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        _Assert.ExpectedError('Refused by the test.');

        // [THEN] The service was asked once, for this tenant, environment and company
        _Assert.AreEqual(1, MockService.CountCreateRequests(), 'The service must be asked for the address exactly once.');
        CreateRequest := MockService.GetCreateRequest();
        _Assert.IsTrue(CreateRequest.Contains('"tenantId":"' + _TenantIdLbl + '"'), 'The request must name the tenant.');
        _Assert.IsTrue(CreateRequest.Contains('"environment":"' + _ThisEnvironmentLbl + '"'), 'The request must name the environment.');
        _Assert.IsTrue(CreateRequest.Contains('"companyName":"' + _ThisCompanyLbl + '"'), 'The request must name the company.');

        // [THEN] Shopify was given the address of the service, and no address of the Azure Function
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionCreate', 'token=SEALED-THIS-COMPANY'), 'The subscription must be registered with the address the service gave.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('npshopifywebhook.azurewebsites.net'), 'No address of the Azure Function may be registered when the service answered.');
    end;

    [Test]
    procedure Enable_WhenNoAddressCanBeHad_ChangesNothingInShopify()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] When neither the service nor the Azure Function can give an address, enabling fails with the reason of the service before Shopify is touched.
        Initialize();

        // [GIVEN] The service does not answer (the key of the Azure Function cannot be read in a test environment either)
        MockService.SetUnreachable();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);

        // [THEN] The error says why the service could not be asked, and Shopify received no request at all
        _Assert.ExpectedError('Mock webhook service simulated transport failure.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Nothing may be read, removed or registered at Shopify without an address.');
    end;

    [Test]
    procedure Enable_WhenTheServiceAnswersWithAnAddressOfAnotherHost_GivesShopifyNothing()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] Shopify sends the product and customer data of the store to the address it is given. So an answer of the service is only taken
        // when its address is one of the service that was asked: any other address is given to nobody.
        Initialize();

        // [GIVEN] The service answers with an address of another host
        MockService.SetRefusal(200, '{"url":"https://other.example/webhook?token=x"}');
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);

        // [THEN] The error says that the service gave no address, no test notification went to the other host, and Shopify received no request at all
        _Assert.ExpectedError('The Shopify webhook service answered without a webhook address.');
        _Assert.AreEqual(0, MockService.CountTestNotifications(), 'No test notification may be sent to an address of another host.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be touched when the service gave an address of another host.');
    end;

    [Test]
    procedure Enable_WhenTheApiKeyIsMissing_NamesTheSecret()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] When the API key of the service cannot be read, the error names the secret, so the user knows what to add.
        Initialize();

        // [GIVEN] The API key of the service cannot be read
        MockService.SimulateMissingApiKey();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);

        // [THEN] The error names the secret that holds the key of the service that this environment uses
        _Assert.IsTrue(GetLastErrorText().Contains('with the name NPCloudflareShopifyWebhookAPIKeyPrelive.'), 'The error must name the secret of the API key. Error: ' + GetLastErrorText());
    end;

    [Test]
    procedure Enable_InASandboxWithoutTheAppOfTheService_RegistersNothingAndSaysWhatToDo()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ErrorText: Text;
    begin
        // [SCENARIO] A sandbox without the Entra app of the service gets no new webhook, not even one with the address of the Azure Function:
        // the user is told to register the app first.
        Initialize();

        // [GIVEN] A sandbox without the app of the service. The Azure Function could deliver there: its app is registered and its key can be read
        UnregisterAppOfTheSandboxService();
        RegisterAppOfTheAzureFunction();
        GiveFunctionKey();
        InitSandboxWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        ErrorText := GetLastErrorText();
        TakeFunctionKeyAway();
        UnregisterAppOfTheAzureFunction();

        // [THEN] The error names the action that registers the app, and neither Shopify nor the service received anything
        _Assert.IsTrue(ErrorText.Contains('Register Webhook Handler App'), 'The error must name the action that registers the app. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Nothing may be read, removed or registered at Shopify while the sandbox waits for the app.');
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service must not be asked while the sandbox waits for the app.');
        _Assert.AreEqual(0, MockService.CountTestNotifications(), 'No test notification may be sent while the sandbox waits for the app.');
    end;

    [Test]
    procedure Enable_WhenALeftoversDestinationIsNotKnown_DeletesAndRegistersNothing()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] A subscription whose destination the service cannot be asked about is never deleted, and nothing is registered next to it.
        Initialize();

        // [GIVEN] Shopify holds a products/update subscription with an address of the service, and the service cannot say where it delivers to
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('2002', 'PRODUCTS_UPDATE', MockService.ServiceUrl('SEALED-SOMEONE'))));
        MockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());
        MockService.FailDescribe();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);

        // [THEN] Enabling fails with the reason, and Shopify was only read
        _Assert.ExpectedError('could not be asked where a subscription delivers to');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'A subscription with an unknown destination must never be deleted.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionCreate'), 'Nothing may be registered while a possible leftover is still there.');
    end;

    [Test]
    procedure ServiceAddressDeliveringHere_IsOK()
    var
        TempSpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription" temporary;
        TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary;
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookSubscrCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        ShopifyErrorText: Text;
    begin
        // [SCENARIO] The destination of an address of the service comes from the service, and a subscription that delivers to this company is OK.

        // [GIVEN] BC and Shopify both hold webhook 1001 with an address of the service that delivers to this company, next to one of another environment
        AddBCSubscription(TempSpfyWebhookSubscription, Enum::"NPR Spfy Webhook Topic"::"customers/update", '1001', MockService.ServiceUrl('SEALED-HERE'));
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-HERE')) + ',' +
            Node('3003', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-SANDBOX'))));
        MockService.AddDestination(MockService.ServiceUrl('SEALED-HERE'), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockService.AddDestination(MockService.ServiceUrl('SEALED-SANDBOX'), _TenantIdLbl, _OtherEnvironmentLbl, _ThisCompanyLbl);
        InitCheck(SpfyWebhookSubscrCheck, MockClient, MockService);

        // [WHEN] The subscriptions are compared
        SpfyWebhookSubscrCheck.CompareWithShopify(_StoreCodeLbl, TempSpfyWebhookSubscription, TempWebhookSubscrBuffer, ShopifyErrorText);

        // [THEN] The subscription of this company is OK, with the destination the service gave
        FindLine(TempWebhookSubscrBuffer, '1001');
        _Assert.AreEqual(TempWebhookSubscrBuffer.Status::OK, TempWebhookSubscrBuffer.Status, 'A subscription that the service delivers to this company must be OK.');
        _Assert.AreEqual(_ThisEnvironmentLbl, TempWebhookSubscrBuffer."Destination Environment", 'The destination environment must be the one the service gave.');
        _Assert.AreEqual(_ThisCompanyLbl, TempWebhookSubscrBuffer."Destination Company", 'The destination company must be the one the service gave.');
        _Assert.IsTrue(TempWebhookSubscrBuffer."Delivers to This Company", 'The subscription must count as delivering to this company.');

        // [THEN] The other one is listed with its own destination, and can be deleted here
        FindLine(TempWebhookSubscrBuffer, '3003');
        _Assert.AreEqual(TempWebhookSubscrBuffer.Status::"Not Registered", TempWebhookSubscrBuffer.Status, 'The sandbox''s subscription must be listed as not registered here.');
        _Assert.AreEqual(_OtherEnvironmentLbl, TempWebhookSubscrBuffer."Destination Environment", 'The destination of the other subscription must be the one the service gave.');
        _Assert.IsFalse(TempWebhookSubscrBuffer."Delivers to This Company", 'The sandbox''s subscription must not count as delivering here.');
        _Assert.IsTrue(TempWebhookSubscrBuffer.CanDeleteInShopify(), 'A subscription that is known to deliver elsewhere can be deleted here.');

        // [THEN] The service was asked about all addresses in one call
        _Assert.AreEqual(1, MockService.CountDescribeRequests(), 'All addresses must be asked about in one call.');
        _Assert.AreEqual('', SpfyWebhookSubscrCheck.ServiceErrorText(), 'No service error may be reported when the service answered.');
    end;

    [Test]
    procedure SealedDestinationInAddresses_IsMasked()
    var
        TempSpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription" temporary;
        TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary;
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookSubscrCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        ShopifyErrorText: Text;
    begin
        // [SCENARIO] The sealed destination in an address of the service lets its holder deliver to the company, so it never reaches the buffer.

        // [GIVEN] BC and Shopify both hold webhook 1001 with an address of the service
        AddBCSubscription(TempSpfyWebhookSubscription, Enum::"NPR Spfy Webhook Topic"::"customers/update", '1001', MockService.ServiceUrl('SEALED-HERE'));
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-HERE'))));
        MockService.AddDestination(MockService.ServiceUrl('SEALED-HERE'), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        InitCheck(SpfyWebhookSubscrCheck, MockClient, MockService);

        // [WHEN] The subscriptions are compared
        SpfyWebhookSubscrCheck.CompareWithShopify(_StoreCodeLbl, TempSpfyWebhookSubscription, TempWebhookSubscrBuffer, ShopifyErrorText);

        // [THEN] Both addresses show the token masked
        FindLine(TempWebhookSubscrBuffer, '1001');
        _Assert.AreEqual(MockService.ServiceUrl('***'), TempWebhookSubscrBuffer."Address in Shopify", 'The token must be masked in the Shopify address.');
        _Assert.AreEqual(MockService.ServiceUrl('***'), TempWebhookSubscrBuffer."Address in BC", 'The token must be masked in the BC address.');
    end;

    [Test]
    procedure ServiceCannotBeAsked_SubscriptionIsNotCheckedAndCannotBeDeleted()
    var
        TempSpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription" temporary;
        TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary;
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookSubscrCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        ShopifyErrorText: Text;
    begin
        // [SCENARIO] When the service cannot be asked, a subscription with one of its addresses is not checked: it is not this company's and not another's, and cannot be deleted.

        // [GIVEN] BC and Shopify both hold webhook 1001 with an address of the service, Shopify also holds 3003, and the service does not answer
        AddBCSubscription(TempSpfyWebhookSubscription, Enum::"NPR Spfy Webhook Topic"::"customers/update", '1001', MockService.ServiceUrl('SEALED-HERE'));
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-HERE')) + ',' +
            Node('3003', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-SANDBOX'))));
        MockService.SetUnreachable();
        InitCheck(SpfyWebhookSubscrCheck, MockClient, MockService);

        // [WHEN] The subscriptions are compared
        _Assert.IsTrue(SpfyWebhookSubscrCheck.CompareWithShopify(_StoreCodeLbl, TempSpfyWebhookSubscription, TempWebhookSubscrBuffer, ShopifyErrorText), 'Shopify itself was read.');

        // [THEN] Both lines are not checked, and the reason is available
        FindLine(TempWebhookSubscrBuffer, '1001');
        _Assert.AreEqual(TempWebhookSubscrBuffer.Status::"Not Checked", TempWebhookSubscrBuffer.Status, 'A registered subscription with an unknown destination must be listed as not checked.');
        _Assert.IsFalse(TempWebhookSubscrBuffer.NeedsAttention(), 'A subscription that was not checked must not ask the user to repair anything.');
        FindLine(TempWebhookSubscrBuffer, '3003');
        _Assert.AreEqual(TempWebhookSubscrBuffer.Status::"Not Checked", TempWebhookSubscrBuffer.Status, 'An unregistered subscription with an unknown destination must be listed as not checked.');
        _Assert.IsFalse(TempWebhookSubscrBuffer.CanDeleteInShopify(), 'A subscription with an unknown destination may be this company''s own, so it cannot be deleted here.');
        _Assert.IsTrue(SpfyWebhookSubscrCheck.ServiceErrorText().Contains('Mock webhook service simulated transport failure.'), 'The reason must be available for the user.');

        // [THEN] The service was asked once, not once per line
        _Assert.AreEqual(1, MockService.CountDescribeRequests(), 'An address without an answer must not be asked about again for every line.');

        // [WHEN] The user tries to delete the line
        TempWebhookSubscrBuffer.SetRange("Webhook ID", '3003');
        asserterror SpfyWebhookSubscrCheck.CheckCanDeleteInShopify(TempWebhookSubscrBuffer);

        // [THEN] The delete is refused
        _Assert.ExpectedError('could not be asked where it delivers to');
    end;

    [Test]
    procedure AddressOfTheOtherService_ShowsTheKindOfEnvironmentItDeliversTo()
    var
        TempSpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription" temporary;
        TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary;
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookSubscrCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        Destinations: Text;
        ShopifyErrorText: Text;
    begin
        // [SCENARIO] A sandbox that is connected to the store of a production environment sees the subscriptions of that environment. Their addresses belong to the
        // production service, which the sandbox cannot ask. The line still says that it is a production environment, so that nobody deletes it as a leftover.

        // [GIVEN] Shopify holds 7007 with an address of the production service and 8008 with an address of the prelive service; this environment uses neither of the two
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('7007', 'CUSTOMERS_UPDATE', 'https://shopify-webhook.npretail.app/webhook?token=SEALED-PRODUCTION') + ',' +
            Node('8008', 'CUSTOMERS_UPDATE', 'https://shopify-webhook-prelive.navipartner-prelive.workers.dev/webhook?token=SEALED-SANDBOX')));
        InitCheck(SpfyWebhookSubscrCheck, MockClient, MockService);

        // [WHEN] The subscriptions are compared
        SpfyWebhookSubscrCheck.CompareWithShopify(_StoreCodeLbl, TempSpfyWebhookSubscription, TempWebhookSubscrBuffer, ShopifyErrorText);

        // [THEN] Neither service was asked, and each line says what kind of environment it delivers to
        _Assert.AreEqual(0, MockService.CountDescribeRequests(), 'An address of another service must not be asked about.');
        FindLine(TempWebhookSubscrBuffer, '7007');
        _Assert.AreEqual('A production environment', TempWebhookSubscrBuffer."Destination Environment", 'The line must say that the subscription belongs to a production environment.');
        _Assert.AreEqual('', TempWebhookSubscrBuffer."Destination Company", 'Which company it is cannot be known.');
        _Assert.IsFalse(TempWebhookSubscrBuffer."Delivers to This Company", 'An address of another service does not deliver here.');
        FindLine(TempWebhookSubscrBuffer, '8008');
        _Assert.AreEqual('A sandbox or a Business Central server', TempWebhookSubscrBuffer."Destination Environment", 'The line must say that the subscription belongs to a sandbox or a server.');

        // [THEN] The question before a delete says it too, without the sealed part of the address
        TempWebhookSubscrBuffer.SetRange("Webhook ID", '7007');
        Destinations := SpfyWebhookSubscrCheck.DescribeDestinations(TempWebhookSubscrBuffer);
        _Assert.IsTrue(Destinations.Contains('A production environment'), 'The question must say that it is a production environment. Text: ' + Destinations);
        _Assert.IsFalse(Destinations.Contains('SEALED-PRODUCTION'), 'The sealed part of the address must not be shown. Text: ' + Destinations);
    end;

    [Test]
    procedure AddressTheServiceDoesNotKnow_IsNotThisCompanys()
    var
        TempSpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription" temporary;
        TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary;
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookSubscrCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        ShopifyErrorText: Text;
    begin
        // [SCENARIO] An address that the service answers about but does not know delivers nowhere, so it is not this company's.

        // [GIVEN] Shopify holds webhook 5005 with an address that the service does not know
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('5005', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('FORGED'))));
        InitCheck(SpfyWebhookSubscrCheck, MockClient, MockService);

        // [WHEN] The subscriptions are compared
        SpfyWebhookSubscrCheck.CompareWithShopify(_StoreCodeLbl, TempSpfyWebhookSubscription, TempWebhookSubscrBuffer, ShopifyErrorText);

        // [THEN] The line has no destination, does not deliver here, and can be deleted
        FindLine(TempWebhookSubscrBuffer, '5005');
        _Assert.AreEqual(TempWebhookSubscrBuffer.Status::"Not Registered", TempWebhookSubscrBuffer.Status, 'The subscription must be listed as not registered here.');
        _Assert.AreEqual('', TempWebhookSubscrBuffer."Destination Company", 'An address the service does not know has no destination.');
        _Assert.IsFalse(TempWebhookSubscrBuffer."Delivers to This Company", 'An address the service does not know must not count as delivering here.');
        _Assert.IsTrue(TempWebhookSubscrBuffer.CanDeleteInShopify(), 'A subscription that delivers nowhere can be deleted here.');
    end;

    [Test]
    procedure Cleanup_RemovesServiceSubscriptionDeliveringHere()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        KeptElsewhere: List of [Text];
    begin
        // [SCENARIO] The cleanup removes this company's subscriptions that deliver through the service, and keeps the ones of others.
        Initialize();

        // [GIVEN] Shopify holds products/update subscriptions of the service for this company and for the sandbox
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('2002', 'PRODUCTS_UPDATE', MockService.ServiceUrl('SEALED-HERE')) + ',' +
            Node('3003', 'PRODUCTS_UPDATE', MockService.ServiceUrl('SEALED-SANDBOX'))));
        MockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());
        MockService.AddDestination(MockService.ServiceUrl('SEALED-HERE'), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockService.AddDestination(MockService.ServiceUrl('SEALED-SANDBOX'), _TenantIdLbl, _OtherEnvironmentLbl, _ThisCompanyLbl);
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] This company's products/update subscriptions are cleaned up
        _Assert.IsTrue(SpfyWebhookMgt.RemoveSubscriptionsDeliveringHere(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", ErrorText, KeptElsewhere), 'The cleanup must succeed.');

        // [THEN] Only this company's subscription is deleted
        _Assert.AreEqual(1, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Exactly one subscription must be deleted.');
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionDelete', 'WebhookSubscription/2002'), 'This company''s subscription must be deleted.');
    end;

    [Test]
    procedure Cleanup_WhenTheServiceCannotBeAsked_DeletesNothingAndFails()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        KeptElsewhere: List of [Text];
    begin
        // [SCENARIO] When the service cannot be asked where one subscription of the topic delivers to, the cleanup deletes nothing at all, and says so.
        Initialize();

        // [GIVEN] Shopify holds a subscription of the service and one of the Azure Function for this company, and the service does not answer
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('2002', 'PRODUCTS_UPDATE', MockService.ServiceUrl('SEALED-HERE')) + ',' +
            Node('6006', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());
        MockService.SetUnreachable();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] This company's products/update subscriptions are cleaned up
        _Assert.IsFalse(SpfyWebhookMgt.RemoveSubscriptionsDeliveringHere(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", ErrorText, KeptElsewhere), 'The cleanup must report that it is not complete.');

        // [THEN] Nothing is deleted, not even the subscription whose address tells its destination, and the reason is given
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'A cleanup that cannot be completed must leave every subscription delivering as before.');
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The reason must be given. Error: ' + ErrorText);
    end;

    [Test]
    procedure Move_ChangesTheAddressOfThisCompanysSubscriptionsInPlace()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] Moving to the service changes the address of this company's subscriptions in Shopify, deletes nothing, and leaves everyone else's alone.
        Initialize();

        // [GIVEN] BC recorded 1001. Shopify holds 1001 and 2002 for this company, 3003 for the sandbox and 4004 for an outside address, all without the service
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', ThisCompanyFunctionUrl()) + ',' +
            Node('3003', 'PRODUCTS_UPDATE', OtherEnvironmentFunctionUrl()) + ',' +
            Node('4004', 'PRODUCTS_UPDATE', 'https://example.com/hooks/products')));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsTrue(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must succeed. Error: ' + ErrorText);

        // [THEN] The two subscriptions of this company got the address of the service, in place
        _Assert.AreEqual(2, MovedCount, 'Both subscriptions of this company must be counted as moved.');
        _Assert.AreEqual(2, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'Only the subscriptions of this company may be changed.');
        _Assert.IsTrue(MockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/1001').Contains('token=SEALED-THIS-COMPANY'), 'The recorded subscription must get the address of the service.');
        _Assert.IsTrue(MockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/2002').Contains('token=SEALED-THIS-COMPANY'), 'The unrecorded subscription must get the address of the service.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Nothing may be deleted by the move.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionCreate'), 'Nothing may be registered by the move.');

        // [THEN] Only the address is sent, so the fields of the subscription stay as they are
        _Assert.IsFalse(MockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/1001').Contains('"includeFields"'), 'The fields of the subscription must not be sent, or they would be replaced.');

        // [THEN] The record of this company has the new address
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record must hold the address Shopify now delivers to.');
    end;

    [Test]
    procedure Move_WhenShopifyRefusesOne_KeepsItAndMovesTheOthers()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] A subscription that Shopify refuses to change keeps its address and its record, the others are moved, and the reason is reported.
        Initialize();

        // [GIVEN] BC recorded 1001 and 2002, both delivering here without the service, and Shopify refuses to change 2002
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"customers/update", '2002', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', 'WebhookSubscription/2002', '{"data":{"webhookSubscriptionUpdate":{"webhookSubscription":null,"userErrors":[{"field":["webhookSubscription","uri"],"message":"Address is not allowed."}]}}}');
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsFalse(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it is not complete.');

        // [THEN] One was moved, and the reason for the other is reported
        _Assert.AreEqual(1, MovedCount, 'Only the changed subscription may be counted as moved.');
        _Assert.AreEqual('Address is not allowed.', ErrorText, 'The reason Shopify gave must be reported.');

        // [THEN] The moved one has the new address on record, the refused one keeps the old one, and nothing was deleted
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The moved subscription must have the address of the service on record.');
        FindRecordedSubscription(SpfyWebhookSubscription, '2002');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The refused subscription must keep the address Shopify still delivers to.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Nothing may be deleted by the move.');
    end;

    [Test]
    procedure Move_WhenTheServiceCannotBeAsked_ChangesNothing()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] Without an address from the service nothing is moved, and Shopify is not touched.
        Initialize();

        // [GIVEN] The service does not answer
        MockService.SetUnreachable();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsFalse(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it did not happen.');

        // [THEN] The reason is reported and Shopify received no request
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The reason must be reported. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be touched when the service gave no address.');
    end;

    [Test]
    procedure Move_SubscriptionAlreadyOnTheService_IsLeftAlone()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] A subscription that already has the address of the service is not changed again; a record that still holds the old address is put right.
        Initialize();

        // [GIVEN] Shopify already delivers 1001 to the address of the service, while BC's record still holds the address of the Azure Function
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.WebhookUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsTrue(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'There is nothing left to move. Error: ' + ErrorText);

        // [THEN] Shopify was not asked to change anything, and the record holds the address Shopify delivers to
        _Assert.AreEqual(0, MovedCount, 'Nothing may be counted as moved.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'A subscription on the service must not be changed again.');
        _Assert.AreEqual(0, MockService.CountTestNotifications(), 'No test notification is needed when nothing is to be changed.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record must hold the address Shopify delivers to.');
    end;

    [Test]
    procedure Move_SendsOneTestNotificationBeforeItChangesAnything()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] Before a subscription is changed, a test notification is sent through the address that the subscriptions are to get. One stands for all of them.
        Initialize();

        // [GIVEN] Shopify holds 1001 and 2002 for this company, both without the service
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsTrue(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must succeed. Error: ' + ErrorText);

        // [THEN] One test notification went to the address of the service, and both subscriptions were moved
        _Assert.AreEqual(1, MockService.CountTestNotifications(), 'One test notification must stand for all subscriptions of the run.');
        _Assert.AreEqual('npretail/connection_test ' + MockService.WebhookUrl(), MockService.GetTestNotification(), 'The test notification must go to the address that the subscriptions get.');
        _Assert.AreEqual(2, MovedCount, 'Both subscriptions must be moved after the test notification got through.');
    end;

    [Test]
    procedure Move_WhenTheTestNotificationDoesNotGetThrough_ChangesNothingInShopify()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] When the service cannot pass a test notification on to this company, no subscription is changed: Shopify keeps delivering to the Azure Function.
        Initialize();

        // [GIVEN] Shopify holds 1001 and 2002 for this company, and the service cannot deliver to this company
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        MockService.RefuseTestNotifications(10, 502, '{"error":"upstream_refused"}');
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsFalse(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it did not happen.');

        // [THEN] Shopify was not asked to change anything, and the reason says what the service answered
        _Assert.AreEqual(0, MovedCount, 'Nothing may be counted as moved.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'No subscription may be changed when the service cannot deliver to this company.');
        _Assert.IsTrue(ErrorText.Contains('could not pass a test notification on to this company (status 502 upstream_refused)'), 'The reason must say what the service answered. Error: ' + ErrorText);

        // [THEN] The test notification was sent again before the move gave up, and not once more for the second subscription
        _Assert.AreEqual(3, MockService.CountTestNotifications(), 'A test notification that did not get through must be sent three times in all, whatever the number of subscriptions.');

        // [THEN] The record keeps the address Shopify still delivers to, with the reason and the time of the try
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The record must keep the address Shopify still delivers to.');
        _Assert.AreEqual(ErrorText, SpfyWebhookSubscription."Service Address Error", 'The record must hold the whole reason for the page.');
        _Assert.AreNotEqual(0DT, SpfyWebhookSubscription."Service Address Checked At", 'The record must hold the time of the try, so that the job waits before the next one.');
    end;

    [Test]
    procedure Move_WhenOnlyTheFirstTestNotificationGetsNoAnswerInTime_Moves()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] The first notification after a pause can take Business Central longer than the service waits. The test notification is then sent again, and the move goes on.
        Initialize();

        // [GIVEN] Shopify holds 1001 for this company, and the first test notification gets no answer in time
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        MockService.RefuseTestNotifications(1, 504, '{"error":"upstream_timeout"}');
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsTrue(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must succeed. Error: ' + ErrorText);

        // [THEN] The second test notification got through, and the subscription was moved
        _Assert.AreEqual(2, MockService.CountTestNotifications(), 'The test notification must be sent again after one that got no answer in time.');
        _Assert.AreEqual(1, MovedCount, 'The subscription must be moved.');
    end;

    [Test]
    procedure Move_WhenTheServiceDoesNotKnowTheAddress_DoesNotSendTheTestNotificationAgain()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] An address that the service itself refuses does not get better with another try, so the test notification is sent once.
        Initialize();

        // [GIVEN] Shopify holds 1001 for this company, and the service answers that it does not know the address
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        MockService.RefuseTestNotifications(10, 404, '{"error":"unknown_address"}');
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsFalse(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it did not happen.');

        // [THEN] One test notification was sent, and nothing was changed in Shopify
        _Assert.AreEqual(1, MockService.CountTestNotifications(), 'A test notification that the service itself refuses must not be sent again.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'No subscription may be changed.');
    end;

    [Test]
    procedure Enable_WhenTheTestNotificationDoesNotGetThrough_DoesNotRegisterTheAddressOfTheService()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] A new subscription does not get an address that the service cannot deliver through. Enabling then goes on with the address of the Azure Function,
        // and fails with the reason of the service where that one cannot be had either.
        Initialize();

        // [GIVEN] The service gives an address but cannot deliver to this company (the key of the Azure Function cannot be read in a test environment)
        MockService.RefuseTestNotifications(10, 502, '{"error":"upstream_refused"}');
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);

        // [THEN] The error says that the test notification did not get through, and Shopify received no request at all
        _Assert.ExpectedError('could not pass a test notification on to this company');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Nothing may be read, removed or registered at Shopify without an address that delivers.');
    end;

    [Test]
    procedure TestNotification_IsNotStored()
    var
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
        SpfyWebhookNotifParser: Codeunit "NPR Spfy Webhook Notif. Parser";
        StoredBefore: Integer;
    begin
        // [SCENARIO] The test notification that Business Central sends to itself through the service only has to arrive. Nothing is stored for it,
        // although it has none of the details that a notification of Shopify has.
        Initialize();
        StoredBefore := SpfyWebhookNotification.Count();

        // [WHEN] A test notification arrives the way the service passes it on: the topic and a webhook ID as its only headers, each as a list, and an empty content
        SpfyWebhookNotifParser.SetWebhook('{"FromHost":"shopify-webhook.test","Path":"/webhook","Query":"","HttpMethod":"POST","HeadersDictionary":{"X-Shopify-Topic":["npretail/connection_test"],"X-Shopify-Webhook-Id":["5f0c1d0e-6a53-4d5e-9a57-2b8f0f6f3c11"]},"Content":"{}"}');
        SpfyWebhookNotifParser.Run();

        // [THEN] No notification was stored, not even one with an error
        _Assert.AreEqual(StoredBefore, SpfyWebhookNotification.Count(), 'Nothing may be stored for a test notification.');

        // [WHEN] A notification of Shopify arrives
        RegisterDelivery(_FirstWebhookIdLbl);

        // [THEN] That one is stored
        _Assert.AreEqual(StoredBefore + 1, SpfyWebhookNotification.Count(), 'A notification of Shopify must still be stored.');
    end;

    [Test]
    procedure Mover_AfterAFailedTry_NotesTheReasonAndWaits()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        TwoHours: Duration;
    begin
        // [SCENARIO] The job notes why a store could not be moved, does not try again right away, and tries again when enough time has passed.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function, and a service that does not answer
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockService.SetUnreachable();
        InitWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);

        // [WHEN] The job runs
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A subscription that was never looked at must be due.');
        _Assert.IsFalse(SpfyWHServiceMover.MoveStore(_StoreCodeLbl), 'The move must fail while the service does not answer.');

        // [THEN] The record keeps its address, with the time and the reason of the failed try
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The subscription must stay where it is.');
        _Assert.AreNotEqual(0DT, SpfyWebhookSubscription."Service Address Checked At", 'The time of the try must be noted.');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('Mock webhook service simulated transport failure.'), 'The reason must be noted.');
        _Assert.AreNotEqual('', SpfyWHServiceMover.LastErrorText(_StoreCodeLbl), 'The reason must be available for the page.');

        // [THEN] It is not tried again right away
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A failed move must not be tried again right away.');

        // [WHEN] Two hours have passed since the failed try
        TwoHours := 2 * 60 * 60 * 1000;
        SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime() - TwoHours;
        SpfyWebhookSubscription.Modify();

        // [THEN] It is due again
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A failed move must be tried again later.');

        // [WHEN] A try ends without anything to move for this record (Shopify no longer holds the subscription)
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        Clear(MockService);
        InitWorker(WebhookWorker, MockService);
        _Assert.IsTrue(SpfyWHServiceMover.MoveStore(_StoreCodeLbl), 'The move must succeed when there is nothing to move.');

        // [THEN] The record has no reason left and is not looked at again
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual('', SpfyWebhookSubscription."Service Address Error", 'The reason of the earlier failure must be gone.');
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A record with nothing to move must not be looked at again.');
    end;

    [Test]
    procedure Mover_WhenTheApiKeyIsMissing_KeepsTheWholeReasonForThePage()
    var
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] When the API key of the service cannot be read, the reason that the page shows is whole: it names the secret to add.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function, and an API key that cannot be read
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockService.SimulateMissingApiKey();
        InitWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);

        // [WHEN] The job runs
        _Assert.IsFalse(SpfyWHServiceMover.MoveStore(_StoreCodeLbl), 'The move must fail without the API key.');

        // [THEN] The reason for the page is the whole text that says what to do
        _Assert.AreEqual(WebhookWorker.ApiKeyMissingErrorText(), SpfyWHServiceMover.LastErrorText(_StoreCodeLbl), 'The reason must not be cut.');
        _Assert.IsTrue(SpfyWHServiceMover.LastErrorText(_StoreCodeLbl).Contains('with the name NPCloudflareShopifyWebhookAPIKeyPrelive.'), 'The reason must name the secret of the API key.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked for anything without an address.');
    end;

    [Test]
    procedure SameDeliveryTwice_IsStoredOnce()
    var
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
        WebhookId: Guid;
    begin
        // [SCENARIO] Shopify sends a delivery again when it got no answer in time. The second one has the same webhook ID and is not stored again.
        Initialize();

        // [GIVEN] A delivery that is already stored
        RegisterDelivery(_FirstWebhookIdLbl);

        // [WHEN] Shopify sends the same delivery again, and then another one
        RegisterDelivery(_FirstWebhookIdLbl);
        RegisterDelivery(_SecondWebhookIdLbl);

        // [THEN] Each delivery is stored once
        Evaluate(WebhookId, _FirstWebhookIdLbl);
        SpfyWebhookNotification.SetRange("Webhook ID", WebhookId);
        _Assert.RecordCount(SpfyWebhookNotification, 1);
        Evaluate(WebhookId, _SecondWebhookIdLbl);
        SpfyWebhookNotification.SetRange("Webhook ID", WebhookId);
        _Assert.RecordCount(SpfyWebhookNotification, 1);
    end;

    [Test]
    procedure Mover_SubscriptionOnTheServiceThatWaitsForAnotherAddress_IsTriedAgainLater()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        TwoHours: Duration;
    begin
        // [SCENARIO] A subscription that is on the service is left alone by the job, unless a change of its address failed: then the job tries again later.
        Initialize();

        // [GIVEN] A recorded subscription that already delivers to the service
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.WebhookUrl());
        InitWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);

        // [THEN] It is not due
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A subscription on the service with nothing noted must not be looked at.');

        // [WHEN] A change of its address failed a moment ago
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime();
        SpfyWebhookSubscription."Service Address Error" := 'Address is not allowed.';
        SpfyWebhookSubscription.Modify();

        // [THEN] It is not tried again right away
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A failed change must not be tried again right away.');

        // [WHEN] Two hours have passed since
        TwoHours := 2 * 60 * 60 * 1000;
        SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime() - TwoHours;
        SpfyWebhookSubscription.Modify();

        // [THEN] It is due again
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A failed change must be tried again later, also for a subscription that is on the service.');
    end;

    [Test]
    procedure SignatureCheck_TurnedOn_GivesTheSubscriptionsTheAddressWithTheCheck()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        TurnedOnAt: DateTime;
    begin
        // [SCENARIO] Turning the signature check on for a store asks the service for an address that holds the client ID of the store's Shopify app,
        // and changes the store's subscriptions to that address in place.
        Initialize();

        // [GIVEN] A store in a production environment whose subscription 1001 delivers to the plain address of this company,
        // and a service that holds the client secret of the Shopify app the store is connected with
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.WebhookUrl());
        MockService.SetProductionService();
        MockService.AddAppWithSecret(_ShopifyClientIdLbl);
        MockService.AddDestination(MockService.WebhookUrl(), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.WebhookUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The check is turned on for the store
        TurnedOnAt := CurrentDateTime();
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyWebhookMgt.ApplySignatureCheck(SpfyStore);

        // [THEN] The service was asked for an address with the client ID that Shopify gave for the store
        _Assert.IsTrue(MockService.GetCreateRequest().Contains('"shopifyClientId":"' + _ShopifyClientIdLbl + '"'), 'The request must name the Shopify app of the store.');

        // [THEN] The test notification went to the address of the company without the check, because the service takes one to the address with the check only from Shopify
        _Assert.AreEqual('npretail/connection_test ' + MockService.WebhookUrl(), MockService.GetTestNotification(), 'The test notification must go to the address without the check.');

        // [THEN] The subscription got that address in place, and the record and the setting say so
        _Assert.IsTrue(MockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/1001').Contains('token=SEALED-CHECKED-' + _ShopifyClientIdLbl), 'The subscription must get the address with the check.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Nothing may be deleted when the check is turned on.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionCreate'), 'Nothing may be registered when the check is turned on.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.CheckedWebhookUrl(_ShopifyClientIdLbl), SpfyWebhookSubscription.Address, 'The record must hold the address Shopify now delivers to.');
        // [THEN] Every subscription of the store has the address with the check, so the store notes from when it refuses what the service did not verify:
        // a day from now. The record of the caller holds it too, so that the page shows it
        _Assert.IsTrue(SpfyStore."Signatures Enforced From" >= TurnedOnAt + 24 * 60 * 60 * 1000, 'The record of the caller must hold the time. Time: ' + Format(SpfyStore."Signatures Enforced From"));
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsTrue(SpfyStore."Check Webhook Signatures", 'The setting must be saved.');
        _Assert.IsTrue(SpfyStore."Signatures Enforced From" >= TurnedOnAt + 24 * 60 * 60 * 1000, 'The refusal must leave a day for what Shopify still sends to the earlier address. Time: ' + Format(SpfyStore."Signatures Enforced From"));
        _Assert.IsTrue(SpfyStore."Signatures Enforced From" <= CurrentDateTime() + 24 * 60 * 60 * 1000, 'The refusal must start a day after the subscriptions were changed. Time: ' + Format(SpfyStore."Signatures Enforced From"));

        // The setting is put back here and not left to Initialize(): an expected error in a later test also undoes what that test's Initialize() did.
        ResetSignatureCheck(_StoreCodeLbl);
    end;

    [Test]
    procedure SignatureCheck_WhenTheServiceHasNoSecretOfTheApp_StaysOff()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] The service refuses every notification to an address whose Shopify app it holds no client secret of.
        // So the check cannot be turned on for a store with such an app, and Shopify never gets such an address.
        Initialize();

        // [GIVEN] A store in a production environment, connected with a Shopify app that the service holds no client secret of
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.WebhookUrl());
        MockService.SetProductionService();
        MockClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.WebhookUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The check is turned on for the store
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        asserterror SpfyWebhookMgt.ApplySignatureCheck(SpfyStore);

        // [THEN] It fails with the reason and the client ID, the setting stays off, and no subscription was changed
        _Assert.ExpectedError('holds no client secret');
        _Assert.IsTrue(GetLastErrorText().Contains(_ShopifyClientIdLbl), 'The error must name the Shopify app. Error: ' + GetLastErrorText());
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsFalse(SpfyStore."Check Webhook Signatures", 'The setting must stay off.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'No subscription may get an address that the service refuses every notification to.');
    end;

    [Test]
    procedure SignatureCheck_OutsideProduction_CannotBeTurnedOn()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] The signature check is for production environments only: a sandbox cannot turn it on, and asks nobody.
        Initialize();

        // [GIVEN] A store in an environment that uses the service for sandboxes
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The check is turned on for the store
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        asserterror SpfyWebhookMgt.ApplySignatureCheck(SpfyStore);

        // [THEN] It is refused before the service or Shopify is asked anything
        _Assert.ExpectedError('only available in production environments');
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service must not be asked.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked.');
    end;

    [Test]
    procedure Enable_ForAStoreWithTheCheckOn_RegistersTheAddressWithTheCheck()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] A webhook that is turned on for a store with the signature check on is registered with the address that holds the client ID of the store's Shopify app.
        Initialize();

        // [GIVEN] A store in a production environment with the check on. Shopify refuses the new subscription, so that the test ends before anything is committed
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyStore.Modify();
        MockService.SetProductionService();
        MockService.AddAppWithSecret(_ShopifyClientIdLbl);
        MockClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        _Assert.ExpectedError('Refused by the test.');

        // [THEN] Shopify was given the address with the check
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionCreate', 'token=SEALED-CHECKED-' + _ShopifyClientIdLbl), 'The subscription must be registered with the address that holds the client ID.');
    end;

    [Test]
    procedure Enable_WhereTheCheckIsNotOffered_IgnoresTheSettingOfTheStore()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] A sandbox that is a copy of production has the setting of the store on, but never asks for an address with the check.
        Initialize();

        // [GIVEN] A store with the check on, in an environment that uses the service for sandboxes
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyStore.Modify();
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        _Assert.ExpectedError('Refused by the test.');

        // [THEN] The service was asked for the plain address of the company, and Shopify was not asked for the app of the store
        _Assert.IsFalse(MockService.GetCreateRequest().Contains('shopifyClientId'), 'A sandbox must never ask for the signature check.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('currentAppInstallation'), 'The app of the store must not be read where the check is not offered.');
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionCreate', 'token=SEALED-THIS-COMPANY'), 'The subscription must be registered with the plain address of the company.');
    end;

    [Test]
    procedure OnPrem_WithoutASignIn_EnablingSaysWhatToDo()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ErrorText: Text;
    begin
        // [SCENARIO] On a Business Central server the service needs a sign-in. Until a user gave one, turning a webhook on fails and says where to give it.
        // The Azure Function serves Business Central online only, so its address is never used in its place.
        Initialize();

        // [GIVEN] A company on a Business Central server that no sign-in was given for. The key of the Azure Function can be read
        GiveFunctionKey();
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, 'Company Without Sign-in');

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        ErrorText := GetLastErrorText();
        TakeFunctionKeyAway();

        // [THEN] The error names the action, and neither the service nor Shopify received a request
        _Assert.IsTrue(ErrorText.Contains('Set Webhook Handler Sign-in'), 'The error must name the action. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service cannot be asked for an address without a sign-in.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Nothing may be read, removed or registered at Shopify without an address.');
    end;

    [Test]
    procedure OnPrem_SignIn_GetsTheAddressOnceAndWebhooksUseIt()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        CreateRequest: Text;
    begin
        // [SCENARIO] The sign-in for a Business Central server is given to the service once. The address that the service makes with it is kept and used for every webhook.
        Initialize();

        // [GIVEN] A company on a Business Central server. Shopify refuses the new subscription, so that the test ends before anything is committed
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, _ThisCompanyLbl);
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());

        // [WHEN] A user gives the sign-in
        SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'WEBHOOKUSER', _SignInPasswordLbl);

        // [THEN] The service was asked for an address with the server, the user and the company, and without a tenant
        CreateRequest := MockService.GetCreateRequest();
        _Assert.IsTrue(CreateRequest.Contains('"bcBaseUrl":"' + _ServerAddressLbl + '"'), 'The request must name the server.');
        _Assert.IsTrue(CreateRequest.Contains('"username":"WEBHOOKUSER"'), 'The request must name the user.');
        _Assert.IsTrue(CreateRequest.Contains('"companyName":"' + _ThisCompanyLbl + '"'), 'The request must name the company.');
        _Assert.IsFalse(CreateRequest.Contains('tenantId'), 'A Business Central server has no tenant.');

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        _Assert.ExpectedError('Refused by the test.');

        // [THEN] Shopify was given the address that was kept, and the service was not asked for an address again
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionCreate', 'token=SEALED-ONPREM-WEBHOOKUSER'), 'The subscription must be registered with the address the service made for the sign-in.');
        _Assert.AreEqual(1, MockService.CountCreateRequests(), 'The service must not be asked for an address again: it could not be, without the password.');
    end;

    [Test]
    procedure OnPrem_WhenTheServiceRefusesTheServerAddress_SaysWhichValue()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        BcBaseUrl: Text;
        WebhookUrl: Text;
    begin
        // [SCENARIO] The service names the value of the sign-in that it refuses, and the user is told which one it is and what it has to look like.
        Initialize();

        // [GIVEN] A company on a Business Central server, and a service that refuses the server address
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, 'Company With Refused Sign-in');
        MockService.SetRefusal(400, '{"error":"invalid_request","field":"bcBaseUrl"}');

        // [WHEN] A user gives the sign-in with a server address the service does not accept
        asserterror SpfyWebhookMgt.SetOnPremSignIn('http://10.0.0.5/BC', 'WEBHOOKUSER', _SignInPasswordLbl);

        // [THEN] The error is about the server address, and no address is kept
        _Assert.ExpectedError('does not accept the server address');
        _Assert.IsFalse(WebhookWorker.GetOnPremWebhookUrl('Company With Refused Sign-in', WebhookUrl, BcBaseUrl), 'No address may be kept when the service gave none.');
    end;

    [Test]
    procedure OnPrem_WhenTheServiceCannotSignIn_SaysSoAndKeepsNoAddress()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        BcBaseUrl: Text;
        WebhookUrl: Text;
    begin
        // [SCENARIO] A sign-in that the service cannot use on the server is found out right away, with a test notification, and not when Shopify notifications get lost.
        Initialize();

        // [GIVEN] A company on a Business Central server, and a service that gets no notification through to it with the sign-in
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, 'Company With Wrong Password');
        MockService.RefuseTestNotifications(10, 502, '{"error":"upstream_refused"}');

        // [WHEN] A user gives the sign-in
        asserterror SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'WEBHOOKUSER', _SignInPasswordLbl);

        // [THEN] The error says what to check, and no address is kept
        _Assert.ExpectedError('Check the server address, the user and the password');
        _Assert.IsFalse(WebhookWorker.GetOnPremWebhookUrl('Company With Wrong Password', WebhookUrl, BcBaseUrl), 'No address may be kept when the service cannot deliver through it.');
    end;

    [Test]
    procedure OnPrem_SubscriptionForThisServerAndCompany_IsOK()
    var
        TempSpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription" temporary;
        TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary;
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWebhookSubscrCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ShopifyErrorText: Text;
    begin
        // [SCENARIO] On a Business Central server "this company" is told by the address of the server and the name of the company that the service delivers to.
        Initialize();

        // [GIVEN] A company on a Business Central server with a sign-in. BC and Shopify both hold webhook 1001 with the address of this company,
        // and Shopify also holds 3003, which delivers to a company of the same name on another server
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, _ThisCompanyLbl);
        SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'WEBHOOKUSER', _SignInPasswordLbl);
        MockService.AddOnPremDestination(MockService.ServiceUrl('SEALED-OTHER-SERVER'), 'https://other.npr-test.example/BC', _ThisCompanyLbl);
        AddBCSubscription(TempSpfyWebhookSubscription, Enum::"NPR Spfy Webhook Topic"::"customers/update", '1001', MockService.OnPremWebhookUrl('WEBHOOKUSER'));
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'CUSTOMERS_UPDATE', MockService.OnPremWebhookUrl('WEBHOOKUSER')) + ',' +
            Node('3003', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-OTHER-SERVER'))));
        SpfyWebhookSubscrCheck.SetGraphQLClient(MockClient);
        SpfyWebhookSubscrCheck.SetWebhookWorker(WebhookWorker);
        SpfyWebhookSubscrCheck.SetCurrentDestination('', _ServerAddressLbl, _ThisCompanyLbl);

        // [WHEN] The subscriptions are compared
        SpfyWebhookSubscrCheck.CompareWithShopify(_StoreCodeLbl, TempSpfyWebhookSubscription, TempWebhookSubscrBuffer, ShopifyErrorText);

        // [THEN] The subscription of this company is OK, and shows the server in place of an environment
        FindLine(TempWebhookSubscrBuffer, '1001');
        _Assert.AreEqual(TempWebhookSubscrBuffer.Status::OK, TempWebhookSubscrBuffer.Status, 'A subscription that the service delivers to this server and company must be OK.');
        _Assert.AreEqual(_ServerAddressLbl, TempWebhookSubscrBuffer."Destination Environment", 'The server must be shown as the destination.');
        _Assert.IsTrue(TempWebhookSubscrBuffer."Delivers to This Company", 'The subscription must count as delivering to this company.');

        // [THEN] The one of the other server does not deliver here
        FindLine(TempWebhookSubscrBuffer, '3003');
        _Assert.IsFalse(TempWebhookSubscrBuffer."Delivers to This Company", 'A company of the same name on another server is not this company.');
        _Assert.IsTrue(TempWebhookSubscrBuffer.CanDeleteInShopify(), 'A subscription that is known to deliver elsewhere can be deleted here.');
    end;

    [Test]
    procedure OnPrem_NewSignIn_ChangesTheSubscriptionsToTheNewAddressInPlace()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] A new sign-in gives the company a new address, because the sign-in is sealed into it. The existing subscriptions get the new address in place.
        Initialize();

        // [GIVEN] A store of a company on a Business Central server, with subscription 1001 on the address of the first sign-in
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, _ThisCompanyLbl);
        SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'FIRSTUSER', _SignInPasswordLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.OnPremWebhookUrl('FIRSTUSER'));
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.OnPremWebhookUrl('FIRSTUSER'))));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());

        // [WHEN] A user gives another sign-in, and the subscriptions of the store are moved
        SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'SECONDUSER', _SignInPasswordLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);
        _Assert.IsTrue(SpfyWHServiceMover.MoveStore(_StoreCodeLbl), 'The move must succeed.');

        // [THEN] The subscription got the address of the new sign-in in place
        _Assert.IsTrue(MockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/1001').Contains('token=SEALED-ONPREM-SECONDUSER'), 'The subscription must get the address of the new sign-in.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Nothing may be deleted by a new sign-in.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.OnPremWebhookUrl('SECONDUSER'), SpfyWebhookSubscription.Address, 'The record must hold the address Shopify now delivers to.');
    end;

    [Test]
    procedure Enable_PublishesTheWebServiceBeforeTheTestNotification()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] The test notification arrives through the web service of the company. For the first webhook of a tenant that web service is not there yet,
        // so it is published before the test notification is sent.
        Initialize();

        // [GIVEN] A tenant without the web service. Shopify refuses the new subscription, which ends the test
        RemoveListenerWebService();
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        _Assert.ExpectedError('Refused by the test.');

        // [THEN] The test notification was sent when the web service was there, and Shopify was given the address of the service
        _Assert.AreEqual(1, MockService.CountTestNotifications(), 'A test notification must be sent.');
        _Assert.AreEqual(0, MockService.CountTestNotificationsWithoutWebService(), 'The web service must be published before the test notification is sent.');
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionCreate', 'token=SEALED-THIS-COMPANY'), 'The subscription must be registered with the address of the service.');
    end;

    [Test]
    procedure Enable_AfterATestNotificationThatFailed_SendsANewOneForTheNextWebhook()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] A test notification that did not get through does not stand for the webhooks that are turned on afterwards: its cause may be gone by then.
        Initialize();

        // [GIVEN] The service cannot deliver the first test notification, and can deliver the next
        MockService.RefuseTestNotifications(1, 404, '{"error":"unknown_address"}');
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] A webhook is enabled (the key of the Azure Function cannot be read in a test environment, so this fails with the reason of the service)
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        _Assert.ExpectedError('could not pass a test notification on to this company');

        // [WHEN] Another webhook is enabled with the same instance, as the Shopify Store card does
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/create", true);
        _Assert.ExpectedError('Refused by the test.');

        // [THEN] A new test notification was sent, and it got the webhook the address of the service
        _Assert.AreEqual(2, MockService.CountTestNotifications(), 'The second webhook must get a test notification of its own.');
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionCreate', 'token=SEALED-THIS-COMPANY'), 'The second webhook must be registered with the address of the service.');
    end;

    [Test]
    procedure Move_WhenASubscriptionWithoutARecordCouldNotBeMoved_KeepsTheReasonForTheNextTry()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        NextMockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        NextMockService: Codeunit "NPR Spfy Mock WH Worker Http";
        NextSpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] A subscription that this company has no record of still delivers to it. When only such a one could not be moved, the reason is kept
        // on the records of the store, so that the page shows it and the job tries the store again.
        Initialize();

        // [GIVEN] BC recorded 1001. Shopify holds 1001 and 2002 for this company, both without the service, and refuses to change 2002
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', 'WebhookSubscription/2002', '{"data":{"webhookSubscriptionUpdate":{"webhookSubscription":null,"userErrors":[{"field":["webhookSubscription","uri"],"message":"Address is not allowed."}]}}}');
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved
        _Assert.IsFalse(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it is not complete.');

        // [THEN] The recorded subscription was moved, and its record holds the reason and the time of the try for the one that was not
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The recorded subscription must have the address of the service on record.');
        _Assert.AreEqual('Address is not allowed.', SpfyWebhookSubscription."Service Address Error", 'The reason must be kept for the store, although its own subscription was moved.');
        _Assert.AreNotEqual(0DT, SpfyWebhookSubscription."Service Address Checked At", 'The time of the try must be kept, so that the job tries again later.');

        // [WHEN] The next try moves 2002 as well
        NextMockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', NextMockService.WebhookUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', ThisCompanyFunctionUrl())));
        NextMockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(NextSpfyWebhookMgt, NextMockClient, NextMockService);
        _Assert.IsTrue(NextSpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The next try must succeed. Error: ' + ErrorText);

        // [THEN] The reason is gone
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual('', SpfyWebhookSubscription."Service Address Error", 'The reason must be gone when everything was moved.');
    end;

    [Test]
    procedure Move_WhenADestinationIsNotKnown_SaysWhyTheServiceCouldNotBeAsked()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] The reason why the service could not be asked where a subscription delivers to is reported, also when the service was called again
        // for something else in between.
        Initialize();

        // [GIVEN] Shopify holds 1001 for this company without the service, and 3003 with an address of the service. The service cannot be asked where addresses deliver to
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl()) + ',' +
            Node('3003', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-SOMEONE'))));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        MockService.FailDescribe();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store's subscriptions are moved: 1001 is moved after a test notification, and 3003 cannot be judged
        _Assert.IsFalse(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it is not complete.');

        // [THEN] The reason says why the service could not be asked
        _Assert.AreEqual(1, MovedCount, 'The subscription whose destination is known must be moved.');
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The reason must say why the service could not be asked. Error: ' + ErrorText);
    end;

    [Test]
    procedure Mover_ATryThatDidNotFinish_WaitsLikeAnyOtherFailure()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] The job notes that it starts on a store before it does. When an error ends its run there, the store waits for the next try like after any other failure,
        // so that it does not come first again in every run.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A subscription that was never looked at must be due.');

        // [WHEN] The job noted that it starts on the store, and its run ended there
        SpfyWebhookMgt.NoteMoveStarted(_StoreCodeLbl);

        // [THEN] The record says so, and the store is not tried again right away
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('did not finish'), 'The record must say that the move did not finish.');
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A store whose move did not finish must wait like after any other failure.');

        // [WHEN] A later try moves the subscription
        _Assert.IsTrue(SpfyWHServiceMover.MoveStore(_StoreCodeLbl), 'The move must succeed.');

        // [THEN] The note is gone
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record must hold the address of the service.');
        _Assert.AreEqual('', SpfyWebhookSubscription."Service Address Error", 'The result of the move must replace the note.');
    end;

    [Test]
    procedure OnPrem_SignIn_PublishesTheWebServiceBeforeTheTestNotification()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        BcBaseUrl: Text;
        WebhookUrl: Text;
    begin
        // [SCENARIO] A Business Central server that never had Shopify webhooks has no web service for them. The sign-in is tried with a test notification,
        // which arrives through that web service, so the web service is published before the test notification is sent.
        Initialize();

        // [GIVEN] A company on a Business Central server without the web service
        RemoveListenerWebService();
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, 'Company On A New Server');

        // [WHEN] A user gives the sign-in
        SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'WEBHOOKUSER', _SignInPasswordLbl);

        // [THEN] The test notification was sent when the web service was there, and the address is kept
        _Assert.AreEqual(1, MockService.CountTestNotifications(), 'A test notification must be sent.');
        _Assert.AreEqual(0, MockService.CountTestNotificationsWithoutWebService(), 'The web service must be published before the test notification is sent.');
        _Assert.IsTrue(WebhookWorker.GetOnPremWebhookUrl('Company On A New Server', WebhookUrl, BcBaseUrl), 'The address must be kept when the test notification got through.');
    end;

    [Test]
    procedure OnPrem_WhenTheServerAddressChanges_LeavesTheSubscriptionsOfTheEarlierAddressAlone()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        EarlierServerAddress: Text;
    begin
        // [SCENARIO] A sign-in for another server address makes this company another destination: from here, a copy of the company on another server
        // cannot be told from this server with a new address. The subscriptions that deliver to the earlier address are left alone, and the caller is told the earlier address.
        Initialize();

        // [GIVEN] A store of a company on a Business Central server, with subscription 1001 on the address of the first sign-in
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, 'Company On A Moved Server');
        EarlierServerAddress := SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'FIRSTUSER', _SignInPasswordLbl);
        _Assert.AreEqual('', EarlierServerAddress, 'A first sign-in has no earlier server address.');
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.OnPremWebhookUrl('FIRSTUSER'));
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.OnPremWebhookUrl('FIRSTUSER'))));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());

        // [WHEN] A user gives a sign-in for another address of the server, and the subscriptions of the store are moved
        EarlierServerAddress := SpfyWebhookMgt.SetOnPremSignIn('https://moved.npr-test.example/BC', 'SECONDUSER', _SignInPasswordLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);
        _Assert.IsTrue(SpfyWHServiceMover.MoveStore(_StoreCodeLbl), 'The move must succeed: there is nothing of this destination to move.');

        // [THEN] The caller got the earlier address, nothing was changed in Shopify, and the record still holds the address of the first sign-in
        _Assert.AreEqual(_ServerAddressLbl, EarlierServerAddress, 'The earlier server address must be returned, so that the user can be told.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'A subscription that delivers to the earlier server address must not be changed.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Nothing may be deleted by a new sign-in.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.OnPremWebhookUrl('FIRSTUSER'), SpfyWebhookSubscription.Address, 'The record must keep the address Shopify still delivers to.');
        _Assert.IsTrue(SpfyWebhookMgt.HasOnPremSubscriptionsAtAnotherAddress(), 'The subscription of the earlier address must be found, so that the user can be told.');
    end;

    [Test]
    procedure Enable_WhenTheServiceDoesNotAnswer_RegistersTheAddressOfTheAzureFunction()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        CreateRequest: Text;
        ErrorText: Text;
    begin
        // [SCENARIO] When the service does not answer, a webhook can still be turned on: Shopify gets the address of the Azure Function, and the subscription is moved later.
        Initialize();

        // [GIVEN] A production environment. The key of the Azure Function can be read, and the service does not answer. Shopify refuses the new subscription, which ends the test
        GiveFunctionKey();
        MockService.SetProductionService();
        MockService.SetUnreachable();
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        ErrorText := GetLastErrorText();
        TakeFunctionKeyAway();

        // [THEN] Shopify was given the address of the Azure Function for this tenant, environment and company, and none of the service
        _Assert.IsTrue(ErrorText.Contains('Refused by the test.'), 'The registration must get as far as Shopify. Error: ' + ErrorText);
        CreateRequest := MockClient.GetRequestContaining('webhookSubscriptionCreate', 'npshopifywebhook.azurewebsites.net/api/ShopifyCloud/' + _TenantIdLbl + '/' + _ThisEnvironmentLbl);
        _Assert.AreNotEqual('', CreateRequest, 'The subscription must be registered with the address of the Azure Function.');
        _Assert.IsTrue(CreateRequest.Contains('code=' + _FunctionKeyLbl), 'The address must hold the key of the Azure Function.');
        _Assert.IsTrue(CreateRequest.Contains('CompanyName=CRONUS'), 'The address must name the company.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('token='), 'No address of the service may be registered when the service did not answer.');
        _Assert.AreEqual(0, MockService.CountTestNotifications(), 'No test notification can be sent without an address of the service.');
    end;

    [Test]
    procedure Enable_WhenTheCallerPreparedFirst_AFailureUndoesWhatTheCallerWrote()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] The web service is published with a commit. A caller that writes something of its own first has it published before that,
        // so that a webhook that cannot be turned on leaves nothing of the caller behind.
        Initialize();

        // [GIVEN] A tenant without the web service, and a store with the setting off. Shopify refuses the new subscription
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        TurnCustomerWebhookSettingOff();
        RemoveListenerWebService();
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The caller prepares, writes its setting and turns the webhook on, as the triggers of the Shopify Store do
        SpfyWebhookMgt.PrepareToTurnWebhooksOn();
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Auto Update Cust. from Shopify" := true;
        SpfyStore.Modify();
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"customers/update", true);
        _Assert.ExpectedError('Refused by the test.');

        // [THEN] The setting is as it was, and the test notification found the web service
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsFalse(SpfyStore."Auto Update Cust. from Shopify", 'A webhook that could not be turned on must not leave the setting of the caller on.');
        _Assert.AreEqual(1, MockService.CountTestNotifications(), 'A test notification must be sent.');
        _Assert.AreEqual(0, MockService.CountTestNotificationsWithoutWebService(), 'The web service must be published before the test notification is sent.');
    end;

    [Test]
    procedure Disable_WhenTheServiceCannotBeAsked_FailsAndTheSettingOfTheCallerStaysOn()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
    begin
        // [SCENARIO] When the service cannot be asked where a subscription of the topic delivers to, nothing is removed in Shopify, and Shopify keeps sending.
        // Turning the webhook off fails then, so that the setting of the caller stays on like the webhook itself, and the records stay.
        Initialize();

        // [GIVEN] A store with "Auto Update Customers from Shopify" on. BC recorded 2002, which Shopify holds with an address of the service, and the service does not answer
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Auto Update Cust. from Shopify" := true;
        SpfyStore.Modify();
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"customers/update", '2002', MockService.ServiceUrl('SEALED-HERE'));
        // The expected error below undoes what is not committed, and the state before the change of the user must outlast it.
        Commit();
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('2002', 'CUSTOMERS_UPDATE', MockService.ServiceUrl('SEALED-HERE'))));
        MockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());
        MockService.SetUnreachable();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The caller writes its setting and turns the webhook off, as the triggers of the Shopify Store do
        SpfyStore."Auto Update Cust. from Shopify" := false;
        SpfyStore.Modify();
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"customers/update", false);
        ErrorText := GetLastErrorText();

        // [THEN] It fails with the reason, nothing was deleted in Shopify, and the setting and the record are as they were
        _Assert.IsTrue(ErrorText.Contains('was not turned off'), 'The error must say that the webhook is still on. Error: ' + ErrorText);
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The error must give the reason. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'A subscription with an unknown destination must never be deleted.');
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsTrue(SpfyStore."Auto Update Cust. from Shopify", 'A webhook that could not be turned off must not leave the setting off.');
        SpfyWebhookSubscription.SetRange("Store Code", _StoreCodeLbl);
        SpfyWebhookSubscription.SetRange(Topic, Enum::"NPR Spfy Webhook Topic"::"customers/update");
        _Assert.RecordCount(SpfyWebhookSubscription, 1);

        ForgetRecordedSubscriptions();
        TurnCustomerWebhookSettingOff();
    end;

    [Test]
    procedure DisableSeveral_WhenOneDestinationIsNotKnown_FailsBeforeAnythingIsTurnedOff()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        Topics: List of [Enum "NPR Spfy Webhook Topic"];
        ErrorText: Text;
    begin
        // [SCENARIO] A setting that turns several webhooks off does so one after another, and each webhook that is off is committed.
        // So before the first one it is checked that none of them will fail because the service cannot be asked: otherwise the first would be off, the setting saved,
        // and Shopify would keep sending for the rest.
        Initialize();

        // [GIVEN] products/create is still on the Azure Function, which needs no answer of the service. products/delete has an address of the service, and the service does not answer
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/create", '1001', ThisCompanyFunctionUrl());
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/delete", '1002', MockService.ServiceUrl('SEALED-HERE'));
        // The expected error below undoes what is not committed.
        Commit();
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_CREATE', ThisCompanyFunctionUrl()) + ',' +
            Node('1002', 'PRODUCTS_DELETE', MockService.ServiceUrl('SEALED-HERE'))));
        MockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());
        MockService.FailDescribe();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The caller checks its topics before it writes anything, as the trigger of "Auto Set as Shopify Item" does
        Topics.Add(Enum::"NPR Spfy Webhook Topic"::"products/create");
        Topics.Add(Enum::"NPR Spfy Webhook Topic"::"products/delete");
        asserterror SpfyWebhookMgt.CheckWebhooksCanBeTurnedOff(_StoreCodeLbl, Topics);
        ErrorText := GetLastErrorText();

        // [THEN] It fails with the reason, and nothing was turned off: not even the webhook that could have been
        _Assert.IsTrue(ErrorText.Contains('was not turned off'), 'The error must say that the webhooks are still on. Error: ' + ErrorText);
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The error must give the reason. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Nothing must be deleted in Shopify.');
        SpfyWebhookSubscription.SetRange("Store Code", _StoreCodeLbl);
        _Assert.RecordCount(SpfyWebhookSubscription, 2);

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure DisableSeveral_AfterTheCheck_NeedsNoSecondAnswerOfTheService()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        Topics: List of [Enum "NPR Spfy Webhook Topic"];
    begin
        // [SCENARIO] The check before several webhooks are turned off keeps what the service answered. A service that stops answering between two of the webhooks
        // can then no longer leave one of them on.
        Initialize();

        // [GIVEN] products/create and products/delete both deliver to this company through the service
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/create", '1001', MockService.ServiceUrl('SEALED-CREATE'));
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/delete", '1002', MockService.ServiceUrl('SEALED-DELETE'));
        MockService.AddDestination(MockService.ServiceUrl('SEALED-CREATE'), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockService.AddDestination(MockService.ServiceUrl('SEALED-DELETE'), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_CREATE', MockService.ServiceUrl('SEALED-CREATE')) + ',' +
            Node('1002', 'PRODUCTS_DELETE', MockService.ServiceUrl('SEALED-DELETE'))));
        MockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The topics are checked, the service stops answering, and the webhooks are turned off one after another
        Topics.Add(Enum::"NPR Spfy Webhook Topic"::"products/create");
        Topics.Add(Enum::"NPR Spfy Webhook Topic"::"products/delete");
        SpfyWebhookMgt.CheckWebhooksCanBeTurnedOff(_StoreCodeLbl, Topics);
        MockService.FailDescribe();
        SpfyWebhookMgt.DisableWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/create");
        SpfyWebhookMgt.DisableWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/delete");

        // [THEN] Both are off: the service was asked once, both subscriptions were deleted in Shopify, and no record is left
        _Assert.AreEqual(1, MockService.CountDescribeRequests(), 'The service must be asked once, before the first webhook is turned off.');
        _Assert.AreEqual(2, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Both subscriptions must be deleted in Shopify.');
        SpfyWebhookSubscription.SetRange("Store Code", _StoreCodeLbl);
        _Assert.RecordCount(SpfyWebhookSubscription, 0);
    end;

    [Test]
    procedure Cleanup_AfterAnEarlierFailure_GivesTheReasonOfThisTry()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        KeptElsewhere: List of [Text];
    begin
        // [SCENARIO] The reason why the service could not be asked is the one of the try at hand, also when an earlier try of the same instance failed for another reason.
        Initialize();

        // [GIVEN] Shopify holds a subscription with an address of the service, and the service does not answer the first time
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('2002', 'PRODUCTS_UPDATE', MockService.ServiceUrl('SEALED-HERE'))));
        MockService.FailDescribe();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);
        _Assert.IsFalse(SpfyWebhookMgt.RemoveSubscriptionsDeliveringHere(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", ErrorText, KeptElsewhere), 'The first cleanup must report that it is not complete.');
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The first reason must be given. Error: ' + ErrorText);

        // [WHEN] The same instance tries again, and the service now refuses the request
        MockService.AnswerAgain();
        MockService.SetRefusal(401, '{"error":"unauthorized"}');
        _Assert.IsFalse(SpfyWebhookMgt.RemoveSubscriptionsDeliveringHere(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", ErrorText, KeptElsewhere), 'The second cleanup must report that it is not complete.');

        // [THEN] The reason is the one of this try
        _Assert.IsTrue(ErrorText.Contains('401'), 'The reason must be the one of this try. Error: ' + ErrorText);
        _Assert.IsFalse(ErrorText.Contains('simulated transport failure'), 'The reason of the earlier try must be gone. Error: ' + ErrorText);
    end;

    [Test]
    procedure Mover_WhenARunEndsWithAnError_TheStoreWaitsAndTheNextStoreGetsItsTurn()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        NextMockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        NextMockService: Codeunit "NPR Spfy Mock WH Worker Http";
        NextSpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        NextSpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        NextWebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] An error that ends the run of the job on one store does not bring that store first again in every run. The try is noted and committed before it starts,
        // so the store waits like after any other failure, and the stores after it get their turn in the next run.
        Initialize();

        // [GIVEN] Two enabled stores, each with a recorded subscription on the Azure Function. The run ends with an error on the first store:
        // the mock of Shopify has no answer to the change of the address, and raises an error
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        LibrarySpfyVoucher.CreateShopifyStore(_SecondStoreCodeLbl);
        AddRecordedSubscription(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        AddRecordedSubscription(_SecondStoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", '2002', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The job runs
        asserterror SpfyWHServiceMover.MoveDueSubscriptions();
        _Assert.ExpectedError('has no canned response');

        // [THEN] The first store kept the note of the try and waits. The second store was not reached and is still due
        FindRecordedSubscription(SpfyWebhookSubscription, _StoreCodeLbl, '1001');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('did not finish'), 'The note of the try must outlast the error that ended the run.');
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'The store whose move ended with an error must wait.');
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_SecondStoreCodeLbl), 'The store that was not reached must still be due.');

        // [WHEN] The job runs again
        NextMockClient.AddResponse('webhookSubscriptions', LastPage(Node('2002', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        NextMockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMover(NextSpfyWHServiceMover, NextSpfyWebhookMgt, NextWebhookWorker, NextMockClient, NextMockService);
        NextSpfyWHServiceMover.MoveDueSubscriptions();

        // [THEN] The second store was moved, and the first was left to wait
        _Assert.AreEqual(1, NextMockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'Only the store that is due must be moved.');
        _Assert.AreNotEqual('', NextMockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/2002'), 'The subscription of the second store must be moved.');
        FindRecordedSubscription(SpfyWebhookSubscription, _SecondStoreCodeLbl, '2002');
        _Assert.AreEqual(NextMockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record of the second store must hold the address of the service.');
        FindRecordedSubscription(SpfyWebhookSubscription, _StoreCodeLbl, '1001');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The first store must be left as it is until it is due again.');
    end;

    [Test]
    procedure Mover_WhereTheServiceIsNotInUse_AsksNothing()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] A sandbox without the Entra app of the service keeps the Azure Function: the job leaves its subscriptions alone.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function, in an environment where the service is not in use
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        InitWorker(WebhookWorker, MockService);
        WebhookWorker.SetAvailable(false);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);

        // [WHEN] The job runs
        SpfyWHServiceMover.MoveDueSubscriptions();

        // [THEN] Neither the service nor Shopify received a request, and the record is as it was
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service must not be asked where it is not in use.');
        _Assert.AreEqual(0, MockService.CountTestNotifications(), 'No test notification may be sent where the service is not in use.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked where the service is not in use.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The subscription must stay on the Azure Function.');
        _Assert.AreEqual(0DT, SpfyWebhookSubscription."Service Address Checked At", 'Nothing must be noted where the service is not in use.');
    end;

    [Test]
    procedure Mover_StoreThatIsNotInUse_IsLeftAlone()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] The job only moves the subscriptions of stores that are in use: a record of a store that is gone is not a reason to call Shopify.
        Initialize();

        // [GIVEN] A recorded subscription of a store that does not exist
        AddRecordedSubscription(_UnusedStoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The job runs
        SpfyWHServiceMover.MoveDueSubscriptions();

        // [THEN] Neither the service nor Shopify received a request, and the record is as it was
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service must not be asked for a store that is not in use.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked for a store that is not in use.');
        FindRecordedSubscription(SpfyWebhookSubscription, _UnusedStoreCodeLbl, '1001');
        _Assert.AreEqual(0DT, SpfyWebhookSubscription."Service Address Checked At", 'Nothing must be noted for a store that is not in use.');
        _Assert.AreEqual('', SpfyWebhookSubscription."Service Address Error", 'Nothing must be noted for a store that is not in use.');
    end;

    [Test]
    procedure Mover_MoveAllStores_ReportsTheFirstFailureAndMovesTheOtherStores()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ErrorText: Text;
    begin
        // [SCENARIO] Moving the subscriptions of all stores goes on after a store that could not be moved, and reports the reason of the first one that could not.
        Initialize();

        // [GIVEN] Two enabled stores, each with a recorded subscription on the Azure Function. The first has the signature check on,
        // and the service holds no client secret of its Shopify app, so it gets no address
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        LibrarySpfyVoucher.CreateShopifyStore(_SecondStoreCodeLbl);
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyStore.Modify();
        AddRecordedSubscription(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        AddRecordedSubscription(_SecondStoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", '2002', ThisCompanyFunctionUrl());
        MockService.SetProductionService();
        MockClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('2002', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The subscriptions of all stores are moved
        _Assert.IsFalse(SpfyWHServiceMover.MoveAllStores(ErrorText), 'The move must report that it is not complete.');

        // [THEN] The reason of the first store is reported and kept on its record, and the second store was moved all the same
        _Assert.IsTrue(ErrorText.Contains('holds no client secret'), 'The reason of the store that could not be moved must be reported. Error: ' + ErrorText);
        FindRecordedSubscription(SpfyWebhookSubscription, _StoreCodeLbl, '1001');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The store that could not be moved must stay where it is.');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('holds no client secret'), 'The reason must be kept on the record of the store.');
        _Assert.AreEqual(1, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'Only the store that has an address must be changed in Shopify.');
        FindRecordedSubscription(SpfyWebhookSubscription, _SecondStoreCodeLbl, '2002');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The other store must be moved all the same.');

        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := false;
        SpfyStore.Modify();
    end;

    [Test]
    procedure StoreSetting_WhenTheWebhookCannotBeTurnedOn_StaysOff()
    var
        SpfyStore: Record "NPR Spfy Store";
        TenantWebService: Record "Tenant Web Service";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
    begin
        // [SCENARIO] A setting of the Shopify Store that turns a webhook on stays off when the webhook cannot be turned on,
        // also when the web service of the webhooks had to be published and committed on the way.
        Initialize();

        // [GIVEN] A store on a Business Central server, which the test environment is, without a sign-in for the service and without the web service
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        TurnCustomerWebhookSettingOff();
        RemoveListenerWebService();

        // [WHEN] A user turns "Auto Update Customers from Shopify" on
        SpfyStore.Get(_StoreCodeLbl);
        asserterror SpfyStore.Validate("Auto Update Cust. from Shopify", true);
        _Assert.ExpectedError('Set Webhook Handler Sign-in');

        // [THEN] The web service was published, and the setting is off
        _Assert.IsTrue(TenantWebService.Get(TenantWebService."Object Type"::Codeunit, 'ShopifyWebhook'), 'The web service must be published before the webhook is turned on.');
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsFalse(SpfyStore."Auto Update Cust. from Shopify", 'A webhook that could not be turned on must not leave the setting on.');
    end;

    [Test]
    procedure OnPrem_ASignInThatIsSetElsewhere_CountsForAnInstanceThatLivesOn()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        CardMockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SetupMockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        CardWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SetupWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        CardWebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        SetupWebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] The Shopify Store card keeps its instance while it is open. A sign-in that is set on the setup page in the meantime counts for that instance:
        // the subscriptions with the address of the sign-in are this company's, and turning a webhook off removes them.
        Initialize();

        // [GIVEN] A company on a Business Central server without a sign-in, and the instance of an open card that found none when a webhook was turned on
        ForgetOnPremSignInOfThisCompany();
        InitOnPremInstance(CardWebhookMgt, CardWebhookWorker, CardMockClient, MockService);
        asserterror CardWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        _Assert.ExpectedError('Set Webhook Handler Sign-in');

        // [GIVEN] Another instance sets the sign-in, and Shopify then holds subscription 1001 of this company with the address of that sign-in
        InitOnPremInstance(SetupWebhookMgt, SetupWebhookWorker, SetupMockClient, MockService);
        SetupWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'WEBHOOKUSER', _SignInPasswordLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.OnPremWebhookUrl('WEBHOOKUSER'));
        CardMockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.OnPremWebhookUrl('WEBHOOKUSER'))));
        CardMockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());

        // [WHEN] The instance of the card turns the webhook off
        CardWebhookMgt.DisableWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update");

        // [THEN] The subscription is removed in Shopify, and its record is gone
        _Assert.AreEqual(1, CardMockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'The subscription of this company must be removed in Shopify.');
        SpfyWebhookSubscription.SetRange("Store Code", _StoreCodeLbl);
        SpfyWebhookSubscription.SetRange(Topic, Enum::"NPR Spfy Webhook Topic"::"products/update");
        _Assert.RecordIsEmpty(SpfyWebhookSubscription);
    end;

    [Test]
    procedure Enable_SandboxWithoutTheAppOfTheFunction_WhenTheServiceDoesNotAnswer_RegistersNothing()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
    begin
        // [SCENARIO] The Azure Function signs in with the Entra app of the production service. A sandbox that has the app of the prelive service alone gets no address
        // of the function when the service does not answer: every notification of Shopify would be lost there. The webhook is not turned on, and the error says why.
        Initialize();

        // [GIVEN] A sandbox in which the Entra app of the Azure Function is not registered. The key of the function can be read, and the service does not answer
        UnregisterAppOfTheAzureFunction();
        GiveFunctionKey();
        MockService.SetUnreachable();
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        ErrorText := GetLastErrorText();
        TakeFunctionKeyAway();

        // [THEN] It fails with the reason of the service, and Shopify received no request
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The error must give the reason of the service. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Nothing may be read, removed or registered at Shopify without an address that delivers.');
    end;

    [Test]
    procedure Enable_SandboxWithTheAppOfTheFunction_WhenTheServiceDoesNotAnswer_UsesTheFunction()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
    begin
        // [SCENARIO] A sandbox that is a copy of production has the Entra app of the Azure Function. There the function delivers,
        // so a webhook can still be turned on with its address when the service does not answer.
        Initialize();

        // [GIVEN] A sandbox in which the Entra app of the Azure Function is registered. The key of the function can be read, and the service does not answer.
        // Shopify refuses the new subscription, which ends the test
        RegisterAppOfTheAzureFunction();
        GiveFunctionKey();
        MockService.SetUnreachable();
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        ErrorText := GetLastErrorText();
        TakeFunctionKeyAway();
        UnregisterAppOfTheAzureFunction();

        // [THEN] Shopify was given the address of the Azure Function
        _Assert.IsTrue(ErrorText.Contains('Refused by the test.'), 'The registration must get as far as Shopify. Error: ' + ErrorText);
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionCreate', 'npshopifywebhook.azurewebsites.net/api/ShopifyCloud/'), 'The subscription must be registered with the address of the Azure Function.');
    end;

    [Test]
    procedure Enable_ForAStoreWithTheCheckOn_WhenTheServiceDoesNotAnswer_RegistersNothing()
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
    begin
        // [SCENARIO] The Azure Function checks no signature. A store with the signature check on gets no address of the function when the service does not answer:
        // the webhook is not turned on, and the error says why.
        Initialize();

        // [GIVEN] A store in a production environment with the check on. The key of the Azure Function can be read, and the service does not answer
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyStore.Modify();
        GiveFunctionKey();
        MockService.SetProductionService();
        MockService.SetUnreachable();
        MockClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The products/update webhook is enabled
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        ErrorText := GetLastErrorText();
        TakeFunctionKeyAway();
        TurnSignatureCheckOff();

        // [THEN] It fails with the reason of the service, and no subscription was read, removed or registered at Shopify
        _Assert.IsTrue(ErrorText.Contains('Mock webhook service simulated transport failure.'), 'The error must give the reason of the service. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscription'), 'Nothing may be read, removed or registered at Shopify without an address with the check.');
    end;

    [Test]
    procedure SignatureCheck_TurnedOff_GivesTheSubscriptionsTheAddressWithoutTheCheck()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] Turning the signature check off for a store asks the service for the address of the company without a Shopify app,
        // and changes the store's subscriptions to that address in place.
        Initialize();

        // [GIVEN] A store in a production environment with the check on, whose subscription 1001 delivers to the address with the check
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyStore.Modify();
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl));
        MockService.SetProductionService();
        MockService.AddAppWithSecret(_ShopifyClientIdLbl);
        MockService.AddDestination(MockService.CheckedWebhookUrl(_ShopifyClientIdLbl), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl))));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The check is turned off for the store
        SpfyStore."Check Webhook Signatures" := false;
        SpfyWebhookMgt.ApplySignatureCheck(SpfyStore);

        // [THEN] The service was asked for an address without a Shopify app, and Shopify was not asked which app the store is connected with
        _Assert.IsFalse(MockService.GetCreateRequest().Contains('shopifyClientId'), 'The address must be asked for without the Shopify app of the store.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('currentAppInstallation'), 'The app of the store must not be read when the check is turned off.');

        // [THEN] The subscription got that address in place, and the record and the setting say so
        _Assert.IsTrue(MockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/1001').Contains('token=SEALED-THIS-COMPANY'), 'The subscription must get the address without the check.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionDelete'), 'Nothing may be deleted when the check is turned off.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionCreate'), 'Nothing may be registered when the check is turned off.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record must hold the address Shopify now delivers to.');
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsFalse(SpfyStore."Check Webhook Signatures", 'The setting must be saved.');
    end;

    [Test]
    procedure Mover_WhenTheProductionServiceDoesNotTakeItsKey_TellsTheDevelopers()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        ReportedText: Text;
    begin
        // [SCENARIO] When the production service does not take its API key, every environment stays on the Azure Function, and no customer can do anything about it.
        // So the job tells the developers. The user still finds the reason on the page.
        Initialize();

        // [GIVEN] A production service that answers 401 to the key
        MockService.SetProductionService();
        MockService.SetRefusal(401, '{"error":"unauthorized"}');

        // [WHEN] The job runs for a store with a subscription on the Azure Function. Nothing started a Sentry transaction before, as in a session of the job queue
        SentryCapture.Start();
        ReportedText := RunMoverForOneStore(MockService);
        SentryCapture.Stop();

        // [THEN] The developers are told which secret it is about, and the record holds the reason for the user
        _Assert.IsTrue(SentryCapture.Contains('does not take its API key'), 'The problem must be sent to Sentry, also when the caller started no transaction.');
        _Assert.IsTrue(ReportedText.Contains('does not take its API key'), 'The developers must be told that the key is not taken. Text: ' + ReportedText);
        _Assert.IsTrue(ReportedText.Contains('(secret NPCloudflareShopifyWebhookAPIKey,'), 'The text must name the secret of the production service. Text: ' + ReportedText);
        _Assert.IsTrue(ReportedText.EndsWith('This is a programming bug.'), 'The text must end the way Sentry texts do. Text: ' + ReportedText);
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('401'), 'The record must hold the reason for the user.');

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure Mover_WhenTheKeyOfTheProductionServiceCannotBeRead_TellsTheDevelopers()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        ReportedText: Text;
    begin
        // [SCENARIO] A production environment that cannot read the API key of the service stays on the Azure Function, and the job tells the developers.
        Initialize();

        // [GIVEN] A production service whose API key cannot be read
        MockService.SetProductionService();
        MockService.SimulateMissingApiKey();

        // [WHEN] The job runs for a store with a subscription on the Azure Function
        SentryCapture.Start();
        ReportedText := RunMoverForOneStore(MockService);
        SentryCapture.Stop();

        // [THEN] The developers are told that the key could not be read, and which secret it is. The reason for the user names the same secret and no page to type it into
        _Assert.IsTrue(SentryCapture.Contains('could not be read from the Azure Key Vault'), 'The problem must be sent to Sentry, also when the caller started no transaction.');
        _Assert.IsTrue(ReportedText.Contains('could not be read from the Azure Key Vault'), 'The developers must be told that the key could not be read. Text: ' + ReportedText);
        _Assert.IsTrue(ReportedText.Contains('(secret NPCloudflareShopifyWebhookAPIKey)'), 'The text must name the secret of the production service. Text: ' + ReportedText);
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('(secret NPCloudflareShopifyWebhookAPIKey).'), 'The reason for the user must name the secret of the production service. Reason: ' + SpfyWebhookSubscription."Service Address Error");

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure Mover_WhenAnotherFailureKeepsTheStoreWhereItIs_TellsNoDeveloper()
    var
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SandboxMockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
    begin
        // [SCENARIO] Only a problem with the key of the production service is for the developers. A sandbox whose key is not taken is for the one who set it up,
        // and a production service that cannot answer right now is tried again by the job.
        Initialize();
        SentryCapture.Start();

        // [WHEN] The job runs against a sandbox service that answers 401 to the key
        SandboxMockService.SetRefusal(401, '{"error":"unauthorized"}');
        _Assert.AreEqual('', RunMoverForOneStore(SandboxMockService), 'A key that a sandbox service does not take must not be reported to the developers.');
        ForgetRecordedSubscriptions();

        // [WHEN] The job runs against a production service that cannot answer
        MockService.SetProductionService();
        MockService.SetRefusal(503, '{"error":"upstream_unreachable"}');
        _Assert.AreEqual('', RunMoverForOneStore(MockService), 'A production service that cannot answer right now must not be reported to the developers.');
        ForgetRecordedSubscriptions();

        // [THEN] Nothing was sent to Sentry
        SentryCapture.Stop();
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), 'Neither of the two failures may send anything to Sentry.');
    end;

    [Test]
    procedure Mover_WhenTheServiceAnswersWithAnAddressOfAnotherHost_LeavesTheSubscriptionWhereItIs()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] The move never gives Shopify an address of anything but the service that was asked, whatever the service answers.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function, and a service that answers with an address of another host.
        // Shopify would take the change
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        MockService.SetRefusal(200, '{"url":"https://other.example/webhook?token=x"}');
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The job runs
        SpfyWHServiceMover.MoveDueSubscriptions();

        // [THEN] Shopify was asked to change nothing, no test notification went to the other host, and the record says why the store waits
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('other.example'), 'Shopify must never get an address of another host.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'No subscription may be changed in Shopify.');
        _Assert.AreEqual(0, MockService.CountTestNotifications(), 'No test notification may be sent to an address of another host.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The subscription must stay where it is.');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('answered without a webhook address'), 'The record must hold the reason. Reason: ' + SpfyWebhookSubscription."Service Address Error");

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure Job_WhenTheMoveEndsWithAnError_NotesTheErrorOnTheStoreAndGoesOn()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWebhookProcessorJQ: Codeunit "NPR Spfy Webhook Processor JQ";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] An error that ends the move of the subscriptions does not end the job, and it is not lost: it is noted on the records of the store
        // that was being moved, so that the page shows why the store waits.
        Initialize();

        // [GIVEN] An enabled store with the signature check on and a recorded subscription on the Azure Function. The move ends with an error:
        // the mock of Shopify has no answer to the question which app the store is connected with
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyStore.Modify();
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockService.SetProductionService();
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);
        // The job runs the move as a call of its own, which cannot start inside a transaction.
        Commit();

        // [WHEN] The job runs the move
        SpfyWebhookProcessorJQ.RunMover(SpfyWHServiceMover);

        // [THEN] No error came out, and the record of the store holds the error that ended the move. The store waits like after any other failure
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('ended with an error'), 'The note must say that the move ended with an error. Note: ' + SpfyWebhookSubscription."Service Address Error");
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('has no canned response'), 'The note must give the error. Note: ' + SpfyWebhookSubscription."Service Address Error");
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The subscription must stay where it is.');
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'The store whose move ended with an error must wait.');

        ForgetRecordedSubscriptions();
        TurnSignatureCheckOff();
    end;

    [Test]
    procedure Job_WhenTheErrorOfTheMoveRepeatsAWebhookAddress_DoesNotNoteIt()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWebhookProcessorJQ: Codeunit "NPR Spfy Webhook Processor JQ";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] A webhook address lets its holder deliver to the company. An error that repeats one is not noted where users read it:
        // the record keeps the note that the move was started.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function. The move ends with an error that repeats the new address:
        // the mock of Shopify has no answer to the change of the address, and its error shows the request
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);
        Commit();

        // [WHEN] The job runs the move
        SpfyWebhookProcessorJQ.RunMover(SpfyWHServiceMover);

        // [THEN] The record holds no address, only the note that the move did not finish, and the store waits
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.IsFalse(SpfyWebhookSubscription."Service Address Error".Contains('token='), 'An error that repeats a webhook address must not be noted.');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('did not finish'), 'The note of the started move must stay. Note: ' + SpfyWebhookSubscription."Service Address Error");
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'The store whose move ended with an error must wait.');

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure Job_WhenTheMoveEndsWithAProgrammingBug_TellsTheDevelopers()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWebhookProcessorJQ: Codeunit "NPR Spfy Webhook Processor JQ";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] The job queue starts no Sentry transaction, and an error that is added without one is never sent. So the job starts one of its own
        // for a programming bug that ends the move: the developers are told, and the job goes on.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function. The move ends with an error that no code expects
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockService.ThrowOnPost('Simulated failure of the move. This is a programming bug.');
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);
        Commit();

        // [WHEN] The job runs the move, and nothing started a Sentry transaction before
        SentryCapture.Start();
        SpfyWebhookProcessorJQ.RunMover(SpfyWHServiceMover);
        SentryCapture.Stop();

        // [THEN] The error was sent to Sentry, and the record of the store holds it as well
        _Assert.IsTrue(SentryCapture.Contains('Simulated failure of the move.'), 'A programming bug that ends the move must be sent to Sentry.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.IsTrue(SpfyWebhookSubscription."Service Address Error".Contains('Simulated failure of the move.'), 'The note must give the error. Note: ' + SpfyWebhookSubscription."Service Address Error");

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure Job_WhenAProgrammingBugRepeatsAWebhookAddress_SendsItNowhere()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWebhookProcessorJQ: Codeunit "NPR Spfy Webhook Processor JQ";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] A webhook address lets its holder deliver to the company. An error that repeats one is sent to nobody, not even when it is a programming bug.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function. The move ends with a programming bug whose text repeats a webhook address
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockService.ThrowOnPost('Simulated failure with ' + MockService.WebhookUrl() + ' in its text. This is a programming bug.');
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);
        Commit();

        // [WHEN] The job runs the move
        SentryCapture.Start();
        SpfyWebhookProcessorJQ.RunMover(SpfyWHServiceMover);
        SentryCapture.Stop();

        // [THEN] Nothing was sent to Sentry, and the record holds no address
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), 'An error that repeats a webhook address must not be sent to Sentry.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.IsFalse(SpfyWebhookSubscription."Service Address Error".Contains('token='), 'An error that repeats a webhook address must not be noted.');

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure Mover_InASandbox_MovesTheSubscriptionsOnceTheAppIsRegistered()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] The job runs in a sandbox as it does everywhere. While the Entra app of the service is missing it leaves the subscriptions on the Azure Function,
        // and its first run after the app was registered moves them, without anyone starting the move.
        Initialize();

        // [GIVEN] A sandbox without the app of the service, and an enabled store with a recorded subscription on the Azure Function
        UnregisterAppOfTheSandboxService();
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitSandboxWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);

        // [WHEN] The job runs
        SpfyWHServiceMover.MoveDueSubscriptions();

        // [THEN] Neither the service nor Shopify received a request, and nothing is noted on the record
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service must not be asked while the sandbox waits for the app.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked while the sandbox waits for the app.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(0DT, SpfyWebhookSubscription."Service Address Checked At", 'Nothing must be noted while the sandbox waits for the app: the first run with the app must find the store due.');

        // [WHEN] The app is registered, and the job runs again
        RegisterAppOfTheSandboxService();
        SpfyWHServiceMover.MoveDueSubscriptions();
        UnregisterAppOfTheSandboxService();

        // [THEN] The subscription was changed in place, and its record holds the address of the service
        _Assert.AreEqual(1, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'The subscription must be changed in Shopify by the first run with the app.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record must hold the address of the service.');

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure Sandbox_WithoutTheAppOfTheService_TellsItsUsersWhatToDo()
    var
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] A sandbox that waits for the Entra app of the service tells its users so. What it tells depends on whether its webhooks still arrive through the Azure Function.
        Initialize();

        // [GIVEN] A sandbox without the app of the service, in which the app of the Azure Function is registered, with a recorded subscription on the function
        UnregisterAppOfTheSandboxService();
        RegisterAppOfTheAzureFunction();
        InitSandboxWorker(WebhookWorker, MockService);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());

        // [THEN] It waits, and says that its webhooks still come through the function and are going to stop
        _Assert.IsTrue(WebhookWorker.WaitsForHandlerApp(), 'A sandbox without the app of the service must wait for it.');
        _Assert.IsTrue(WebhookWorker.HandlerAppMissingText().StartsWith('Shopify webhooks will stop arriving in this sandbox. Register the webhook handler app'), 'The text must say that the webhooks still arrive and are going to stop, and what to do. Text: ' + WebhookWorker.HandlerAppMissingText());
        _Assert.IsTrue(StrLen(WebhookWorker.HandlerAppMissingText()) <= 120, 'The text must fit into the notification bar of a page, or the page cuts the name of the action as well. Text: ' + WebhookWorker.HandlerAppMissingText());

        // [WHEN] One of its subscriptions is on the service already, which cannot sign in without its app
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/create", '1002', MockService.WebhookUrl());

        // [THEN] It says that webhooks do not arrive
        _Assert.IsTrue(WebhookWorker.HandlerAppMissingText().StartsWith('Shopify webhooks do not arrive in this sandbox. Register the webhook handler app'), 'With a subscription on the service the text must say that webhooks do not arrive. Text: ' + WebhookWorker.HandlerAppMissingText());
        _Assert.IsTrue(StrLen(WebhookWorker.HandlerAppMissingText()) <= 120, 'The text must fit into the notification bar of a page, or the page cuts the name of the action as well. Text: ' + WebhookWorker.HandlerAppMissingText());

        // [WHEN] All subscriptions are on the function, and the app of the Azure Function is not registered either
        ForgetRecordedSubscriptions();
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        UnregisterAppOfTheAzureFunction();

        // [THEN] It says that no webhooks arrive
        _Assert.IsTrue(WebhookWorker.HandlerAppMissingText().StartsWith('Shopify webhooks do not arrive in this sandbox.'), 'The text must say that no webhooks arrive. Text: ' + WebhookWorker.HandlerAppMissingText());

        // [WHEN] The app of the service is registered
        RegisterAppOfTheSandboxService();

        // [THEN] The sandbox waits for nothing and has nothing to tell
        _Assert.IsFalse(WebhookWorker.WaitsForHandlerApp(), 'A sandbox with the app of the service must not wait.');
        _Assert.AreEqual('', WebhookWorker.HandlerAppMissingText(), 'A sandbox with the app of the service has nothing to tell.');

        UnregisterAppOfTheSandboxService();
        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure ProductionAndOnPrem_NeverWaitForAnApp()
    var
        OnPremService: Codeunit "NPR Spfy Mock WH Worker Http";
        ProductionService: Codeunit "NPR Spfy Mock WH Worker Http";
        OnPremWorker: Codeunit "NPR Spfy Webhook Worker";
        ProductionWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] Only a sandbox waits for an app. A production environment is moved without anyone being asked for anything,
        // and a Business Central server is signed in to with a user and a password.
        Initialize();

        // [GIVEN] No Entra app of the service or of the Azure Function is registered
        UnregisterAppOfTheSandboxService();
        UnregisterAppOfTheAzureFunction();

        // [THEN] A production environment does not wait and has nothing to tell
        ProductionService.SetProductionService();
        ProductionWorker.SetHttp(ProductionService);
        ProductionWorker.SetOnPrem(false);
        _Assert.IsFalse(ProductionWorker.WaitsForHandlerApp(), 'A production environment must never wait for an app.');
        _Assert.AreEqual('', ProductionWorker.HandlerAppMissingText(), 'A production environment has nothing to tell.');

        // [THEN] Neither does a Business Central server
        OnPremWorker.SetHttp(OnPremService);
        OnPremWorker.SetOnPrem(true);
        _Assert.IsFalse(OnPremWorker.WaitsForHandlerApp(), 'A Business Central server must never wait for an app.');
        _Assert.AreEqual('', OnPremWorker.HandlerAppMissingText(), 'A Business Central server has nothing to tell.');
    end;

    [Test]
    procedure AppRegistration_MovesTheSubscriptionsOfTheCompanyRightAway()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ResultText: Text;
    begin
        // [SCENARIO] The action that registers the Entra app of the service moves the subscriptions of the company right afterwards, so that nobody waits for the job.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function, and a service that can now deliver
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The step after the registration runs
        ResultText := SpfyIntegrationMgt.MoveWebhookSubscriptionsAfterAppRegistration(SpfyWHServiceMover);

        // [THEN] The subscription is on the service, and the user is told so
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record must hold the address of the service.');
        _Assert.IsTrue(ResultText.Contains('deliver through the Shopify webhook service'), 'The user must be told that the subscriptions deliver through the service. Text: ' + ResultText);

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure AppRegistration_WhenTheSubscriptionsCannotBeMoved_SaysWhy()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ResultText: Text;
    begin
        // [SCENARIO] When the subscriptions cannot be moved right after the registration, the user is told why, and that it is tried again.
        Initialize();

        // [GIVEN] An enabled store with a recorded subscription on the Azure Function, and a service that does not answer
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockService.SetUnreachable();
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The step after the registration runs
        ResultText := SpfyIntegrationMgt.MoveWebhookSubscriptionsAfterAppRegistration(SpfyWHServiceMover);

        // [THEN] The subscription stays where it is, and the user gets the reason
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The subscription must stay on the Azure Function.');
        _Assert.IsTrue(ResultText.Contains('not every webhook subscription'), 'The user must be told that not everything was moved. Text: ' + ResultText);
        _Assert.IsTrue(ResultText.Contains('Mock webhook service simulated transport failure.'), 'The user must get the reason. Text: ' + ResultText);

        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure AppRegistration_InACompanyWithoutWebhooks_SaysNothing()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // [SCENARIO] A company that has no webhook subscriptions has nothing to move after the registration: nothing is asked and nothing is told.
        Initialize();

        // [GIVEN] No recorded subscription
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The step after the registration runs
        _Assert.AreEqual('', SpfyIntegrationMgt.MoveWebhookSubscriptionsAfterAppRegistration(SpfyWHServiceMover), 'Nothing must be told where there is nothing to move.');

        // [THEN] Neither the service nor Shopify received a request
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service must not be asked where there is nothing to move.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Shopify must not be asked where there is nothing to move.');
    end;

    [Test]
    procedure HandlerApp_IsTheOneOfProductionInAProductionEnvironmentOnly()
    var
        OnPremService: Codeunit "NPR Spfy Mock WH Worker Http";
        ProductionService: Codeunit "NPR Spfy Mock WH Worker Http";
        SandboxService: Codeunit "NPR Spfy Mock WH Worker Http";
        OnPremWorker: Codeunit "NPR Spfy Webhook Worker";
        ProductionWorker: Codeunit "NPR Spfy Webhook Worker";
        SandboxWorker: Codeunit "NPR Spfy Webhook Worker";
        PreliveAppId: Guid;
        ProductionAppId: Guid;
    begin
        // [SCENARIO] An environment registers the Entra app that its own service signs in with: "Shopify Webhooks" in a production environment,
        // "Shopify Webhooks Prelive" in a sandbox and on a Business Central server. Mixed up, a production environment would register an app that the
        // production service does not sign in with, or the prelive service would get into a production environment.
        Evaluate(ProductionAppId, _FunctionAppIdLbl);
        Evaluate(PreliveAppId, _SandboxAppIdLbl);

        // [THEN] A production environment registers the app of the production service
        ProductionService.SetProductionService();
        ProductionWorker.SetHttp(ProductionService);
        ProductionWorker.SetOnPrem(false);
        _Assert.AreEqual(ProductionAppId, ProductionWorker.HandlerAppClientId(), 'A production environment must register the app that the production service signs in with.');
        _Assert.AreEqual('Shopify Webhooks', ProductionWorker.HandlerAppDisplayName(), 'A production environment must list the app under the name of the production one.');

        // [THEN] A sandbox registers the app of the prelive service
        SandboxWorker.SetHttp(SandboxService);
        SandboxWorker.SetOnPrem(false);
        _Assert.AreEqual(PreliveAppId, SandboxWorker.HandlerAppClientId(), 'A sandbox must register the app that the prelive service signs in with.');
        _Assert.AreEqual('Shopify Webhooks Prelive', SandboxWorker.HandlerAppDisplayName(), 'A sandbox must list the app under the name of the prelive one.');

        // [THEN] So does a Business Central server
        OnPremWorker.SetHttp(OnPremService);
        OnPremWorker.SetOnPrem(true);
        _Assert.AreEqual(PreliveAppId, OnPremWorker.HandlerAppClientId(), 'A Business Central server must never register the app of the production service.');
        _Assert.AreEqual('Shopify Webhooks Prelive', OnPremWorker.HandlerAppDisplayName(), 'A Business Central server must list the app under the name of the prelive one.');
    end;

    [Test]
    procedure Enable_InASandboxWhoseAppsTheUserCannotRead_RegistersNothingAndSaysWhy()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ErrorText: Text;
    begin
        // [SCENARIO] A user of a sandbox who has no permission to read the registered Entra apps cannot tell whether the service or the Azure Function can sign in there.
        // A webhook that such a user turns on gets no address, not even one of the function, and the user is told which permission is missing.
        Initialize();

        // [GIVEN] A sandbox in which both apps are registered and the key of the function can be read: the function would give an address
        RegisterAppOfTheSandboxService();
        RegisterAppOfTheAzureFunction();
        GiveFunctionKey();
        MockClient.AddResponse('webhookSubscriptions', LastPage(''));
        MockClient.AddResponse('webhookSubscriptionCreate', RefusedCreateResponse());
        InitSandboxWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);

        // [GIVEN] A user who cannot read the registered apps
        WebhookWorker.SetCanReadApps(false);

        // [THEN] Such a user sees neither a sandbox that uses the service nor one that waits for its app
        _Assert.IsFalse(WebhookWorker.IsAvailable(), 'Without the apps it cannot be told that the service is in use.');
        _Assert.IsFalse(WebhookWorker.WaitsForHandlerApp(), 'Without the apps it cannot be told that the app of the service is missing.');
        _Assert.IsTrue(WebhookWorker.CannotTellRegisteredApps(), 'The sandbox must say that the apps cannot be read.');

        // [WHEN] The user turns the products/update webhook on
        asserterror SpfyWebhookMgt.ToggleWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", true);
        ErrorText := GetLastErrorText();
        TakeFunctionKeyAway();
        UnregisterAppOfTheSandboxService();
        UnregisterAppOfTheAzureFunction();

        // [THEN] It fails with the reason, and neither the service nor Shopify received a request: no address of the Azure Function was registered
        _Assert.IsTrue(ErrorText.Contains('no permission to read the table'), 'The error must name the missing permission. Error: ' + ErrorText);
        _Assert.AreEqual(0, MockService.RequestCount(), 'The service must not be asked.');
        _Assert.AreEqual(0, MockClient.RequestCount(), 'Nothing may be read, removed or registered at Shopify by a user who cannot tell what delivers.');

        // [THEN] A user who can read the apps is not held up
        WebhookWorker.SetCanReadApps(true);
        _Assert.IsFalse(WebhookWorker.CannotTellRegisteredApps(), 'A user who can read the apps must not be held up.');
    end;

    [Test]
    procedure SignatureCheck_TurnedOffWhileTheServiceCannotTellWhatIsChecked_MovesTheSubscriptions()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] While the service cannot find out which Shopify apps it holds a client secret of, it refuses every notification to an address with the check.
        // Turning the check off is the way out, so that must work then: the service still tells where the address with the check delivers to,
        // only without saying whether it is checked, and that is all the move needs.
        Initialize();

        // [GIVEN] A store in a production environment with the check on, whose subscription 1001 delivers to the address with the check
        CreateStoreOfShop(_StoreCodeLbl, 'npr-test.myshopify.com', true, CurrentDateTime());
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl));
        MockService.SetProductionService();
        MockService.AddDestination(MockService.CheckedWebhookUrl(_ShopifyClientIdLbl), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl))));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [GIVEN] The service cannot tell what is checked
        MockService.SetCannotTellWhatIsChecked();

        // [WHEN] The check is turned off for the store
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := false;
        SpfyWebhookMgt.ApplySignatureCheck(SpfyStore);

        // [THEN] The service was asked where the address delivers to, and the subscription got the address without the check in place
        _Assert.IsTrue(MockService.CountDescribeRequests() > 0, 'The service must be asked where the subscription delivers to.');
        _Assert.IsTrue(MockClient.GetRequestContaining('webhookSubscriptionUpdate', 'WebhookSubscription/1001').Contains('token=SEALED-THIS-COMPANY'), 'The subscription must get the address without the check.');
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The record must hold the address Shopify now delivers to.');
        _Assert.AreEqual('', SpfyWebhookSubscription."Service Address Error", 'Nothing must be left waiting.');

        // [THEN] The setting is off, and nothing is refused for the store any more
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsFalse(SpfyStore."Check Webhook Signatures", 'The setting must be saved.');
        _Assert.AreEqual(0DT, SpfyStore."Signatures Enforced From", 'A store without the check must refuse nothing.');
    end;

    [Test]
    procedure Disable_WhileTheServiceCannotTellWhatIsChecked_RemovesTheSubscription()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] A webhook can also be turned off while the service cannot find out which Shopify apps it holds a client secret of:
        // the service still tells where the address with the check delivers to, so the subscription is known to be this company's and is removed.
        Initialize();

        // [GIVEN] A subscription of this company that delivers to the address with the check, and a service that cannot tell what is checked
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl));
        MockService.SetProductionService();
        MockService.AddDestination(MockService.CheckedWebhookUrl(_ShopifyClientIdLbl), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        MockService.SetCannotTellWhatIsChecked();
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl))));
        MockClient.AddResponse('webhookSubscriptionDelete', DeleteResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The webhook is turned off
        SpfyWebhookMgt.DisableWebhook(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update");

        // [THEN] It does not fail: the subscription was deleted in Shopify, and the record is gone
        _Assert.AreNotEqual('', MockClient.GetRequestContaining('webhookSubscriptionDelete', 'WebhookSubscription/1001'), 'The subscription of this company must be deleted in Shopify.');
        SpfyWebhookSubscription.SetRange("Store Code", _StoreCodeLbl);
        _Assert.RecordIsEmpty(SpfyWebhookSubscription);
    end;

    [Test]
    procedure AppRegistration_WithAStoreThatIsNotInUse_SaysThatItWasLeftAlone()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ErrorText: Text;
        ResultText: Text;
        StoresLeftAlone: Integer;
    begin
        // [SCENARIO] The step after the app registration leaves the subscriptions of a store alone that the Shopify integration is not enabled for, as the job does.
        // That is no failure, but the user must not be told that everything delivers through the service.
        Initialize();

        // [GIVEN] An enabled store and a store that is not enabled, each with a recorded subscription on the Azure Function
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        LibrarySpfyVoucher.CreateShopifyStore(_SecondStoreCodeLbl);
        SpfyStore.Get(_SecondStoreCodeLbl);
        SpfyStore.Enabled := false;
        SpfyStore.Modify();
        AddRecordedSubscription(_StoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        AddRecordedSubscription(_SecondStoreCodeLbl, Enum::"NPR Spfy Webhook Topic"::"products/update", '2002', ThisCompanyFunctionUrl());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [WHEN] The step after the registration runs
        ResultText := SpfyIntegrationMgt.MoveWebhookSubscriptionsAfterAppRegistration(SpfyWHServiceMover);

        // [THEN] The enabled store was moved, and the other one is where it was
        FindRecordedSubscription(SpfyWebhookSubscription, _StoreCodeLbl, '1001');
        _Assert.AreEqual(MockService.WebhookUrl(), SpfyWebhookSubscription.Address, 'The store in use must be moved.');
        FindRecordedSubscription(SpfyWebhookSubscription, _SecondStoreCodeLbl, '2002');
        _Assert.AreEqual(ThisCompanyFunctionUrl(), SpfyWebhookSubscription.Address, 'The store that is not in use must be left alone.');
        _Assert.AreEqual(1, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'Only the store in use may be changed in Shopify.');

        // [THEN] The user is told about the store that was left alone, and not that everything delivers through the service
        _Assert.IsTrue(ResultText.Contains('1 store(s) were left as they are'), 'The user must be told that a store was left alone. Text: ' + ResultText);
        _Assert.IsTrue(ResultText.Contains('where the Shopify integration is enabled for the store'), 'The user must be told which subscriptions deliver through the service. Text: ' + ResultText);
        _Assert.IsFalse(ResultText.Contains('not every webhook subscription'), 'A store that was left alone is not a failed move. Text: ' + ResultText);

        // [WHEN] All stores are moved again
        _Assert.IsTrue(SpfyWHServiceMover.MoveAllStores(ErrorText, StoresLeftAlone), 'Leaving a store alone is no failure. Error: ' + ErrorText);

        // [THEN] The store that is not in use still counts as left alone, until its subscription is on the service
        _Assert.AreEqual(1, StoresLeftAlone, 'The store that is not in use must be counted.');
        FindRecordedSubscription(SpfyWebhookSubscription, _SecondStoreCodeLbl, '2002');
        SpfyWebhookSubscription.Address := CopyStr(MockService.WebhookUrl(), 1, MaxStrLen(SpfyWebhookSubscription.Address));
        SpfyWebhookSubscription.Modify();
        _Assert.IsTrue(SpfyWHServiceMover.MoveAllStores(ErrorText, StoresLeftAlone), 'Leaving a store alone is no failure. Error: ' + ErrorText);
        _Assert.AreEqual(0, StoresLeftAlone, 'A store whose subscriptions are on the service has nothing that was left alone.');

        SpfyStore.Get(_SecondStoreCodeLbl);
        SpfyStore.Enabled := true;
        SpfyStore.Modify();
        ForgetRecordedSubscriptions();
    end;

    [Test]
    procedure StoreThatIsNotInUse_IsNotPromisedATryEveryHour()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        Told: Text;
    begin
        // [SCENARIO] The job that tries a failed change again every hour leaves a store alone that the Shopify integration is not enabled for.
        // So what the user is told about such a store promises a try after the integration is enabled, and no try every hour.
        Initialize();

        // [GIVEN] A store whose last move failed
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime();
        SpfyWebhookSubscription."Service Address Error" := 'Address is not allowed.';
        SpfyWebhookSubscription.Modify();
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [THEN] While the store is in use, the user is told that the change is tried again every hour, on the page of the subscriptions and after a change of the signature check
        Told := SpfyWHServiceMover.NotMovedText(_StoreCodeLbl);
        _Assert.IsTrue(Told.Contains('tried again every hour') and Told.Contains('Address is not allowed.'), 'A store in use is tried again every hour. Text: ' + Told);
        Told := SpfyWebhookMgt.SignatureCheckNotAppliedText(_StoreCodeLbl, 'Address is not allowed.');
        _Assert.IsTrue(Told.Contains('tried again every hour') and Told.Contains('Address is not allowed.'), 'A store in use is tried again every hour. Text: ' + Told);

        // [WHEN] The store is not enabled
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore.Enabled := false;
        SpfyStore.Modify();

        // [THEN] The user is told that the change waits for the integration, with the reason, and is promised no try every hour
        Told := SpfyWHServiceMover.NotMovedText(_StoreCodeLbl);
        _Assert.IsFalse(Told.Contains('every hour'), 'A store that is not in use is not tried every hour. Text: ' + Told);
        _Assert.IsTrue(Told.Contains('after the Shopify integration is enabled for the store') and Told.Contains('Address is not allowed.'), 'The user must be told what the change waits for, and why it failed. Text: ' + Told);
        Told := SpfyWebhookMgt.SignatureCheckNotAppliedText(_StoreCodeLbl, 'Address is not allowed.');
        _Assert.IsFalse(Told.Contains('every hour'), 'A store that is not in use is not tried every hour. Text: ' + Told);
        _Assert.IsTrue(Told.Contains('after the Shopify integration is enabled for the store') and Told.Contains('Address is not allowed.'), 'The user must be told what the change waits for, and why it failed. Text: ' + Told);

        // [THEN] The job does leave the store alone
        SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime() - 2 * 60 * 60 * 1000;
        SpfyWebhookSubscription.Modify();
        SpfyWHServiceMover.MoveDueSubscriptions();
        _Assert.AreEqual(0, MockService.RequestCount(), 'The job must not ask the service for a store that is not in use.');

        // [THEN] A store whose last move did not fail has nothing to tell
        SpfyWebhookSubscription."Service Address Error" := '';
        SpfyWebhookSubscription.Modify();
        _Assert.AreEqual('', SpfyWHServiceMover.NotMovedText(_StoreCodeLbl), 'Without a failed move there is nothing to tell.');

        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore.Enabled := true;
        SpfyStore.Modify();
    end;

    [Test]
    procedure MoveToService_WhenShopifyHoldsNothingForThisCompany_DoesNotSayThatAllIsOnTheService()
    var
        FirstClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SecondClient: Codeunit "NPR Spfy Mock GraphQL Client";
        ThirdClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        FirstCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        SecondCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        ThirdCheck: Codeunit "NPR Spfy Webhook Subscr. Check";
        Told: Text;
    begin
        // [SCENARIO] The action "Move to Webhook Service" tells what it found. When Shopify holds no subscription of the store that delivers to this company,
        // it does not say that all subscriptions deliver through the service: the page may show records of this company that are missing in Shopify.
        Initialize();

        // [GIVEN] This company has a record of 1001, which Shopify no longer holds. Shopify only holds a subscription of another environment
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        FirstClient.AddResponse('webhookSubscriptions', LastPage(Node('3003', 'PRODUCTS_UPDATE', OtherEnvironmentFunctionUrl())));
        InitCheck(FirstCheck, FirstClient, MockService);

        // [WHEN] The action runs
        Told := FirstCheck.MoveToService(_StoreCodeLbl);

        // [THEN] It says that Shopify holds nothing to move, and what to do about a record that is missing in Shopify
        _Assert.IsTrue(Told.Contains('Shopify holds no subscription of this store that delivers to this company'), 'The user must be told that Shopify holds nothing for this company. Text: ' + Told);
        _Assert.IsTrue(Told.Contains('Missing in Shopify'), 'The user must be told what to do about a record that is missing in Shopify. Text: ' + Told);
        _Assert.IsFalse(Told.Contains('already deliver through'), 'Nothing delivers, so nothing must be said to deliver through the service. Text: ' + Told);
        _Assert.AreEqual(0, FirstClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'The subscription of the other environment must not be touched.');

        // [WHEN] Shopify holds 1001 on the service already
        SecondClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.WebhookUrl())));
        InitCheck(SecondCheck, SecondClient, MockService);
        Told := SecondCheck.MoveToService(_StoreCodeLbl);

        // [THEN] The action says that everything Shopify holds for this company delivers through the service
        _Assert.IsTrue(Told.Contains('All subscriptions that Shopify holds for this company already deliver through'), 'With everything on the service the user must be told so. Text: ' + Told);

        // [WHEN] Shopify holds 1001 on the Azure Function
        ThirdClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        ThirdClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitCheck(ThirdCheck, ThirdClient, MockService);
        Told := ThirdCheck.MoveToService(_StoreCodeLbl);

        // [THEN] The action says how many were moved
        _Assert.IsTrue(Told.Contains('1 subscription(s) were moved'), 'The user must be told how many subscriptions were moved. Text: ' + Told);
    end;

    [Test]
    procedure SignatureCheck_WhileASubscriptionWaitsForItsAddress_RefusesNothingYet()
    var
        SpfyStore: Record "NPR Spfy Store";
        FirstClient: Codeunit "NPR Spfy Mock GraphQL Client";
        LastClient: Codeunit "NPR Spfy Mock GraphQL Client";
        NextClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        FirstMgt: Codeunit "NPR Spfy Webhook Mgt.";
        LastMgt: Codeunit "NPR Spfy Webhook Mgt.";
        NextMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        EnforcedFrom: DateTime;
        StartedAt: DateTime;
        MovedCount: Integer;
        OneHour: Duration;
    begin
        // [SCENARIO] An address without the check stays valid after a store got the check, and the Azure Function checks nothing. So Business Central refuses
        // what the service did not verify, for a store with the check on. It only starts once every subscription of the store has the address with the check,
        // and a day later than that, so that notifications which Shopify still sends to the earlier address are not lost.
        Initialize();
        OneHour := 60 * 60 * 1000;
        StartedAt := CurrentDateTime();

        // [GIVEN] A store in a production environment with the check on. Shopify holds two subscriptions of it for this company, and refuses to change 2002
        CreateStoreOfShop(_StoreCodeLbl, 'npr-test.myshopify.com', true, 0DT);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.WebhookUrl());
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"customers/update", '2002', MockService.WebhookUrl());
        MockService.SetProductionService();
        MockService.AddAppWithSecret(_ShopifyClientIdLbl);
        MockService.AddDestination(MockService.WebhookUrl(), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        FirstClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        FirstClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', MockService.WebhookUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', MockService.WebhookUrl())));
        FirstClient.AddResponse('webhookSubscriptionUpdate', 'WebhookSubscription/2002', '{"data":{"webhookSubscriptionUpdate":{"webhookSubscription":null,"userErrors":[{"field":["webhookSubscription","uri"],"message":"Address is not allowed."}]}}}');
        FirstClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(FirstMgt, FirstClient, MockService);

        // [WHEN] The subscriptions of the store are moved to the address with the check
        _Assert.IsFalse(FirstMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it is not complete.');

        // [THEN] One was changed, and nothing is refused yet: 2002 still delivers unchecked, and its notifications must arrive
        _Assert.AreEqual(1, MovedCount, 'The subscription that Shopify lets change must get the address with the check.');
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.AreEqual(0DT, SpfyStore."Signatures Enforced From", 'Nothing may be refused while a subscription of the store still waits for the address with the check.');

        // [WHEN] A later move gets 2002 to the address with the check as well
        NextClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        NextClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl)) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', MockService.WebhookUrl())));
        NextClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(NextMgt, NextClient, MockService);
        _Assert.IsTrue(NextMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The next try must succeed. Error: ' + ErrorText);

        // [THEN] The store notes from when it refuses what was not verified: a day from now
        SpfyStore.Get(_StoreCodeLbl);
        EnforcedFrom := SpfyStore."Signatures Enforced From";
        _Assert.IsTrue(EnforcedFrom >= StartedAt + 24 * OneHour, 'The refusal must leave a day for what Shopify still sends to the earlier address. Time: ' + Format(EnforcedFrom));
        _Assert.IsTrue(EnforcedFrom <= CurrentDateTime() + 24 * OneHour, 'The refusal must start a day after the last subscription was changed. Time: ' + Format(EnforcedFrom));

        // [WHEN] The store is moved once more, with nothing left to change
        SpfyStore."Signatures Enforced From" := EnforcedFrom - OneHour;
        SpfyStore.Modify();
        LastClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        LastClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl)) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl))));
        InitMgt(LastMgt, LastClient, MockService);
        _Assert.IsTrue(LastMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'There is nothing left to move. Error: ' + ErrorText);

        // [THEN] The time that was noted stays: the day does not start again with every move
        _Assert.AreEqual(0, MovedCount, 'Nothing was left to change.');
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.AreEqual(EnforcedFrom - OneHour, SpfyStore."Signatures Enforced From", 'A later move must not start the day again.');

        ResetSignatureCheck(_StoreCodeLbl);
    end;

    [Test]
    procedure SignatureCheck_ForAStoreWithoutTheCheck_AMoveNotesNothing()
    var
        SpfyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        ErrorText: Text;
        MovedCount: Integer;
    begin
        // [SCENARIO] A store without the signature check refuses nothing, however complete its move to the service is.
        Initialize();

        // [GIVEN] A store in a production environment without the check, with a subscription on the Azure Function
        CreateStoreOfShop(_StoreCodeLbl, 'npr-test.myshopify.com', false, 0DT);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        MockService.SetProductionService();
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', ThisCompanyFunctionUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The store is moved to the service
        _Assert.IsTrue(SpfyWebhookMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must succeed. Error: ' + ErrorText);

        // [THEN] The store notes nothing
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.AreEqual(0DT, SpfyStore."Signatures Enforced From", 'A store without the check must refuse nothing.');
    end;

    [Test]
    procedure SignatureCheck_AgainstAServiceThatMarksNothingAsVerified_StaysOff()
    var
        SpfyStore: Record "NPR Spfy Store";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // [SCENARIO] With the check on, Business Central refuses what the service did not mark as verified. A service that marks nothing would lose
        // every notification of the store that way, so the check cannot be turned on against it, and Shopify never gets an address with the check from it.
        Initialize();

        // [GIVEN] A store in a production environment, and a service that holds the client secret of its Shopify app but does not mark what it verified
        CreateStoreOfShop(_StoreCodeLbl, 'npr-test.myshopify.com', false, 0DT);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.WebhookUrl());
        MockService.SetProductionService();
        MockService.AddAppWithSecret(_ShopifyClientIdLbl);
        MockService.SetMarksNothingAsVerified();
        MockClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        MockClient.AddResponse('webhookSubscriptions', LastPage(Node('1001', 'PRODUCTS_UPDATE', MockService.WebhookUrl())));
        MockClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(SpfyWebhookMgt, MockClient, MockService);

        // [WHEN] The check is turned on for the store
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        asserterror SpfyWebhookMgt.ApplySignatureCheck(SpfyStore);

        // [THEN] It fails with the reason, the setting stays off, and no subscription was changed
        _Assert.ExpectedError('does not tell Business Central which notifications it verified');
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsFalse(SpfyStore."Check Webhook Signatures", 'The setting must stay off.');
        _Assert.AreEqual(0, MockClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'No subscription may get an address whose notifications Business Central would refuse.');
    end;

    [Test]
    procedure Notification_ThatWasNotVerified_ForAStoreThatTakesVerifiedOnly_IsRefusedAndNotStored()
    var
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ErrorText: Text;
        StoredBefore: Integer;
    begin
        // [SCENARIO] For a store that takes verified notifications only, a notification that the service did not mark as verified is refused and not stored:
        // one that arrives through the Azure Function, which sends no mark, and one that the service passed on unchecked. A verified one is stored.
        Initialize();
        StoredBefore := SpfyWebhookNotification.Count();

        // [GIVEN] A production environment with a store that has the check on and refuses what was not verified since a minute ago
        CreateStoreOfShop(_StoreCodeLbl, 'npr-wh-checked.myshopify.com', true, CurrentDateTime() - 60 * 1000);
        Commit();
        InitProductionWorker(WebhookWorker, MockService);

        // [WHEN] A notification for the store arrives without a mark, as the Azure Function passes it on
        asserterror Deliver(WebhookWorker, _FirstWebhookIdLbl, 'npr-wh-checked.myshopify.com', '');
        ErrorText := GetLastErrorText();

        // [THEN] It is refused with the reason and the store
        _Assert.IsTrue(ErrorText.Contains('only takes notifications whose signature the Shopify webhook service verified'), 'The error must give the reason. Error: ' + ErrorText);
        _Assert.IsTrue(ErrorText.Contains(_StoreCodeLbl), 'The error must name the store. Error: ' + ErrorText);

        // [WHEN] One arrives that the service marked as not verified, as it does for an address without the check
        asserterror Deliver(WebhookWorker, _FirstWebhookIdLbl, 'npr-wh-checked.myshopify.com', 'false');

        // [THEN] It is refused as well, and nothing was stored for either of the two
        _Assert.ExpectedError('only takes notifications whose signature the Shopify webhook service verified');
        _Assert.AreEqual(StoredBefore, SpfyWebhookNotification.Count(), 'Nothing may be stored for a notification that was refused.');

        // [WHEN] A sender puts the mark where a sender can put something: among the headers, and into the content
        asserterror Deliver(WebhookWorker, _FirstWebhookIdLbl, 'npr-wh-checked.myshopify.com', 'forged');

        // [THEN] That is refused too
        _Assert.ExpectedError('only takes notifications whose signature the Shopify webhook service verified');
        _Assert.AreEqual(StoredBefore, SpfyWebhookNotification.Count(), 'Nothing may be stored for a notification with a mark of its sender.');

        // [WHEN] One arrives that the service marked as verified
        Deliver(WebhookWorker, _FirstWebhookIdLbl, 'npr-wh-checked.myshopify.com', 'true');

        // [THEN] It is stored
        _Assert.AreEqual(StoredBefore + 1, SpfyWebhookNotification.Count(), 'A verified notification must be stored.');

        // [WHEN] A test notification arrives, which Business Central sends to itself and cannot sign
        Deliver(WebhookWorker, _SecondWebhookIdLbl, 'npr-wh-checked.myshopify.com', 'test');

        // [THEN] It is not refused, and nothing is stored for it
        _Assert.AreEqual(StoredBefore + 1, SpfyWebhookNotification.Count(), 'A test notification must arrive, and nothing is stored for it.');

        ResetSignatureCheck(_StoreCodeLbl);
        Commit();
    end;

    [Test]
    procedure Notification_ThatWasNotVerified_IsStoredWhereNothingIsRefused()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
        ProductionService: Codeunit "NPR Spfy Mock WH Worker Http";
        SandboxService: Codeunit "NPR Spfy Mock WH Worker Http";
        OnPremWorker: Codeunit "NPR Spfy Webhook Worker";
        ProductionWorker: Codeunit "NPR Spfy Webhook Worker";
        SandboxWorker: Codeunit "NPR Spfy Webhook Worker";
        OneHour: Duration;
        StoredBefore: Integer;
    begin
        // [SCENARIO] Unverified notifications are the rule: every store without the check gets nothing else. They are only refused for a store with the check on,
        // from the time that the store noted, in a production environment. Everywhere else they are stored as they always were.
        Initialize();
        OneHour := 60 * 60 * 1000;
        StoredBefore := SpfyWebhookNotification.Count();
        InitProductionWorker(ProductionWorker, ProductionService);

        // [GIVEN] A store with the check on whose subscriptions do not all have the address with the check yet
        CreateStoreOfShop(_StoreCodeLbl, 'npr-wh-checked.myshopify.com', true, 0DT);

        // [THEN] An unverified notification for it is stored
        Deliver(ProductionWorker, Format(CreateGuid()), 'npr-wh-checked.myshopify.com', '');
        _Assert.AreEqual(StoredBefore + 1, SpfyWebhookNotification.Count(), 'Nothing may be refused while a subscription of the store still delivers unchecked.');

        // [WHEN] All of its subscriptions got the address with the check an hour ago, so the day of grace still runs
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Signatures Enforced From" := CurrentDateTime() + 23 * OneHour;
        SpfyStore.Modify();

        // [THEN] An unverified notification for it is still stored
        Deliver(ProductionWorker, Format(CreateGuid()), 'npr-wh-checked.myshopify.com', 'false');
        _Assert.AreEqual(StoredBefore + 2, SpfyWebhookNotification.Count(), 'Nothing may be refused before the time that the store noted.');

        // [WHEN] The time has come
        SpfyStore."Signatures Enforced From" := CurrentDateTime() - OneHour;
        SpfyStore.Modify();

        // [THEN] A sandbox still stores an unverified notification for the store: a sandbox that was copied from production has the store as it was there
        SandboxWorker.SetHttp(SandboxService);
        SandboxWorker.SetOnPrem(false);
        Deliver(SandboxWorker, Format(CreateGuid()), 'npr-wh-checked.myshopify.com', '');
        _Assert.AreEqual(StoredBefore + 3, SpfyWebhookNotification.Count(), 'A sandbox must refuse nothing.');

        // [THEN] So does a Business Central server
        OnPremWorker.SetHttp(SandboxService);
        OnPremWorker.SetOnPrem(true);
        Deliver(OnPremWorker, Format(CreateGuid()), 'npr-wh-checked.myshopify.com', '');
        _Assert.AreEqual(StoredBefore + 4, SpfyWebhookNotification.Count(), 'A Business Central server must refuse nothing.');

        // [THEN] The production environment stores an unverified notification for another store, which has no check
        CreateStoreOfShop(_SecondStoreCodeLbl, 'npr-wh-plain.myshopify.com', false, CurrentDateTime() - OneHour);
        Deliver(ProductionWorker, Format(CreateGuid()), 'npr-wh-plain.myshopify.com', '');
        _Assert.AreEqual(StoredBefore + 5, SpfyWebhookNotification.Count(), 'A store without the check must take unverified notifications, whatever time it has noted.');

        // [THEN] And one for a shop that no store of this company is connected with, and one that names no shop: they are processed for no store
        Deliver(ProductionWorker, Format(CreateGuid()), 'npr-wh-unknown.myshopify.com', '');
        Deliver(ProductionWorker, Format(CreateGuid()), '', '');
        _Assert.AreEqual(StoredBefore + 7, SpfyWebhookNotification.Count(), 'A notification that names no store of this company must be stored as before.');

        // [WHEN] The store with the check is not enabled, so that no notification is processed for it
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore.Enabled := false;
        SpfyStore.Modify();

        // [THEN] An unverified notification for its shop is stored as before
        Deliver(ProductionWorker, Format(CreateGuid()), 'npr-wh-checked.myshopify.com', '');
        _Assert.AreEqual(StoredBefore + 8, SpfyWebhookNotification.Count(), 'A store that is not enabled is not the store of any notification.');

        // [WHEN] The check is turned off for the store, in a place where the setting changes nothing else
        SpfyStore.Enabled := true;
        SpfyStore."Check Webhook Signatures" := false;
        TurnOffThroughTheSetting(SpfyStore);

        // [THEN] The store has nothing noted any more
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.AreEqual(0DT, SpfyStore."Signatures Enforced From", 'Turning the check off must stop the refusal.');

        ResetSignatureCheck(_SecondStoreCodeLbl);
    end;

    [Test]
    procedure Mover_StoreWithTheCheckOnThatNotedNoTime_IsMovedUntilItRefuses()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        FirstClient: Codeunit "NPR Spfy Mock GraphQL Client";
        JobClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        FirstMgt: Codeunit "NPR Spfy Webhook Mgt.";
        JobMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        ErrorText: Text;
        StartedAt: DateTime;
        MovedCount: Integer;
        OneHour: Duration;
    begin
        // [SCENARIO] A store with the check on refuses what was not verified from a time that only a move notes, once every subscription of the store has the address with the check.
        // A subscription can get that address without a move: its move failed, and the user then turned its webhook off and on again, as the page suggests.
        // No record of the store waits for another try then. The job moves such a store all the same, so that the check does not stay on with nothing refused.
        Initialize();
        OneHour := 60 * 60 * 1000;
        StartedAt := CurrentDateTime();

        // [GIVEN] A store in a production environment with the check on, whose move left 2002 behind: Shopify refused to change it
        CreateStoreOfShop(_StoreCodeLbl, 'npr-test.myshopify.com', true, 0DT);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.WebhookUrl());
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"customers/update", '2002', MockService.WebhookUrl());
        MockService.SetProductionService();
        MockService.AddAppWithSecret(_ShopifyClientIdLbl);
        MockService.AddDestination(MockService.WebhookUrl(), _TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        FirstClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        FirstClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', MockService.WebhookUrl()) + ',' +
            Node('2002', 'CUSTOMERS_UPDATE', MockService.WebhookUrl())));
        FirstClient.AddResponse('webhookSubscriptionUpdate', 'WebhookSubscription/2002', '{"data":{"webhookSubscriptionUpdate":{"webhookSubscription":null,"userErrors":[{"field":["webhookSubscription","uri"],"message":"Address is not allowed."}]}}}');
        FirstClient.AddResponse('webhookSubscriptionUpdate', UpdateResponse());
        InitMgt(FirstMgt, FirstClient, MockService);
        _Assert.IsFalse(FirstMgt.MoveSubscriptionsToService(_StoreCodeLbl, MovedCount, ErrorText), 'The move must report that it is not complete.');
        InitMover(SpfyWHServiceMover, JobMgt, WebhookWorker, JobClient, MockService);
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A store whose move failed a moment ago must wait for the next try.');

        // [WHEN] The user turns the customer webhook off and on: the subscription that could not be changed is gone, and the new one was registered with the address with the check
        FindRecordedSubscription(SpfyWebhookSubscription, '2002');
        SpfyWebhookSubscription.Delete();
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"customers/update", '3003', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl));

        // [THEN] No record of the store waits for a try and the store has noted no time, but the job tries the store
        SpfyWebhookSubscription.Reset();
        SpfyWebhookSubscription.SetRange("Store Code", _StoreCodeLbl);
        SpfyWebhookSubscription.SetFilter("Service Address Error", '<>%1', '');
        _Assert.IsTrue(SpfyWebhookSubscription.IsEmpty(), 'No record of the store may hold the reason of a failed try any more.');
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.AreEqual(0DT, SpfyStore."Signatures Enforced From", 'Turning a webhook on notes no time.');
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A store with the check on that has noted no time must be tried by the job.');

        // [WHEN] The job runs
        JobClient.AddResponse('currentAppInstallation', AppInstallationResponse());
        JobClient.AddResponse('webhookSubscriptions', LastPage(
            Node('1001', 'PRODUCTS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl)) + ',' +
            Node('3003', 'CUSTOMERS_UPDATE', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl))));
        SpfyWHServiceMover.MoveDueSubscriptions();

        // [THEN] The store notes from when it refuses what was not verified: a day from now. Nothing was left to change in Shopify
        SpfyStore.Get(_StoreCodeLbl);
        _Assert.IsTrue(SpfyStore."Signatures Enforced From" >= StartedAt + 24 * OneHour, 'The job must make the store note from when it refuses. Time: ' + Format(SpfyStore."Signatures Enforced From"));
        _Assert.IsTrue(SpfyStore."Signatures Enforced From" <= CurrentDateTime() + 24 * OneHour, 'The refusal must start a day after the job found every subscription in place. Time: ' + Format(SpfyStore."Signatures Enforced From"));
        _Assert.AreEqual(0, JobClient.CountRequestsContaining('webhookSubscriptionUpdate'), 'Nothing was left to change in Shopify.');

        // [THEN] The job leaves the store alone from then on, however long ago it looked at the records
        SpfyWebhookSubscription.Reset();
        SpfyWebhookSubscription.SetRange("Store Code", _StoreCodeLbl);
        SpfyWebhookSubscription.ModifyAll("Service Address Checked At", CurrentDateTime() - 2 * OneHour);
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A store that has noted the time must not be tried again.');

        ResetSignatureCheck(_StoreCodeLbl);
        ForgetRecordedSubscriptions();
        Commit();
    end;

    [Test]
    procedure Mover_StoreThatWaitsToRefuse_IsTriedOnceAnHourAndOnlyWhereTheCheckIsOffered()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SandboxClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SandboxService: Codeunit "NPR Spfy Mock WH Worker Http";
        SandboxMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SandboxMover: Codeunit "NPR Spfy WH Service Mover";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        SandboxWorker: Codeunit "NPR Spfy Webhook Worker";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        OneHour: Duration;
    begin
        // [SCENARIO] The job tries a store with the check on that has noted no time like a store whose last try failed: not again within the hour.
        // It does so only where the check is offered and on, and only until the time is noted.
        Initialize();
        OneHour := 60 * 60 * 1000;

        // [GIVEN] A store in a production environment with the check on and no time noted. Its subscription has the address with the check, and no try failed
        CreateStoreOfShop(_StoreCodeLbl, 'npr-test.myshopify.com', true, 0DT);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', MockService.CheckedWebhookUrl(_ShopifyClientIdLbl));
        MockService.SetProductionService();
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);

        // [THEN] The store is due
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A store with the check on that has noted no time must be due.');

        // [WHEN] The record was looked at a moment ago, and nothing is noted on it
        FindRecordedSubscription(SpfyWebhookSubscription, '1001');
        SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime();
        SpfyWebhookSubscription.Modify();

        // [THEN] The store waits
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'The store must not be tried again right away, whatever the last try left on its records.');

        // [WHEN] Two hours have passed since
        SpfyWebhookSubscription."Service Address Checked At" := CurrentDateTime() - 2 * OneHour;
        SpfyWebhookSubscription.Modify();

        // [THEN] The store is due again
        _Assert.IsTrue(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'The store must be tried again later, until it has noted the time.');

        // [THEN] In a sandbox the store is not due: the check is not offered there, whatever a store says that was copied from a production environment
        InitMover(SandboxMover, SandboxMgt, SandboxWorker, SandboxClient, SandboxService);
        _Assert.IsFalse(SandboxMover.IsDueStore(_StoreCodeLbl), 'Where the check is not offered, the setting of the store must not make the job try the store.');

        // [WHEN] The store has noted the time
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Signatures Enforced From" := CurrentDateTime() + 24 * OneHour;
        SpfyStore.Modify();

        // [THEN] The store is not due
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A store that has noted the time must not be tried.');

        // [WHEN] The check is off for the store
        SpfyStore."Check Webhook Signatures" := false;
        SpfyStore."Signatures Enforced From" := 0DT;
        SpfyStore.Modify();

        // [THEN] The store is not due
        _Assert.IsFalse(SpfyWHServiceMover.IsDueStore(_StoreCodeLbl), 'A store without the check has no time to note.');
    end;

    [Test]
    procedure Notification_ForAShopWhoseNameEndsTheNameOfAnother_IsForItsOwnStore()
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        WebhookId: Guid;
        StoredBefore: Integer;
    begin
        // [SCENARIO] The store of a notification is the one whose address has the shop of the notification as its host. The name of one shop can end the name of another:
        // a notification for "npr-wh.myshopify.com" is not for the store of "dk-npr-wh.myshopify.com". That store would refuse it when only it has the check on,
        // and Shopify removes a subscription whose notifications keep failing.
        Initialize();
        StoredBefore := SpfyWebhookNotification.Count();

        // [GIVEN] Two stores. The shop name of the one that comes first ends with the shop name of the other
        CreateStoreOfShop(_StoreCodeLbl, 'dk-npr-wh.myshopify.com', false, 0DT);
        CreateStoreOfShop(_SecondStoreCodeLbl, 'npr-wh.myshopify.com', false, 0DT);

        // [THEN] Each shop has its own store, whatever the case of the letters
        _Assert.AreEqual(_SecondStoreCodeLbl, StoreOfShop('npr-wh.myshopify.com'), 'The shop whose name ends the name of the other must have its own store.');
        _Assert.AreEqual(_StoreCodeLbl, StoreOfShop('dk-npr-wh.myshopify.com'), 'The shop with the longer name must have its own store.');
        _Assert.AreEqual(_SecondStoreCodeLbl, StoreOfShop('NPR-WH.MyShopify.com'), 'The case of the letters must not count.');

        // [THEN] A name that only ends the names of both shops has no store
        _Assert.AreEqual('', StoreOfShop('wh.myshopify.com'), 'The end of a shop name is not the shop.');

        // [WHEN] The address of the second store ends with a slash
        SpfyStore.Get(_SecondStoreCodeLbl);
        SpfyStore."Shopify Url" := 'https://npr-wh.myshopify.com/';
        SpfyStore.Modify();

        // [THEN] Its shop still has the store
        _Assert.AreEqual(_SecondStoreCodeLbl, StoreOfShop('npr-wh.myshopify.com'), 'A slash at the end of the address must not count.');

        // [WHEN] Only the first store has the check on and refuses what was not verified, in a production environment, and an unverified notification arrives for the shop of the second
        SpfyStore.Get(_StoreCodeLbl);
        SpfyStore."Check Webhook Signatures" := true;
        SpfyStore."Signatures Enforced From" := CurrentDateTime() - 60 * 1000;
        SpfyStore.Modify();
        InitProductionWorker(WebhookWorker, MockService);
        WebhookId := CreateGuid();
        Deliver(WebhookWorker, Format(WebhookId), 'npr-wh.myshopify.com', '');

        // [THEN] It is stored, and it is for the second store
        _Assert.AreEqual(StoredBefore + 1, SpfyWebhookNotification.Count(), 'A notification for a store without the check must not be refused because of another store.');
        SpfyWebhookNotification.SetRange("Webhook ID", WebhookId);
        SpfyWebhookNotification.FindFirst();
        _Assert.AreEqual(_SecondStoreCodeLbl, SpfyWebhookNotification.GetStoreCode(), 'The notification must be processed for the store of its own shop.');

        ResetSignatureCheck(_StoreCodeLbl);
    end;

    local procedure RunMoverForOneStore(var MockService: Codeunit "NPR Spfy Mock WH Worker Http"): Text
    var
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // Runs the job for one enabled store with a recorded subscription on the Azure Function, and returns what the job told the developers.
        LibrarySpfyVoucher.CreateShopifyStore(_StoreCodeLbl);
        AddRecordedSubscription(Enum::"NPR Spfy Webhook Topic"::"products/update", '1001', ThisCompanyFunctionUrl());
        InitMover(SpfyWHServiceMover, SpfyWebhookMgt, WebhookWorker, MockClient, MockService);
        SpfyWHServiceMover.MoveDueSubscriptions();
        exit(SpfyWHServiceMover.ReportedKeyProblem());
    end;

    local procedure ForgetRecordedSubscriptions()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        // A test that committed records takes them away at its end and does not leave them to Initialize(): an expected error in a later test also undoes what that test's Initialize() did.
        SpfyWebhookSubscription.SetFilter("Store Code", '%1|%2|%3', _StoreCodeLbl, _SecondStoreCodeLbl, _UnusedStoreCodeLbl);
        if not SpfyWebhookSubscription.IsEmpty() then
            SpfyWebhookSubscription.DeleteAll();
    end;

    local procedure TurnSignatureCheckOff()
    begin
        ResetSignatureCheck(_StoreCodeLbl);
    end;

    local procedure ResetSignatureCheck(StoreCode: Code[20])
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        if not SpfyStore.Get(StoreCode) then
            exit;
        if not SpfyStore."Check Webhook Signatures" and (SpfyStore."Signatures Enforced From" = 0DT) then
            exit;
        SpfyStore."Check Webhook Signatures" := false;
        SpfyStore."Signatures Enforced From" := 0DT;
        SpfyStore.Modify();
    end;

    local procedure TurnOffThroughTheSetting(var SpfyStore: Record "NPR Spfy Store")
    var
        SandboxService: Codeunit "NPR Spfy Mock WH Worker Http";
        SandboxClient: Codeunit "NPR Spfy Mock GraphQL Client";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
    begin
        // In a sandbox the setting changes nothing about the subscriptions, so nothing but the store is written.
        InitMgt(SpfyWebhookMgt, SandboxClient, SandboxService);
        SpfyWebhookMgt.ApplySignatureCheck(SpfyStore);
    end;

    local procedure CreateStoreOfShop(StoreCode: Code[20]; ShopDomain: Text; ChecksSignatures: Boolean; EnforcedFrom: DateTime)
    var
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyVoucher: Codeunit "NPR Library - Spfy Voucher";
    begin
        LibrarySpfyVoucher.CreateShopifyStore(StoreCode);
        SpfyStore.Get(StoreCode);
        SpfyStore."Shopify Url" := CopyStr('https://' + ShopDomain, 1, MaxStrLen(SpfyStore."Shopify Url"));
        SpfyStore."Check Webhook Signatures" := ChecksSignatures;
        SpfyStore."Signatures Enforced From" := EnforcedFrom;
        SpfyStore.Modify();
    end;

    local procedure StoreOfShop(ShopDomain: Text[200]): Code[20]
    var
        SpfyStore: Record "NPR Spfy Store";
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
    begin
        // The code of the store that a notification for the shop is processed for, or an empty code when there is none.
        SpfyWebhookNotification."Shop Domain" := ShopDomain;
        SpfyWebhookNotification.FilterStore(SpfyStore);
        if SpfyStore.FindFirst() then
            exit(SpfyStore.Code);
        exit('');
    end;

    local procedure InitProductionWorker(var WebhookWorker: Codeunit "NPR Spfy Webhook Worker"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http")
    begin
        MockService.SetProductionService();
        WebhookWorker.SetHttp(MockService);
        WebhookWorker.SetOnPrem(false);
    end;

    local procedure Deliver(var WebhookWorker: Codeunit "NPR Spfy Webhook Worker"; WebhookId: Text; ShopDomain: Text; Mark: Text)
    var
        SpfyWebhookNotifParser: Codeunit "NPR Spfy Webhook Notif. Parser";
        Headers: JsonObject;
        Payload: JsonObject;
        PayloadText: Text;
    begin
        // A notification the way the service passes it on: each header as a list with its one value, and the mark of the check next to the headers.
        // Mark: 'true' or 'false' as the service sets it, '' for none as from the Azure Function, 'forged' for what a sender can add, 'test' for a test notification.
        if Mark = 'test' then
            Headers.Add('X-Shopify-Topic', ListOf('npretail/connection_test'))
        else
            Headers.Add('X-Shopify-Topic', ListOf('customers/update'));
        if ShopDomain <> '' then
            Headers.Add('X-Shopify-Shop-Domain', ListOf(ShopDomain));
        Headers.Add('X-Shopify-Api-Version', ListOf('2025-10'));
        Headers.Add('X-Shopify-Event-Id', ListOf(DelChr(Format(CreateGuid()), '=', '{}')));
        Headers.Add('X-Shopify-Triggered-At', ListOf('2026-12-01T10:00:00.000Z'));
        Headers.Add('X-Shopify-Webhook-Id', ListOf(DelChr(WebhookId, '=', '{}')));
        if Mark = 'forged' then begin
            Headers.Add('SignatureVerified', ListOf('true'));
            Headers.Add('X-Shopify-Signatureverified', ListOf('true'));
        end;
        Payload.Add('HeadersDictionary', Headers);
        case Mark of
            'true':
                Payload.Add('SignatureVerified', true);
            'false', 'test', 'forged':
                Payload.Add('SignatureVerified', false);
        end;
        if Mark = 'forged' then
            Payload.Add('Content', '{"id":7001,"SignatureVerified":true}')
        else
            Payload.Add('Content', '{"id":7001}');
        Payload.WriteTo(PayloadText);
        SpfyWebhookNotifParser.SetWebhookWorker(WebhookWorker);
        SpfyWebhookNotifParser.SetWebhook(PayloadText);
        SpfyWebhookNotifParser.Run();
    end;

    local procedure ListOf(Value: Text) List: JsonArray
    begin
        List.Add(Value);
    end;

    local procedure GiveFunctionKey()
    var
        SandboxSecretInjection: Codeunit "NPR Sandbox Secret Injection";
    begin
        // A test environment cannot read the key of the Azure Function, so the address of the function can only be had where a test gives the key.
        SandboxSecretInjection.AddSecret(_FunctionKeyNameLbl, _FunctionKeyLbl);
    end;

    local procedure TakeFunctionKeyAway()
    var
        SandboxSecretInjection: Codeunit "NPR Sandbox Secret Injection";
        InjectedKey: Text;
    begin
        // Other tests count on a test environment that cannot read the key, so it is taken away again where an expected error did not undo it.
        if SandboxSecretInjection.TryGetSecret(_FunctionKeyNameLbl, InjectedKey) then
            SandboxSecretInjection.RemoveSecret(_FunctionKeyNameLbl);
    end;

    local procedure RegisterAppOfTheAzureFunction()
    begin
        RegisterApp(_FunctionAppIdLbl, 'Shopify Webhooks');
    end;

    local procedure UnregisterAppOfTheAzureFunction()
    begin
        UnregisterApp(_FunctionAppIdLbl);
    end;

    local procedure RegisterAppOfTheSandboxService()
    begin
        RegisterApp(_SandboxAppIdLbl, 'Shopify Webhooks Prelive');
    end;

    local procedure UnregisterAppOfTheSandboxService()
    begin
        UnregisterApp(_SandboxAppIdLbl);
    end;

    local procedure RegisterApp(AppId: Text; AppDescription: Text[50])
    var
        AADApplication: Record "AAD Application";
        ClientId: Guid;
    begin
        UnregisterApp(AppId);
        Evaluate(ClientId, AppId);
        AADApplication.Init();
        AADApplication."Client Id" := ClientId;
        AADApplication.Description := AppDescription;
        AADApplication.State := AADApplication.State::Enabled;
        AADApplication.Insert();
    end;

    local procedure UnregisterApp(AppId: Text)
    var
        AADApplication: Record "AAD Application";
        ClientId: Guid;
    begin
        Evaluate(ClientId, AppId);
        if AADApplication.Get(ClientId) then
            AADApplication.Delete();
    end;

    local procedure Initialize()
    var
        SpfyWebhookNotification: Record "NPR Spfy Webhook Notification";
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        WebhookId: Guid;
    begin
        // Test isolation is per codeunit, so records written by an earlier test are still there.
        SpfyWebhookSubscription.SetFilter("Store Code", '%1|%2|%3', _StoreCodeLbl, _SecondStoreCodeLbl, _UnusedStoreCodeLbl);
        if not SpfyWebhookSubscription.IsEmpty() then
            SpfyWebhookSubscription.DeleteAll();
        ResetSignatureCheck(_StoreCodeLbl);
        ResetSignatureCheck(_SecondStoreCodeLbl);
        Evaluate(WebhookId, _FirstWebhookIdLbl);
        SpfyWebhookNotification.SetRange("Webhook ID", WebhookId);
        if not SpfyWebhookNotification.IsEmpty() then
            SpfyWebhookNotification.DeleteAll();
        Evaluate(WebhookId, _SecondWebhookIdLbl);
        SpfyWebhookNotification.SetRange("Webhook ID", WebhookId);
        if not SpfyWebhookNotification.IsEmpty() then
            SpfyWebhookNotification.DeleteAll();
    end;

    local procedure RemoveListenerWebService()
    var
        TenantWebService: Record "Tenant Web Service";
    begin
        if TenantWebService.Get(TenantWebService."Object Type"::Codeunit, 'ShopifyWebhook') then
            TenantWebService.Delete();
    end;

    local procedure TurnCustomerWebhookSettingOff()
    var
        SpfyStore: Record "NPR Spfy Store";
    begin
        SpfyStore.Get(_StoreCodeLbl);
        if not SpfyStore."Auto Update Cust. from Shopify" then
            exit;
        SpfyStore."Auto Update Cust. from Shopify" := false;
        SpfyStore.Modify();
    end;

    local procedure InitMover(var SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover"; var SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt."; var WebhookWorker: Codeunit "NPR Spfy Webhook Worker"; var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http")
    begin
        InitWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
        SpfyWHServiceMover.SetWebhookMgt(SpfyWebhookMgt);
    end;

    local procedure InitWorker(var WebhookWorker: Codeunit "NPR Spfy Webhook Worker"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http")
    begin
        WebhookWorker.SetHttp(MockService);
        WebhookWorker.SetOnPrem(false);
        WebhookWorker.SetAvailable(true);
    end;

    local procedure InitSandboxWorker(var WebhookWorker: Codeunit "NPR Spfy Webhook Worker"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http")
    begin
        // Whether the service is in use is not set here: the Entra apps that are registered decide it, as they do in a sandbox.
        WebhookWorker.SetHttp(MockService);
        WebhookWorker.SetOnPrem(false);
    end;

    local procedure InitMgt(var SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt."; var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http")
    var
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        InitWorker(WebhookWorker, MockService);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
    end;

    local procedure InitOnPremMgt(var SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt."; var WebhookWorker: Codeunit "NPR Spfy Webhook Worker"; var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http"; DestinationCompanyName: Text)
    begin
        // The company is named by the test: an address that an earlier test made the service keep was made for another company, and does not count for this one.
        WebhookWorker.SetHttp(MockService);
        WebhookWorker.SetOnPrem(true);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
        SpfyWebhookMgt.SetCurrentDestination('', '', DestinationCompanyName);
    end;

    local procedure InitOnPremInstance(var SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt."; var WebhookWorker: Codeunit "NPR Spfy Webhook Worker"; var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http")
    begin
        // No company is named: the one that the tests run in counts, as it does for a user.
        WebhookWorker.SetHttp(MockService);
        WebhookWorker.SetOnPrem(true);
        SpfyWebhookMgt.SetGraphQLClient(MockClient);
        SpfyWebhookMgt.SetWebhookWorker(WebhookWorker);
    end;

    local procedure ForgetOnPremSignInOfThisCompany()
    var
        MockClient: Codeunit "NPR Spfy Mock GraphQL Client";
        MockService: Codeunit "NPR Spfy Mock WH Worker Http";
        SpfyWebhookMgt: Codeunit "NPR Spfy Webhook Mgt.";
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        // A company keeps one webhook address, and a test cannot take it away. One that was made for a company of another name does not count for this one,
        // so a sign-in for such a company leaves this company without one.
        InitOnPremMgt(SpfyWebhookMgt, WebhookWorker, MockClient, MockService, 'A Company Of Another Test');
        SpfyWebhookMgt.SetOnPremSignIn(_ServerAddressLbl, 'OTHERUSER', _SignInPasswordLbl);
    end;

    local procedure InitCheck(var SpfyWebhookSubscrCheck: Codeunit "NPR Spfy Webhook Subscr. Check"; var MockClient: Codeunit "NPR Spfy Mock GraphQL Client"; var MockService: Codeunit "NPR Spfy Mock WH Worker Http")
    var
        WebhookWorker: Codeunit "NPR Spfy Webhook Worker";
    begin
        InitWorker(WebhookWorker, MockService);
        SpfyWebhookSubscrCheck.SetGraphQLClient(MockClient);
        SpfyWebhookSubscrCheck.SetWebhookWorker(WebhookWorker);
        SpfyWebhookSubscrCheck.SetCurrentDestination(_TenantIdLbl, _ThisEnvironmentLbl, _ThisCompanyLbl);
    end;

    local procedure RegisterDelivery(WebhookId: Text)
    var
        SpfyWebhookNotifParser: Codeunit "NPR Spfy Webhook Notif. Parser";
        Headers: JsonObject;
        Payload: JsonObject;
        PayloadText: Text;
    begin
        Headers.Add('X-Shopify-Topic', 'customers/update');
        Headers.Add('X-Shopify-Shop-Domain', 'npr-test.myshopify.com');
        Headers.Add('X-Shopify-Api-Version', '2025-10');
        Headers.Add('X-Shopify-Event-Id', DelChr(Format(CreateGuid()), '=', '{}'));
        Headers.Add('X-Shopify-Triggered-At', '2026-12-01T10:00:00.000Z');
        Headers.Add('X-Shopify-Webhook-Id', DelChr(WebhookId, '=', '{}'));
        Payload.Add('HeadersDictionary', Headers);
        Payload.Add('Content', '{"id":7001}');
        Payload.WriteTo(PayloadText);
        SpfyWebhookNotifParser.SetWebhook(PayloadText);
        SpfyWebhookNotifParser.Run();
    end;

    local procedure AddRecordedSubscription(Topic: Enum "NPR Spfy Webhook Topic"; WebhookId: Text[50]; Address: Text)
    begin
        AddRecordedSubscription(_StoreCodeLbl, Topic, WebhookId, Address);
    end;

    local procedure AddRecordedSubscription(StoreCode: Code[20]; Topic: Enum "NPR Spfy Webhook Topic"; WebhookId: Text[50]; Address: Text)
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        SpfyWebhookSubscription.Init();
        SpfyWebhookSubscription."Entry No." := 0;
        SpfyWebhookSubscription."Store Code" := StoreCode;
        SpfyWebhookSubscription.Topic := Topic;
        SpfyWebhookSubscription."Webhook ID" := WebhookId;
        SpfyWebhookSubscription."Api Version" := '2025-10';
        SpfyWebhookSubscription.Address := CopyStr(Address, 1, MaxStrLen(SpfyWebhookSubscription.Address));
        SpfyWebhookSubscription.Insert();
    end;

    local procedure FindRecordedSubscription(var SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription"; WebhookId: Text[50])
    begin
        FindRecordedSubscription(SpfyWebhookSubscription, _StoreCodeLbl, WebhookId);
    end;

    local procedure FindRecordedSubscription(var SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription"; StoreCode: Code[20]; WebhookId: Text[50])
    begin
        SpfyWebhookSubscription.Reset();
        SpfyWebhookSubscription.SetRange("Store Code", StoreCode);
        SpfyWebhookSubscription.SetRange("Webhook ID", WebhookId);
        SpfyWebhookSubscription.FindFirst();
    end;

    local procedure AddBCSubscription(var TempSpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription" temporary; Topic: Enum "NPR Spfy Webhook Topic"; WebhookId: Text[50]; Address: Text)
    var
        EntryNo: BigInteger;
    begin
        TempSpfyWebhookSubscription.Reset();
        if TempSpfyWebhookSubscription.FindLast() then
            EntryNo := TempSpfyWebhookSubscription."Entry No.";
        TempSpfyWebhookSubscription.Init();
        TempSpfyWebhookSubscription."Entry No." := EntryNo + 1;
        TempSpfyWebhookSubscription."Store Code" := _StoreCodeLbl;
        TempSpfyWebhookSubscription.Topic := Topic;
        TempSpfyWebhookSubscription."Webhook ID" := WebhookId;
        TempSpfyWebhookSubscription."Api Version" := '2025-10';
        TempSpfyWebhookSubscription.Address := CopyStr(Address, 1, MaxStrLen(TempSpfyWebhookSubscription.Address));
        TempSpfyWebhookSubscription.Insert();
    end;

    local procedure FindLine(var TempWebhookSubscrBuffer: Record "NPR Spfy WH Subscr. Buffer" temporary; WebhookId: Text)
    begin
        TempWebhookSubscrBuffer.Reset();
        TempWebhookSubscrBuffer.SetRange("Webhook ID", WebhookId);
        _Assert.RecordCount(TempWebhookSubscrBuffer, 1);
        TempWebhookSubscrBuffer.FindFirst();
        TempWebhookSubscrBuffer.Reset();
    end;

    local procedure FunctionUrl(EnvironmentName: Text): Text
    var
        FunctionUrlTok: Label 'https://npshopifywebhook.azurewebsites.net/api/ShopifyCloud/%1/%2?code=%3&CompanyName=%4', Locked = true;
        SecretLbl: Label 'S3cr3tFunctionKey==', Locked = true;
    begin
        exit(StrSubstNo(FunctionUrlTok, _TenantIdLbl, EnvironmentName, SecretLbl, 'CRONUS%20Golf'));
    end;

    local procedure ThisCompanyFunctionUrl(): Text
    begin
        exit(FunctionUrl(_ThisEnvironmentLbl));
    end;

    local procedure OtherEnvironmentFunctionUrl(): Text
    begin
        exit(FunctionUrl(_OtherEnvironmentLbl));
    end;

    local procedure AppInstallationResponse(): Text
    var
        AppInstallationTok: Label '{"data":{"currentAppInstallation":{"app":{"apiKey":"%1"}}}}', Locked = true;
    begin
        exit(StrSubstNo(AppInstallationTok, _ShopifyClientIdLbl));
    end;

    local procedure RefusedCreateResponse(): Text
    begin
        exit('{"data":{"webhookSubscriptionCreate":{"webhookSubscription":null,"userErrors":[{"field":["webhookSubscription"],"message":"Refused by the test."}]}}}');
    end;

    local procedure DeleteResponse(): Text
    begin
        exit('{"data":{"webhookSubscriptionDelete":{"deletedWebhookSubscriptionId":"gid://shopify/WebhookSubscription/1","userErrors":[]}}}');
    end;

    local procedure UpdateResponse(): Text
    begin
        exit('{"data":{"webhookSubscriptionUpdate":{"webhookSubscription":{"id":"gid://shopify/WebhookSubscription/1","topic":"PRODUCTS_UPDATE","includeFields":[],"uri":"https://shopify-webhook.test/webhook?token=SEALED-THIS-COMPANY"},"userErrors":[]}}}');
    end;

    local procedure Node(WebhookId: Text; GraphQLTopic: Text; Address: Text): Text
    var
        NodeTok: Label '{"node":{"id":"gid://shopify/WebhookSubscription/%1","apiVersion":{"displayName":"2025-10","supported":true},"topic":"%2","uri":"%3","createdAt":"2026-10-20T08:15:00Z"}}', Locked = true;
    begin
        exit(StrSubstNo(NodeTok, WebhookId, GraphQLTopic, Address));
    end;

    local procedure LastPage(Edges: Text): Text
    var
        SubscriptionsPageTok: Label '{"data":{"webhookSubscriptions":{"edges":[%1],"pageInfo":{"endCursor":null,"hasNextPage":false}}}}', Locked = true;
    begin
        exit(StrSubstNo(SubscriptionsPageTok, Edges));
    end;
}
#endif
