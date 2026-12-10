codeunit 85710 "NPR API Shopify Store Tests"
{
    // [FEATURE] Shopify store registration through POST /shopify/store and the ShopifyAppRequest web service

    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _LibraryNPRetailAPI: Codeunit "NPR Library - NPRetail API";
        _PermissionSetTok: Label 'NPR API Shopify', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_NewShopDomain_CreatesStore()
    var
        ShopifyStore: Record "NPR Spfy Store";
        Response: JsonObject;
        ShopUrl: Text;
    begin
        // [SCENARIO] A store registration for an unknown shop domain creates the store with the access token and answers 200.

        // [GIVEN] The caller has the NPR API Shopify permission set and no store exists for the shop domain
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        ShopUrl := 'https://c3024-new.myshopify.com';
        DeleteStores(ShopUrl);

        // [WHEN] The store is registered
        Response := CallUpsertStore('c3024-new.myshopify.com', 'shpat_new_token');

        // [THEN] The response is 200
        _Assert.AreEqual(200, GetStatusCode(Response), 'Status code');

        // [THEN] Exactly one store exists for the shop domain, holding the access token
        ShopifyStore.SetRange("Shopify Url", ShopUrl);
        _Assert.AreEqual(1, ShopifyStore.Count(), 'Stores for the shop domain');
        ShopifyStore.FindFirst();
        _Assert.AreEqual('shpat_new_token', ShopifyStore."Shopify Access Token", 'Access token');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_KnownShopDomain_UpdatesAccessToken()
    var
        ShopifyStore: Record "NPR Spfy Store";
        Response: JsonObject;
        ShopUrl: Text;
    begin
        // [SCENARIO] A store registration for a known shop domain replaces the access token on that store without creating another one.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);

        // [GIVEN] A store exists for the shop domain with an old access token
        ShopUrl := 'https://c3024-known.myshopify.com';
        DeleteStores(ShopUrl);
        ShopifyStore.Init();
        ShopifyStore.Code := 'C3024KNOWN';
        ShopifyStore."Shopify Url" := CopyStr(ShopUrl, 1, MaxStrLen(ShopifyStore."Shopify Url"));
        ShopifyStore."Shopify Access Token" := 'shpat_old_token';
        ShopifyStore.Insert();

        // [WHEN] The store is registered again with a new access token
        Response := CallUpsertStore(ShopUrl, 'shpat_new_token');

        // [THEN] The response is 200
        _Assert.AreEqual(200, GetStatusCode(Response), 'Status code');

        // [THEN] The existing store holds the new access token and no other store was created
        ShopifyStore.Reset();
        ShopifyStore.SetRange("Shopify Url", ShopUrl);
        _Assert.AreEqual(1, ShopifyStore.Count(), 'Stores for the shop domain');
        ShopifyStore.Get('C3024KNOWN');
        _Assert.AreEqual('shpat_new_token', ShopifyStore."Shopify Access Token", 'Access token');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_WithoutPermissionSet_Returns403()
    var
        AccessControl: Record "Access Control";
        ShopifyStore: Record "NPR Spfy Store";
        Response: JsonObject;
        ShopUrl: Text;
    begin
        // [SCENARIO] A caller without the NPR API Shopify permission set is refused with 403 and no store is created.

        // [GIVEN] The caller does not have the NPR API Shopify permission set
        AccessControl.SetRange("User Security ID", UserSecurityId());
        AccessControl.SetRange("Role ID", _PermissionSetTok);
        AccessControl.DeleteAll();
        ShopUrl := 'https://c3024-forbidden.myshopify.com';
        DeleteStores(ShopUrl);

        // [WHEN] The store is registered
        Response := CallUpsertStore(ShopUrl, 'shpat_token');

        // [THEN] The response is 403
        _Assert.AreEqual(403, GetStatusCode(Response), 'Status code');

        // [THEN] No store was created
        ShopifyStore.SetRange("Shopify Url", ShopUrl);
        _Assert.IsTrue(ShopifyStore.IsEmpty(), 'No store should be created without the permission set');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_MissingAccessToken_Returns400WithoutAppRequest()
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        Body: JsonObject;
        Response: JsonObject;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] A request without an access token answers 400 invalid_input and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();

        // [WHEN] The store is registered without an access token
        Body.Add('shopDomain', 'c3024-notoken.myshopify.com');
        Response := CallApi(Body);

        // [THEN] The response is 400 invalid_input naming the missing field
        _Assert.AreEqual(400, GetStatusCode(Response), 'Status code');
        _Assert.AreEqual('invalid_input', GetBodyText(Response, 'code'), 'Error code');
        _Assert.AreEqual('accessToken is required', GetBodyText(Response, 'message'), 'Error message');

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_MissingShopDomain_Returns400WithoutAppRequest()
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        Body: JsonObject;
        Response: JsonObject;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] A request without a shop domain answers 400 invalid_input and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();

        // [WHEN] The store is registered without a shop domain
        Body.Add('accessToken', 'shpat_token');
        Response := CallApi(Body);

        // [THEN] The response is 400 invalid_input naming the missing field
        AssertInvalidInput(Response, 'shopDomain is required');

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_NullAccessToken_Returns400WithoutAppRequest()
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        Body: JsonObject;
        NullValue: JsonValue;
        Response: JsonObject;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] A request whose access token is JSON null answers 400 invalid_input and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();

        // [WHEN] The store is registered with a null access token
        Body.Add('shopDomain', 'c3024-null.myshopify.com');
        NullValue.SetValueToNull();
        Body.Add('accessToken', NullValue);
        Response := CallApi(Body);

        // [THEN] The response is 400 invalid_input naming the field
        AssertInvalidInput(Response, 'accessToken is required');

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_BlankAccessToken_Returns400WithoutAppRequest()
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        Response: JsonObject;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] A request whose access token holds only spaces answers 400 invalid_input and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();

        // [WHEN] The store is registered with a blank access token
        Response := CallUpsertStore('c3024-blank.myshopify.com', '   ');

        // [THEN] The response is 400 invalid_input naming the field
        AssertInvalidInput(Response, 'accessToken is required');

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_BodyNotAnObject_Returns400WithoutAppRequest()
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        Body: JsonArray;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        Response: JsonObject;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] A request whose body is not a JSON object answers 400 invalid_input and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();

        // [WHEN] The store is registered with an array body
        Body.Add('c3024-array.myshopify.com');
        SelectLatestVersion();
        Response := _LibraryNPRetailAPI.CallApi('POST', '/shopify/store', Body.AsToken(), QueryParams, Headers);

        // [THEN] The response is 400 invalid_input
        AssertInvalidInput(Response, 'Body must be a JSON object');

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_InvalidShopDomain_Returns400WithoutAppRequest()
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        Response: JsonObject;
        ExpectedError: Text;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] A shop domain outside myshopify.com answers 400 invalid_input with the store's URL validation error and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();
        ExpectedError := GetShopUrlValidationError('https://c3024.example.com');

        // [WHEN] A store is registered with a shop domain outside myshopify.com
        Response := CallUpsertStore('https://c3024.example.com', 'shpat_token');

        // [THEN] The response is 400 invalid_input with the URL validation error
        AssertInvalidInput(Response, ExpectedError);

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_TooLongAccessToken_Returns400WithoutAppRequest()
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyAppRequest: Record "NPR Spfy App Request";
        Response: JsonObject;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] An access token longer than the store field answers 400 invalid_input without echoing the token and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();

        // [WHEN] The store is registered with a token one character over the limit
        Response := CallUpsertStore('c3024-long.myshopify.com', PadStr('', MaxStrLen(ShopifyStore."Shopify Access Token") + 1, 'a'));

        // [THEN] The response is 400 invalid_input naming the limit
        AssertInvalidInput(Response, StrSubstNo('accessToken must be at most %1 characters', MaxStrLen(ShopifyStore."Shopify Access Token")));

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_TooLongShopDomain_Returns400WithoutAppRequest()
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyAppRequest: Record "NPR Spfy App Request";
        Response: JsonObject;
        AppRequestCount: Integer;
    begin
        // [SCENARIO] A shop domain longer than the store's URL field answers 400 invalid_input naming the limit and stores no app request.

        // [GIVEN] The caller has the NPR API Shopify permission set
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        AppRequestCount := SpfyAppRequest.Count();

        // [WHEN] The store is registered with a shop domain one character over the limit
        Response := CallUpsertStore(PadStr('', MaxStrLen(ShopifyStore."Shopify Url") - StrLen('.myshopify.com') + 1, 'a') + '.myshopify.com', 'shpat_token');

        // [THEN] The response is 400 invalid_input naming the limit
        AssertInvalidInput(Response, StrSubstNo('shopDomain must be at most %1 characters', MaxStrLen(ShopifyStore."Shopify Url")));

        // [THEN] No app request was stored
        _Assert.AreEqual(AppRequestCount, SpfyAppRequest.Count(), 'App requests');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UpsertStore_StoreSaveFails_Returns409AndKeepsErrorOnAppRequest()
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyAppRequest: Record "NPR Spfy App Request";
        FailStoreSave: Codeunit "NPR API Spfy Store Fail Sub";
        Response: JsonObject;
        ShopUrl: Text;
    begin
        // [SCENARIO] A failure while the store is saved answers 409 with the error message, and the app request keeps the error for support.

        // [GIVEN] The caller has the NPR API Shopify permission set and no store exists for the shop domain
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), _PermissionSetTok);
        ShopUrl := 'https://c3024-fail.myshopify.com';
        DeleteStores(ShopUrl);

        // [GIVEN] Saving a Shopify store fails
        BindSubscription(FailStoreSave);

        // [WHEN] The store is registered
        Response := CallUpsertStore(ShopUrl, 'shpat_token');
        UnbindSubscription(FailStoreSave);

        // [THEN] The response is 409 generic_error with the save failure as its message
        _Assert.AreEqual(409, GetStatusCode(Response), 'Status code');
        _Assert.AreEqual('generic_error', GetBodyText(Response, 'code'), 'Error code');
        _Assert.AreEqual(FailStoreSave.GetFailureText(), GetBodyText(Response, 'message'), 'Error message');

        // [THEN] The latest app request is in Error with the same message
        SpfyAppRequest.FindLast();
        _Assert.AreEqual(SpfyAppRequest.Status::Error, SpfyAppRequest.Status, 'App request status');
        _Assert.AreEqual(FailStoreSave.GetFailureText(), SpfyAppRequest.GetErrorMessage(), 'App request error message');

        // [THEN] No store was created
        ShopifyStore.SetRange("Shopify Url", ShopUrl);
        _Assert.IsTrue(ShopifyStore.IsEmpty(), 'No store should be created when the save fails');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WebService_UpsertShopifyStore_CreatesStore()
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyAppRequestWS: Codeunit "NPR Spfy App Request WS";
        ShopUrl: Text;
    begin
        // [SCENARIO] The ShopifyAppRequest web service still registers a store from its JSON parameter.

        // [GIVEN] No store exists for the shop domain
        ShopUrl := 'https://c3024-ws.myshopify.com';
        DeleteStores(ShopUrl);

        // [WHEN] The web service registers the store
        SpfyAppRequestWS.UpsertShopifyStore('{"shopDomain": "c3024-ws.myshopify.com", "accessToken": "shpat_ws_token"}');

        // [THEN] The store exists with the access token
        ShopifyStore.SetRange("Shopify Url", ShopUrl);
        _Assert.IsTrue(ShopifyStore.FindFirst(), 'The store should be created');
        _Assert.AreEqual('shpat_ws_token', ShopifyStore."Shopify Access Token", 'Access token');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WebService_UpsertShopifyStore_InvalidShopDomain_RaisesStoredError()
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        SpfyAppRequestWS: Codeunit "NPR Spfy App Request WS";
        ExpectedError: Text;
        ErrorText: Text;
    begin
        // [SCENARIO] A failed web service registration raises the URL validation error and stores it on the app request.

        // [GIVEN] The URL validation error for a shop domain outside myshopify.com
        ExpectedError := GetShopUrlValidationError('https://c3024.example.com');

        // [WHEN] The web service registers a store with that shop domain
        asserterror SpfyAppRequestWS.UpsertShopifyStore('{"shopDomain": "https://c3024.example.com", "accessToken": "shpat_ws_token"}');
        ErrorText := GetLastErrorText();

        // [THEN] The raised error is the URL validation error
        _Assert.AreEqual(ExpectedError, ErrorText, 'Raised error message');

        // [THEN] The latest app request is in Error with the same message
        SpfyAppRequest.FindLast();
        _Assert.AreEqual(SpfyAppRequest.Status::Error, SpfyAppRequest.Status, 'App request status');
        _Assert.AreEqual(ExpectedError, SpfyAppRequest.GetErrorMessage(), 'App request error message');
    end;

    local procedure CallUpsertStore(ShopDomain: Text; AccessToken: Text): JsonObject
    var
        Body: JsonObject;
    begin
        Body.Add('shopDomain', ShopDomain);
        Body.Add('accessToken', AccessToken);
        exit(CallApi(Body));
    end;

    local procedure CallApi(Body: JsonObject): JsonObject
    var
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
    begin
        SelectLatestVersion();
        exit(_LibraryNPRetailAPI.CallApi('POST', '/shopify/store', Body, QueryParams, Headers));
    end;

    local procedure AssertInvalidInput(Response: JsonObject; ExpectedMessage: Text)
    begin
        _Assert.AreEqual(400, GetStatusCode(Response), 'Status code');
        _Assert.AreEqual('invalid_input', GetBodyText(Response, 'code'), 'Error code');
        _Assert.AreEqual(ExpectedMessage, GetBodyText(Response, 'message'), 'Error message');
    end;

    local procedure GetShopUrlValidationError(ShopDomain: Text[250]): Text
    var
        TempShopifyStore: Record "NPR Spfy Store" temporary;
    begin
        asserterror TempShopifyStore.Validate("Shopify Url", ShopDomain);
        exit(GetLastErrorText());
    end;

    local procedure DeleteStores(ShopUrl: Text)
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        ShopifyStore.SetRange("Shopify Url", ShopUrl);
        ShopifyStore.DeleteAll();
    end;

    local procedure GetStatusCode(Response: JsonObject): Integer
    var
        Token: JsonToken;
    begin
        Response.Get('statusCode', Token);
        exit(Token.AsValue().AsInteger());
    end;

    local procedure GetBodyText(Response: JsonObject; Name: Text): Text
    var
        Token: JsonToken;
    begin
        if not _LibraryNPRetailAPI.GetResponseBody(Response).Get(Name, Token) then
            exit('');
        exit(Token.AsValue().AsText());
    end;
}
