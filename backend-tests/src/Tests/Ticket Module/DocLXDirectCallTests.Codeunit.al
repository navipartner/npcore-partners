// [FEATURE] DocLX City Card direct call
codeunit 85724 "NPR DocLX Direct Call Tests"
{
    Access = Internal;
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _DirectMode: Boolean;
        _CapturedUrls: List of [Text];
        _CapturedGetCount: Integer;
        _CapturedQueryParameterCount: Integer;
        _AnswerStatus: Integer;
        _AnswerReason: Text;
        _AnswerBody: Text;
        _InjectedSecretNames: List of [Text];
        _DirectCallFlagTok: Label 'docLxCityCardDirectCall', Locked = true;
        _CityCodeTok: Label 'DLXTEST', Locked = true;
        _LocationCodeTok: Label 'DLXLOC', Locked = true;
        _HostSecretTok: Label 'DocLXCityCardOsloProdHost', Locked = true;
        _CipherKeySecretTok: Label 'DocLXCityCardOsloProdCipherKey', Locked = true;
        _CipherKeyTok: Label '0123456789ABCDEF0123456789ABCDEF', Locked = true;
        _ValidateUrlTok: Label 'https://host.example.com/v1.1/coupon/validate/', Locked = true;
        _RedeemUrlTok: Label 'https://host.example.com/v1.1/coupon/redeem/', Locked = true;
        _FunctionHostTok: Label 'npdoclxcitycardapi.azurewebsites.net', Locked = true;
        _FailedPrefixTok: Label 'Card validation failed ', Locked = true;
        _StateOkBodyTok: Label '{"state":{"code":200,"message":"OK"}}', Locked = true;
        _EnvelopeTok: Label '{"value":"%1","iv":"%2"}', Locked = true;
        _ValidateJsonTok: Label '{"coupon_key":"%1","location_id":1001}', Locked = true;
        _RedeemJsonTok: Label '{"coupon_key":"%1","redeem_date":%2,"location_id":1001,"device_key":"POS01"}', Locked = true;
        _ReachableTok: Label 'DocLX at host.example.com answered the check. The service can be reached.', Locked = true;
        _CheckFailedTok: Label 'The check of DocLX at host.example.com failed: %1', Locked = true;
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
    procedure DirectValidateSendsOneEncryptedGetToDocLX()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        CipherBase64: Text;
        IvBase64: Text;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation sends one GET to the DocLX host of the setup's city and environment, whose envelope decrypts to the card and location JSON followed by zero bytes to 256 bytes.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] The decryption check of this codeunit reproduces the JS validate vector with the fixed IV 0123456789abcdef
        AssertJsVectorDecrypts(_JsValidateCipherTok, StrSubstNo(_ValidateJsonTok, CardNo()));

        // [GIVEN] S1.a, S2.a: the Oslo production fixture with card 1234567890123456 and DocLX location id 1001, and DocLX answers 200 with state OK
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is validated
        DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] One GET goes to the DocLX validate address and none to the function
        _Assert.AreEqual(1, _CapturedUrls.Count(), 'S1.a: requests sent by one validation');
        _Assert.AreEqual(1, _CapturedGetCount, 'S1.a: GET requests sent by one validation');
        _Assert.IsTrue(_CapturedUrls.Get(1).StartsWith(_ValidateUrlTok), StrSubstNo('S1.a: request URL starts with %1, got %2', _ValidateUrlTok, _CapturedUrls.Get(1)));
        _Assert.IsFalse(_CapturedUrls.Get(1).Contains(_FunctionHostTok), StrSubstNo('S1.a: no request to %1, got %2', _FunctionHostTok, _CapturedUrls.Get(1)));

        // [THEN] The envelope holds value then iv, the IV is 16 lowercase hex characters, and the value decrypts to the validate JSON followed by 204 zero bytes
        _Assert.AreEqual(0, _CapturedQueryParameterCount, 'S2.a: query parameters on the validate request');
        DecodeEnvelope('S2.a', _CapturedUrls.Get(1), _ValidateUrlTok, CipherBase64, IvBase64);
        AssertIvIsHex('S2.a', IvBase64);
        AssertDecryptsTo('S2.a', CipherBase64, IvBase64, StrSubstNo(_ValidateJsonTok, CardNo()), 256, _JsValidateCipherTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectValidateUsesNewIvPerRequest()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        FirstCipherBase64: Text;
        FirstIvBase64: Text;
        SecondCipherBase64: Text;
        SecondIvBase64: Text;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode two validations of the same card send two requests with different IVs.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] S2.b: the Oslo production fixture, and DocLX answers 200 with state OK to both validations of card 1234567890123456
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The same card is validated twice
        DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] Two requests went out, their IVs differ, and each ciphertext decrypts with its own IV
        _Assert.AreEqual(2, _CapturedUrls.Count(), 'S2.b: requests sent by two validations');
        DecodeEnvelope('S2.b', _CapturedUrls.Get(1), _ValidateUrlTok, FirstCipherBase64, FirstIvBase64);
        DecodeEnvelope('S2.b', _CapturedUrls.Get(2), _ValidateUrlTok, SecondCipherBase64, SecondIvBase64);
        _Assert.AreNotEqual(AssertIvIsHex('S2.b', FirstIvBase64), AssertIvIsHex('S2.b', SecondIvBase64), 'S2.b: IV of the second validation differs from the IV of the first');
        AssertDecryptsTo('S2.b first', FirstCipherBase64, FirstIvBase64, StrSubstNo(_ValidateJsonTok, CardNo()), 256, _JsValidateCipherTok);
        AssertDecryptsTo('S2.b second', SecondCipherBase64, SecondIvBase64, StrSubstNo(_ValidateJsonTok, CardNo()), 256, _JsValidateCipherTok);
    end;

    [Test]
    procedure DirectValidateWithoutHostSecretStores5100()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation without the host secret sends no request, stores and returns 5100 and raises no error.
        Initialize();
        if not _DirectMode then begin
            RemoveInjectedSecrets();
            exit;
        end;

        // [GIVEN] S2.c: the Oslo production fixture without the secret DocLXCityCardOsloProdHost
        RemoveSecret(_HostSecretTok);

        // [WHEN] The card is validated
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The history row and the result carry 5100 with the exact message of the check
        AssertValidateStores5100WithoutRequest('S2.c', EntryNo, Result, 'Failed to retrieve Azure KeyVault secret ' + _HostSecretTok);
    end;
    #endregion

    #region Redeem request
    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectRedeemRequestDecryptsToPayloadS3a()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode the redeem request of a row validated at 2026-12-11T13:45:12Z decrypts to redeem_date 1796996712.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] The decryption check of this codeunit reproduces the three JS redeem vectors with the fixed IV 0123456789abcdef
        AssertJsVectorDecrypts(_JsRedeemCipherTok, StrSubstNo(_RedeemJsonTok, CardNo(), '1796996712'));
        AssertJsVectorDecrypts(_JsRedeemFractionCipherTok, StrSubstNo(_RedeemJsonTok, CardNo(), '1796996712.78'));
        AssertJsVectorDecrypts(_JsRedeemMillisCipherTok, StrSubstNo(_RedeemJsonTok, CardNo(), '1796996712.123'));

        // [GIVEN] S3.a: a history row validated with code 200, no redemption code, device POS01 and the stored time 2026-12-11T13:45:12Z, and DocLX answers 200 with state OK
        CreateValidatedHistoryRow('2026-12-11T13:45:12Z', _DeviceIdTok);
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is redeemed
        DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] One GET goes to the DocLX redeem address, and its value decrypts to the redeem JSON with redeem_date 1796996712
        AssertRedeemPayload('S3.a', '1796996712', _JsRedeemCipherTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectRedeemRequestDecryptsToPayloadS3b()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode the redeem request of a row validated at 2026-12-11T13:45:12.780Z decrypts to redeem_date 1796996712.78.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] S3.b: a history row validated with code 200, no redemption code, device POS01 and the stored time 2026-12-11T13:45:12.780Z, and DocLX answers 200 with state OK
        CreateValidatedHistoryRow('2026-12-11T13:45:12.780Z', _DeviceIdTok);
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is redeemed
        DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] One GET goes to the DocLX redeem address, and its value decrypts to the redeem JSON with redeem_date 1796996712.78
        AssertRedeemPayload('S3.b', '1796996712.78', _JsRedeemFractionCipherTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectRedeemRequestDecryptsToPayloadS3c()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode the redeem request of a row validated at 2026-12-11T13:45:12.123Z decrypts to redeem_date 1796996712.123.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] S3.c: a history row validated with code 200, no redemption code, device POS01 and the stored time 2026-12-11T13:45:12.123Z, and DocLX answers 200 with state OK
        CreateValidatedHistoryRow('2026-12-11T13:45:12.123Z', _DeviceIdTok);
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is redeemed
        DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] One GET goes to the DocLX redeem address, and its value decrypts to the redeem JSON with redeem_date 1796996712.123
        AssertRedeemPayload('S3.c', '1796996712.123', _JsRedeemMillisCipherTok);
    end;
    #endregion

    #region DocLX answer
    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectValidateStoresDocLXAnswer()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        EntryNos: List of [Integer];
        RequestCounts: List of [Integer];
        RequestUrls: List of [Text];
        Results: List of [Text];
        Result: JsonObject;
        EntryNo: Integer;
        RowNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation stores and returns the DocLX answer when it is a 2xx JSON with an object state, and 5100 for every other answer, after exactly one request to DocLX.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] S4.a: DocLX answers 200 with state code 200, message OK and article A1 Museum valid for 24 hours
        ResetCapture(200, 'OK', S4aBody());
        // [WHEN] The card is validated
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        KeepValidateRow(Result, EntryNo, EntryNos, RequestCounts, RequestUrls, Results);

        // [GIVEN] S4.b: DocLX answers 500 Internal Server Error with a state OK body
        ResetCapture(500, 'Internal Server Error', _StateOkBodyTok);
        // [WHEN] The card is validated
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        KeepValidateRow(Result, EntryNo, EntryNos, RequestCounts, RequestUrls, Results);

        // [GIVEN] S4.c: DocLX answers 200 with a JSON body without state
        ResetCapture(200, 'OK', '{"result":"ok"}');
        // [WHEN] The card is validated
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        KeepValidateRow(Result, EntryNo, EntryNos, RequestCounts, RequestUrls, Results);

        // [GIVEN] S4.f: DocLX answers 200 with the HTML body <html>maintenance</html>
        ResetCapture(200, 'OK', '<html>maintenance</html>');
        // [WHEN] The card is validated
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        KeepValidateRow(Result, EntryNo, EntryNos, RequestCounts, RequestUrls, Results);

        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] S4.a stores code 200, message OK, article A1 Museum, time span 24, and returns the DocLX body after one request to DocLX
        RowNo := 1;
        AssertValidationStored('S4.a', EntryNos.Get(RowNo), '200', 'OK', false);
        AssertValidationArticle('S4.a', EntryNos.Get(RowNo), 'A1', 'Museum', 24);
        _Assert.AreEqual(NormalizedJson(S4aBody()), Results.Get(RowNo), 'S4.a: returned result is the DocLX body');
        AssertOneRequestTo('S4.a', RequestCounts.Get(RowNo), RequestUrls.Get(RowNo), _ValidateUrlTok);

        // [THEN] S4.b stores and returns 5100 with the status and reason, after one request to DocLX and no fallback
        RowNo := 2;
        AssertValidationStored('S4.b', EntryNos.Get(RowNo), '5100', 'Card validation failed 500 - Internal Server Error:', false);
        Result.ReadFrom(Results.Get(RowNo));
        AssertReturnedState('S4.b', Result, 5100, 'Card validation failed 500 - Internal Server Error:', false);
        AssertOneRequestTo('S4.b', RequestCounts.Get(RowNo), RequestUrls.Get(RowNo), _ValidateUrlTok);

        // [THEN] S4.c stores and returns 5100 with a message that starts with Card validation failed, after one request to DocLX
        RowNo := 3;
        AssertValidationStored('S4.c', EntryNos.Get(RowNo), '5100', _FailedPrefixTok, true);
        Result.ReadFrom(Results.Get(RowNo));
        AssertReturnedState('S4.c', Result, 5100, _FailedPrefixTok, true);
        AssertOneRequestTo('S4.c', RequestCounts.Get(RowNo), RequestUrls.Get(RowNo), _ValidateUrlTok);

        // [THEN] S4.f stores and returns 5100 with a message that starts with Card validation failed, after one request to DocLX
        RowNo := 4;
        AssertValidationStored('S4.f', EntryNos.Get(RowNo), '5100', _FailedPrefixTok, true);
        Result.ReadFrom(Results.Get(RowNo));
        AssertReturnedState('S4.f', Result, 5100, _FailedPrefixTok, true);
        AssertOneRequestTo('S4.f', RequestCounts.Get(RowNo), RequestUrls.Get(RowNo), _ValidateUrlTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectRedeemStoresDocLXAnswerS4d()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        History: Record "NPR DocLXCityCardHistory";
        Result: JsonObject;
        ResultText: Text;
        HistoryEntryNo: Integer;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption that DocLX answers with 200 and state OK stores and returns that answer and sets the redeemed date-time.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] S4.d: a history row validated with code 200 and device POS01, and DocLX answers 200 with state code 200 and message OK
        HistoryEntryNo := CreateValidatedHistoryRow(_StoredTimeTok, _DeviceIdTok);
        ResetCapture(200, 'OK', _StateOkBodyTok);

        // [WHEN] The card is redeemed
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] The history row holds redemption code 200, message OK and a redeemed date-time
        AssertRedemptionStored('S4.d', HistoryEntryNo, '200', 'OK', false);
        History.Get(HistoryEntryNo);
        _Assert.AreNotEqual(0DT, History.RedeemedAtDateTime, 'S4.d: redeemed date-time is set');

        // [THEN] The returned result is the DocLX body, after one request to the DocLX redeem address
        Result.WriteTo(ResultText);
        _Assert.AreEqual(NormalizedJson(_StateOkBodyTok), ResultText, 'S4.d: returned result is the DocLX body');
        AssertOneRequestTo('S4.d', _CapturedUrls.Count(), FirstCapturedUrl(), _RedeemUrlTok);
    end;

    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectRedeemStoresDocLXAnswerS4e()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        Result: JsonObject;
        HistoryEntryNo: Integer;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption that DocLX answers with 500 stores and returns 5200 with the status and reason after one request.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] S4.e: a history row validated with code 200 and device POS01, and DocLX answers 500 Internal Server Error
        HistoryEntryNo := CreateValidatedHistoryRow(_StoredTimeTok, _DeviceIdTok);
        ResetCapture(500, 'Internal Server Error', '');

        // [WHEN] The card is redeemed
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();
        if not _DirectMode then
            exit;

        // [THEN] The history row and the result carry 5200 with the status and reason, after one request to the DocLX redeem address
        AssertRedemptionStored('S4.e', HistoryEntryNo, '5200', 'Card validation failed 500 - Internal Server Error:', false);
        AssertReturnedState('S4.e', Result, 5200, 'Card validation failed 500 - Internal Server Error:', false);
        AssertOneRequestTo('S4.e', _CapturedUrls.Count(), FirstCapturedUrl(), _RedeemUrlTok);
    end;
    #endregion

    #region Checks before the request
    [Test]
    procedure DirectRedeemCheckBeforeRequestStores5200S3e()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        Result: JsonObject;
        HistoryEntryNo: Integer;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption of a row whose stored validation time is not a date sends no request and stores 5200.
        Initialize();
        if not _DirectMode then begin
            RemoveInjectedSecrets();
            exit;
        end;

        // [GIVEN] S3.e: a history row validated with code 200 and device POS01 whose stored validation time is not-a-date
        HistoryEntryNo := CreateValidatedHistoryRow('not-a-date', _DeviceIdTok);

        // [WHEN] The card is redeemed
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The history row and the result carry 5200 with the exact message of the check
        AssertRedeemStores5200WithoutRequest('S3.e', HistoryEntryNo, Result, 'The stored validation time is not a valid date and time.');
    end;

    [Test]
    procedure DirectRedeemCheckBeforeRequestStores5200S5a()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        Result: JsonObject;
        HistoryEntryNo: Integer;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a redemption of a row without a device id sends no request and stores 5200.
        Initialize();
        if not _DirectMode then begin
            RemoveInjectedSecrets();
            exit;
        end;

        // [GIVEN] S5.a: a history row validated with code 200 at 2026-12-11T13:45:12Z with an empty device id
        HistoryEntryNo := CreateValidatedHistoryRow(_StoredTimeTok, '');

        // [WHEN] The card is redeemed
        Result := DocLXCityCard.RedeemCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The history row and the result carry 5200 with the exact message of the check
        AssertRedeemStores5200WithoutRequest('S5.a', HistoryEntryNo, Result, 'A device ID is required to redeem a city card.');
    end;

    [Test]
    procedure DirectValidateCheckBeforeRequestStores5100S5b()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation with a 31-byte cipher key sends no request and stores 5100.
        Initialize();
        if not _DirectMode then begin
            RemoveInjectedSecrets();
            exit;
        end;

        // [GIVEN] S5.b: the cipher key secret is 0123456789ABCDEF0123456789ABCDE (31 bytes)
        InjectSecret(_CipherKeySecretTok, '0123456789ABCDEF0123456789ABCDE');

        // [WHEN] The card is validated
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The history row and the result carry 5100 with the exact message of the check
        AssertValidateStores5100WithoutRequest('S5.b', EntryNo, Result, 'The DocLX cipher key must be 32 bytes long.');
    end;

    [Test]
    procedure DirectValidateCheckBeforeRequestStores5100S5c()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation of a card number with a non-ASCII character, whose padded plaintext is 257 bytes, sends no request and stores 5100.
        Initialize();
        if not _DirectMode then begin
            RemoveInjectedSecrets();
            exit;
        end;

        // [GIVEN] S5.c: the card number 12345678901234Ø (15 characters, 16 UTF-8 bytes)

        // [WHEN] That card is validated
        Result := DocLXCityCard.ValidateCityCard('12345678901234Ø', _CityCodeTok, _LocationCodeTok, '', EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The history row and the result carry 5100 with the exact message of the check
        AssertValidateStores5100WithoutRequest('S5.c', EntryNo, Result, 'The city card data cannot be encrypted, because its length is not a multiple of 16 bytes.');
    end;

    [Test]
    procedure DirectValidateCheckBeforeRequestStores5100S5d()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        Result: JsonObject;
        EntryNo: Integer;
    begin
        // [SCENARIO] In direct mode a validation with the 32-byte cipher key plus a trailing space sends no request and stores 5100.
        Initialize();
        if not _DirectMode then begin
            RemoveInjectedSecrets();
            exit;
        end;

        // [GIVEN] S5.d: the cipher key secret is 0123456789ABCDEF0123456789ABCDEF with a trailing space (33 bytes)
        InjectSecret(_CipherKeySecretTok, '0123456789ABCDEF0123456789ABCDEF ');

        // [WHEN] The card is validated
        Result := DocLXCityCard.ValidateCityCard(CardNo(), _CityCodeTok, _LocationCodeTok, '', EntryNo);
        RemoveInjectedSecrets();

        // [THEN] The history row and the result carry 5100 with the exact message of the check
        AssertValidateStores5100WithoutRequest('S5.d', EntryNo, Result, 'The DocLX cipher key must be 32 bytes long.');
    end;
    #endregion

    #region Check Service
    [Test]
    [HandlerFunctions('AnswerDocLX')]
    procedure DirectCheckServiceNeedsTheDocLXStateAnswer()
    var
        DocLXCityCard: Codeunit "NPR DocLXCityCard";
        ShownText: Text;
    begin
        // [SCENARIO] In direct mode Check Service sends one GET with the text healthcheck after the DocLX validate address, and reports success only when the answer is the DocLX state JSON.
        Initialize();
        if not _DirectMode then
            InjectFunctionKeySecrets();

        // [GIVEN] S6.a: DocLX answers 200 with its state JSON, as it does for a request it cannot decrypt
        ResetCapture(200, 'OK', _InvalidParamsBodyTok);
        // [WHEN] The user runs Check Service on the location's city
        ShownText := DocLXCityCard.CheckService(_CityCodeTok);
        if not _DirectMode then begin
            RemoveInjectedSecrets();
            exit;
        end;

        // [THEN] S6.a shows success after one GET to the validate address followed by healthcheck, with no query
        _Assert.AreEqual(_ReachableTok, ShownText, 'S6.a: text shown for the DocLX state answer');
        _Assert.AreEqual(1, _CapturedUrls.Count(), 'S6.a: requests sent by Check Service');
        _Assert.AreEqual(1, _CapturedGetCount, 'S6.a: GET requests sent by Check Service');
        _Assert.AreEqual(_ValidateUrlTok + 'healthcheck', FirstCapturedUrl(), 'S6.a: Check Service request URL');
        _Assert.AreEqual(0, _CapturedQueryParameterCount, 'S6.a: query parameters on the Check Service request');

        // [GIVEN] S6.b: the host answers 404 Not Found with an HTML page, as a web server without the DocLX route does
        ResetCapture(404, 'Not Found', '<html>');
        // [WHEN] The user runs Check Service on the location's city
        asserterror DocLXCityCard.CheckService(_CityCodeTok);
        // [THEN] S6.b fails with the HTTP status
        _Assert.AreEqual(StrSubstNo(_CheckFailedTok, '404 - Not Found'), GetLastErrorText(), 'S6.b: error for a 404 answer');

        // [GIVEN] S6.c: the host answers 200 OK with an HTML page
        Initialize();
        ResetCapture(200, 'OK', '<html>');
        // [WHEN] The user runs Check Service on the location's city
        asserterror DocLXCityCard.CheckService(_CityCodeTok);
        // [THEN] S6.c fails, because the answer is not the DocLX state JSON
        _Assert.AreEqual(StrSubstNo(_CheckFailedTok, 'DocLX sent an answer that is not valid.'), GetLastErrorText(), 'S6.c: error for a 200 answer with an HTML body');

        RemoveInjectedSecrets();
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
        if not _DirectMode then begin
            Response.HttpStatusCode := 200;
            Response.Content.WriteFrom('{}');
            exit(false);
        end;
        Response.HttpStatusCode := _AnswerStatus;
        Response.ReasonPhrase := _AnswerReason;
        Response.Content.WriteFrom(_AnswerBody);
        exit(false);
    end;

    local procedure Initialize()
    var
        FeatureFlag: Record "NPR Feature Flag";
        FeatureFlagsManagement: Codeunit "NPR Feature Flags Management";
    begin
        _Assert.IsTrue(FeatureFlag.Get(_DirectCallFlagTok), 'The flag docLxCityCardDirectCall is missing from the CI flag snapshot, so no CI run takes the direct route. Run npm run flags:sync.');
        _DirectMode := FeatureFlagsManagement.IsEnabled(_DirectCallFlagTok);
        ResetCapture(0, '', '');
        RemoveInjectedSecrets();
        CreateDocLXSetup();
        InjectSecret(_HostSecretTok, 'host.example.com');
        InjectSecret(_CipherKeySecretTok, _CipherKeyTok);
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

    local procedure InjectFunctionKeySecrets()
    begin
        InjectSecret('DocLXCityCardProxyUrlCode', 'test-code');
        InjectSecret('DocLXCityCardHelloUrlCode', 'test-code');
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
        CityCardSetup.City := Enum::"NPR DocLXCities"::OSLO;
        CityCardSetup.Environment := CityCardSetup.Environment::PRODUCTION;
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

    local procedure CreateValidatedHistoryRow(StoredTime: Text[30]; DeviceId: Code[10]): Integer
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
        History.ValidationResultCode := '200';
        History.ValidationResultMessage := 'OK';
        History.Insert();
        exit(History.EntryNo);
    end;

    local procedure CardNo(): Code[20]
    begin
        exit('1234567890123456');
    end;

    local procedure S4aBody(): Text
    begin
        exit('{"state":{"code":200,"message":"OK"},"data":{"article_id":"A1","article_name":"Museum","valid_time_span":24}}');
    end;

    local procedure KeepValidateRow(Result: JsonObject; EntryNo: Integer; var EntryNos: List of [Integer]; var RequestCounts: List of [Integer]; var RequestUrls: List of [Text]; var Results: List of [Text])
    var
        ResultText: Text;
    begin
        Result.WriteTo(ResultText);
        EntryNos.Add(EntryNo);
        RequestCounts.Add(_CapturedUrls.Count());
        RequestUrls.Add(FirstCapturedUrl());
        Results.Add(ResultText);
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

    local procedure AssertRedeemStores5200WithoutRequest(RowId: Text; HistoryEntryNo: Integer; Result: JsonObject; ExpectedError: Text)
    var
        History: Record "NPR DocLXCityCardHistory";
        ExpectedMessage: Text;
    begin
        ExpectedMessage := _FailedPrefixTok + ExpectedError + ':';
        AssertRedemptionStored(RowId, HistoryEntryNo, '5200', CopyStr(ExpectedMessage, 1, MaxStrLen(History.RedemptionResultMessage)), false);
        AssertReturnedState(RowId, Result, 5200, ExpectedMessage, false);
    end;

    local procedure AssertValidateStores5100WithoutRequest(RowId: Text; EntryNo: Integer; Result: JsonObject; ExpectedError: Text)
    var
        History: Record "NPR DocLXCityCardHistory";
        ExpectedMessage: Text;
    begin
        ExpectedMessage := _FailedPrefixTok + ExpectedError + ':';
        AssertValidationStored(RowId, EntryNo, '5100', CopyStr(ExpectedMessage, 1, MaxStrLen(History.ValidationResultMessage)), false);
        AssertReturnedState(RowId, Result, 5100, ExpectedMessage, false);
    end;

    local procedure AssertValidationStored(RowId: Text; EntryNo: Integer; ExpectedCode: Code[10]; ExpectedMessage: Text; MessageIsPrefix: Boolean)
    var
        History: Record "NPR DocLXCityCardHistory";
    begin
        _Assert.IsTrue(History.Get(EntryNo), StrSubstNo('%1: history row %2 of the validation exists', RowId, EntryNo));
        _Assert.AreEqual(ExpectedCode, History.ValidationResultCode, StrSubstNo('%1: stored validation code', RowId));
        AssertMessage(RowId + ': stored validation message', ExpectedMessage, History.ValidationResultMessage, MessageIsPrefix);
    end;

    local procedure AssertValidationArticle(RowId: Text; EntryNo: Integer; ExpectedArticleId: Code[10]; ExpectedArticleName: Text; ExpectedTimeSpan: Integer)
    var
        History: Record "NPR DocLXCityCardHistory";
    begin
        History.Get(EntryNo);
        _Assert.AreEqual(ExpectedArticleId, History.ArticleId, StrSubstNo('%1: stored article id', RowId));
        _Assert.AreEqual(ExpectedArticleName, History.ArticleName, StrSubstNo('%1: stored article name', RowId));
        _Assert.AreEqual(ExpectedTimeSpan, History.ValidTimeSpan, StrSubstNo('%1: stored valid time span', RowId));
    end;

    local procedure AssertRedemptionStored(RowId: Text; HistoryEntryNo: Integer; ExpectedCode: Code[10]; ExpectedMessage: Text; MessageIsPrefix: Boolean)
    var
        History: Record "NPR DocLXCityCardHistory";
    begin
        _Assert.IsTrue(History.Get(HistoryEntryNo), StrSubstNo('%1: history row %2 of the redemption exists', RowId, HistoryEntryNo));
        _Assert.AreEqual(ExpectedCode, History.RedemptionResultCode, StrSubstNo('%1: stored redemption code', RowId));
        AssertMessage(RowId + ': stored redemption message', ExpectedMessage, History.RedemptionResultMessage, MessageIsPrefix);
    end;

    local procedure AssertReturnedState(RowId: Text; Result: JsonObject; ExpectedCode: Integer; ExpectedMessage: Text; MessageIsPrefix: Boolean)
    var
        Token: JsonToken;
        ReturnedCode: Integer;
        ReturnedMessage: Text;
    begin
        if Result.SelectToken('state.code', Token) then
            if Token.IsValue() then
                ReturnedCode := Token.AsValue().AsInteger();
        if Result.SelectToken('state.message', Token) then
            if Token.IsValue() then
                ReturnedMessage := Token.AsValue().AsText();
        _Assert.AreEqual(ExpectedCode, ReturnedCode, StrSubstNo('%1: returned state code', RowId));
        AssertMessage(RowId + ': returned state message', ExpectedMessage, ReturnedMessage, MessageIsPrefix);
    end;

    local procedure AssertMessage(What: Text; ExpectedMessage: Text; ActualMessage: Text; MessageIsPrefix: Boolean)
    begin
        if MessageIsPrefix then
            _Assert.IsTrue(ActualMessage.StartsWith(ExpectedMessage), StrSubstNo('%1 starts with "%2", got "%3"', What, ExpectedMessage, ActualMessage))
        else
            _Assert.AreEqual(ExpectedMessage, ActualMessage, What);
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

    #region Secrets
    local procedure InjectSecret(SecretName: Text; SecretValue: Text)
    var
        SandboxSecretInjection: Codeunit "NPR Sandbox Secret Injection";
    begin
        SandboxSecretInjection.AddSecret(SecretName, SecretValue);
        if not _InjectedSecretNames.Contains(SecretName) then
            _InjectedSecretNames.Add(SecretName);
    end;

    local procedure RemoveSecret(SecretName: Text)
    var
        SandboxSecretInjection: Codeunit "NPR Sandbox Secret Injection";
        SecretValue: Text;
    begin
        if SandboxSecretInjection.TryGetSecret(SecretName, SecretValue) then
            SandboxSecretInjection.RemoveSecret(SecretName);
        if _InjectedSecretNames.Contains(SecretName) then
            _InjectedSecretNames.Remove(SecretName);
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
}
