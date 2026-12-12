codeunit 6184862 "NPR AT Fiskaly JWT"
{
    Access = Internal;
    SingleInstance = true;

    var
        _ConnectionFingerprints: Dictionary of [Guid, Text];
        AccessTokenExpiryTerm: Dictionary of [Guid, DateTime];
        RefreshTokenExpiryTerm: Dictionary of [Guid, DateTime];
        AccessTokens: Dictionary of [Guid, Text];
        RefreshTokens: Dictionary of [Guid, Text];

    internal procedure GetToken(ATOrganization: Record "NPR AT Organization"; var AccessTokenOut: Text; var RefreshTokenOut: Text; var ConnectionFingerprintOut: Text): Boolean
    var
        JobQueueManagement: Codeunit "NPR Job Queue Management";
        ExpirationThresholdDateTime: DateTime;
        SelectedTokenExpiresAt: DateTime;
        ConnectionID: Guid;
        SelectedAccessToken: Text;
        SelectedRefreshToken: Text;
    begin
        AccessTokenOut := '';
        RefreshTokenOut := '';
        ConnectionID := ATOrganization.SystemId;
        ConnectionFingerprintOut := GetConnectionFingerprint(ATOrganization);
        if not IsCachedForConnection(ConnectionID, ConnectionFingerprintOut) then begin
            ClearTokens(ConnectionID);
            exit(false);
        end;

        if not AccessTokens.Get(ConnectionID, SelectedAccessToken) or (SelectedAccessToken = '') then
            exit(false);

        ExpirationThresholdDateTime := RoundDateTime(JobQueueManagement.NowWithDelayInSeconds(-120), 1000);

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

    internal procedure SetToken(ConnectionId: Guid; ConnectionFingerprint: Text; ResponseJson: JsonToken; var AccessTokenOut: Text)
    var
        TypeHelper: Codeunit "Type Helper";
        JToken: JsonToken;
    begin
        _ConnectionFingerprints.Set(ConnectionId, ConnectionFingerprint);

        ResponseJson.SelectToken('access_token', JToken);
        if AccessTokens.ContainsKey(ConnectionId) then
            AccessTokens.Remove(ConnectionId);
        AccessTokens.Add(ConnectionId, JToken.AsValue().AsText());

        ResponseJson.SelectToken('access_token_expires_at', JToken);
        if AccessTokenExpiryTerm.ContainsKey(ConnectionId) then
            AccessTokenExpiryTerm.Remove(ConnectionId);
        AccessTokenExpiryTerm.Add(ConnectionId, TypeHelper.EvaluateUnixTimestamp(JToken.AsValue().AsBigInteger()));

        ResponseJson.SelectToken('refresh_token', JToken);
        if RefreshTokens.ContainsKey(ConnectionId) then
            RefreshTokens.Remove(ConnectionId);
        RefreshTokens.Add(ConnectionId, JToken.AsValue().AsText());

        ResponseJson.SelectToken('refresh_token_expires_at', JToken);
        if RefreshTokenExpiryTerm.ContainsKey(ConnectionId) then
            RefreshTokenExpiryTerm.Remove(ConnectionId);
        RefreshTokenExpiryTerm.Add(ConnectionId, TypeHelper.EvaluateUnixTimestamp(JToken.AsValue().AsBigInteger()));

        AccessTokens.Get(ConnectionId, AccessTokenOut);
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
    local procedure GetConnectionFingerprint(ATOrganization: Record "NPR AT Organization"): Text
    var
        ATFiscalizationSetup: Record "NPR AT Fiscalization Setup";
        CryptographyManagement: Codeunit "Cryptography Management";
        ATSecretMgt: Codeunit "NPR AT Secret Mgt.";
        HashAlgorithmType: Option MD5,SHA1,SHA256,SHA384,SHA512;
        FingerprintSourceLbl: Label '%1|%2|%3', Locked = true;
    begin
        ATFiscalizationSetup.SetLoadFields("Fiskaly API URL");
        if not ATFiscalizationSetup.Get() then
            Clear(ATFiscalizationSetup);
        exit(CryptographyManagement.GenerateHash(
            StrSubstNo(
                FingerprintSourceLbl,
                ATFiscalizationSetup."Fiskaly API URL",
                ATSecretMgt.GetSecretKey(ATOrganization.GetAPIKeyName()),
                ATSecretMgt.GetSecretKey(ATOrganization.GetAPISecretName())),
            HashAlgorithmType::SHA256));
    end;
}
