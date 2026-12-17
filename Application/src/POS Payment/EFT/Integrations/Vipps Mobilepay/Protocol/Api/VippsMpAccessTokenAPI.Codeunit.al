codeunit 6184709 "NPR Vipps Mp AccessToken API"
{
    Access = Internal;
    SingleInstance = true;

    var
        _AccessTokens: Dictionary of [Text, SecretText];
        _AccessTokensExpiresAt: Dictionary of [Text, DateTime];

    internal procedure ClearCachedAccessTokens()
    begin
        clear(_AccessTokens);
        clear(_AccessTokensExpiresAt);
    end;

    internal procedure SetCachedAccessToken(client_id: Text; token: SecretText; expiresAt: DateTime)
    begin
        _AccessTokens.Set(client_id, token);
        _AccessTokensExpiresAt.Set(client_id, expiresAt);
    end;

    [TryFunction]
    internal procedure GetAccessToken(VippsMpStore: Record "NPR Vipps Mp Store"; var AccessToken: SecretText)
    var
        ExpiresAt: DateTime;
    begin
        GetAccessToken(VippsMpStore, AccessToken, ExpiresAt);
    end;

    [TryFunction]
    internal procedure GetAccessToken(VippsMpStore: Record "NPR Vipps Mp Store"; var AccessToken: SecretText; var ExpiresAt: DateTime)
    var
        VippsMpUtil: Codeunit "NPR Vipps Mp Util";
        Partner_client_id: Text;
        Partner_client_secret: SecretText;
        Partner_client_sub: SecretText;
    begin
        if (VippsMpStore."Partner API Enabled") then begin
            if (VippsMpStore.Sandbox) then Error('Can''t use Partner keys in Sandbox mode.');
            Partner_client_id := VippsMpUtil.VippsPartnerClientId();
            Partner_client_secret := VippsMpUtil.VippsPartnerClientSecret();
            Partner_client_sub := VippsMpUtil.VippsPartnerSubkey();
            GetAccessToken(VippsMpStore."Merchant Serial Number", Partner_client_id, Partner_client_secret, Partner_client_sub, False, AccessToken, ExpiresAt);
        end else begin
            GetAccessToken(VippsMpStore."Merchant Serial Number", VippsMpStore."Client Id", VippsMpStore."Client Secret", VippsMpStore."Client Sub. Key", VippsMpStore.Sandbox, AccessToken, ExpiresAt);
        end;
    end;

    [TryFunction]
    internal procedure GetAccessToken(Msn: Text; ClientId: Text; ClientSecret: SecretText; SubscriptionKey: SecretText; Sandbox: Boolean; var AccessToken: SecretText)
    var
        ExpiresAt: DateTime;
    begin
        GetAccessToken(Msn, ClientId, ClientSecret, SubscriptionKey, Sandbox, AccessToken, ExpiresAt);
    end;

    [TryFunction]
    [NonDebuggable]
    internal procedure GetAccessToken(Msn: Text; ClientId: Text; ClientSecret: SecretText; SubscriptionKey: SecretText; Sandbox: Boolean; var AccessToken: SecretText; var ExpiresAt: DateTime)
    var
        VippsMpUtil: Codeunit "NPR Vipps Mp Util";
        VippsMpResponseHandler: Codeunit "NPR Vipps Mp Response Handler";
        Http: HttpClient;
        HttpContent: HttpContent;
        HttpResponse: HttpResponseMessage;
        HttpResponseTxt: Text;
        Response: JsonObject;
        Token1: JsonToken;
        Token2: JsonToken;
        TokenErr: Label 'Vipps refused the access token request.\Status Code: %1 - %2\Error: %3', Comment = '%1 = http status code, %2 = http reason phrase, %3 = error description';
    begin
        if (ValidateAccessToken(ClientId)) then begin
            AccessToken := _AccessTokens.Get(ClientId);
            ExpiresAt := _AccessTokensExpiresAt.Get(ClientId);
            exit;
        end;
        VippsMpUtil.InitHttpClient(Http, Sandbox);
        Http.DefaultRequestHeaders().Add(VippsMpUtil.HeaderNameClientId(), ClientId);
        Http.DefaultRequestHeaders().Add(VippsMpUtil.HeaderNameClientSecret(), ClientSecret);
        Http.DefaultRequestHeaders().Add(VippsMpUtil.HeaderNameClientSubKey(), SubscriptionKey);
        Http.DefaultRequestHeaders().Add(VippsMpUtil.HeaderNameMerchantSerialNo(), Msn);
        Http.Post('accesstoken/get', HttpContent, HttpResponse);
        HttpResponse.Content.ReadAs(HttpResponseTxt);
        if (HttpResponse.IsSuccessStatusCode()) then begin
            Response.ReadFrom(HttpResponseTxt);
            Response.Get('access_token', Token1);
            Response.Get('expires_in', Token2);
            AccessToken := Token1.AsValue().AsText();
            //Now + (Expires in Seconds) - (10 minute buffer)
            ExpiresAt := CurrentDateTime + (Token2.AsValue().AsInteger() * 1000) - (10 * 60 * 1000);
            SetCachedAccessToken(ClientId, AccessToken, ExpiresAt);
        end else begin
            // An unexpected body shape keeps the raw answer rather than replacing it with a parse error
            if Response.ReadFrom(HttpResponseTxt) then
                if VippsMpResponseHandler.HttpErrorResponseMessage(Response, HttpResponseTxt) then;
            Error(TokenErr, HttpResponse.HttpStatusCode(), HttpResponse.ReasonPhrase(), HttpResponseTxt);
        end;
    end;

    local procedure ValidateAccessToken(client_id: Text): Boolean
    begin
        if (not _AccessTokens.ContainsKey(client_id)) then
            exit(false);
        if (_AccessTokensExpiresAt.Get(client_id) < CurrentDateTime) then begin
            _AccessTokens.Remove(client_id);
            _AccessTokensExpiresAt.Remove(client_id);
            exit(false);
        end;
        exit(true);
    end;
}