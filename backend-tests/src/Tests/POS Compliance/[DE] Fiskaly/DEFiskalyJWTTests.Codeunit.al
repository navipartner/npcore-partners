codeunit 85682 "NPR DE Fiskaly JWT Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _DESecretMgt: Codeunit "NPR DE Secret Mgt.";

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
