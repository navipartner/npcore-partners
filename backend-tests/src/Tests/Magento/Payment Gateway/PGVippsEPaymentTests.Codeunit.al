codeunit 85725 "NPR PG Vipps ePayment Tests"
{
    // [FEATURE] Vipps payment gateway calls the ePayment API for capture, refund and cancel

    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _OperationRequestCount: Integer;
        _OperationPath: Text;
        _OperationWasPost: Boolean;
        _OperationStatusCode: Integer;
        _OperationResponseBody: Text;
        _TokenStatusCode: Integer;
        _TokenResponseBody: Text;
        _GatewayCodeLbl: Label 'VIPPSTEST', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CaptureBodyCarriesMinorUnitsAndLocalCurrency()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
        Body: Text;
    begin
        // [SCENARIO] A capture sends the payment line amount in minor units and the local currency's ISO code.

        // [GIVEN] The local currency is NOK
        SetLocalCurrency('NOK');

        // [GIVEN] A Vipps payment line of 1,234.56 on an order without a foreign currency
        CreatePaymentLine('VIPPSLCY01', 1234.56, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The capture body is built
        Body := VippsIntegration.BuildRequestBody('capture', TempRequest);

        // [THEN] The modification amount is 123456 NOK
        _Assert.AreEqual(123456, GetJsonValue(Body, 'modificationAmount.value').AsInteger(), 'Capture amount in minor units');
        _Assert.AreEqual('NOK', GetJsonValue(Body, 'modificationAmount.currency').AsText(), 'Capture currency');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RefundBodyUsesTheDocumentCurrencyISOCode()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
        Body: Text;
    begin
        // [SCENARIO] A refund sends the ISO code of the document currency, not the BC currency code.

        // [GIVEN] The local currency is NOK
        SetLocalCurrency('NOK');

        // [GIVEN] An order in currency VPEURO, whose ISO code is EUR, with a Vipps payment line of 10.50
        CreateSalesOrderInCurrency('VIPPSFCY01', 'VPEURO', 'EUR');
        CreatePaymentLine('VIPPSFCY01', 10.5, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The refund body is built
        Body := VippsIntegration.BuildRequestBody('refund', TempRequest);

        // [THEN] The modification amount is 1050 EUR
        _Assert.AreEqual(1050, GetJsonValue(Body, 'modificationAmount.value').AsInteger(), 'Refund amount in minor units');
        _Assert.AreEqual('EUR', GetJsonValue(Body, 'modificationAmount.currency').AsText(), 'Refund currency');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CaptureInDanishKroneSendsDKKEvenWhenTheCurrencyCodeDiffers()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
        Body: Text;
    begin
        // [SCENARIO] A capture in Danish krone sends the ISO code DKK, also when the BC currency code is a different three-letter code.

        // [GIVEN] The local currency is NOK
        SetLocalCurrency('NOK');

        // [GIVEN] An order in currency DKR, whose ISO code is DKK, with a Vipps payment line of 99.95
        CreateSalesOrderInCurrency('VIPPSFCY03', 'DKR', 'DKK');
        CreatePaymentLine('VIPPSFCY03', 99.95, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The capture body is built
        Body := VippsIntegration.BuildRequestBody('capture', TempRequest);

        // [THEN] The modification amount is 9995 DKK
        _Assert.AreEqual(9995, GetJsonValue(Body, 'modificationAmount.value').AsInteger(), 'Capture amount in minor units');
        _Assert.AreEqual('DKK', GetJsonValue(Body, 'modificationAmount.currency').AsText(), 'Capture currency');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CurrencyVippsDoesNotAcceptIsRejectedBeforeTheCall()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] A capture in a currency Vipps does not accept for merchants fails with a clear error before anything is sent.
        // No HTTP handler is registered: a token or capture request sent first would fail with a different error.

        // [GIVEN] The local currency is NOK
        SetLocalCurrency('NOK');

        // [GIVEN] An order in currency VPSEK, whose ISO code is SEK, with a Vipps payment line
        CreateSalesOrderInCurrency('VIPPSFCY02', 'VPSEK', 'SEK');
        CreateGatewayPaymentLine('VIPPSFCY02', 100, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The payment is captured
        asserterror VippsIntegration.Capture(TempRequest, TempResponse);

        // [THEN] The error names the currency and its ISO code, so nothing reached Vipps first
        _Assert.ExpectedError(UnsupportedCurrencyError('VPSEK', 'SEK'));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LocalCurrencyCodeThatIsNoISOCodeNamesTheSetupToFix()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] A local currency code that is not an ISO code is refused with an error that points at the currency and the local currency setup.

        // [GIVEN] The local currency code is NKR, which has no currency record
        SetLocalCurrency('NKR');

        // [GIVEN] A Vipps payment line on an order in the local currency
        CreatePaymentLine('VIPPSLCY02', 100, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The capture body is built
        asserterror VippsIntegration.BuildRequestBody('capture', TempRequest);

        // [THEN] The error names NKR as the ISO code read, the currency ISO code and the local currency setup
        _Assert.ExpectedError(UnsupportedCurrencyError('NKR', 'NKR'));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BlankLocalCurrencyCodeNamesTheSetupToFix()
    var
        GLSetup: Record "General Ledger Setup";
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] A payment in the local currency with a blank local currency code is refused with an error that names the field to fill in.

        // [GIVEN] The local currency code is blank
        SetLocalCurrency('');

        // [GIVEN] A Vipps payment line on an order in the local currency
        CreatePaymentLine('VIPPSLCY03', 100, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The capture body is built
        asserterror VippsIntegration.BuildRequestBody('capture', TempRequest);

        // [THEN] The error names the local currency code field of the general ledger setup
        _Assert.IsTrue(GetLastErrorText().Contains(GLSetup.FieldCaption("LCY Code")), 'The error must name the LCY Code field');
        _Assert.IsTrue(GetLastErrorText().Contains(GLSetup.TableCaption()), 'The error must name the General Ledger Setup');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CurrencyWithoutISOCodeNamesTheFieldToFill()
    var
        Currency: Record Currency;
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
        NoISOCodeErr: Label 'Vipps needs the ISO code of currency %1. Fill in %2 on currency %1.', Locked = true;
    begin
        // [SCENARIO] A payment in a currency whose code is not three letters and that has no ISO code is refused with an error that names the field to fill in.

        // [GIVEN] The local currency is NOK
        SetLocalCurrency('NOK');

        // [GIVEN] An order in currency VPEUR2 without an ISO code, with a Vipps payment line
        CreateSalesOrderInCurrency('VIPPSFCY04', 'VPEUR2', '');
        CreatePaymentLine('VIPPSFCY04', 100, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The capture body is built
        asserterror VippsIntegration.BuildRequestBody('capture', TempRequest);

        // [THEN] The error names the currency and its ISO code field
        _Assert.ExpectedError(StrSubstNo(NoISOCodeErr, 'VPEUR2', Currency.FieldCaption("ISO Code")));
    end;

    local procedure UnsupportedCurrencyError(CurrencyCode: Text; ISOCode: Text): Text
    var
        Currency: Record Currency;
        GLSetup: Record "General Ledger Setup";
        UnsupportedCurrencyErr: Label 'Vipps accepts payments in NOK, DKK and EUR only. This payment is in currency %1, read as ISO code %2. If that ISO code is wrong, fill in %3 on currency %1, or for the local currency correct %4 in %5.', Locked = true;
    begin
        exit(StrSubstNo(UnsupportedCurrencyErr, CurrencyCode, ISOCode, Currency.FieldCaption("ISO Code"), GLSetup.FieldCaption("LCY Code"), GLSetup.TableCaption()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CancelBodyAlsoReleasesAnAuthorizedAmount()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
        Body: Text;
    begin
        // [SCENARIO] A cancel carries no amount and cancels an authorized payment too.

        // [GIVEN] A Vipps payment line
        CreatePaymentLine('VIPPSCAN01', 100, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [WHEN] The cancel body is built
        Body := VippsIntegration.BuildRequestBody('cancel', TempRequest);

        // [THEN] cancelTransactionOnly is false and there is no amount
        _Assert.IsFalse(GetJsonValue(Body, 'cancelTransactionOnly').AsBoolean(), 'cancelTransactionOnly');
        _Assert.IsFalse(Body.Contains('modificationAmount'), 'Cancel must not send an amount');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IdempotencyKeyIsStablePerPaymentLineAndOperation()
    var
        FirstLine: Record "NPR Magento Payment Line";
        SecondLine: Record "NPR Magento Payment Line";
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
        FirstCaptureKey: Text;
        FirstCaptureRetryKey: Text;
        FirstCancelKey: Text;
        SecondCaptureKey: Text;
    begin
        // [SCENARIO] A retry of the same operation on the same payment line reuses its idempotency key, while other lines and other operations get their own.

        // [GIVEN] Two Vipps payment lines of the same order, as two partial captures leave them
        CreatePaymentLine('VIPPSKEY01', 60, FirstLine);
        CreatePaymentLine('VIPPSKEY01', 40, SecondLine);

        // [WHEN] Idempotency keys are built for a capture, its retry and a cancel of the first line, and a capture of the second
        FirstCaptureKey := VippsIntegration.BuildIdempotencyKey('capture', FirstLine.SystemId);
        FirstCaptureRetryKey := VippsIntegration.BuildIdempotencyKey('capture', FirstLine.SystemId);
        FirstCancelKey := VippsIntegration.BuildIdempotencyKey('cancel', FirstLine.SystemId);
        SecondCaptureKey := VippsIntegration.BuildIdempotencyKey('capture', SecondLine.SystemId);

        // [THEN] The retry reuses the key of the first capture
        _Assert.AreEqual(FirstCaptureKey, FirstCaptureRetryKey, 'A retry must reuse the key');

        // [THEN] The cancel and the second line's capture have keys of their own
        _Assert.AreNotEqual(FirstCaptureKey, FirstCancelKey, 'Another operation on the same line must get another key');
        _Assert.AreNotEqual(FirstCaptureKey, SecondCaptureKey, 'Another payment line must get another key');

        // [THEN] The key fits the Vipps limit of 50 characters and carries no braces
        _Assert.IsTrue(StrLen(FirstCaptureKey) <= 50, 'Idempotency key length');
        _Assert.IsFalse(FirstCaptureKey.Contains('{') or FirstCaptureKey.Contains('}'), 'Idempotency key must not carry braces');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OperationPathUsesTheOriginalReference()
    var
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
        Path: Text;
    begin
        // [SCENARIO] The ePayment path carries the Magento payment reference unchanged.

        // [GIVEN] The Magento payment reference L1000230787

        // [WHEN] The refund path is built
        Path := VippsIntegration.BuildOperationPath('refund', 'L1000230787');

        // [THEN] It addresses the ePayment refund of that reference
        _Assert.AreEqual('epayment/v1/payments/L1000230787/refund', Path, 'Refund path');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure CaptureIsPostedToTheEPaymentCaptureEndpoint()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] A capture through the gateway posts one ePayment capture of the line amount for the payment reference and succeeds on 200.
        Initialize();

        // [GIVEN] The local currency is NOK and a Vipps payment line of 25.00 for reference L1000230787
        SetLocalCurrency('NOK');
        CreateGatewayPaymentLine('VIPPSHTTP01', 25, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps answers the capture with 200 and 25.00 captured
        SetOperationAnswer(200, AggregateAnswer('capturedAmount', 2500));

        // [WHEN] The payment is captured
        VippsIntegration.Capture(TempRequest, TempResponse);

        // [THEN] One POST reached the ePayment capture endpoint of the reference, and the stored request body has 2500 NOK
        AssertOperationRequest('/epayment/v1/payments/L1000230787/capture');
        _Assert.AreEqual(2500, GetJsonValue(GetRequestBody(TempRequest), 'modificationAmount.value').AsInteger(), 'Captured amount in minor units');
        _Assert.AreEqual('NOK', GetJsonValue(GetRequestBody(TempRequest), 'modificationAmount.currency').AsText(), 'Captured currency');

        // [THEN] The capture is a success
        _Assert.IsTrue(TempResponse."Response Success", 'A 200 answer must make the capture a success');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure RefundIsPostedToTheEPaymentRefundEndpoint()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] A refund through the gateway posts one ePayment refund of the line amount for the payment reference and succeeds on 200.
        Initialize();

        // [GIVEN] The local currency is NOK and a Vipps payment line of 12.50 for reference L1000230787
        SetLocalCurrency('NOK');
        CreateGatewayPaymentLine('VIPPSHTTP02', 12.5, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps answers the refund with 200 and 12.50 refunded
        SetOperationAnswer(200, AggregateAnswer('refundedAmount', 1250));

        // [WHEN] The payment is refunded
        VippsIntegration.Refund(TempRequest, TempResponse);

        // [THEN] One POST reached the ePayment refund endpoint of the reference, and the stored request body has 1250 NOK
        AssertOperationRequest('/epayment/v1/payments/L1000230787/refund');
        _Assert.AreEqual(1250, GetJsonValue(GetRequestBody(TempRequest), 'modificationAmount.value').AsInteger(), 'Refunded amount in minor units');
        _Assert.AreEqual('NOK', GetJsonValue(GetRequestBody(TempRequest), 'modificationAmount.currency').AsText(), 'Refunded currency');

        // [THEN] The refund is a success
        _Assert.IsTrue(TempResponse."Response Success", 'A 200 answer must make the refund a success');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure CancelIsPostedToTheEPaymentCancelEndpoint()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] A cancel through the gateway posts one ePayment cancel for the payment reference and succeeds on 200.
        Initialize();

        // [GIVEN] A Vipps payment line for reference L1000230787
        CreateGatewayPaymentLine('VIPPSHTTP03', 40, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps answers the cancel with 200
        SetOperationAnswer(200, '{"reference":"L1000230787"}');

        // [WHEN] The payment is cancelled
        VippsIntegration.Cancel(TempRequest, TempResponse);

        // [THEN] One POST reached the ePayment cancel endpoint of the reference
        AssertOperationRequest('/epayment/v1/payments/L1000230787/cancel');

        // [THEN] The cancel is a success
        _Assert.IsTrue(TempResponse."Response Success", 'A 200 answer must make the cancel a success');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure CaptureBelowTheRequestedAmountIsNotASuccess()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] When Vipps answers 200 but has captured less than requested, the capture fails and is not a success.
        Initialize();

        // [GIVEN] The local currency is NOK and a Vipps payment line of 25.00
        SetLocalCurrency('NOK');
        CreateGatewayPaymentLine('VIPPSHTTP06', 25, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps answers the capture with 200 and 20.00 captured
        SetOperationAnswer(200, AggregateAnswer('capturedAmount', 2000));

        // [WHEN] The payment is captured
        asserterror VippsIntegration.Capture(TempRequest, TempResponse);

        // [THEN] The error says that Vipps reports less than requested
        _Assert.IsTrue(GetLastErrorText().Contains('reports only'), 'The error must say that the captured amount is too low');

        // [THEN] The capture is not a success, so the payment line stays open for capture
        _Assert.IsFalse(TempResponse."Response Success", 'A short capture must not be a success');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure RefundBelowTheRequestedAmountIsNotASuccess()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] When Vipps answers 200 but has refunded less than requested, the refund fails and is not a success.
        Initialize();

        // [GIVEN] The local currency is NOK and a Vipps payment line of 12.50
        SetLocalCurrency('NOK');
        CreateGatewayPaymentLine('VIPPSHTTP07', 12.5, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps answers the refund with 200 and 12.50 captured, but only 10.00 refunded
        SetOperationAnswer(200, '{"aggregate":{"capturedAmount":{"currency":"NOK","value":1250},"refundedAmount":{"currency":"NOK","value":1000}}}');

        // [WHEN] The payment is refunded
        asserterror VippsIntegration.Refund(TempRequest, TempResponse);

        // [THEN] The error says that Vipps reports less than requested
        _Assert.IsTrue(GetLastErrorText().Contains('reports only'), 'The error must say that the refunded amount is too low');

        // [THEN] The refund is not a success
        _Assert.IsFalse(TempResponse."Response Success", 'A short refund must not be a success');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure LaterPartialCaptureAcceptsTheRunningTotal()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] A later partial capture succeeds when Vipps reports the total captured so far, which is more than this capture.
        Initialize();

        // [GIVEN] The local currency is NOK and a Vipps payment line of 25.00, the second partial capture of its payment
        SetLocalCurrency('NOK');
        CreateGatewayPaymentLine('VIPPSHTTP08', 25, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps answers the capture with 200 and 85.00 captured in total
        SetOperationAnswer(200, AggregateAnswer('capturedAmount', 8500));

        // [WHEN] The payment is captured
        VippsIntegration.Capture(TempRequest, TempResponse);

        // [THEN] The capture is a success
        _Assert.IsTrue(TempResponse."Response Success", 'A running total above the requested amount must be accepted');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure RejectedRefundFailsWithTheVippsErrorAndIsNotASuccess()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] When Vipps rejects a refund sent through the gateway, the refund fails with the Vipps error and is not a success.
        Initialize();

        // [GIVEN] The local currency is NOK and a Vipps payment line of 12.50 for reference L1000230787
        SetLocalCurrency('NOK');
        CreateGatewayPaymentLine('VIPPSHTTP05', 12.5, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps answers the refund with 400, nothing left to refund
        SetOperationAnswer(400, '{"title":"Bad Request","status":400,"detail":"Cannot refund more than the available amount.","extraDetails":[{"name":"ErrorCode","reason":"6150"}]}');

        // [WHEN] The payment is refunded
        asserterror VippsIntegration.Refund(TempRequest, TempResponse);

        // [THEN] The refund reached Vipps once and failed with the Vipps detail and error code, not the raw body
        AssertOperationRequest('/epayment/v1/payments/L1000230787/refund');
        _Assert.IsTrue(GetLastErrorText().Contains('Cannot refund more than the available amount.'), 'Vipps error detail');
        _Assert.IsTrue(GetLastErrorText().Contains('6150'), 'Vipps error code');
        _Assert.IsFalse(GetLastErrorText().Contains('extraDetails'), 'The error must show the parsed Vipps error, not the raw body');

        // [THEN] The refund is not a success
        _Assert.IsFalse(TempResponse."Response Success", 'A rejected refund must not be a success');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('VippsAnswers')]
    procedure RefusedAccessTokenStopsTheCallWithTheVippsError()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        VippsIntegration: Codeunit "NPR PG Vipps Integration Mgt.";
    begin
        // [SCENARIO] When Vipps refuses the access token, the capture is not sent and the error shows why.
        Initialize();

        // [GIVEN] The local currency is NOK and a Vipps payment line
        SetLocalCurrency('NOK');
        CreateGatewayPaymentLine('VIPPSHTTP04', 25, PaymentLine);
        PaymentLine.ToRequest(TempRequest);

        // [GIVEN] Vipps refuses the access token request with 401
        SetOperationAnswer(200, '{"reference":"L1000230787"}');
        _TokenStatusCode := 401;
        _TokenResponseBody := '{"error":"unauthorized_client","error_description":"The client secret is wrong."}';

        // [WHEN] The payment is captured
        asserterror VippsIntegration.Capture(TempRequest, TempResponse);

        // [THEN] The error names the token problem and carries the Vipps answer
        _Assert.IsTrue(GetLastErrorText().Contains('Could not get an access token from Vipps'), 'Token error');
        _Assert.IsTrue(GetLastErrorText().Contains('The client secret is wrong.'), 'Vipps token error text');

        // [THEN] No capture request was sent
        _Assert.AreEqual(0, _OperationRequestCount, 'No capture may be sent without an access token');
    end;

    local procedure Initialize()
    var
        AccessTokenAPI: Codeunit "NPR Vipps Mp AccessToken API";
    begin
        // Tests answer the token call themselves, so a token cached by an earlier test must not skip it
        AccessTokenAPI.ClearCachedAccessTokens();
        _OperationRequestCount := 0;
        _OperationPath := '';
        _OperationWasPost := false;
        _TokenStatusCode := 200;
        _TokenResponseBody := '{"access_token":"test-token","expires_in":3600}';
    end;

    local procedure SetOperationAnswer(StatusCode: Integer; ResponseBody: Text)
    var
        LibraryEntria: Codeunit "NPR Library - Entria";
    begin
        LibraryEntria.SetHttpClientRequestsAllowed(true);
        _OperationStatusCode := StatusCode;
        _OperationResponseBody := ResponseBody;
    end;

    local procedure AggregateAnswer(AmountName: Text; TotalAmount: Integer) Answer: Text
    var
        Aggregate: JsonObject;
        Amount: JsonObject;
        Json: JsonObject;
    begin
        Amount.Add('currency', 'NOK');
        Amount.Add('value', TotalAmount);
        Aggregate.Add(AmountName, Amount);
        Json.Add('reference', 'L1000230787');
        Json.Add('aggregate', Aggregate);
        Json.WriteTo(Answer);
    end;

    local procedure AssertOperationRequest(ExpectedPath: Text)
    var
        WrongPathMsg: Label 'The request path %1 must end with %2', Locked = true;
    begin
        _Assert.AreEqual(1, _OperationRequestCount, 'Vipps must receive exactly one operation request');
        _Assert.IsTrue(_OperationWasPost, 'The operation must be a POST');
        _Assert.IsTrue(_OperationPath.EndsWith(ExpectedPath), StrSubstNo(WrongPathMsg, _OperationPath, ExpectedPath));
    end;

    [HttpClientHandler]
    procedure VippsAnswers(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    begin
        if Request.Path.EndsWith('/accesstoken/get') then begin
            Response.HttpStatusCode := _TokenStatusCode;
            Response.Content.WriteFrom(_TokenResponseBody);
            exit(false);
        end;
        _OperationRequestCount += 1;
        _OperationPath := Request.Path;
        _OperationWasPost := Request.RequestType = HttpRequestType::Post;
        Response.HttpStatusCode := _OperationStatusCode;
        Response.Content.WriteFrom(_OperationResponseBody);
        exit(false);
    end;

    local procedure CreateGatewayPaymentLine(DocumentNo: Code[20]; Amount: Decimal; var PaymentLine: Record "NPR Magento Payment Line")
    begin
        CreateVippsSetup();
        CreatePaymentLine(DocumentNo, Amount, PaymentLine);
        PaymentLine."Payment Gateway Code" := CopyStr(_GatewayCodeLbl, 1, MaxStrLen(PaymentLine."Payment Gateway Code"));
        PaymentLine.Modify();
    end;

    local procedure CreateVippsSetup()
    var
        VippsSetup: Record "NPR PG Vipps Setup";
        TestKey: Text;
    begin
        if VippsSetup.Get(_GatewayCodeLbl) then
            exit;
        VippsSetup.Init();
        VippsSetup.Code := CopyStr(_GatewayCodeLbl, 1, MaxStrLen(VippsSetup.Code));
        VippsSetup.Environment := VippsSetup.Environment::Test;
        VippsSetup."Merchant Serial Number" := '123456';
        VippsSetup."API Client ID" := 'test-client';
        TestKey := 'test-key';
        VippsSetup.SetAPIClientSecret(TestKey);
        VippsSetup.SetOcpApimSubscriptionKey(TestKey);
        VippsSetup.Insert();
    end;

    local procedure GetRequestBody(var TempRequest: Record "NPR PG Payment Request" temporary) Body: Text
    var
        IStr: InStream;
    begin
        TempRequest."Request Body".CreateInStream(IStr);
        IStr.ReadText(Body);
    end;

    local procedure SetLocalCurrency(CurrencyCode: Code[10])
    var
        GLSetup: Record "General Ledger Setup";
    begin
        GLSetup.Get();
        GLSetup."LCY Code" := CurrencyCode;
        GLSetup.Modify();
    end;

    local procedure CreateSalesOrderInCurrency(DocumentNo: Code[20]; CurrencyCode: Code[10]; ISOCode: Code[3])
    var
        Currency: Record Currency;
        SalesHeader: Record "Sales Header";
    begin
        Currency.Init();
        Currency.Code := CurrencyCode;
        Currency."ISO Code" := ISOCode;
        Currency.Insert();

        SalesHeader.Init();
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."No." := DocumentNo;
        SalesHeader."Currency Code" := CurrencyCode;
        SalesHeader."Currency Factor" := 0.5;
        SalesHeader.Insert();
    end;

    local procedure CreatePaymentLine(DocumentNo: Code[20]; Amount: Decimal; var PaymentLine: Record "NPR Magento Payment Line")
    var
        LastPaymentLine: Record "NPR Magento Payment Line";
        LineNo: Integer;
    begin
        LastPaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        LastPaymentLine.SetRange("Document Type", LastPaymentLine."Document Type"::Order);
        LastPaymentLine.SetRange("Document No.", DocumentNo);
        if LastPaymentLine.FindLast() then
            LineNo := LastPaymentLine."Line No.";

        PaymentLine.Init();
        PaymentLine."Document Table No." := Database::"Sales Header";
        PaymentLine."Document Type" := PaymentLine."Document Type"::Order;
        PaymentLine."Document No." := DocumentNo;
        PaymentLine."Line No." := LineNo + 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine."Transaction ID" := 'L1000230787';
        PaymentLine.Amount := Amount;
        PaymentLine.Insert();
    end;

    local procedure GetJsonValue(Body: Text; Path: Text): JsonValue
    var
        Json: JsonObject;
        Token: JsonToken;
        MissingTokenMsg: Label 'The body %1 has no %2', Locked = true;
    begin
        Json.ReadFrom(Body);
        _Assert.IsTrue(Json.SelectToken(Path, Token), StrSubstNo(MissingTokenMsg, Body, Path));
        exit(Token.AsValue());
    end;
}
