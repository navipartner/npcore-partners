// [FEATURE] DocLX City Card direct call
// The wrapper tests check only when the flag docLxCityCardDirectCall is on: al-runner mode on and servers with the flag on.
// The client tests check the encryption against the JS vectors and the cipher key on every environment.
codeunit 85724 "NPR DocLX Direct Call Tests"
{
    Access = Internal;
    Subtype = Test;
    TestPermissions = Disabled;
    TestHttpRequestPolicy = BlockOutboundRequests;

    var
        _Assert: Codeunit Assert;
        _InjectedSecretNames: List of [Text];
        _DirectCallFlagTok: Label 'docLxCityCardDirectCall', Locked = true;
        _CityCodeTok: Label 'DLXW', Locked = true;
        _LocationCodeTok: Label 'DLXWLOC', Locked = true;
        _ValidatePathTok: Label '/v1.1/coupon/validate/', Locked = true;
        _RedeemPathTok: Label '/v1.1/coupon/redeem/', Locked = true;
        _FailedPrefixTok: Label 'Card validation failed ', Locked = true;
        _Status500MessageTok: Label 'Card validation failed 500 - Internal Server Error:', Locked = true;
        _InvalidAnswerMessageTok: Label 'Card validation failed DocLX sent an answer that is not valid.:', Locked = true;
        _OsloCityCodeTok: Label 'DLXO', Locked = true;
        _OsloLocationCodeTok: Label 'DLXOLOC', Locked = true;
        _MissingOsloHostMessageTok: Label 'Card validation failed Failed to retrieve Azure KeyVault secret DocLXCityCardOsloProdHost:', Locked = true;
        _CapturedUrls: List of [Text];
        _CapturedGetCount: Integer;
        _CapturedQueryParameterCount: Integer;
        _AnswerStatus: Integer;
        _AnswerReason: Text;
        _AnswerBody: Text;
        _CipherKeyTok: Label '0123456789ABCDEF0123456789ABCDEF', Locked = true;
        _HostTok: Label 'host.example.com', Locked = true;
        _InvalidAnswerTok: Label 'DocLX sent an answer that is not valid.', Locked = true;
        _ValidateUrlTok: Label 'https://host.example.com/v1.1/coupon/validate/', Locked = true;
        _RedeemUrlTok: Label 'https://host.example.com/v1.1/coupon/redeem/', Locked = true;
        _StateOkBodyTok: Label '{"state":{"code":200,"message":"OK"}}', Locked = true;
        _EnvelopeTok: Label '{"value":"%1","iv":"%2"}', Locked = true;
        _ValidateJsonTok: Label '{"coupon_key":"%1","location_id":1001}', Locked = true;
        _RedeemJsonTok: Label '{"coupon_key":"%1","redeem_date":%2,"location_id":1001,"device_key":"POS01"}', Locked = true;
        _InvalidParamsBodyTok: Label '{"state":{"code":407,"message":"Invalid Request Params"}}', Locked = true;
        _StoredTimeTok: Label '2026-12-11T13:45:12Z', Locked = true;
        _DeviceIdTok: Label 'POS01', Locked = true;
        _JsIvTok: Label 'MDEyMzQ1Njc4OWFiY2RlZg==', Locked = true;
        _JsValidateCipherTok: Label 'BtRwgNSVy0dvy/aDKoONTk9SHr2H99BsPrMylPqWiYj/PXMT4/Wpf4KuPh5a4F/2EZpDpEgy+ESXYja6m55ahYZ7fCvLukCF9Z5hysGXN8OcXYGd9cvmTdmuDPjsnBNWFFsBYt2ecBj2eD2kVPff9qhWak2vFWcQZJ/1zlynIJIFQApLM9BrUS7Aku/6TT59Q5VkUXaa76WGpEUsx0dsOx4d65xzM1HP/7XpNJjuY4EoTXiE6nxmXZN/9QIcbvrRqx9ZUanC+PUDu1kUlnxjQ0VTPfOyg7ZouDzuW3XhWcP3xXdeVBaR0MzGDEfxQOdE2667hlJoLfFmGRjt7O/jcg==', Locked = true;
        _JsRedeemCipherTok: Label 'BtRwgNSVy0dvy/aDKoONTk9SHr2H99BsPrMylPqWiYieFSYgxXV5ZwC2k5AVXke2O5mBXrT37xe4s/4L7VHWH4F76/ZP0n8SeKlOl6FfAFm3zFS4RwXKJYcweJqsSi2gBhJYa4A00QcJ+DgmY1/bttalC4YYBeQtPuWqob6rKr3QLWBoqhv4X5/o3MURhZ+wwgPoECbBes8NrfNPN0j6rLGqatHzu+bk+INbKeGlxN715HjyHfm6pHz9cEbm8YFV+KIlyjUUV+/EL6PPpDt1tzEyWv5zjWdayNBDsUos5UZIWeqOPCGVdHXLsLut/CW3jwObRVCLVBtYqW8SF2K6jg==', Locked = true;
        _JsRedeemFractionCipherTok: Label 'BtRwgNSVy0dvy/aDKoONTk9SHr2H99BsPrMylPqWiYieFSYgxXV5ZwC2k5AVXke2lEX9ngs8zGRsGoq7zVTOnGajmn1e7pW/FfD8LLcRuyJrtTaEay2ZGTaFqSyjGhkc98oW3iRMEqjuvScxNTcpAgdIM3gmEIXTgIp65Vhio6hclMy5d1vo3tRZ4zuweI/i9J95MAS0Z+W/URvRNGtgoMD2dzm9eufk4+rkEOBOgPA6PtiPe6Z+hIV/vM+uEfxoY3NcRUlzupymFokNI0JlPQOIF9mmamRGA65HJEecDwvSO/etbuq4QMKGqTnBvtRk/SQFjSWBmVQcIeRU1OwevA==', Locked = true;
        _JsRedeemMillisCipherTok: Label 'BtRwgNSVy0dvy/aDKoONTk9SHr2H99BsPrMylPqWiYieFSYgxXV5ZwC2k5AVXke2WdGKS1jBLxwwo1MViXb07IKr9UsNzJsC17V1bUUe/Q6V+MLozbPzaGF1hXE9ZyjsQ65JBtKVxS0yXGP421LZc7SsMjJTXSjoJyU9KHUax1xLZ2VR7IK2DsM84c+uKWBGYUsdCnE5xczazhOm9e3BS3tICcRxjfhN0e6eZa4rAYyOkWw2Sqk4mCHLxATd0H+KjVNZQVW7+YozFD3jSglKyrzNhBfjweduR06Hs5GhsvddoFy5VopLVFaB+S5aBgth/0bohZxIrfL2iekWWiYGMg==', Locked = true;

    #region Validate request
    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure ClientValidateSendsOneEncryptedGetToDocLX()
    var
        Client: Codeunit "NPR DocLX City Card Client";
        Result: JsonObject;
        CipherBase64: Text;
        IvBase64: Text;
    begin
        // [SCENARIO] A validation sends one GET to the DocLX host, whose envelope decrypts to the card and location JSON followed by zero bytes to 256 bytes.
        // [GIVEN] The decryption check of this codeunit reproduces the JS validate vector with the fixed IV 0123456789abcdef
        AssertJsVectorDecrypts(_JsValidateCipherTok, StrSubstNo(_ValidateJsonTok, CardNo()));

        // [GIVEN] S1.a, S2.a: host host.example.com, the 32-byte test cipher key, card 1234567890123456 and DocLX location id 1001, and DocLX answers 200 with state OK
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is validated
        Client.Validate(_HostTok, Client.CheckAndWrapCipherKey(_CipherKeyTok), CardNo(), 1001, Result);

        // [THEN] One GET goes to the DocLX validate address
        _Assert.AreEqual(1, _CapturedUrls.Count(), 'S1.a: requests sent by one validation');
        _Assert.AreEqual(1, _CapturedGetCount, 'S1.a: GET requests sent by one validation');
        _Assert.IsTrue(_CapturedUrls.Get(1).StartsWith(_ValidateUrlTok), StrSubstNo('S1.a: request URL starts with %1, got %2', _ValidateUrlTok, _CapturedUrls.Get(1)));

        // [THEN] The envelope holds value then iv, the IV is 16 lowercase hex characters, and the value decrypts to the validate JSON followed by 204 zero bytes
        _Assert.AreEqual(0, _CapturedQueryParameterCount, 'S2.a: query parameters on the validate request');
        DecodeEnvelope('S2.a', _CapturedUrls.Get(1), _ValidateUrlTok, CipherBase64, IvBase64);
        AssertIvIsHex('S2.a', IvBase64);
        AssertDecryptsTo('S2.a', CipherBase64, IvBase64, StrSubstNo(_ValidateJsonTok, CardNo()), 256, _JsValidateCipherTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure ClientValidateUsesNewIvPerRequest()
    var
        Client: Codeunit "NPR DocLX City Card Client";
        Result: JsonObject;
        FirstCipherBase64: Text;
        FirstIvBase64: Text;
        SecondCipherBase64: Text;
        SecondIvBase64: Text;
    begin
        // [SCENARIO] Two validations of the same card send two requests with different IVs.
        // [GIVEN] S2.b: DocLX answers 200 with state OK to both validations of card 1234567890123456
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The same card is validated twice
        Client.Validate(_HostTok, Client.CheckAndWrapCipherKey(_CipherKeyTok), CardNo(), 1001, Result);
        Client.Validate(_HostTok, Client.CheckAndWrapCipherKey(_CipherKeyTok), CardNo(), 1001, Result);

        // [THEN] Two requests went out, their IVs differ, and each ciphertext decrypts with its own IV
        _Assert.AreEqual(2, _CapturedUrls.Count(), 'S2.b: requests sent by two validations');
        DecodeEnvelope('S2.b', _CapturedUrls.Get(1), _ValidateUrlTok, FirstCipherBase64, FirstIvBase64);
        DecodeEnvelope('S2.b', _CapturedUrls.Get(2), _ValidateUrlTok, SecondCipherBase64, SecondIvBase64);
        _Assert.AreNotEqual(AssertIvIsHex('S2.b', FirstIvBase64), AssertIvIsHex('S2.b', SecondIvBase64), 'S2.b: IV of the second validation differs from the IV of the first');
        AssertDecryptsTo('S2.b first', FirstCipherBase64, FirstIvBase64, StrSubstNo(_ValidateJsonTok, CardNo()), 256, _JsValidateCipherTok);
        AssertDecryptsTo('S2.b second', SecondCipherBase64, SecondIvBase64, StrSubstNo(_ValidateJsonTok, CardNo()), 256, _JsValidateCipherTok);
    end;
    #endregion

    #region Redeem request
    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure ClientRedeemRequestDecryptsToPayloadS3a()
    begin
        // [SCENARIO] The redeem request of a row validated at 2026-12-11T13:45:12Z decrypts to redeem_date 1796996712.
        // [GIVEN] The decryption check of this codeunit reproduces the three JS redeem vectors with the fixed IV 0123456789abcdef
        AssertJsVectorDecrypts(_JsRedeemCipherTok, StrSubstNo(_RedeemJsonTok, CardNo(), '1796996712'));
        AssertJsVectorDecrypts(_JsRedeemFractionCipherTok, StrSubstNo(_RedeemJsonTok, CardNo(), '1796996712.78'));
        AssertJsVectorDecrypts(_JsRedeemMillisCipherTok, StrSubstNo(_RedeemJsonTok, CardNo(), '1796996712.123'));

        // [GIVEN] S3.a: the stored validation time 2026-12-11T13:45:12Z and device POS01, and DocLX answers 200 with state OK
        // [WHEN] The card is redeemed
        // [THEN] One GET goes to the DocLX redeem address, and its value decrypts to the redeem JSON with redeem_date 1796996712
        RedeemAndAssertPayload('S3.a', '2026-12-11T13:45:12Z', '1796996712', _JsRedeemCipherTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure ClientRedeemRequestDecryptsToPayloadS3b()
    begin
        // [SCENARIO] The redeem request of a row validated at 2026-12-11T13:45:12.780Z decrypts to redeem_date 1796996712.78.
        // [GIVEN] S3.b: the stored validation time 2026-12-11T13:45:12.780Z and device POS01, and DocLX answers 200 with state OK
        // [WHEN] The card is redeemed
        // [THEN] One GET goes to the DocLX redeem address, and its value decrypts to the redeem JSON with redeem_date 1796996712.78
        RedeemAndAssertPayload('S3.b', '2026-12-11T13:45:12.780Z', '1796996712.78', _JsRedeemFractionCipherTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure ClientRedeemRequestDecryptsToPayloadS3c()
    begin
        // [SCENARIO] The redeem request of a row validated at 2026-12-11T13:45:12.123Z decrypts to redeem_date 1796996712.123.
        // [GIVEN] S3.c: the stored validation time 2026-12-11T13:45:12.123Z and device POS01, and DocLX answers 200 with state OK
        // [WHEN] The card is redeemed
        // [THEN] One GET goes to the DocLX redeem address, and its value decrypts to the redeem JSON with redeem_date 1796996712.123
        RedeemAndAssertPayload('S3.c', '2026-12-11T13:45:12.123Z', '1796996712.123', _JsRedeemMillisCipherTok);
    end;
    #endregion

    #region Checks before the request
    [Test]
    procedure ClientRefusesCipherKeyOf31BytesS5b()
    var
        Client: Codeunit "NPR DocLX City Card Client";
    begin
        // [SCENARIO] A cipher key of 31 bytes is refused before a request can be built.
        // [GIVEN] S5.b: the cipher key 0123456789ABCDEF0123456789ABCDE (31 bytes)
        // [WHEN] The key is checked
        asserterror Client.CheckAndWrapCipherKey('0123456789ABCDEF0123456789ABCDE');
        // [THEN] The error is the message of the check
        _Assert.AreEqual('The DocLX cipher key must be 32 bytes long.', GetLastErrorText(), 'S5.b: error for a 31-byte key');
    end;

    [Test]
    procedure ClientRefusesCipherKeyWithTrailingSpaceS5d()
    var
        Client: Codeunit "NPR DocLX City Card Client";
    begin
        // [SCENARIO] The 32-byte cipher key with a trailing space is refused before a request can be built.
        // [GIVEN] S5.d: the cipher key 0123456789ABCDEF0123456789ABCDEF with a trailing space (33 bytes)
        // [WHEN] The key is checked
        asserterror Client.CheckAndWrapCipherKey('0123456789ABCDEF0123456789ABCDEF ');
        // [THEN] The error is the message of the check
        _Assert.AreEqual('The DocLX cipher key must be 32 bytes long.', GetLastErrorText(), 'S5.d: error for a 33-byte key');
    end;
    #endregion

    #region Wrapper, direct route
    // These tests call NPR DocLXCityCard. It takes the direct route only when the flag docLxCityCardDirectCall is on.
    // With the flag off, each test stops at ContinueInDirectMode with no checks, after the call or, in a test without an HTTP handler, before it.
    // The DocLX host and cipher key come from the injected secrets, or from Key Vault on a server that has it.
    // So no check here uses the host or the key: the request checks use only the path, and the encryption checks are in the client tests.

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure WrapperValidateStoresDocLXAnswer()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        History: Record "NPR DocLXCityCardHistory";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        ResultText: Text;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation that DocLX answers with 200 and state OK stores the answer and every data field, and returns the DocLX body after one request.
        InitializeWrapper();
        // [GIVEN] W1: DocLX answers 200 with state OK and the data of article A1 Museum, and the POS unit is POS01
        ResetCapture(200, 'OK', W1Body());

        // [WHEN] The card is validated
        SentryCapture.Start();
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, _DeviceIdTok, EntryNo);
        SentryCapture.Stop();
        if not ContinueInDirectMode() then
            exit;
        RemoveInjectedSecrets();

        // [THEN] The history row holds code 200, message OK, every data field, the POS unit and the UTC validation time
        AssertValidationStored('W1', EntryNo, '200', 'OK');
        History.Get(EntryNo);
        _Assert.AreEqual('A1', History.ArticleId, 'W1: stored article id');
        _Assert.AreEqual('Museum', History.ArticleName, 'W1: stored article name');
        _Assert.AreEqual('SHOP1', History.ShopKey, 'W1: stored shop key');
        _Assert.AreEqual('Museums', History.CategoryName, 'W1: stored category name');
        _Assert.AreEqual('2026-12-11', History.ActivationDate, 'W1: stored activation date');
        _Assert.AreEqual('2026-12-12', History.ValidUntilDate, 'W1: stored valid-until date');
        _Assert.AreEqual(24, History.ValidTimeSpan, 'W1: stored valid time span');
        _Assert.AreEqual(_DeviceIdTok, History.POSUnitNo, 'W1: stored POS unit');
        _Assert.AreNotEqual('', History.ValidatedAtDateTimeUtc, 'W1: stored UTC validation time');

        // [THEN] The returned result is the DocLX body, after one GET to the DocLX validate path, and nothing goes to Sentry
        Result.WriteTo(ResultText);
        _Assert.AreEqual(NormalizedJson(W1Body()), ResultText, 'W1: returned result is the DocLX body');
        AssertOneDirectRequest('W1', _ValidatePathTok);
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), 'W1: Sentry payloads of a successful validation');
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure WrapperValidateStores5100OnHttpError()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation that DocLX answers with 500 stores and returns 5100 after one request, and reports the failure to Sentry.
        InitializeWrapper();
        // [GIVEN] W2: DocLX answers 500 Internal Server Error
        ResetCapture(500, 'Internal Server Error', _StateOkBodyTok);

        // [WHEN] The card is validated
        SentryCapture.Start();
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, _DeviceIdTok, EntryNo);
        SentryCapture.Stop();
        if not ContinueInDirectMode() then
            exit;
        RemoveInjectedSecrets();

        // [THEN] The history row and the result carry 5100 with the status and reason, after one GET to the DocLX validate path
        AssertValidationStored('W2', EntryNo, '5100', _Status500MessageTok);
        AssertReturnedState('W2', Result, 5100, _Status500MessageTok);
        AssertOneDirectRequest('W2', _ValidatePathTok);

        // [THEN] One error goes to Sentry for the failed direct validate call
        _Assert.AreEqual(1, SentryCapture.ExceptionCount(), 'W2: Sentry errors of a failed validation');
        _Assert.IsTrue(SentryCapture.Contains(StrSubstNo('direct validate call for city %1 failed and stored result code 5100', _CityCodeTok)), 'W2: Sentry error text of a failed validation');
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure WrapperValidateStores5100OnInvalidAnswer()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation stores 5100 and reports to Sentry when the DocLX answer has no state or is not JSON, and keeps a business state that DocLX sends.
        InitializeWrapper();
        // [GIVEN] W3.a: DocLX answers 200 with a JSON body without state
        ResetCapture(200, 'OK', '{"result":"ok"}');
        // [WHEN] The card is validated
        SentryCapture.Start();
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, _DeviceIdTok, EntryNo);
        SentryCapture.Stop();
        if not ContinueInDirectMode() then
            exit;
        // [THEN] The history row and the result carry 5100 with the invalid-answer message, after one GET, and one error goes to Sentry
        AssertValidationStored('W3.a', EntryNo, '5100', _InvalidAnswerMessageTok);
        AssertReturnedState('W3.a', Result, 5100, _InvalidAnswerMessageTok);
        AssertOneDirectRequest('W3.a', _ValidatePathTok);
        _Assert.AreEqual(1, SentryCapture.ExceptionCount(), 'W3.a: Sentry errors of an answer without state');

        // [GIVEN] W3.b: DocLX answers 200 with the HTML body <html>maintenance</html>
        ResetCapture(200, 'OK', '<html>maintenance</html>');
        // [WHEN] The card is validated
        SentryCapture.Start();
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, _DeviceIdTok, EntryNo);
        SentryCapture.Stop();
        // [THEN] The history row and the result carry 5100 with the invalid-answer message, after one GET, and one error goes to Sentry
        AssertValidationStored('W3.b', EntryNo, '5100', _InvalidAnswerMessageTok);
        AssertReturnedState('W3.b', Result, 5100, _InvalidAnswerMessageTok);
        AssertOneDirectRequest('W3.b', _ValidatePathTok);
        _Assert.AreEqual(1, SentryCapture.ExceptionCount(), 'W3.b: Sentry errors of an HTML answer');

        // [GIVEN] W3.c: DocLX answers 200 with state 523 Card already redeemed
        ResetCapture(200, 'OK', '{"state":{"code":523,"message":"Card already redeemed"}}');
        // [WHEN] The card is validated
        SentryCapture.Start();
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, _DeviceIdTok, EntryNo);
        SentryCapture.Stop();
        RemoveInjectedSecrets();
        // [THEN] The history row and the result keep 523 and the DocLX message, and nothing goes to Sentry, because 523 is a business answer
        AssertValidationStored('W3.c', EntryNo, '523', 'Card already redeemed');
        AssertReturnedState('W3.c', Result, 523, 'Card already redeemed');
        AssertOneDirectRequest('W3.c', _ValidatePathTok);
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), 'W3.c: Sentry payloads of a business answer');
    end;

    [Test]
    procedure WrapperValidateOfNonAsciiCardStores5100()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        History: Record "NPR DocLXCityCardHistory";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        ExpectedMessage: Text;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation of a card number whose padded data is 257 bytes stores and returns 5100, sends no request and reports nothing to Sentry.
        InitializeWrapper();
        if not ContinueInDirectMode() then
            exit;
        // [GIVEN] W4: the card number 12345678901234Ø (15 characters, 16 UTF-8 bytes)
        ExpectedMessage := _FailedPrefixTok + 'The city card data cannot be encrypted, because its length is not a multiple of 16 bytes.:';

        // [WHEN] That card is validated
        SentryCapture.Start();
        Result := DocLXCityCard.ValidateCityCard('12345678901234Ø', _CityCodeTok, _LocationCodeTok, _DeviceIdTok, EntryNo);
        SentryCapture.Stop();
        RemoveInjectedSecrets();

        // [THEN] The result carries the full 113-character message, and the history row its first 100 characters
        _Assert.AreEqual(113, StrLen(ExpectedMessage), 'W4: length of the expected message');
        AssertReturnedState('W4', Result, 5100, ExpectedMessage);
        AssertValidationStored('W4', EntryNo, '5100', CopyStr(ExpectedMessage, 1, MaxStrLen(History.ValidationResultMessage)));

        // [THEN] No request goes out and nothing goes to Sentry, because the card number is a caller input error
        _Assert.AreEqual(0, _CapturedUrls.Count(), 'W4: requests sent');
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), 'W4: Sentry payloads of a caller input error');
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure WrapperRedeemStoresAnswerAndRedeemsOnce()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        History: Record "NPR DocLXCityCardHistory";
        Result: JsonObject;
        ResultText: Text;
        HistoryEntryNo: Integer;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption that DocLX answers with 200 and state OK stores and returns the answer, and a second redemption of the card finds no open row.
        InitializeWrapper();
        // [GIVEN] W5: a history row validated with code 200 at 2026-12-11T13:45:12Z on device POS01, and DocLX answers 200 with state OK
        HistoryEntryNo := CreateHistoryRow(_StoredTimeTok, _DeviceIdTok, '200', '');
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is redeemed
        SentryCapture.Start();
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        SentryCapture.Stop();
        if not ContinueInDirectMode() then
            exit;

        // [THEN] The history row holds redemption code 200, message OK and a redeemed date-time, and nothing goes to Sentry
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), 'W5: Sentry payloads of a successful redemption');
        AssertRedemptionStored('W5', HistoryEntryNo, '200', 'OK');
        History.Get(HistoryEntryNo);
        _Assert.AreNotEqual(0DT, History.RedeemedAtDateTime, 'W5: redeemed date-time is set');

        // [THEN] The result is the DocLX body for that row, after one GET to the DocLX redeem path
        Result.WriteTo(ResultText);
        _Assert.AreEqual(NormalizedJson(_StateOkBodyTok), ResultText, 'W5: returned result is the DocLX body');
        _Assert.AreEqual(HistoryEntryNo, EntryNo, 'W5: returned entry number');
        AssertOneDirectRequest('W5', _RedeemPathTok);

        // [WHEN] The card is redeemed a second time
        ResetCapture(200, 'OK', _StateOkBodyTok);
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The second redemption returns 5200 not found and entry number -1, and sends no request
        AssertReturnedState('W5 second', Result, 5200, StrSubstNo('Card validation entry not found for card: %1', CardNo()));
        _Assert.AreEqual(-1, EntryNo, 'W5 second: returned entry number');
        _Assert.AreEqual(0, _CapturedUrls.Count(), 'W5 second: requests sent');
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure WrapperRedeemPicksTheLastOpenRow()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        RedeemedEntryNo: Integer;
        RejectedEntryNo: Integer;
        FirstOpenEntryNo: Integer;
        LastOpenEntryNo: Integer;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption updates only the open row with the highest entry number, and no other row of the card.
        InitializeWrapper();
        // [GIVEN] W6: four rows of the card: validated 200 and redeemed 200, two rows validated 200 and not redeemed, and the newest row validated 523
        RedeemedEntryNo := CreateHistoryRow(_StoredTimeTok, _DeviceIdTok, '200', '200');
        FirstOpenEntryNo := CreateHistoryRow(_StoredTimeTok, _DeviceIdTok, '200', '');
        LastOpenEntryNo := CreateHistoryRow(_StoredTimeTok, _DeviceIdTok, '200', '');
        RejectedEntryNo := CreateHistoryRow(_StoredTimeTok, _DeviceIdTok, '523', '');
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is redeemed
        SentryCapture.Start();
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        SentryCapture.Stop();
        if not ContinueInDirectMode() then
            exit;
        RemoveInjectedSecrets();

        // [THEN] Only the last open row holds the redemption, the other rows keep every result value, and nothing goes to Sentry
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), 'W6: Sentry payloads of a successful redemption');
        _Assert.AreEqual(LastOpenEntryNo, EntryNo, 'W6: returned entry number');
        AssertRedemptionStored('W6 last open row', LastOpenEntryNo, '200', 'OK');
        AssertRowUnchanged('W6 first open row', FirstOpenEntryNo, '200', '');
        AssertRowUnchanged('W6 rejected row', RejectedEntryNo, '523', '');
        AssertRowUnchanged('W6 redeemed row', RedeemedEntryNo, '200', '200');
        AssertOneDirectRequest('W6', _RedeemPathTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure WrapperRedeemStores5200OnHttpError()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        History: Record "NPR DocLXCityCardHistory";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        HistoryEntryNo: Integer;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption that DocLX answers with 500 stores and returns 5200 after one request, reports the failure to Sentry and closes the row.
        InitializeWrapper();
        // [GIVEN] W7: a history row validated with code 200 on device POS01, and DocLX answers 500 Internal Server Error
        HistoryEntryNo := CreateHistoryRow(_StoredTimeTok, _DeviceIdTok, '200', '');
        ResetCapture(500, 'Internal Server Error', '');

        // [WHEN] The card is redeemed
        SentryCapture.Start();
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        SentryCapture.Stop();
        if not ContinueInDirectMode() then
            exit;

        // [THEN] The history row and the result carry 5200 with the status and reason and a redeemed date-time, after one GET to the DocLX redeem path
        AssertRedemptionStored('W7', HistoryEntryNo, '5200', _Status500MessageTok);
        AssertReturnedState('W7', Result, 5200, _Status500MessageTok);
        History.Get(HistoryEntryNo);
        _Assert.AreNotEqual(0DT, History.RedeemedAtDateTime, 'W7: redeemed date-time is set');
        AssertOneDirectRequest('W7', _RedeemPathTok);

        // [THEN] One error goes to Sentry for the failed direct redeem call
        _Assert.AreEqual(1, SentryCapture.ExceptionCount(), 'W7: Sentry errors of a failed redemption');
        _Assert.IsTrue(SentryCapture.Contains(StrSubstNo('direct redeem call for city %1 failed and stored result code 5200', _CityCodeTok)), 'W7: Sentry error text of a failed redemption');

        // [WHEN] The card is redeemed a second time
        ResetCapture(200, 'OK', _StateOkBodyTok);
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The failed row is closed: the second redemption returns 5200 not found and sends no request
        AssertReturnedState('W7 second', Result, 5200, StrSubstNo('Card validation entry not found for card: %1', CardNo()));
        _Assert.AreEqual(0, _CapturedUrls.Count(), 'W7 second: requests sent');
    end;

    [Test]
    procedure WrapperRedeemWithoutDeviceIdStores5200()
    var
        HistoryEntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption of a row without a device id stores and returns 5200, sends no request and reports nothing to Sentry.
        InitializeWrapper();
        if not ContinueInDirectMode() then
            exit;
        // [GIVEN] W8: a history row validated with code 200 at 2026-12-11T13:45:12Z with an empty device id
        HistoryEntryNo := CreateHistoryRow(_StoredTimeTok, '', '200', '');
        // [WHEN] The card is redeemed
        // [THEN] The history row and the result carry 5200 with the message of the device id check, no request goes out and nothing goes to Sentry
        RedeemAndAssertInputError('W8', HistoryEntryNo, 'A device ID is required to redeem a city card.');
    end;

    [Test]
    procedure WrapperRedeemWithBadStoredTimeStores5200()
    var
        HistoryEntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption of a row whose stored validation time is not a date stores and returns 5200, sends no request and reports nothing to Sentry.
        InitializeWrapper();
        if not ContinueInDirectMode() then
            exit;
        // [GIVEN] W9: a history row validated with code 200 on device POS01 whose stored validation time is not-a-date
        HistoryEntryNo := CreateHistoryRow('not-a-date', _DeviceIdTok, '200', '');
        // [WHEN] The card is redeemed
        // [THEN] The history row and the result carry 5200 with the message of the time check, no request goes out and nothing goes to Sentry
        RedeemAndAssertInputError('W9', HistoryEntryNo, 'The stored validation time is not a valid date and time.');
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure WrapperCheckServiceUsesTheDocLXHealthcheck()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        ShownText: Text;
        HostName: Text;
    begin
        // [SCENARIO] In direct mode Check Service sends one GET to the healthcheck path of the host it reports, shows success for the DocLX state answer and fails for a 404 answer.
        InitializeWrapper();
        // [GIVEN] W10: DocLX answers 200 with its state JSON, as it does for a request it cannot decrypt
        ResetCapture(200, 'OK', _InvalidParamsBodyTok);

        // [WHEN] The user runs Check Service on the city
        ShownText := DocLXCityCard.CheckService(_CityCodeTok);
        if not ContinueInDirectMode() then
            exit;

        // [THEN] The text shows success for a host that is not empty, and the one GET went to the healthcheck path of that host
        _Assert.IsTrue(ShownText.StartsWith('DocLX at '), StrSubstNo('W10: shown text starts with DocLX at, got %1', ShownText));
        _Assert.IsTrue(ShownText.EndsWith(' answered the check. The service can be reached.'), StrSubstNo('W10: shown text reports success, got %1', ShownText));
        HostName := CopyStr(ShownText, StrLen('DocLX at ') + 1, StrLen(ShownText) - StrLen('DocLX at ') - StrLen(' answered the check. The service can be reached.'));
        _Assert.AreNotEqual('', HostName, 'W10: host in the shown text');
        _Assert.AreEqual(1, _CapturedUrls.Count(), 'W10: requests sent by Check Service');
        _Assert.AreEqual(1, _CapturedGetCount, 'W10: GET requests sent by Check Service');
        _Assert.AreEqual(0, _CapturedQueryParameterCount, 'W10: query parameters on the Check Service request');
        _Assert.AreEqual('https://' + HostName + _ValidatePathTok + 'healthcheck', FirstCapturedUrl(), 'W10: Check Service request URL');

        // [GIVEN] W10.b: the host answers 404 Not Found with an HTML page
        ResetCapture(404, 'Not Found', '<html>');
        // [WHEN] The user runs Check Service on the city
        asserterror DocLXCityCard.CheckService(_CityCodeTok);
        // [THEN] Check Service fails with the HTTP status
        _Assert.AreEqual('The check of DocLX at ' + HostName + ' failed: 404 - Not Found', GetLastErrorText(), 'W10.b: error of a 404 answer');

        // [GIVEN] W10.c: the host answers 200 OK with an HTML page; the setup is made again, because asserterror rolled it back
        InitializeWrapper();
        ResetCapture(200, 'OK', '<html>');
        // [WHEN] The user runs Check Service on the city
        asserterror DocLXCityCard.CheckService(_CityCodeTok);
        // [THEN] Check Service fails, because the answer is not the DocLX state JSON
        _Assert.AreEqual('The check of DocLX at ' + HostName + ' failed: ' + _InvalidAnswerTok, GetLastErrorText(), 'W10.c: error of an HTML answer');
        RemoveInjectedSecrets();
    end;

    [Test]
    procedure WrapperValidateWithoutHostSecretStores5100()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation for a city whose host secret is missing stores and returns 5100, raises no error, sends no request and reports to Sentry.
        InitializeWrapper();
        if not ContinueInDirectMode() then
            exit;
        RemoveInjectedSecrets();
        // [GIVEN] W11: an Oslo production city, whose secrets exist neither in Key Vault nor as injected secrets
        CreateOsloProdSetup();

        // [WHEN] A card is validated in that city
        SentryCapture.Start();
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _OsloCityCodeTok, _OsloLocationCodeTok, _DeviceIdTok, EntryNo);
        SentryCapture.Stop();

        // [THEN] The history row and the result carry 5100 with the name of the missing host secret, no request goes out, and one error goes to Sentry
        AssertValidationStored('W11', EntryNo, '5100', _MissingOsloHostMessageTok);
        AssertReturnedState('W11', Result, 5100, _MissingOsloHostMessageTok);
        _Assert.AreEqual(0, _CapturedUrls.Count(), 'W11: requests sent');
        _Assert.AreEqual(1, SentryCapture.ExceptionCount(), 'W11: Sentry errors of a validation without the host secret');
    end;
    #endregion

    #region Handler and fixture
    [HttpClientHandler]
    procedure AnswerDocLX(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    begin
        _CapturedUrls.Add(Request.Path());
        if Request.RequestType() = HttpRequestType::Get then
            _CapturedGetCount += 1;
        _CapturedQueryParameterCount += Request.QueryParameters().Count();
        Response.HttpStatusCode := _AnswerStatus;
        Response.ReasonPhrase := _AnswerReason;
        Response.Content.WriteFrom(_AnswerBody);
        exit(false);
    end;

    local procedure RedeemAndAssertPayload(RowId: Text; StoredTime: Text[30]; ExpectedRedeemDate: Text; JsCipherBase64: Text)
    var
        Client: Codeunit "NPR DocLX City Card Client";
        Result: JsonObject;
    begin
        ResetCapture(200, 'OK', _StateOkBodyTok);
        Client.Redeem(_HostTok, Client.CheckAndWrapCipherKey(_CipherKeyTok), CardNo(), 1001, StoredTime, _DeviceIdTok, Result);
        AssertRedeemPayload(RowId, ExpectedRedeemDate, JsCipherBase64);
    end;

    local procedure ResetCapture(Status: Integer; Reason: Text; Body: Text)
    begin
        Clear(_CapturedUrls);
        _CapturedGetCount := 0;
        _CapturedQueryParameterCount := 0;
        _AnswerStatus := Status;
        _AnswerReason := Reason;
        _AnswerBody := Body;
    end;

    local procedure CardNo(): Code[20]
    begin
        exit('1234567890123456');
    end;

    local procedure FirstCapturedUrl(): Text
    begin
        if _CapturedUrls.Count() = 0 then
            exit('');
        exit(_CapturedUrls.Get(1));
    end;

    local procedure NormalizedJson(JsonText: Text) Normalized: Text
    var
        JsonObj: JsonObject;
    begin
        JsonObj.ReadFrom(JsonText);
        JsonObj.WriteTo(Normalized);
    end;

    local procedure InitializeWrapper()
    begin
        RemoveInjectedSecrets();
        CreateDocLXSetup();
        InjectSecret('DocLXCityCardCopenhagenDemoHost', _HostTok);
        InjectSecret('DocLXCityCardCopenhagenDemoCipherKey', _CipherKeyTok);
        InjectSecret('DocLXCityCardProxyUrlCode', 'test-code');
        InjectSecret('DocLXCityCardHelloUrlCode', 'test-code');
        ResetCapture(0, '', '');
    end;

    local procedure ContinueInDirectMode(): Boolean
    var
        FeatureFlagsManagement: Codeunit "NPR Feature Flags Management";
    begin
        if FeatureFlagsManagement.IsEnabled(_DirectCallFlagTok) then
            exit(true);
        RemoveInjectedSecrets();
        exit(false);
    end;

    local procedure CreateDocLXSetup()
    var
        CityCardSetup: Record "NPR DocLXCityCardSetup";
        CityCardLocation: Record "NPR DocLXCityCardLocation";
        History: Record "NPR DocLXCityCardHistory";
    begin
        if not CityCardSetup.Get(_CityCodeTok) then begin
            CityCardSetup.Init();
            CityCardSetup.Code := _CityCodeTok;
            CityCardSetup.Insert();
        end;
        CityCardSetup.City := Enum::"NPR DocLXCities"::COPENHAGEN;
        CityCardSetup.Environment := CityCardSetup.Environment::DEMO;
        CityCardSetup.Modify();

        if not CityCardLocation.Get(_CityCodeTok, _LocationCodeTok) then begin
            CityCardLocation.Init();
            CityCardLocation.CityCode := _CityCodeTok;
            CityCardLocation.Code := _LocationCodeTok;
            CityCardLocation.Insert();
        end;
        CityCardLocation.CityCardLocationId := 1001;
        CityCardLocation.CouponSelection := CityCardLocation.CouponSelection::ITEM;
        CityCardLocation.Modify();

        History.SetRange(CityCode, _CityCodeTok);
        if not History.IsEmpty() then
            History.DeleteAll();
    end;

    local procedure CreateOsloProdSetup()
    var
        CityCardSetup: Record "NPR DocLXCityCardSetup";
        CityCardLocation: Record "NPR DocLXCityCardLocation";
        History: Record "NPR DocLXCityCardHistory";
    begin
        if not CityCardSetup.Get(_OsloCityCodeTok) then begin
            CityCardSetup.Init();
            CityCardSetup.Code := _OsloCityCodeTok;
            CityCardSetup.Insert();
        end;
        CityCardSetup.City := Enum::"NPR DocLXCities"::OSLO;
        CityCardSetup.Environment := CityCardSetup.Environment::PRODUCTION;
        CityCardSetup.Modify();

        if not CityCardLocation.Get(_OsloCityCodeTok, _OsloLocationCodeTok) then begin
            CityCardLocation.Init();
            CityCardLocation.CityCode := _OsloCityCodeTok;
            CityCardLocation.Code := _OsloLocationCodeTok;
            CityCardLocation.Insert();
        end;
        CityCardLocation.CityCardLocationId := 1001;
        CityCardLocation.CouponSelection := CityCardLocation.CouponSelection::ITEM;
        CityCardLocation.Modify();

        History.SetRange(CityCode, _OsloCityCodeTok);
        if not History.IsEmpty() then
            History.DeleteAll();
    end;

    local procedure CreateHistoryRow(StoredTime: Text[30]; DeviceId: Code[10]; ValidationCode: Code[10]; RedemptionCode: Code[10]): Integer
    var
        History: Record "NPR DocLXCityCardHistory";
    begin
        History.Init();
        History.EntryNo := 0;
        History.CardNumber := CardNo();
        History.CityCode := _CityCodeTok;
        History.LocationCode := _LocationCodeTok;
        History.POSUnitNo := DeviceId;
        History.ValidatedAtDateTimeUtc := StoredTime;
        History.ValidationResultCode := ValidationCode;
        History.RedemptionResultCode := RedemptionCode;
        History.Insert();
        exit(History.EntryNo);
    end;

    local procedure RedeemAndAssertInputError(RowId: Text; HistoryEntryNo: Integer; ExpectedError: Text)
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        SentryCapture.Start();
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        SentryCapture.Stop();
        RemoveInjectedSecrets();
        AssertRedemptionStored(RowId, HistoryEntryNo, '5200', _FailedPrefixTok + ExpectedError + ':');
        AssertReturnedState(RowId, Result, 5200, _FailedPrefixTok + ExpectedError + ':');
        _Assert.AreEqual(0, _CapturedUrls.Count(), StrSubstNo('%1: requests sent', RowId));
        _Assert.AreEqual(0, SentryCapture.PayloadCount(), StrSubstNo('%1: Sentry payloads of a caller input error', RowId));
    end;

    local procedure W1Body(): Text
    begin
        exit('{"state":{"code":200,"message":"OK"},"data":{"article_id":"A1","article_name":"Museum","shop_key":"SHOP1","category_name":"Museums","activation_date":"2026-12-11","valid_until":"2026-12-12","valid_time_span":24}}');
    end;

    local procedure InjectSecret(SecretName: Text; SecretValue: Text)
    var
        SandboxSecretInjection: Codeunit "NPR Sandbox Secret Injection";
    begin
        SandboxSecretInjection.AddSecret(SecretName, SecretValue);
        if not _InjectedSecretNames.Contains(SecretName) then
            _InjectedSecretNames.Add(SecretName);
    end;

    local procedure RemoveInjectedSecrets()
    var
        SandboxSecretInjection: Codeunit "NPR Sandbox Secret Injection";
        SecretName: Text;
        SecretValue: Text;
    begin
        foreach SecretName in _InjectedSecretNames do
            if SandboxSecretInjection.TryGetSecret(SecretName, SecretValue) then
                SandboxSecretInjection.RemoveSecret(SecretName);
        Clear(_InjectedSecretNames);
    end;
    #endregion

    #region Assertions
    local procedure AssertRedeemPayload(RowId: Text; ExpectedRedeemDate: Text; JsCipherBase64: Text)
    var
        CipherBase64: Text;
        IvBase64: Text;
    begin
        _Assert.AreEqual(1, _CapturedUrls.Count(), StrSubstNo('%1: requests sent by one redemption', RowId));
        _Assert.AreEqual(1, _CapturedGetCount, StrSubstNo('%1: GET requests sent by one redemption', RowId));
        _Assert.AreEqual(0, _CapturedQueryParameterCount, StrSubstNo('%1: query parameters on the redeem request', RowId));
        DecodeEnvelope(RowId, _CapturedUrls.Get(1), _RedeemUrlTok, CipherBase64, IvBase64);
        AssertIvIsHex(RowId, IvBase64);
        AssertDecryptsTo(RowId, CipherBase64, IvBase64, StrSubstNo(_RedeemJsonTok, CardNo(), ExpectedRedeemDate), 256, JsCipherBase64);
    end;

    local procedure AssertOneDirectRequest(RowId: Text; PathTok: Text)
    begin
        _Assert.AreEqual(1, _CapturedUrls.Count(), StrSubstNo('%1: requests sent', RowId));
        _Assert.AreEqual(1, _CapturedGetCount, StrSubstNo('%1: GET requests sent', RowId));
        _Assert.AreEqual(0, _CapturedQueryParameterCount, StrSubstNo('%1: query parameters on the request', RowId));
        _Assert.IsTrue(FirstCapturedUrl().Contains(PathTok), StrSubstNo('%1: request URL contains %2, got %3', RowId, PathTok, FirstCapturedUrl()));
    end;

    local procedure AssertValidationStored(RowId: Text; EntryNo: Integer; ExpectedCode: Code[10]; ExpectedMessage: Text)
    var
        History: Record "NPR DocLXCityCardHistory";
    begin
        _Assert.IsTrue(History.Get(EntryNo), StrSubstNo('%1: history row %2 of the validation exists', RowId, EntryNo));
        _Assert.AreEqual(ExpectedCode, History.ValidationResultCode, StrSubstNo('%1: stored validation code', RowId));
        _Assert.AreEqual(ExpectedMessage, History.ValidationResultMessage, StrSubstNo('%1: stored validation message', RowId));
    end;

    local procedure AssertRedemptionStored(RowId: Text; HistoryEntryNo: Integer; ExpectedCode: Code[10]; ExpectedMessage: Text)
    var
        History: Record "NPR DocLXCityCardHistory";
    begin
        _Assert.IsTrue(History.Get(HistoryEntryNo), StrSubstNo('%1: history row %2 of the redemption exists', RowId, HistoryEntryNo));
        _Assert.AreEqual(ExpectedCode, History.RedemptionResultCode, StrSubstNo('%1: stored redemption code', RowId));
        _Assert.AreEqual(ExpectedMessage, History.RedemptionResultMessage, StrSubstNo('%1: stored redemption message', RowId));
    end;

    local procedure AssertRowUnchanged(RowId: Text; HistoryEntryNo: Integer; ValidationCode: Code[10]; RedemptionCode: Code[10])
    var
        History: Record "NPR DocLXCityCardHistory";
    begin
        History.Get(HistoryEntryNo);
        _Assert.AreEqual(ValidationCode, History.ValidationResultCode, StrSubstNo('%1: stored validation code', RowId));
        _Assert.AreEqual('', History.ValidationResultMessage, StrSubstNo('%1: stored validation message', RowId));
        _Assert.AreEqual(RedemptionCode, History.RedemptionResultCode, StrSubstNo('%1: stored redemption code', RowId));
        _Assert.AreEqual('', History.RedemptionResultMessage, StrSubstNo('%1: stored redemption message', RowId));
        _Assert.AreEqual(0DT, History.RedeemedAtDateTime, StrSubstNo('%1: redeemed date-time', RowId));
        _Assert.AreEqual(_StoredTimeTok, History.ValidatedAtDateTimeUtc, StrSubstNo('%1: stored validation time', RowId));
        _Assert.AreEqual(_DeviceIdTok, History.POSUnitNo, StrSubstNo('%1: stored POS unit', RowId));
    end;

    local procedure AssertReturnedState(RowId: Text; Result: JsonObject; ExpectedCode: Integer; ExpectedMessage: Text)
    var
        ReturnedCode: Integer;
        ReturnedMessage: Text;
    begin
        ReadReturnedState(Result, ReturnedCode, ReturnedMessage);
        _Assert.AreEqual(ExpectedCode, ReturnedCode, StrSubstNo('%1: returned state code', RowId));
        _Assert.AreEqual(ExpectedMessage, ReturnedMessage, StrSubstNo('%1: returned state message', RowId));
    end;

    local procedure ReadReturnedState(Result: JsonObject; var ReturnedCode: Integer; var ReturnedMessage: Text)
    var
        Token: JsonToken;
    begin
        if Result.SelectToken('state.code', Token) then
            if Token.IsValue() then
                ReturnedCode := Token.AsValue().AsInteger();
        if Result.SelectToken('state.message', Token) then
            if Token.IsValue() then
                ReturnedMessage := Token.AsValue().AsText();
    end;

    local procedure AssertOneRequestTo(RowId: Text; RequestCount: Integer; RequestUrl: Text; ExpectedPrefix: Text)
    begin
        _Assert.AreEqual(1, RequestCount, StrSubstNo('%1: requests sent', RowId));
        _Assert.IsTrue(RequestUrl.StartsWith(ExpectedPrefix), StrSubstNo('%1: request URL starts with %2, got %3', RowId, ExpectedPrefix, RequestUrl));
    end;

    local procedure DecodeEnvelope(RowId: Text; Url: Text; ExpectedPrefix: Text; var CipherBase64: Text; var IvBase64: Text)
    var
        Base64Convert: Codeunit "Base64 Convert";
        Envelope: JsonObject;
        Token: JsonToken;
        EnvelopeText: Text;
    begin
        _Assert.IsTrue(Url.StartsWith(ExpectedPrefix), StrSubstNo('%1: request URL starts with %2, got %3', RowId, ExpectedPrefix, Url));
        EnvelopeText := Base64Convert.FromBase64(CopyStr(Url, StrLen(ExpectedPrefix) + 1));
        _Assert.IsTrue(Envelope.ReadFrom(EnvelopeText), StrSubstNo('%1: the decoded envelope is JSON, got %2', RowId, EnvelopeText));
        _Assert.IsTrue(Envelope.Get('value', Token), StrSubstNo('%1: the envelope has the key value, got %2', RowId, EnvelopeText));
        CipherBase64 := Token.AsValue().AsText();
        _Assert.IsTrue(Envelope.Get('iv', Token), StrSubstNo('%1: the envelope has the key iv, got %2', RowId, EnvelopeText));
        IvBase64 := Token.AsValue().AsText();
        _Assert.AreEqual(StrSubstNo(_EnvelopeTok, CipherBase64, IvBase64), EnvelopeText, StrSubstNo('%1: envelope text with value then iv and no spaces', RowId));
    end;

    local procedure AssertIvIsHex(RowId: Text; IvBase64: Text) IvText: Text
    var
        Base64Convert: Codeunit "Base64 Convert";
    begin
        IvText := Base64Convert.FromBase64(IvBase64);
        _Assert.AreEqual(16, StrLen(IvText), StrSubstNo('%1: IV length in characters, IV %2', RowId, IvText));
        _Assert.AreEqual('', DelChr(IvText, '=', '0123456789abcdef'), StrSubstNo('%1: IV characters outside 0123456789abcdef, IV %2', RowId, IvText));
    end;

    local procedure AssertDecryptsTo(RowId: Text; CipherBase64: Text; IvBase64: Text; ExpectedJson: Text; ExpectedByteCount: Integer; JsCipherBase64: Text)
    begin
        _Assert.AreEqual(ExpectedJson, Decrypt(CipherBase64, IvBase64), StrSubstNo('%1: decrypted plaintext before the zero bytes', RowId));
        _Assert.AreEqual(ExpectedByteCount, CipherByteCount(CipherBase64), StrSubstNo('%1: plaintext byte count, the JSON followed by zero bytes', RowId));
#if not BC27
        _Assert.AreEqual(DecryptBytesBase64(JsCipherBase64, _JsIvTok), DecryptBytesBase64(CipherBase64, IvBase64), StrSubstNo('%1: plaintext bytes equal the bytes of the JS function', RowId));
#endif
    end;

    local procedure AssertJsVectorDecrypts(CipherBase64: Text; ExpectedJson: Text)
    begin
        _Assert.AreEqual(ExpectedJson, Decrypt(CipherBase64, _JsIvTok), 'The decryption check must reproduce the plaintext of the JS vector');
        _Assert.AreEqual(256, CipherByteCount(CipherBase64), 'The decryption check must count 256 bytes for the JS vector');
    end;

    local procedure Decrypt(CipherBase64: Text; IvBase64: Text): Text
    var
        Rijndael: Codeunit "Rijndael Cryptography";
        Base64Convert: Codeunit "Base64 Convert";
    begin
        Rijndael.InitRijndaelProvider();
        Rijndael.SetBlockSize(128);
        Rijndael.SetCipherMode('CBC');
        Rijndael.SetPaddingMode('None');
        Rijndael.SetEncryptionData(Base64Convert.ToBase64(_CipherKeyTok, TextEncoding::UTF8), IvBase64);
        exit(Rijndael.Decrypt(CipherBase64));
    end;

#if not BC27
    local procedure DecryptBytesBase64(CipherBase64: Text; IvBase64: Text): Text
    var
        Rijndael: Codeunit "Rijndael Cryptography";
        Base64Convert: Codeunit "Base64 Convert";
    begin
        Rijndael.InitRijndaelProvider();
        Rijndael.SetBlockSize(128);
        Rijndael.SetCipherMode('CBC');
        Rijndael.SetPaddingMode('None');
        Rijndael.SetEncryptionData(Base64Convert.ToBase64(_CipherKeyTok, TextEncoding::UTF8), IvBase64);
        exit(Rijndael.DecryptBinaryData(CipherBase64));
    end;

#endif
    local procedure CipherByteCount(CipherBase64: Text): Integer
    var
        Base64Convert: Codeunit "Base64 Convert";
        TempBlob: Codeunit "Temp Blob";
        CipherOutStream: OutStream;
    begin
        TempBlob.CreateOutStream(CipherOutStream);
        Base64Convert.FromBase64(CipherBase64, CipherOutStream);
        exit(TempBlob.Length());
    end;
    #endregion
}
