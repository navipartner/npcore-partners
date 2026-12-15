codeunit 6014560 "NPR FiskalyJWT"
{
    Access = Internal;
    SingleInstance = true;

    procedure SetJWT(ConnectionID: Guid; ConnectionFingerprint: Text; ResponseJson: JsonToken; var AccessTokenOut: Text)
    var
        TypeHelper: Codeunit "Type Helper";
        JToken: JsonToken;
    begin
        _ConnectionFingerprints.Set(ConnectionID, ConnectionFingerprint);
        if _RefreshDeferredUntil.ContainsKey(ConnectionID) then
            _RefreshDeferredUntil.Remove(ConnectionID);

        ResponseJson.SelectToken('access_token', JToken);
        if AccessTokens.ContainsKey(ConnectionID) then
            AccessTokens.Remove(ConnectionID);
        AccessTokens.Add(ConnectionID, JToken.AsValue().AsText());

        ResponseJson.SelectToken('access_token_expires_at', JToken);
        if AccessTokenExpiryTerm.ContainsKey(ConnectionID) then
            AccessTokenExpiryTerm.Remove(ConnectionID);
        AccessTokenExpiryTerm.Add(ConnectionID, TypeHelper.EvaluateUnixTimestamp(JToken.AsValue().AsBigInteger()));

        ResponseJson.SelectToken('refresh_token', JToken);
        if RefreshTokens.ContainsKey(ConnectionID) then
            RefreshTokens.Remove(ConnectionID);
        RefreshTokens.Add(ConnectionID, JToken.AsValue().AsText());

        ResponseJson.SelectToken('refresh_token_expires_at', JToken);
        if RefreshTokenExpiryTerm.ContainsKey(ConnectionID) then
            RefreshTokenExpiryTerm.Remove(ConnectionID);
        RefreshTokenExpiryTerm.Add(ConnectionID, TypeHelper.EvaluateUnixTimestamp(JToken.AsValue().AsBigInteger()));

        AccessTokens.Get(ConnectionID, AccessTokenOut);
    end;

    procedure GetToken(ConnectionParameters: Record "NPR DE Audit Setup"; var AccessTokenOut: Text; var RefreshTokenOut: Text; var ConnectionFingerprintOut: Text): Boolean
    var
        SelectedAccessToken: Text;
        SelectedRefreshToken: Text;
        ExpirationThresholdDateTime: DateTime;
        SelectedTokenExpiresAt: DateTime;
        ConnectionID: Guid;
    begin
        AccessTokenOut := '';
        RefreshTokenOut := '';
        ConnectionID := ConnectionParameters.SystemId;
        ConnectionFingerprintOut := GetConnectionFingerprint(ConnectionParameters);
        if not IsCachedForConnection(ConnectionID, ConnectionFingerprintOut) then begin
            ClearTokens(ConnectionID);
            exit(false);
        end;

        if not AccessTokens.Get(ConnectionID, SelectedAccessToken) or (SelectedAccessToken = '') then
            exit(false);

        ExpirationThresholdDateTime := CurrentDateTime() + ExpirySafetyMarginInSeconds() * 1000;

        if AccessTokenExpiryTerm.Get(ConnectionID, SelectedTokenExpiresAt) then
            if (ExpirationThresholdDateTime < SelectedTokenExpiresAt) and (SelectedTokenExpiresAt <> 0DT) then begin
                AccessTokenOut := SelectedAccessToken;
                exit(true);
            end;

        if IsRefreshDeferred(ConnectionID) then
            if GetUnexpiredAccessToken(ConnectionID, ConnectionFingerprintOut, AccessTokenOut) then
                exit(true);

        if RefreshTokens.Get(ConnectionID, SelectedRefreshToken) and (SelectedRefreshToken <> '') then
            if RefreshTokenExpiryTerm.Get(ConnectionID, SelectedTokenExpiresAt) then
                if (ExpirationThresholdDateTime < SelectedTokenExpiresAt) and (SelectedTokenExpiresAt <> 0DT) then
                    RefreshTokenOut := SelectedRefreshToken;

        exit(false);
    end;

    procedure GetUnexpiredAccessToken(ConnectionID: Guid; ConnectionFingerprint: Text; var AccessTokenOut: Text): Boolean
    var
        SelectedAccessToken: Text;
        SelectedTokenExpiresAt: DateTime;
    begin
        AccessTokenOut := '';
        if not IsCachedForConnection(ConnectionID, ConnectionFingerprint) then
            exit(false);
        if not AccessTokens.Get(ConnectionID, SelectedAccessToken) or (SelectedAccessToken = '') then
            exit(false);
        if not AccessTokenExpiryTerm.Get(ConnectionID, SelectedTokenExpiresAt) then
            exit(false);
        if (SelectedTokenExpiresAt = 0DT) or (SelectedTokenExpiresAt <= CurrentDateTime() + MinimumRemainingLifetimeInSeconds() * 1000) then
            exit(false);
        AccessTokenOut := SelectedAccessToken;
        exit(true);
    end;

    procedure InvalidateToken(ConnectionID: Guid)
    begin
        ClearTokens(ConnectionID);
    end;

    procedure InvalidateRefreshToken(ConnectionID: Guid)
    begin
        if RefreshTokens.ContainsKey(ConnectionID) then
            RefreshTokens.Remove(ConnectionID);
        if RefreshTokenExpiryTerm.ContainsKey(ConnectionID) then
            RefreshTokenExpiryTerm.Remove(ConnectionID);
    end;

    procedure DeferRefresh(ConnectionID: Guid)
    begin
        _RefreshDeferredUntil.Set(ConnectionID, CurrentDateTime() + RefreshRetryDelayInSeconds() * 1000);
    end;

    local procedure IsRefreshDeferred(ConnectionID: Guid): Boolean
    var
        DeferredUntil: DateTime;
    begin
        if not _RefreshDeferredUntil.Get(ConnectionID, DeferredUntil) then
            exit(false);
        exit(CurrentDateTime() < DeferredUntil);
    end;

    local procedure MinimumRemainingLifetimeInSeconds(): Integer
    begin
        exit(10);
    end;

    local procedure RefreshRetryDelayInSeconds(): Integer
    begin
        exit(30);
    end;

    local procedure ExpirySafetyMarginInSeconds(): Integer
    begin
        exit(120);
    end;

    local procedure IsCachedForConnection(ConnectionID: Guid; ConnectionFingerprint: Text): Boolean
    var
        CachedFingerprint: Text;
    begin
        if not _ConnectionFingerprints.Get(ConnectionID, CachedFingerprint) then
            exit(false);
        exit(CachedFingerprint = ConnectionFingerprint);
    end;

    local procedure ClearTokens(ConnectionID: Guid)
    begin
        if _ConnectionFingerprints.ContainsKey(ConnectionID) then
            _ConnectionFingerprints.Remove(ConnectionID);
        if AccessTokens.ContainsKey(ConnectionID) then
            AccessTokens.Remove(ConnectionID);
        if AccessTokenExpiryTerm.ContainsKey(ConnectionID) then
            AccessTokenExpiryTerm.Remove(ConnectionID);
        if RefreshTokens.ContainsKey(ConnectionID) then
            RefreshTokens.Remove(ConnectionID);
        if RefreshTokenExpiryTerm.ContainsKey(ConnectionID) then
            RefreshTokenExpiryTerm.Remove(ConnectionID);
        if _RefreshDeferredUntil.ContainsKey(ConnectionID) then
            _RefreshDeferredUntil.Remove(ConnectionID);
    end;

    [NonDebuggable]
    local procedure GetConnectionFingerprint(ConnectionParameters: Record "NPR DE Audit Setup"): Text
    var
        CryptographyManagement: Codeunit "Cryptography Management";
        DESecretMgt: Codeunit "NPR DE Secret Mgt.";
        HashAlgorithmType: Option MD5,SHA1,SHA256,SHA384,SHA512;
        FingerprintSourceLbl: Label '%1|%2|%3|%4|%5', Locked = true;
    begin
        exit(CryptographyManagement.GenerateHash(
            StrSubstNo(
                FingerprintSourceLbl,
                ConnectionParameters."Api URL",
                ConnectionParameters."DSFINVK Api URL",
                ConnectionParameters."Submission Api URL",
                DESecretMgt.GetSecretKey(ConnectionParameters.ApiKeyLbl()),
                DESecretMgt.GetSecretKey(ConnectionParameters.ApiSecretLbl())),
            HashAlgorithmType::SHA256));
    end;

    var
        _ConnectionFingerprints: Dictionary of [Guid, Text];
        AccessTokens: Dictionary of [Guid, Text];
        RefreshTokens: Dictionary of [Guid, Text];
        AccessTokenExpiryTerm: Dictionary of [Guid, DateTime];
        RefreshTokenExpiryTerm: Dictionary of [Guid, DateTime];
        _RefreshDeferredUntil: Dictionary of [Guid, DateTime];
}
