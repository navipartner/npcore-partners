#if not BC17
codeunit 6185010 "NPR Spfy WH Worker Http" implements "NPR Spfy IWebhook Worker Http"
{
    Access = Internal;

    var
        _ApiKeyMissing: Boolean;

    procedure BaseUrl(): Text
    begin
        if UsesProductionService() then
            exit(ProductionBaseUrl());
        exit(PreliveBaseUrl());
    end;

    procedure Post(Path: Text; RequestBody: Text; var StatusCode: Integer; var ResponseBody: Text): Boolean
    begin
        StatusCode := 0;
        ResponseBody := '';
        _ApiKeyMissing := false;
        ClearLastError();
        exit(TryPost(BaseUrl() + Path, RequestBody, StatusCode, ResponseBody));
    end;

    procedure PostTestNotification(WebhookUrl: Text; Topic: Text; var StatusCode: Integer; var ResponseBody: Text): Boolean
    begin
        StatusCode := 0;
        ResponseBody := '';
        _ApiKeyMissing := false;
        ClearLastError();
        exit(TryPostTestNotification(WebhookUrl, Topic, StatusCode, ResponseBody));
    end;

    procedure ApiKeyMissing(): Boolean
    begin
        exit(_ApiKeyMissing);
    end;

    internal procedure ProductionBaseUrl(): Text
    var
        ProductionBaseUrlTok: Label 'https://shopify-webhook.npretail.app', Locked = true;
    begin
        exit(ProductionBaseUrlTok);
    end;

    internal procedure PreliveBaseUrl(): Text
    var
        PreliveBaseUrlTok: Label 'https://shopify-webhook-prelive.navipartner-prelive.workers.dev', Locked = true;
    begin
        exit(PreliveBaseUrlTok);
    end;

    /// <summary>
    /// Only a production environment of Business Central online uses the production service.
    /// Sandboxes and Business Central on-prem use the prelive one, so the key of the production service is never typed in by hand anywhere.
    /// </summary>
    procedure UsesProductionService(): Boolean
    var
        EnvironmentInformation: Codeunit "Environment Information";
    begin
        exit(EnvironmentInformation.IsSaaSInfrastructure() and EnvironmentInformation.IsProduction());
    end;

    /// <summary>Name of the Azure Key Vault secret that holds the API key of the service this environment uses. The Bitwarden entry of the prelive key has the same name.</summary>
    internal procedure ApiKeyName(): Text
    begin
        exit(ApiKeyName(UsesProductionService()));
    end;

    /// <summary>Name of the Azure Key Vault secret that holds the API key of the production service, or of the prelive one.</summary>
    internal procedure ApiKeyName(ProductionService: Boolean): Text
    var
        ProductionKeyNameTok: Label 'NPCloudflareShopifyWebhookAPIKey', Locked = true;
        PreliveKeyNameTok: Label 'NPCloudflareShopifyWebhookAPIKeyPrelive', Locked = true;
    begin
        if ProductionService then
            exit(ProductionKeyNameTok);
        exit(PreliveKeyNameTok);
    end;

    [TryFunction]
    [NonDebuggable]
    local procedure TryPost(Url: Text; RequestBody: Text; var StatusCode: Integer; var ResponseBody: Text)
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
        Content: HttpContent;
        ContentHeaders: HttpHeaders;
        RequestHeaders: HttpHeaders;
        RequestMessage: HttpRequestMessage;
        ApiKey: Text;
    begin
        if not AzureKeyVaultMgt.TryGetAzureKeyVaultSecret(ApiKeyName(), ApiKey) then begin
            _ApiKeyMissing := true;
            Error(GetLastErrorText());
        end;

        Content.WriteFrom(RequestBody);
        Content.GetHeaders(ContentHeaders);
        if ContentHeaders.Contains('Content-Type') then
            ContentHeaders.Remove('Content-Type');
        ContentHeaders.Add('Content-Type', 'application/json');

        RequestMessage.Method := 'POST';
        RequestMessage.SetRequestUri(Url);
        RequestMessage.Content := Content;
        RequestMessage.GetHeaders(RequestHeaders);
        RequestHeaders.Add('Authorization', 'Bearer ' + ApiKey);

        Send(RequestMessage, StatusCode, ResponseBody);
    end;

    [TryFunction]
    [NonDebuggable]
    local procedure TryPostTestNotification(WebhookUrl: Text; Topic: Text; var StatusCode: Integer; var ResponseBody: Text)
    var
        Content: HttpContent;
        ContentHeaders: HttpHeaders;
        RequestHeaders: HttpHeaders;
        RequestMessage: HttpRequestMessage;
    begin
        Content.WriteFrom('{}');
        Content.GetHeaders(ContentHeaders);
        if ContentHeaders.Contains('Content-Type') then
            ContentHeaders.Remove('Content-Type');
        ContentHeaders.Add('Content-Type', 'application/json');

        // The address is the key to its company, as it is for Shopify. The API key of the service is not for this call.
        RequestMessage.Method := 'POST';
        RequestMessage.SetRequestUri(WebhookUrl);
        RequestMessage.Content := Content;
        RequestMessage.GetHeaders(RequestHeaders);
        RequestHeaders.Add('X-Shopify-Topic', Topic);
        RequestHeaders.Add('X-Shopify-Webhook-Id', LowerCase(DelChr(Format(CreateGuid()), '=', '{}')));

        Send(RequestMessage, StatusCode, ResponseBody);
    end;

    [NonDebuggable]
    local procedure Send(RequestMessage: HttpRequestMessage; var StatusCode: Integer; var ResponseBody: Text)
    var
        Client: HttpClient;
        ResponseMessage: HttpResponseMessage;
        ClientErrorText: Text;
        BlockedErr: Label 'Business Central blocked the call to the Shopify webhook service. Allow HttpClient requests for the NP Retail extension on the Extension Management page.';
        NoAnswerErr: Label 'The Shopify webhook service did not answer.';
        NoAnswerReasonErr: Label 'The Shopify webhook service did not answer: %1', Comment = '%1 - Error of the HTTP client';
    begin
        Client.Timeout := 15000;
        if not Client.Send(RequestMessage, ResponseMessage) then begin
            if ResponseMessage.IsBlockedByEnvironment() then
                Error(BlockedErr);
            ClientErrorText := GetLastErrorText();
            // A webhook address lets its holder deliver to the company, so an error that repeats the address is not passed on.
            if (ClientErrorText = '') or ClientErrorText.Contains('token=') then
                Error(NoAnswerErr);
            Error(NoAnswerReasonErr, ClientErrorText);
        end;
        StatusCode := ResponseMessage.HttpStatusCode();
        ResponseMessage.Content.ReadAs(ResponseBody);
    end;
}
#endif
