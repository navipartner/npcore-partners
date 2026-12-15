codeunit 85682 "NPR DE Fiskaly JWT Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _DESecretMgt: Codeunit "NPR DE Secret Mgt.";
        _MockStatusCodes: List of [Integer];
        _MockBodies: List of [Text];
        _MockRequestPaths: List of [Text];

    [Test]
    procedure CachedTokenIsReusedWhileConnectionIsUnchanged()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1966: the cached access token is reused while the connection is unchanged
        // [GIVEN] A connection parameter set with a cached, valid access token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] Asking for a token again
        // [THEN] The cached access token is returned
        _Assert.IsTrue(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'The cached access token should be used.');
        _Assert.AreEqual('access-1', AccessToken, 'Wrong access token.');
    end;

    [Test]
    procedure ChangedApiKeyDropsCachedAccessToken()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
    begin
        // [SCENARIO] COM-1966: entering a new API key drops the token cached for the old key
        // [GIVEN] A connection parameter set with a cached, valid access token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] The API key is replaced
        _DESecretMgt.SetSecretKey(ConnectionParameterSet.ApiKeyLbl(), 'new-key');

        // [THEN] Neither the old access token nor the old refresh token is offered
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    procedure RemovedApiSecretDropsCachedRefreshToken()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1966: removing the API secret drops the refresh token cached for the old credentials
        // [GIVEN] A connection parameter set with an expired access token and a valid refresh token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 172800);

        // [WHEN] The API secret is removed
        _DESecretMgt.RemoveSecretKey(ConnectionParameterSet.ApiSecretLbl());

        // [THEN] The old refresh token is not offered
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    procedure ChangedApiUrlDropsCachedRefreshToken()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1966: pointing the connection at another SIGN DE endpoint drops the cached refresh token
        // [GIVEN] A connection parameter set with an expired access token and a valid refresh token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 172800);

        // [WHEN] The API URL is changed
        ConnectionParameterSet."Api URL" := 'https://kassensichv.fiskaly.com/api/v2';
        ConnectionParameterSet.Modify();

        // [THEN] The old refresh token is not offered
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    procedure ChangedSubmissionApiUrlDropsCachedAccessToken()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1966: changing the submission API URL drops the token cached for the old configuration
        // [GIVEN] A connection parameter set with a cached, valid access token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] The submission API URL is changed
        ConnectionParameterSet."Submission Api URL" := 'https://kassensichv.fiskaly.com/submission-api/v1';
        ConnectionParameterSet.Modify();

        // [THEN] Neither the old access token nor the old refresh token is offered
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    procedure CachedRefreshTokenIsOfferedWhileConnectionIsUnchanged()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1966: with an expired access token, the cached refresh token is still offered while the connection is unchanged
        // [GIVEN] A connection parameter set with an expired access token and a valid refresh token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 172800);

        // [WHEN] Asking for a token again
        // [THEN] No access token is returned, but the cached refresh token is
        _Assert.IsFalse(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'An expired access token should not be used.');
        _Assert.AreEqual('', AccessToken, 'An expired access token should not be used.');
        _Assert.AreEqual('refresh-1', RefreshToken, 'The cached refresh token should be offered.');
    end;

    [Test]
    procedure ChangedDSFinVKApiUrlDropsCachedAccessToken()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1966: changing the DSFinV-K API URL drops the token cached for the old configuration
        // [GIVEN] A connection parameter set with a cached, valid access token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] The DSFinV-K API URL is changed
        ConnectionParameterSet."DSFINVK Api URL" := 'https://dsfinvk.fiskaly.com/api/v1';
        ConnectionParameterSet.Modify();

        // [THEN] Neither the old access token nor the old refresh token is offered
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    procedure ChangeOfOneConnectionKeepsTokensOfAnotherConnection()
    var
        ChangedConnectionParameterSet: Record "NPR DE Audit Setup";
        UnchangedConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1966: changing one connection parameter set does not drop the tokens cached for another one
        // [GIVEN] Two connection parameter sets, each with a cached, valid access token
        CreateConnectionParameterSet(ChangedConnectionParameterSet);
        CreateConnectionParameterSet(UnchangedConnectionParameterSet);
        CacheTokens(ChangedConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);
        CacheTokens(UnchangedConnectionParameterSet, 'access-2', 86400, 'refresh-2', 172800);

        // [WHEN] The API key of the first set is replaced and a token is asked for it
        _DESecretMgt.SetSecretKey(ChangedConnectionParameterSet.ApiKeyLbl(), 'new-key');
        AssertNoCachedToken(ChangedConnectionParameterSet);

        // [THEN] The token cached for the second set is still used
        _Assert.IsTrue(FiskalyJWT.GetToken(UnchangedConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'The token of the unchanged connection should still be used.');
        _Assert.AreEqual('access-2', AccessToken, 'Wrong access token.');
    end;

    [Test]
    procedure CredentialChangeDuringAuthenticationDoesNotKeepOldTokens()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1966: tokens issued for the old credentials are not kept when the credentials change while the /auth request is in flight
        // [GIVEN] A connection parameter set without cached tokens, and a session that starts to authenticate with the old credentials
        CreateConnectionParameterSet(ConnectionParameterSet);
        FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint);

        // [WHEN] Another session replaces the API key before the tokens for the old key are cached
        _DESecretMgt.SetSecretKey(ConnectionParameterSet.ApiKeyLbl(), 'new-key');
        SetJWT(FiskalyJWT, ConnectionParameterSet, ConnectionFingerprint, 'access-1', 86400, 'refresh-1', 172800);

        // [THEN] Neither token issued for the old key is offered
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    procedure NewTokenIsCachedAfterConnectionChange()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1966: after a change, the token issued for the new credentials is cached and reused
        // [GIVEN] A connection parameter set whose API key was replaced after a token was cached
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);
        _DESecretMgt.SetSecretKey(ConnectionParameterSet.ApiKeyLbl(), 'new-key');
        AssertNoCachedToken(ConnectionParameterSet);

        // [WHEN] A token is issued for the new credentials
        CacheTokens(ConnectionParameterSet, 'access-2', 86400, 'refresh-2', 172800);

        // [THEN] That token is reused
        _Assert.IsTrue(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'The new access token should be used.');
        _Assert.AreEqual('access-2', AccessToken, 'Wrong access token.');
    end;

    [Test]
    procedure AccessTokenOutsideSafetyMarginIsUsed()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1636: an access token that is valid for longer than the safety margin is reused
        // [GIVEN] A connection parameter set with an access token that expires in 10 minutes
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 600, 'refresh-1', 172800);

        // [WHEN] Asking for a token again
        // [THEN] The cached access token is returned
        _Assert.IsTrue(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'An access token outside the safety margin should be used.');
        _Assert.AreEqual('access-1', AccessToken, 'Wrong access token.');
    end;

    [Test]
    procedure AccessTokenExpiringWithinSafetyMarginIsRefreshed()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1636: an access token that expires within the safety margin is refreshed before it expires
        // [GIVEN] A connection parameter set with an access token that expires in 60 seconds and a valid refresh token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 60, 'refresh-1', 172800);

        // [WHEN] Asking for a token again
        // [THEN] The access token is not used and the refresh token is offered
        _Assert.IsFalse(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'An access token that expires within the safety margin should not be used.');
        _Assert.AreEqual('', AccessToken, 'An access token that expires within the safety margin should not be used.');
        _Assert.AreEqual('refresh-1', RefreshToken, 'The cached refresh token should be offered.');
    end;

    [Test]
    procedure AccessTokenExpiredWithinLastTwoMinutesIsNotUsed()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1636: an access token that expired 60 seconds ago is not sent to fiskaly
        // [GIVEN] A connection parameter set with an access token that expired 60 seconds ago and a valid refresh token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -60, 'refresh-1', 172800);

        // [WHEN] Asking for a token again
        // [THEN] The expired access token is not used and the refresh token is offered
        _Assert.IsFalse(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'An expired access token should not be used.');
        _Assert.AreEqual('', AccessToken, 'An expired access token should not be used.');
        _Assert.AreEqual('refresh-1', RefreshToken, 'The cached refresh token should be offered.');
    end;

    [Test]
    procedure RefreshTokenExpiringWithinSafetyMarginIsNotOffered()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1636: a refresh token that expires within the safety margin is not offered, so the API key and secret are used
        // [GIVEN] A connection parameter set with an expired access token and a refresh token that expires in 60 seconds
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 60);

        // [WHEN] Asking for a token again
        // [THEN] Neither token is offered
        _Assert.IsFalse(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'An expired access token should not be used.');
        _Assert.AreEqual('', AccessToken, 'An expired access token should not be used.');
        _Assert.AreEqual('', RefreshToken, 'A refresh token that expires within the safety margin should not be offered.');
    end;

    [Test]
    procedure RefreshTokenExpiredWithinLastTwoMinutesIsNotOffered()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1636: a refresh token that expired 60 seconds ago is not sent to fiskaly
        // [GIVEN] A connection parameter set with an expired access token and a refresh token that expired 60 seconds ago
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', -60);

        // [WHEN] Asking for a token again
        // [THEN] Neither token is offered
        _Assert.IsFalse(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'An expired access token should not be used.');
        _Assert.AreEqual('', AccessToken, 'An expired access token should not be used.');
        _Assert.AreEqual('', RefreshToken, 'An expired refresh token should not be offered.');
    end;

    [Test]
    procedure InvalidatedTokenIsNotUsed()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
    begin
        // [SCENARIO] COM-1636: after fiskaly rejects the token with 401, the cached tokens are dropped so the next request re-authenticates
        // [GIVEN] A connection parameter set with a cached, valid access token
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] The cached tokens are invalidated
        FiskalyJWT.InvalidateToken(ConnectionParameterSet.SystemId);

        // [THEN] Neither the access token nor the refresh token is offered
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    procedure InvalidatingOneConnectionKeepsTokensOfAnotherConnection()
    var
        InvalidatedConnectionParameterSet: Record "NPR DE Audit Setup";
        OtherConnectionParameterSet: Record "NPR DE Audit Setup";
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1636: a 401 for one connection parameter set does not drop the tokens of another one
        // [GIVEN] Two connection parameter sets, each with a cached, valid access token
        CreateConnectionParameterSet(InvalidatedConnectionParameterSet);
        CreateConnectionParameterSet(OtherConnectionParameterSet);
        CacheTokens(InvalidatedConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);
        CacheTokens(OtherConnectionParameterSet, 'access-2', 86400, 'refresh-2', 172800);

        // [WHEN] The tokens of the first set are invalidated
        FiskalyJWT.InvalidateToken(InvalidatedConnectionParameterSet.SystemId);

        // [THEN] The token cached for the second set is still used
        _Assert.IsTrue(FiskalyJWT.GetToken(OtherConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'The token of the other connection should still be used.');
        _Assert.AreEqual('access-2', AccessToken, 'Wrong access token.');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure RejectedRefreshTokenFallsBackToApiKeyAndSecret()
    begin
        // [SCENARIO] COM-1636: when fiskaly turns down the refresh token with 400, NP Retail logs in again with the API key and secret
        AssertRejectedRefreshFallsBackToApiKeyAndSecret(400, SignDEApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedRefreshFallsBackToApiKeyAndSecret()
    begin
        // [SCENARIO] COM-1636: when fiskaly turns down the refresh token with 401, NP Retail logs in again with the API key and secret
        AssertRejectedRefreshFallsBackToApiKeyAndSecret(401, SignDEApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure ForbiddenRefreshFallsBackToApiKeyAndSecret()
    begin
        // [SCENARIO] COM-1636: when fiskaly turns down the refresh token with 403, NP Retail logs in again with the API key and secret
        AssertRejectedRefreshFallsBackToApiKeyAndSecret(403, SignDEApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure SuccessfulRefreshIsUsedBeforeAccessTokenExpires()
    begin
        // [SCENARIO] COM-1636: a SIGN DE access token close to expiry is renewed with the refresh token before the request is sent
        AssertSuccessfulRefreshIsUsedBeforeAccessTokenExpires(SignDEApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure SuccessfulRefreshIsUsedBeforeAccessTokenExpiresForDSFinVK()
    begin
        // [SCENARIO] COM-1636: a DSFinV-K access token close to expiry is renewed with the DSFinV-K refresh before the request is sent
        AssertSuccessfulRefreshIsUsedBeforeAccessTokenExpires(DSFinVKApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure SuccessfulRefreshIsUsedBeforeAccessTokenExpiresForSubmission()
    begin
        // [SCENARIO] COM-1636: a SIGN DE Submission access token close to expiry is renewed with the Submission refresh before the request is sent
        AssertSuccessfulRefreshIsUsedBeforeAccessTokenExpires(SubmissionApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedRefreshFallsBackToApiKeyAndSecretForDSFinVK()
    begin
        // [SCENARIO] COM-1636: when the DSFinV-K /auth turns down the refresh token with 401, NP Retail logs in again with the API key and secret
        AssertRejectedRefreshFallsBackToApiKeyAndSecret(401, DSFinVKApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedRefreshFallsBackToApiKeyAndSecretForSubmission()
    begin
        // [SCENARIO] COM-1636: when the SIGN DE Submission /auth turns down the refresh token with 401, NP Retail logs in again with the API key and secret
        AssertRejectedRefreshFallsBackToApiKeyAndSecret(401, SubmissionApi());
    end;

    local procedure AssertSuccessfulRefreshIsUsedBeforeAccessTokenExpires(Api: Integer)
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 60, 'refresh-1', 172800);

        EnqueueMockResponse(200, CreateTokenResponse('access-2', 'refresh-2'));
        EnqueueMockResponse(200, '{}');

        _Assert.IsTrue(SendRequest(ConnectionParameterSet, Api), 'The request should succeed after the refresh.');
        _Assert.AreEqual(2, _MockRequestPaths.Count(), 'Expected the refresh and the request itself.');
        _Assert.IsTrue(_MockRequestPaths.Get(1).EndsWith(AuthPath(Api)), 'The first call should be the refresh at the /auth of the same API.');
        _Assert.IsTrue(_MockRequestPaths.Get(2).EndsWith('/tss'), 'The second call should be the request itself.');
        AssertCachedAccessToken(ConnectionParameterSet, 'access-2');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure ThrottledEarlyRefreshUsesUnexpiredAccessToken()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: when the early refresh is throttled, the access token that has not expired yet is still used, so the sale is not failed
        // [GIVEN] A connection parameter set with an access token that expires in 60 seconds and a valid refresh token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 60, 'refresh-1', 172800);

        // [GIVEN] fiskaly throttles the refresh and then answers the request
        EnqueueMockResponse(429, '{"code":"E_TOO_MANY_REQUESTS"}');
        EnqueueMockResponse(200, '{}');

        // [WHEN] A SIGN DE request is sent
        // [THEN] It succeeds with the access token that has not expired yet
        _Assert.IsTrue(SendSignDERequest(ConnectionParameterSet), 'The request should use the access token that has not expired yet.');
        _Assert.AreEqual(2, _MockRequestPaths.Count(), 'Expected the refresh and the request itself.');
        _Assert.IsTrue(_MockRequestPaths.Get(2).EndsWith('/tss'), 'The second call should be the request itself.');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure RejectedRefreshTokenIsDroppedWhenApiKeyLoginFails()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: a refresh token that fiskaly rejected is not sent again, even when the login with the API key and secret fails too
        // [GIVEN] A connection parameter set with an expired access token and a cached refresh token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 172800);

        // [GIVEN] fiskaly rejects the refresh token and then fails the login with the API key and secret
        EnqueueMockResponse(400, '{"code":"E_BAD_REQUEST"}');
        EnqueueMockResponse(500, '{"code":"E_INTERNAL"}');

        // [WHEN] A SIGN DE request is sent
        // [THEN] It fails and the rejected refresh token is no longer offered
        _Assert.IsFalse(SendSignDERequest(ConnectionParameterSet), 'The request should fail when both logins fail.');
        _Assert.AreEqual(2, _MockRequestPaths.Count(), 'Expected the refresh and the login with the API key and secret.');
        AssertCachedRefreshToken(ConnectionParameterSet, '');
    end;

    local procedure AssertRejectedRefreshFallsBackToApiKeyAndSecret(RejectionStatusCode: Integer; Api: Integer)
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 172800);

        EnqueueMockResponse(RejectionStatusCode, '{"code":"E_REJECTED"}');
        EnqueueMockResponse(200, CreateTokenResponse('access-2', 'refresh-2'));
        EnqueueMockResponse(200, '{}');

        _Assert.IsTrue(SendRequest(ConnectionParameterSet, Api), 'The request should succeed after logging in with the API key and secret.');
        _Assert.AreEqual(3, _MockRequestPaths.Count(), 'Expected a refresh, a login with the API key and secret, and the request itself.');
        _Assert.IsTrue(_MockRequestPaths.Get(1).EndsWith(AuthPath(Api)), 'The first call should be the refresh at the /auth of the same API.');
        _Assert.IsTrue(_MockRequestPaths.Get(2).EndsWith(AuthPath(Api)), 'The second call should be the login with the API key and secret at the /auth of the same API.');
        _Assert.IsTrue(_MockRequestPaths.Get(3).EndsWith('/tss'), 'The third call should be the request itself.');
        AssertCachedAccessToken(ConnectionParameterSet, 'access-2');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure ThrottledRefreshDoesNotFallBackToApiKeyAndSecret()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: a throttled refresh (429) is not taken as a rejected refresh token, so the API key and secret are not sent to the same throttled endpoint
        // [GIVEN] A connection parameter set with an expired access token and a cached refresh token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 172800);

        // [GIVEN] fiskaly throttles the refresh
        EnqueueMockResponse(429, '{"code":"E_TOO_MANY_REQUESTS"}');

        // [WHEN] A SIGN DE request is sent
        // [THEN] It fails after the single refresh attempt
        _Assert.IsFalse(SendSignDERequest(ConnectionParameterSet), 'The request should fail when the refresh is throttled.');
        _Assert.AreEqual(1, _MockRequestPaths.Count(), 'Only the refresh should be sent.');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure ServerErrorOnRefreshDoesNotFallBackToApiKeyAndSecret()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: a fiskaly server error on the refresh is not taken as a rejected refresh token
        // [GIVEN] A connection parameter set with an expired access token and a cached refresh token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', -3600, 'refresh-1', 172800);

        // [GIVEN] fiskaly fails the refresh with a server error
        EnqueueMockResponse(500, '{"code":"E_INTERNAL"}');

        // [WHEN] A SIGN DE request is sent
        // [THEN] It fails after the single refresh attempt and the refresh token is kept
        _Assert.IsFalse(SendSignDERequest(ConnectionParameterSet), 'The request should fail when the refresh fails with a server error.');
        _Assert.AreEqual(1, _MockRequestPaths.Count(), 'Only the refresh should be sent.');
        AssertCachedRefreshToken(ConnectionParameterSet, 'refresh-1');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedResponseDropsCachedTokens()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: a 401 on a SIGN DE request drops the cached tokens so the next request logs in again
        // [GIVEN] A connection parameter set with a cached, valid access token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        // [GIVEN] fiskaly rejects the access token
        EnqueueMockResponse(401, '{"code":"E_UNAUTHORIZED"}');

        // [WHEN] A SIGN DE request is sent
        // [THEN] It fails and neither cached token is offered any more
        _Assert.IsFalse(SendSignDERequest(ConnectionParameterSet), 'The request should fail when fiskaly answers 401.');
        _Assert.AreEqual(1, _MockRequestPaths.Count(), 'Only the request itself should be sent.');
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure ServerErrorOnRequestKeepsCachedTokens()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: a fiskaly server error on a SIGN DE request does not drop the cached tokens
        // [GIVEN] A connection parameter set with a cached, valid access token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        // [GIVEN] fiskaly fails the request with a server error
        EnqueueMockResponse(500, '{"code":"E_INTERNAL"}');

        // [WHEN] A SIGN DE request is sent
        // [THEN] It fails and the cached access token is still used
        _Assert.IsFalse(SendSignDERequest(ConnectionParameterSet), 'The request should fail when fiskaly answers 500.');
        AssertCachedAccessToken(ConnectionParameterSet, 'access-1');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedEarlyRefreshKeepsUnexpiredAccessTokenForSignDE()
    begin
        // [SCENARIO] COM-1636: a 401 from /auth on the early SIGN DE refresh does not drop the access token that has not expired yet, so the request still goes out when the API key login fails too
        AssertUnauthorizedEarlyRefreshKeepsUnexpiredAccessToken(SignDEApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedEarlyRefreshKeepsUnexpiredAccessTokenForDSFinVK()
    begin
        // [SCENARIO] COM-1636: a 401 from /auth on the early DSFinV-K refresh does not drop the access token that has not expired yet, so the request still goes out when the API key login fails too
        AssertUnauthorizedEarlyRefreshKeepsUnexpiredAccessToken(DSFinVKApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedEarlyRefreshKeepsUnexpiredAccessTokenForSubmission()
    begin
        // [SCENARIO] COM-1636: a 401 from /auth on the early SIGN DE Submission refresh does not drop the access token that has not expired yet, so the request still goes out when the API key login fails too
        AssertUnauthorizedEarlyRefreshKeepsUnexpiredAccessToken(SubmissionApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedResponseDropsCachedTokensForDSFinVK()
    begin
        // [SCENARIO] COM-1636: a 401 on a DSFinV-K request drops the cached tokens so the next request logs in again
        AssertUnauthorizedResponseDropsCachedTokens(DSFinVKApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure UnauthorizedResponseDropsCachedTokensForSubmission()
    begin
        // [SCENARIO] COM-1636: a 401 on a SIGN DE Submission request drops the cached tokens so the next request logs in again
        AssertUnauthorizedResponseDropsCachedTokens(SubmissionApi());
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure FailedEarlyRefreshIsNotRetriedOnNextRequest()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: after the early refresh fails for a temporary reason, the next request uses the access token that has not expired yet without calling /auth again
        // [GIVEN] A connection parameter set with an access token that expires in 60 seconds and a valid refresh token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 60, 'refresh-1', 172800);

        // [GIVEN] fiskaly throttles the refresh and then answers two requests
        EnqueueMockResponse(429, '{"code":"E_TOO_MANY_REQUESTS"}');
        EnqueueMockResponse(200, '{}');
        EnqueueMockResponse(200, '{}');

        // [WHEN] Two SIGN DE requests are sent right after each other
        _Assert.IsTrue(SendRequest(ConnectionParameterSet, SignDEApi()), 'The first request should use the access token that has not expired yet.');
        _Assert.IsTrue(SendRequest(ConnectionParameterSet, SignDEApi()), 'The second request should use the access token that has not expired yet.');

        // [THEN] The refresh is not repeated for the second request
        _Assert.AreEqual(3, _MockRequestPaths.Count(), 'Expected one refresh and the two requests.');
        _Assert.IsTrue(_MockRequestPaths.Get(1).EndsWith('/auth'), 'The first call should be the refresh.');
        _Assert.IsTrue(_MockRequestPaths.Get(2).EndsWith('/tss'), 'The second call should be the first request.');
        _Assert.IsTrue(_MockRequestPaths.Get(3).EndsWith('/tss'), 'The third call should be the second request.');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure FailedApiKeyLoginIsNotRetriedOnNextRequest()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: after the refresh token is rejected and the API key login fails for a temporary reason, the next request uses the access token that has not expired yet without calling /auth again
        // [GIVEN] A connection parameter set with an access token that expires in 60 seconds and a valid refresh token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 60, 'refresh-1', 172800);

        // [GIVEN] fiskaly rejects the refresh token, fails the API key login and then answers two requests
        EnqueueMockResponse(401, '{"code":"E_UNAUTHORIZED"}');
        EnqueueMockResponse(500, '{"code":"E_INTERNAL"}');
        EnqueueMockResponse(200, '{}');
        EnqueueMockResponse(200, '{}');

        // [WHEN] Two SIGN DE requests are sent right after each other
        _Assert.IsTrue(SendRequest(ConnectionParameterSet, SignDEApi()), 'The first request should use the access token that has not expired yet.');
        _Assert.IsTrue(SendRequest(ConnectionParameterSet, SignDEApi()), 'The second request should use the access token that has not expired yet.');

        // [THEN] Neither login is repeated for the second request
        _Assert.AreEqual(4, _MockRequestPaths.Count(), 'Expected the refresh, the API key login and the two requests.');
        _Assert.IsTrue(_MockRequestPaths.Get(4).EndsWith('/tss'), 'The fourth call should be the second request.');
    end;

    [Test]
    [HandlerFunctions('MockFiskaly')]
    procedure AccessTokenAboutToExpireIsNotUsedWhenRefreshFails()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        // [SCENARIO] COM-1636: an access token with only seconds left is not sent when the refresh fails, because it would expire before fiskaly receives it and the 401 would drop the refresh token too
        // [GIVEN] A connection parameter set with an access token that expires in 5 seconds and a valid refresh token
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 5, 'refresh-1', 172800);

        // [GIVEN] fiskaly throttles the refresh
        EnqueueMockResponse(429, '{"code":"E_TOO_MANY_REQUESTS"}');

        // [WHEN] A SIGN DE request is sent
        // [THEN] It fails after the single refresh attempt and the refresh token is kept
        _Assert.IsFalse(SendRequest(ConnectionParameterSet, SignDEApi()), 'The request should fail instead of sending an access token that is about to expire.');
        _Assert.AreEqual(1, _MockRequestPaths.Count(), 'Only the refresh should be sent.');
        AssertCachedRefreshToken(ConnectionParameterSet, 'refresh-1');
    end;

    local procedure AssertUnauthorizedEarlyRefreshKeepsUnexpiredAccessToken(Api: Integer)
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 60, 'refresh-1', 172800);

        EnqueueMockResponse(401, '{"code":"E_UNAUTHORIZED"}');
        EnqueueMockResponse(500, '{"code":"E_INTERNAL"}');
        EnqueueMockResponse(200, '{}');

        _Assert.IsTrue(SendRequest(ConnectionParameterSet, Api), 'The request should use the access token that has not expired yet.');
        _Assert.AreEqual(3, _MockRequestPaths.Count(), 'Expected the refresh, the API key login and the request itself.');
        _Assert.IsTrue(_MockRequestPaths.Get(1).EndsWith(AuthPath(Api)), 'The first call should be the refresh at the /auth of the same API.');
        _Assert.IsTrue(_MockRequestPaths.Get(2).EndsWith(AuthPath(Api)), 'The second call should be the login with the API key and secret at the /auth of the same API.');
        _Assert.IsTrue(_MockRequestPaths.Get(3).EndsWith('/tss'), 'The third call should be the request itself.');
    end;

    local procedure AssertUnauthorizedResponseDropsCachedTokens(Api: Integer)
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
    begin
        InitializeMockFiskaly();
        CreateConnectionParameterSet(ConnectionParameterSet);
        CacheTokens(ConnectionParameterSet, 'access-1', 86400, 'refresh-1', 172800);

        EnqueueMockResponse(401, '{"code":"E_UNAUTHORIZED"}');

        _Assert.IsFalse(SendRequest(ConnectionParameterSet, Api), 'The request should fail when fiskaly answers 401.');
        _Assert.AreEqual(1, _MockRequestPaths.Count(), 'Only the request itself should be sent.');
        AssertNoCachedToken(ConnectionParameterSet);
    end;

    local procedure SendRequest(ConnectionParameterSet: Record "NPR DE Audit Setup"; Api: Integer): Boolean
    var
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
        RequestBody: JsonObject;
        ResponseJson: JsonToken;
        ResponseText: Text;
    begin
        case Api of
            SignDEApi():
                exit(DEFiskalyCommunication.SendRequest_signDE_V2(RequestBody, ResponseJson, ConnectionParameterSet, Enum::"Http Request Type"::GET, '/tss'));
            DSFinVKApi():
                exit(DEFiskalyCommunication.SendRequest_DSFinV_K(RequestBody, ResponseJson, ConnectionParameterSet, Enum::"Http Request Type"::GET, '/tss'));
            SubmissionApi():
                exit(DEFiskalyCommunication.SendRequest_SIGNDE_Submission(RequestBody, ResponseText, ConnectionParameterSet, Enum::"Http Request Type"::GET, '/tss'));
        end;
    end;

    local procedure AuthPath(Api: Integer): Text
    begin
        case Api of
            SignDEApi():
                exit('/api/v2/auth');
            DSFinVKApi():
                exit('/api/v0/auth');
            SubmissionApi():
                exit('/submission-api/v1/auth');
        end;
    end;

    local procedure SignDEApi(): Integer
    begin
        exit(1);
    end;

    local procedure DSFinVKApi(): Integer
    begin
        exit(2);
    end;

    local procedure SubmissionApi(): Integer
    begin
        exit(3);
    end;

    [HttpClientHandler]
    procedure MockFiskaly(Request: TestHttpRequestMessage; var Response: TestHttpResponseMessage): Boolean
    var
        StatusCode: Integer;
        ResponseBody: Text;
    begin
        _MockRequestPaths.Add(Request.Path());

        if _MockStatusCodes.Count() < _MockRequestPaths.Count() then begin
            StatusCode := 404;
            ResponseBody := '{"code":"E_UNEXPECTED_REQUEST"}';
        end else begin
            StatusCode := _MockStatusCodes.Get(_MockRequestPaths.Count());
            ResponseBody := _MockBodies.Get(_MockRequestPaths.Count());
        end;

        Response.HttpStatusCode := StatusCode;
        Response.Content.WriteFrom(ResponseBody);
        exit(false);
    end;

    local procedure InitializeMockFiskaly()
    var
        NAVAppSetting: Record "NAV App Setting";
        NPRetailAppId: Guid;
    begin
        Clear(_MockStatusCodes);
        Clear(_MockBodies);
        Clear(_MockRequestPaths);

        Evaluate(NPRetailAppId, '992c2309-cca4-43cb-9e41-911f482ec088');
        if not NAVAppSetting.Get(NPRetailAppId) then begin
            NAVAppSetting.Init();
            NAVAppSetting."App ID" := NPRetailAppId;
            NAVAppSetting.Insert();
        end;
        NAVAppSetting."Allow HttpClient Requests" := true;
        NAVAppSetting.Modify();
    end;

    local procedure EnqueueMockResponse(StatusCode: Integer; Body: Text)
    begin
        _MockStatusCodes.Add(StatusCode);
        _MockBodies.Add(Body);
    end;

    local procedure CreateTokenResponse(AccessToken: Text; RefreshToken: Text): Text
    var
        ResponseJson: JsonObject;
        ResponseText: Text;
    begin
        ResponseJson.Add('access_token', AccessToken);
        ResponseJson.Add('access_token_expires_at', UnixNow() + 86400);
        ResponseJson.Add('refresh_token', RefreshToken);
        ResponseJson.Add('refresh_token_expires_at', UnixNow() + 172800);
        ResponseJson.WriteTo(ResponseText);
        exit(ResponseText);
    end;

    local procedure SendSignDERequest(ConnectionParameterSet: Record "NPR DE Audit Setup"): Boolean
    var
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
        RequestBody: JsonObject;
        ResponseJson: JsonToken;
    begin
        exit(DEFiskalyCommunication.SendRequest_signDE_V2(RequestBody, ResponseJson, ConnectionParameterSet, Enum::"Http Request Type"::GET, '/tss'));
    end;

    local procedure AssertCachedAccessToken(ConnectionParameterSet: Record "NPR DE Audit Setup"; ExpectedAccessToken: Text)
    var
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        _Assert.IsTrue(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'A cached access token should be used.');
        _Assert.AreEqual(ExpectedAccessToken, AccessToken, 'Wrong access token.');
    end;

    local procedure AssertCachedRefreshToken(ConnectionParameterSet: Record "NPR DE Audit Setup"; ExpectedRefreshToken: Text)
    var
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint);
        _Assert.AreEqual(ExpectedRefreshToken, RefreshToken, 'Wrong refresh token.');
    end;

    local procedure AssertNoCachedToken(ConnectionParameterSet: Record "NPR DE Audit Setup")
    var
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        _Assert.IsFalse(FiskalyJWT.GetToken(ConnectionParameterSet, AccessToken, RefreshToken, ConnectionFingerprint), 'A token cached for the old connection should not be used.');
        _Assert.AreEqual('', AccessToken, 'A token cached for the old connection should not be used.');
        _Assert.AreEqual('', RefreshToken, 'A refresh token cached for the old connection should not be used.');
    end;

    local procedure CacheTokens(ConnectionParameterSet: Record "NPR DE Audit Setup"; AccessToken: Text; AccessExpiresInSeconds: Integer; RefreshToken: Text; RefreshExpiresInSeconds: Integer)
    var
        FiskalyJWT: Codeunit "NPR FiskalyJWT";
        AccessTokenOut: Text;
        RefreshTokenOut: Text;
        ConnectionFingerprint: Text;
    begin
        FiskalyJWT.GetToken(ConnectionParameterSet, AccessTokenOut, RefreshTokenOut, ConnectionFingerprint);
        SetJWT(FiskalyJWT, ConnectionParameterSet, ConnectionFingerprint, AccessToken, AccessExpiresInSeconds, RefreshToken, RefreshExpiresInSeconds);
    end;

    local procedure SetJWT(var FiskalyJWT: Codeunit "NPR FiskalyJWT"; ConnectionParameterSet: Record "NPR DE Audit Setup"; ConnectionFingerprint: Text; AccessToken: Text; AccessExpiresInSeconds: Integer; RefreshToken: Text; RefreshExpiresInSeconds: Integer)
    var
        ResponseJson: JsonObject;
        AccessTokenOut: Text;
    begin
        ResponseJson.Add('access_token', AccessToken);
        ResponseJson.Add('access_token_expires_at', UnixNow() + AccessExpiresInSeconds);
        ResponseJson.Add('refresh_token', RefreshToken);
        ResponseJson.Add('refresh_token_expires_at', UnixNow() + RefreshExpiresInSeconds);
        FiskalyJWT.SetJWT(ConnectionParameterSet.SystemId, ConnectionFingerprint, ResponseJson.AsToken(), AccessTokenOut);
    end;

    local procedure UnixNow(): BigInteger
    var
        TypeHelper: Codeunit "Type Helper";
        SinceEpoch: Duration;
        Milliseconds: BigInteger;
    begin
        SinceEpoch := CurrentDateTime() - TypeHelper.EvaluateUnixTimestamp(0);
        Milliseconds := SinceEpoch;
        exit(Milliseconds div 1000);
    end;

    local procedure CreateConnectionParameterSet(var ConnectionParameterSet: Record "NPR DE Audit Setup")
    var
        LibraryUtility: Codeunit "Library - Utility";
    begin
        ConnectionParameterSet.Init();
        ConnectionParameterSet."Primary Key" :=
            CopyStr(
                LibraryUtility.GenerateRandomCode(ConnectionParameterSet.FieldNo("Primary Key"), Database::"NPR DE Audit Setup"),
                1,
                MaxStrLen(ConnectionParameterSet."Primary Key"));
        ConnectionParameterSet."Api URL" := 'https://kassensichv-middleware.fiskaly.com/api/v2';
        ConnectionParameterSet."DSFINVK Api URL" := 'https://dsfinvk.fiskaly.com/api/v0';
        ConnectionParameterSet."Submission Api URL" := 'https://kassensichv-middleware.fiskaly.com/submission-api/v1';
        ConnectionParameterSet.Insert(true);
        _DESecretMgt.SetSecretKey(ConnectionParameterSet.ApiKeyLbl(), 'old-key');
        _DESecretMgt.SetSecretKey(ConnectionParameterSet.ApiSecretLbl(), 'old-secret');
    end;
}
