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
        NPRJobQueueMgt: Codeunit "NPR Job Queue Management";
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

        ExpirationThresholdDateTime := RoundDateTime(NPRJobQueueMgt.NowWithDelayInSeconds(-120), 1000);

        if AccessTokenExpiryTerm.Get(ConnectionID, SelectedTokenExpiresAt) then
            if (ExpirationThresholdDateTime < SelectedTokenExpiresAt) and (SelectedTokenExpiresAt <> 0DT) then begin
                AccessTokenOut := SelectedAccessToken;
                exit(true);
            end;

        if RefreshTokens.Get(ConnectionID, SelectedRefreshToken) and (SelectedRefreshToken <> '') then
            if RefreshTokenExpiryTerm.Get(ConnectionID, SelectedTokenExpiresAt) then
                if (ExpirationThresholdDateTime < SelectedTokenExpiresAt) and (SelectedTokenExpiresAt <> 0DT) then
                    RefreshTokenOut := SelectedRefreshToken;

        exit(false);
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
}
