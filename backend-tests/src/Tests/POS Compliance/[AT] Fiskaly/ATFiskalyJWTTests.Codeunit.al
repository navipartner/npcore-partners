codeunit 85714 "NPR AT Fiskaly JWT Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _ATSecretMgt: Codeunit "NPR AT Secret Mgt.";

    [Test]
    procedure CachedTokenIsReusedWhileConnectionIsUnchanged()
    var
        ATOrganization: Record "NPR AT Organization";
        ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1949: the cached access token is reused while the connection is unchanged
        // [GIVEN] An AT organization with a cached, valid access token
        CreateOrganization(ATOrganization);
        CacheTokens(ATOrganization, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] Asking for a token again
        // [THEN] The cached access token is returned
        _Assert.IsTrue(ATFiskalyJWT.GetToken(ATOrganization, AccessToken, RefreshToken, ConnectionFingerprint), 'The cached access token should be used.');
        _Assert.AreEqual('access-1', AccessToken, 'Wrong access token.');
    end;

    [Test]
    procedure CachedRefreshTokenIsOfferedWhileConnectionIsUnchanged()
    var
        ATOrganization: Record "NPR AT Organization";
        ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1949: with an expired access token, the cached refresh token is still offered while the connection is unchanged
        // [GIVEN] An AT organization with an expired access token and a valid refresh token
        CreateOrganization(ATOrganization);
        CacheTokens(ATOrganization, 'access-1', -3600, 'refresh-1', 172800);

        // [WHEN] Asking for a token again
        // [THEN] No access token is returned, but the cached refresh token is
        _Assert.IsFalse(ATFiskalyJWT.GetToken(ATOrganization, AccessToken, RefreshToken, ConnectionFingerprint), 'An expired access token should not be used.');
        _Assert.AreEqual('', AccessToken, 'An expired access token should not be used.');
        _Assert.AreEqual('refresh-1', RefreshToken, 'The cached refresh token should be offered.');
    end;

    [Test]
    procedure ChangedApiKeyDropsCachedAccessToken()
    var
        ATOrganization: Record "NPR AT Organization";
    begin
        // [SCENARIO] COM-1949: entering a new API key drops the tokens cached for the old key
        // [GIVEN] An AT organization with a cached, valid access token
        CreateOrganization(ATOrganization);
        CacheTokens(ATOrganization, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] The API key is replaced
        _ATSecretMgt.SetSecretKey(ATOrganization.GetAPIKeyName(), 'new-key');

        // [THEN] Neither the old access token nor the old refresh token is offered
        AssertNoCachedToken(ATOrganization);
    end;

    [Test]
    procedure ChangedApiSecretDropsCachedAccessToken()
    var
        ATOrganization: Record "NPR AT Organization";
    begin
        // [SCENARIO] COM-1949: entering a new API secret drops the tokens cached for the old secret
        // [GIVEN] An AT organization with a cached, valid access token
        CreateOrganization(ATOrganization);
        CacheTokens(ATOrganization, 'access-1', 86400, 'refresh-1', 172800);

        // [WHEN] The API secret is replaced
        _ATSecretMgt.SetSecretKey(ATOrganization.GetAPISecretName(), 'new-secret');

        // [THEN] Neither the old access token nor the old refresh token is offered
        AssertNoCachedToken(ATOrganization);
    end;

    [Test]
    procedure RemovedApiKeyDropsCachedRefreshToken()
    var
        ATOrganization: Record "NPR AT Organization";
    begin
        // [SCENARIO] COM-1949: removing the API key drops the refresh token cached for the old credentials
        // [GIVEN] An AT organization with an expired access token and a valid refresh token
        CreateOrganization(ATOrganization);
        CacheTokens(ATOrganization, 'access-1', -3600, 'refresh-1', 172800);

        // [WHEN] The API key is removed
        _ATSecretMgt.RemoveSecretKey(ATOrganization.GetAPIKeyName());

        // [THEN] The old refresh token is not offered
        AssertNoCachedToken(ATOrganization);
    end;

    [Test]
    procedure ChangedFiskalyApiUrlDropsCachedRefreshToken()
    var
        ATOrganization: Record "NPR AT Organization";
    begin
        // [SCENARIO] COM-1949: pointing the setup at another Fiskaly API URL drops the cached tokens
        // [GIVEN] An AT organization with an expired access token and a valid refresh token
        CreateOrganization(ATOrganization);
        CacheTokens(ATOrganization, 'access-1', -3600, 'refresh-1', 172800);

        // [WHEN] The Fiskaly API URL is changed
        SetFiskalyApiUrl('https://rksv.fiskaly.com/api/v2/');

        // [THEN] The old refresh token is not offered
        AssertNoCachedToken(ATOrganization);
    end;

    [Test]
    procedure ChangeOfOneOrganizationKeepsTokensOfAnotherOrganization()
    var
        ChangedATOrganization: Record "NPR AT Organization";
        UnchangedATOrganization: Record "NPR AT Organization";
        ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1949: changing the credentials of one organization does not drop the tokens cached for another one
        // [GIVEN] Two AT organizations, each with a cached, valid access token
        CreateOrganization(ChangedATOrganization);
        CreateOrganization(UnchangedATOrganization);
        CacheTokens(ChangedATOrganization, 'access-1', 86400, 'refresh-1', 172800);
        CacheTokens(UnchangedATOrganization, 'access-2', 86400, 'refresh-2', 172800);

        // [WHEN] The API key of the first organization is replaced and a token is asked for it
        _ATSecretMgt.SetSecretKey(ChangedATOrganization.GetAPIKeyName(), 'new-key');
        AssertNoCachedToken(ChangedATOrganization);

        // [THEN] The token cached for the second organization is still used
        _Assert.IsTrue(ATFiskalyJWT.GetToken(UnchangedATOrganization, AccessToken, RefreshToken, ConnectionFingerprint), 'The token of the unchanged organization should still be used.');
        _Assert.AreEqual('access-2', AccessToken, 'Wrong access token.');
    end;

    [Test]
    procedure CredentialChangeDuringAuthenticationDoesNotKeepOldTokens()
    var
        ATOrganization: Record "NPR AT Organization";
        ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1949: tokens issued for the old credentials are not kept when the credentials change while the /auth request is in flight
        // [GIVEN] An AT organization without cached tokens, and a session that starts to authenticate with the old credentials
        CreateOrganization(ATOrganization);
        ATFiskalyJWT.GetToken(ATOrganization, AccessToken, RefreshToken, ConnectionFingerprint);

        // [WHEN] Another session replaces the API key before the tokens for the old key are cached
        _ATSecretMgt.SetSecretKey(ATOrganization.GetAPIKeyName(), 'new-key');
        SetToken(ATFiskalyJWT, ATOrganization, ConnectionFingerprint, 'access-1', 86400, 'refresh-1', 172800);

        // [THEN] Neither token issued for the old key is offered
        AssertNoCachedToken(ATOrganization);
    end;

    [Test]
    procedure NewTokenIsCachedAfterConnectionChange()
    var
        ATOrganization: Record "NPR AT Organization";
        ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        // [SCENARIO] COM-1949: after a change, the token issued for the new credentials is cached and reused
        // [GIVEN] An AT organization whose API key was replaced after a token was cached
        CreateOrganization(ATOrganization);
        CacheTokens(ATOrganization, 'access-1', 86400, 'refresh-1', 172800);
        _ATSecretMgt.SetSecretKey(ATOrganization.GetAPIKeyName(), 'new-key');
        AssertNoCachedToken(ATOrganization);

        // [WHEN] A token is issued for the new credentials
        CacheTokens(ATOrganization, 'access-2', 86400, 'refresh-2', 172800);

        // [THEN] That token is reused
        _Assert.IsTrue(ATFiskalyJWT.GetToken(ATOrganization, AccessToken, RefreshToken, ConnectionFingerprint), 'The new access token should be used.');
        _Assert.AreEqual('access-2', AccessToken, 'Wrong access token.');
    end;

    local procedure AssertNoCachedToken(ATOrganization: Record "NPR AT Organization")
    var
        ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT";
        AccessToken: Text;
        RefreshToken: Text;
        ConnectionFingerprint: Text;
    begin
        _Assert.IsFalse(ATFiskalyJWT.GetToken(ATOrganization, AccessToken, RefreshToken, ConnectionFingerprint), 'A token cached for the old connection should not be used.');
        _Assert.AreEqual('', AccessToken, 'A token cached for the old connection should not be used.');
        _Assert.AreEqual('', RefreshToken, 'A refresh token cached for the old connection should not be used.');
    end;

    local procedure CacheTokens(ATOrganization: Record "NPR AT Organization"; AccessToken: Text; AccessExpiresInSeconds: Integer; RefreshToken: Text; RefreshExpiresInSeconds: Integer)
    var
        ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT";
        AccessTokenOut: Text;
        RefreshTokenOut: Text;
        ConnectionFingerprint: Text;
    begin
        ATFiskalyJWT.GetToken(ATOrganization, AccessTokenOut, RefreshTokenOut, ConnectionFingerprint);
        SetToken(ATFiskalyJWT, ATOrganization, ConnectionFingerprint, AccessToken, AccessExpiresInSeconds, RefreshToken, RefreshExpiresInSeconds);
    end;

    local procedure SetToken(var ATFiskalyJWT: Codeunit "NPR AT Fiskaly JWT"; ATOrganization: Record "NPR AT Organization"; ConnectionFingerprint: Text; AccessToken: Text; AccessExpiresInSeconds: Integer; RefreshToken: Text; RefreshExpiresInSeconds: Integer)
    var
        ResponseJson: JsonObject;
        AccessTokenOut: Text;
    begin
        ResponseJson.Add('access_token', AccessToken);
        ResponseJson.Add('access_token_expires_at', UnixNow() + AccessExpiresInSeconds);
        ResponseJson.Add('refresh_token', RefreshToken);
        ResponseJson.Add('refresh_token_expires_at', UnixNow() + RefreshExpiresInSeconds);
        ATFiskalyJWT.SetToken(ATOrganization.SystemId, ConnectionFingerprint, ResponseJson.AsToken(), AccessTokenOut);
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

    local procedure CreateOrganization(var ATOrganization: Record "NPR AT Organization")
    var
        ATFiscalLibrary: Codeunit "NPR Library AT Fiscal";
    begin
        SetFiskalyApiUrl('https://rksv.fiskaly.com/api/v1/');
        ATFiscalLibrary.CreateATOrganization(ATOrganization);
        _ATSecretMgt.SetSecretKey(ATOrganization.GetAPIKeyName(), 'old-key');
        _ATSecretMgt.SetSecretKey(ATOrganization.GetAPISecretName(), 'old-secret');
    end;

    local procedure SetFiskalyApiUrl(FiskalyApiUrl: Text[250])
    var
        ATFiscalizationSetup: Record "NPR AT Fiscalization Setup";
    begin
        if not ATFiscalizationSetup.Get() then
            ATFiscalizationSetup.Insert();
        ATFiscalizationSetup."Fiskaly API URL" := FiskalyApiUrl;
        ATFiscalizationSetup.Modify();
    end;
}
