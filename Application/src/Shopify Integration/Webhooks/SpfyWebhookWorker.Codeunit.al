#if not BC17
codeunit 6185009 "NPR Spfy Webhook Worker"
{
    // The Shopify webhook service is the Cloudflare Worker "shopify-webhook". Shopify sends the notifications to an address of that service, and the service
    // passes them on to this company. The address shows nothing about its destination, so the service is also the only one who can tell where an address delivers to.
    Access = Internal;

    var
        _Http: Interface "NPR Spfy IWebhook Worker Http";
        _Destinations: Dictionary of [Text, Text];
        _NotAnswered: List of [Text];
        _DestinationsErrorText: Text;
        _LastApiStatusCode: Integer;
        _LastErrorText: Text;
        _HttpSet: Boolean;
        _Available: Boolean;
        _AvailableSet: Boolean;
        _OnPrem: Boolean;
        _OnPremSet: Boolean;
        _CanReadApps: Boolean;
        _CanReadAppsSet: Boolean;
        _WebhookPathTok: Label '/webhook?', Locked = true;
        _OnPremAddressKeyTok: Label 'NPRSpfyWebhookOnPremAddress', Locked = true;

    internal procedure SetHttp(Http: Interface "NPR Spfy IWebhook Worker Http")
    begin
        _Http := Http;
        _HttpSet := true;
    end;

    /// <summary>Overrides whether this environment gets its webhook addresses from the service. Defaults to the rule in IsAvailable().</summary>
    internal procedure SetAvailable(Available: Boolean)
    begin
        _Available := Available;
        _AvailableSet := true;
    end;

    /// <summary>Overrides whether this is Business Central on-prem. Defaults to the current server.</summary>
    internal procedure SetOnPrem(OnPrem: Boolean)
    begin
        _OnPrem := OnPrem;
        _OnPremSet := true;
    end;

    /// <summary>Overrides whether the user can read which Entra apps are registered in this environment. Defaults to the permissions of the user.</summary>
    internal procedure SetCanReadApps(CanRead: Boolean)
    begin
        _CanReadApps := CanRead;
        _CanReadAppsSet := true;
    end;

    local procedure CanReadApps(): Boolean
    var
        AADApplication: Record "AAD Application";
    begin
        if _CanReadAppsSet then
            exit(_CanReadApps);
        exit(AADApplication.ReadPermission());
    end;

    local procedure GetHttp(): Interface "NPR Spfy IWebhook Worker Http"
    var
        DefaultHttp: Codeunit "NPR Spfy WH Worker Http";
    begin
        if not _HttpSet then begin
            _Http := DefaultHttp;
            _HttpSet := true;
        end;
        exit(_Http);
    end;

    internal procedure IsOnPrem(): Boolean
    var
        EnvironmentInformation: Codeunit "Environment Information";
    begin
        if _OnPremSet then
            exit(_OnPrem);
        exit(not EnvironmentInformation.IsSaaSInfrastructure());
    end;

    /// <summary>
    /// Whether this environment gets its webhook addresses from the service.
    /// A sandbox does only when the Entra app that the prelive service signs in with is registered in it. Until then the subscriptions it has stay where they are.
    /// </summary>
    internal procedure IsAvailable(): Boolean
    begin
        if _AvailableSet then
            exit(_Available);
        if IsOnPrem() or GetHttp().UsesProductionService() then
            exit(true);
        exit(AppIsRegistered(HandlerAppClientId()));
    end;

    /// <summary>
    /// Whether the Azure Function can pass notifications on to this environment. The function signs in with the Entra app of the production service.
    /// A sandbox can be set up with the app of the prelive service alone: an address of the function would then take the notifications of Shopify and lose them all.
    /// </summary>
    internal procedure FunctionCanDeliver(): Boolean
    begin
        if IsOnPrem() then
            exit(false);
        if GetHttp().UsesProductionService() then
            exit(true);
        exit(AppIsRegistered(ProductionAppClientId()));
    end;

    /// <summary>
    /// Whether this is a sandbox of Business Central online in which the Entra app of the service is not registered. The service cannot sign in to such a sandbox,
    /// so it is not asked for an address there, and no webhook is turned on: a user registers the app and gives it consent first.
    /// </summary>
    internal procedure WaitsForHandlerApp(): Boolean
    begin
        if IsOnPrem() or GetHttp().UsesProductionService() then
            exit(false);
        if IsAvailable() then
            exit(false);
        // Who cannot read the apps cannot say that this one is missing: see CannotTellRegisteredApps().
        exit(CanReadApps());
    end;

    /// <summary>
    /// Whether this is a sandbox of Business Central online whose user cannot read which Entra apps are registered in it. For such a user neither the service
    /// nor the Azure Function is known to be able to sign in here, so no webhook is turned on: Shopify would get an address that may take its notifications and lose them all.
    /// </summary>
    internal procedure CannotTellRegisteredApps(): Boolean
    begin
        if _AvailableSet or IsOnPrem() or GetHttp().UsesProductionService() then
            exit(false);
        exit(not CanReadApps());
    end;

    /// <summary>Why no webhook can be turned on by a user of a sandbox who cannot read which Entra apps are registered in it, and what to do about it.</summary>
    internal procedure AppsNotReadableErrorText(): Text
    var
        AADApplication: Record "AAD Application";
        AppsNotReadableErr: Label 'Shopify webhooks cannot be turned on in this sandbox by a user who has no permission to read the table "%1": without it, it cannot be told whether the webhook handler app for sandboxes is registered here. Ask an administrator to turn the webhook on, or to give you that permission.', Comment = '%1 - Caption of the table that holds the registered Microsoft Entra applications';
    begin
        exit(StrSubstNo(AppsNotReadableErr, AADApplication.TableCaption()));
    end;

    /// <summary>
    /// What the pages tell the users of a sandbox that waits for the Entra app of the service, or an empty text where nothing waits.
    /// The subscriptions that such a sandbox has on the Azure Function keep delivering as long as the function can sign in there.
    /// A subscription that is on the service already delivers nothing until the app is registered.
    /// Each text is one short line: a page cuts a notification that does not fit into its bar, and the name of the action with it.
    /// </summary>
    internal procedure HandlerAppMissingText(): Text
    var
        StillThroughFunctionMsg: Label 'Shopify webhooks will stop arriving in this sandbox. Register the webhook handler app for sandboxes to keep them.';
        NothingArrivesMsg: Label 'Shopify webhooks do not arrive in this sandbox. Register the webhook handler app for sandboxes to get them.';
    begin
        if not WaitsForHandlerApp() then
            exit('');
        if FunctionCanDeliver() and not SomeSubscriptionIsOnTheService() then
            exit(StillThroughFunctionMsg);
        exit(NothingArrivesMsg);
    end;

    local procedure SomeSubscriptionIsOnTheService(): Boolean
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        SpfyWebhookSubscription.SetLoadFields(Address);
        if SpfyWebhookSubscription.FindSet() then
            repeat
                if IsAddressOfThisService(SpfyWebhookSubscription.Address) then
                    exit(true);
            until SpfyWebhookSubscription.Next() = 0;
        exit(false);
    end;

    /// <summary>Why no webhook can be turned on in a sandbox that waits for the Entra app of the service, and what to do about it.</summary>
    internal procedure HandlerAppMissingErrorText(): Text
    var
        RegisterAppFirstErr: Label 'Shopify webhooks cannot be turned on in this sandbox yet, because the webhook handler app for sandboxes is not registered in it. Run the action "Register Webhook Handler App" on the Shopify Integration Setup page first. It registers the app and asks for admin consent, so it takes a user who is both a Microsoft Entra ID administrator and a Business Central administrator.';
    begin
        exit(RegisterAppFirstErr);
    end;

    /// <summary>
    /// Whether a store of this environment can have the signatures of its notifications checked by the service.
    /// Only production environments of Business Central online can: sandboxes and Business Central on-prem get every notification passed on unchecked.
    /// </summary>
    internal procedure OffersSignatureCheck(): Boolean
    begin
        if IsOnPrem() then
            exit(false);
        exit(GetHttp().UsesProductionService());
    end;

    /// <summary>
    /// Client ID of the Entra app that the service of this environment signs in to Business Central with.
    /// The prelive service has an app of its own, which production environments never register, so nothing of prelive can reach a production environment.
    /// </summary>
    internal procedure HandlerAppClientId() ClientId: Guid
    var
        PreliveAppIdTok: Label '{22c45268-dc48-4a83-8971-129499546bd9}', Locked = true;
    begin
        if GetHttp().UsesProductionService() then
            exit(ProductionAppClientId());
        Evaluate(ClientId, PreliveAppIdTok);
    end;

    /// <summary>Client ID of the Entra app that the production service signs in with, and the Azure Function too.</summary>
    local procedure ProductionAppClientId() ClientId: Guid
    var
        ProductionAppIdTok: Label '{cc658235-645e-4fd3-a254-2f777077579a}', Locked = true;
    begin
        Evaluate(ClientId, ProductionAppIdTok);
    end;

    internal procedure HandlerAppDisplayName(): Text[50]
    var
        ProductionAppNameTok: Label 'Shopify Webhooks', Locked = true;
        PreliveAppNameTok: Label 'Shopify Webhooks Prelive', Locked = true;
    begin
        if GetHttp().UsesProductionService() then
            exit(ProductionAppNameTok);
        exit(PreliveAppNameTok);
    end;

    local procedure AppIsRegistered(ClientId: Guid): Boolean
    var
        AADApplication: Record "AAD Application";
    begin
        if not CanReadApps() then
            exit(false);
        if not AADApplication.Get(ClientId) then
            exit(false);
        exit(AADApplication.State = AADApplication.State::Enabled);
    end;

    /// <summary>
    /// Asks the service for the webhook address of a company in Business Central online. The same company always gets the same address.
    /// Returns false when no address was received; LastErrorText() then says why.
    /// </summary>
    internal procedure TryGetWebhookUrl(TenantId: Text; EnvironmentName: Text; DestinationCompanyName: Text; var WebhookUrl: Text): Boolean
    var
        Request: JsonObject;
        ReportsVerification: Boolean;
        SignatureCheck: Boolean;
    begin
        Request.Add('tenantId', TenantId);
        Request.Add('environment', EnvironmentName);
        Request.Add('companyName', DestinationCompanyName);
        exit(RequestWebhookUrl(Request, WebhookUrl, SignatureCheck, ReportsVerification));
    end;

    /// <summary>
    /// Asks the service for the webhook address of a company in Business Central online that holds the client ID of a Shopify app.
    /// The service passes a notification to such an address on only when that app signed it. Each Shopify app gets an address of its own.
    /// SignatureCheck is false when the service holds no client secret of the app. It then refuses every notification to the address, so the address must not be given to Shopify.
    /// ReportsVerification is false when the service does not mark the notifications that it verified. Business Central refuses what is not marked for a store
    /// with the check on, so the address of such a service must not be given to Shopify either.
    /// Returns false when no address was received; LastErrorText() then says why.
    /// </summary>
    internal procedure TryGetWebhookUrl(TenantId: Text; EnvironmentName: Text; DestinationCompanyName: Text; ShopifyClientId: Text; var WebhookUrl: Text; var SignatureCheck: Boolean; var ReportsVerification: Boolean): Boolean
    var
        Request: JsonObject;
    begin
        Request.Add('tenantId', TenantId);
        Request.Add('environment', EnvironmentName);
        Request.Add('companyName', DestinationCompanyName);
        Request.Add('shopifyClientId', ShopifyClientId);
        exit(RequestWebhookUrl(Request, WebhookUrl, SignatureCheck, ReportsVerification));
    end;

    /// <summary>
    /// Asks the service for the webhook address of a company on a Business Central server. The service signs in to the server with the given user and password,
    /// which it seals into the address. Returns false when no address was received; LastErrorText() then says why.
    /// </summary>
    [NonDebuggable]
    internal procedure TryGetOnPremWebhookUrl(BcBaseUrl: Text; UserName: Text; Password: Text; DestinationCompanyName: Text; var WebhookUrl: Text): Boolean
    var
        Request: JsonObject;
        ReportsVerification: Boolean;
        SignatureCheck: Boolean;
    begin
        Request.Add('bcBaseUrl', BcBaseUrl);
        Request.Add('username', UserName);
        Request.Add('password', Password);
        Request.Add('companyName', DestinationCompanyName);
        exit(RequestWebhookUrl(Request, WebhookUrl, SignatureCheck, ReportsVerification));
    end;

    /// <summary>
    /// Asks the service for the webhook address of a company on this Business Central server, with the sign-in that the service is to use there, and keeps the address.
    /// The address is kept because it cannot be asked for again without the password. It lets its holder deliver to the company, so it is kept where only this extension reads it.
    /// StoredBcBaseUrl is the address of the server as the service tells it for the new webhook address, which is how other addresses of this server are recognised later.
    /// The address is only kept after a test notification got through it, which shows that the service can reach the server and sign in with the user and the password.
    /// Returns false when no address was received or the test notification did not get through; LastErrorText() then says why, and an address that was kept before stays.
    /// </summary>
    [NonDebuggable]
    internal procedure SetUpOnPremWebhookUrl(BcBaseUrl: Text; UserName: Text; Password: Text; DestinationCompanyName: Text; var StoredBcBaseUrl: Text): Boolean
    var
        Stored: JsonObject;
        DescribedCompanyName: Text;
        EnvironmentName: Text;
        StoredText: Text;
        TenantId: Text;
        WebhookUrl: Text;
        Known: Boolean;
        NoServerAddressErr: Label 'The Shopify webhook service gave a webhook address, but did not confirm that it delivers to this Business Central server. Nothing was changed. Try again.';
    begin
        StoredBcBaseUrl := '';
        if not TryGetOnPremWebhookUrl(BcBaseUrl, UserName, Password, DestinationCompanyName, WebhookUrl) then
            exit(false);
        if not GetDestination(WebhookUrl, Known, TenantId, EnvironmentName, StoredBcBaseUrl, DescribedCompanyName) then begin
            if _LastErrorText = '' then
                _LastErrorText := NoServerAddressErr;
            exit(false);
        end;
        if not Known or (StoredBcBaseUrl = '') then begin
            StoredBcBaseUrl := '';
            _LastErrorText := NoServerAddressErr;
            exit(false);
        end;
        if not TryConfirmDelivery(WebhookUrl) then begin
            StoredBcBaseUrl := '';
            exit(false);
        end;

        Stored.Add('url', WebhookUrl);
        Stored.Add('bcBaseUrl', StoredBcBaseUrl);
        Stored.Add('companyName', DestinationCompanyName);
        Stored.WriteTo(StoredText);
        IsolatedStorage.Set(_OnPremAddressKeyTok, StoredText, DataScope::Company);
        exit(true);
    end;

    /// <summary>
    /// The webhook address that is kept for a company on this Business Central server, and the address of the server that the service delivers to.
    /// Returns false when none is kept, and when the one that is kept was made for another company, as in a copy of a company.
    /// </summary>
    [NonDebuggable]
    internal procedure GetOnPremWebhookUrl(DestinationCompanyName: Text; var WebhookUrl: Text; var StoredBcBaseUrl: Text): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Stored: JsonToken;
        StoredText: Text;
    begin
        WebhookUrl := '';
        StoredBcBaseUrl := '';
        if not IsolatedStorage.Contains(_OnPremAddressKeyTok, DataScope::Company) then
            exit(false);
        if not IsolatedStorage.Get(_OnPremAddressKeyTok, DataScope::Company, StoredText) then
            exit(false);
        if not Stored.ReadFrom(StoredText) then
            exit(false);
        if LowerCase(JsonHelper.GetJText(Stored, 'companyName', false)) <> LowerCase(DestinationCompanyName) then
            exit(false);
        if not IsAddressOfThisService(JsonHelper.GetJText(Stored, 'url', false)) or (JsonHelper.GetJText(Stored, 'bcBaseUrl', false) = '') then
            exit(false);
        WebhookUrl := JsonHelper.GetJText(Stored, 'url', false);
        StoredBcBaseUrl := JsonHelper.GetJText(Stored, 'bcBaseUrl', false);
        exit(true);
    end;

    [NonDebuggable]
    local procedure RequestWebhookUrl(Request: JsonObject; var WebhookUrl: Text; var SignatureCheck: Boolean; var ReportsVerification: Boolean): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Response: JsonToken;
        RequestText: Text;
        ResponseBody: Text;
        StatusCode: Integer;
        CreatePathTok: Label '/api/webhook-urls', Locked = true;
        NoAddressErr: Label 'The Shopify webhook service answered without a webhook address.';
    begin
        WebhookUrl := '';
        SignatureCheck := false;
        ReportsVerification := false;
        _LastErrorText := '';
        Request.WriteTo(RequestText);
        if not PostToApi(CreatePathTok, RequestText, StatusCode, ResponseBody) then begin
            _LastErrorText := GetLastErrorText();
            exit(false);
        end;
        if StatusCode <> 200 then begin
            _LastErrorText := RefusalText(StatusCode, ResponseBody);
            exit(false);
        end;
        if Response.ReadFrom(ResponseBody) then
            WebhookUrl := JsonHelper.GetJText(Response, 'url', false);
        // An address of anything but the service that was asked is never given to Shopify.
        if not IsAddressOfThisService(WebhookUrl) then begin
            WebhookUrl := '';
            _LastErrorText := NoAddressErr;
            exit(false);
        end;
        SignatureCheck := JsonHelper.GetJBoolean(Response, 'signatureCheck', false);
        ReportsVerification := JsonHelper.GetJBoolean(Response, 'reportsVerification', false);
        exit(true);
    end;

    /// <summary>Sends a request to the API of the service, and keeps the status of its answer for KeyProblemOfProductionService().</summary>
    [NonDebuggable]
    local procedure PostToApi(Path: Text; RequestText: Text; var StatusCode: Integer; var ResponseBody: Text): Boolean
    begin
        _LastApiStatusCode := 0;
        if not GetHttp().Post(Path, RequestText, StatusCode, ResponseBody) then
            exit(false);
        _LastApiStatusCode := StatusCode;
        exit(true);
    end;

    /// <summary>
    /// Sends a test notification to a webhook address of the service, to see that the service can pass a notification on to the company that the address belongs to:
    /// that it can sign in there, and that the web service of the company takes the notification. Business Central stores nothing for a test notification.
    /// The address must be one without the signature check: the service takes a notification to an address with the check only when Shopify signed it.
    /// Returns false when the test notification did not get through; LastErrorText() then says why.
    /// </summary>
    [NonDebuggable]
    internal procedure TryConfirmDelivery(WebhookUrl: Text): Boolean
    var
        SpfyWebhookNotifParser: Codeunit "NPR Spfy Webhook Notif. Parser";
        ResponseBody: Text;
        Attempt: Integer;
        StatusCode: Integer;
        NotThisServiceErr: Label 'A test notification can only be sent to an address of the Shopify webhook service that this environment uses.';
    begin
        _LastErrorText := NotThisServiceErr;
        if not IsAddressOfThisService(WebhookUrl) then
            exit(false);
        // The first notification after a pause can take Business Central longer than the service waits for it, so one that did not get through is sent again.
        for Attempt := 1 to MaxTestNotifications() do
            if not GetHttp().PostTestNotification(WebhookUrl, SpfyWebhookNotifParser.TestNotificationTopic(), StatusCode, ResponseBody) then
                _LastErrorText := GetLastErrorText()
            else begin
                if StatusCode = 200 then begin
                    _LastErrorText := '';
                    exit(true);
                end;
                _LastErrorText := TestNotificationRefusalText(StatusCode, ResponseBody);
                // Below 500 the service refuses the address itself, and that does not change with another try.
                if StatusCode < 500 then
                    exit(false);
            end;
        exit(false);
    end;

    local procedure TestNotificationRefusalText(StatusCode: Integer; ResponseBody: Text): Text
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Response: JsonToken;
        ErrorCode: Text;
        NotPassedOnErr: Label 'The Shopify webhook service could not pass a test notification on to this company (status %1 %2), so notifications from Shopify would not arrive through it either. Check that the webhook handler app is registered in this environment and has consent: see the action "Register Webhook Handler App" on the Shopify Integration Setup page.', Comment = '%1 - HTTP status code, %2 - Error code of the service';
        NotPassedOnOnPremErr: Label 'The Shopify webhook service could not pass a test notification on to this company (status %1 %2), so notifications from Shopify would not arrive through it either. Check the server address, the user and the password that the webhook handler signs in with, and that the server can be reached from the internet: see the action "Set Webhook Handler Sign-in" on the Shopify Integration Setup page.', Comment = '%1 - HTTP status code, %2 - Error code of the service';
    begin
        if Response.ReadFrom(ResponseBody) then
            ErrorCode := JsonHelper.GetJText(Response, 'error', false);
        if IsOnPrem() then
            exit(StrSubstNo(NotPassedOnOnPremErr, StatusCode, ErrorCode));
        exit(StrSubstNo(NotPassedOnErr, StatusCode, ErrorCode));
    end;

    local procedure MaxTestNotifications(): Integer
    begin
        exit(3);
    end;

    /// <summary>
    /// Asks the service where the given addresses deliver to, and keeps the answers. Addresses that the service of this environment did not make are skipped.
    /// Returns false when the service could not be asked about at least one of them; DestinationsErrorText() then says why.
    /// </summary>
    internal procedure LoadDestinations(WebhookUrls: List of [Text]): Boolean
    begin
        // The reason why an earlier request got no answer does not stand for this one.
        _DestinationsErrorText := '';
        exit(LoadMissingDestinations(WebhookUrls));
    end;

    local procedure LoadMissingDestinations(WebhookUrls: List of [Text]) AllAnswered: Boolean
    var
        Batch: List of [Text];
        WebhookUrl: Text;
    begin
        AllAnswered := true;
        foreach WebhookUrl in WebhookUrls do
            if IsAddressOfThisService(WebhookUrl) and not _Destinations.ContainsKey(WebhookUrl) and not Batch.Contains(WebhookUrl) then begin
                Batch.Add(WebhookUrl);
                if Batch.Count() = MaxAddressesPerRequest() then begin
                    if not LoadBatch(Batch) then
                        AllAnswered := false;
                    Clear(Batch);
                end;
            end;
        if Batch.Count() > 0 then
            if not LoadBatch(Batch) then
                AllAnswered := false;
    end;

    local procedure LoadBatch(Batch: List of [Text]): Boolean
    var
        Request: JsonObject;
        Urls: JsonArray;
        Response: JsonToken;
        Results: JsonToken;
        Result: JsonToken;
        UrlToken: JsonToken;
        WebhookUrl: Text;
        RequestText: Text;
        ResponseBody: Text;
        ResultText: Text;
        StatusCode: Integer;
        Answered: Boolean;
        DescribePathTok: Label '/api/webhook-urls/describe', Locked = true;
        NoDestinationsErr: Label 'The Shopify webhook service answered without the destinations of the addresses.';
    begin
        foreach WebhookUrl in Batch do begin
            Urls.Add(WebhookUrl);
            if _NotAnswered.Contains(WebhookUrl) then
                _NotAnswered.Remove(WebhookUrl);
        end;
        Request.Add('urls', Urls);
        Request.WriteTo(RequestText);

        _LastErrorText := '';
        if not PostToApi(DescribePathTok, RequestText, StatusCode, ResponseBody) then
            _LastErrorText := GetLastErrorText()
        else
            if StatusCode <> 200 then
                _LastErrorText := RefusalText(StatusCode, ResponseBody)
            else
                if Response.ReadFrom(ResponseBody) then
                    if Response.SelectToken('results', Results) then
                        if Results.IsArray() then begin
                            Answered := true;
                            foreach Result in Results.AsArray() do
                                if Result.IsObject() then
                                    if Result.AsObject().Get('url', UrlToken) then
                                        if UrlToken.IsValue() then begin
                                            Result.WriteTo(ResultText);
                                            _Destinations.Set(UrlToken.AsValue().AsText(), ResultText);
                                        end;
                        end;
        // An address without an answer is remembered, so that it is not asked about once more for every line that shows it.
        foreach WebhookUrl in Batch do
            if not _Destinations.ContainsKey(WebhookUrl) then begin
                Answered := false;
                _NotAnswered.Add(WebhookUrl);
            end;
        if not Answered then begin
            if _LastErrorText = '' then
                _LastErrorText := NoDestinationsErr;
            // Later calls to the service replace the reason of the last call, so the reason why destinations are not known is kept apart.
            if _DestinationsErrorText = '' then
                _DestinationsErrorText := LastErrorText();
        end;
        exit(Answered);
    end;

    /// <summary>
    /// Where an address of the service delivers to. Known is false for an address that the service did not make with a key it still has.
    /// A destination in Business Central online has TenantId and EnvironmentName; one on a Business Central server has BcBaseUrl.
    /// Returns false when the service could not be asked, or when the address is not one of the service of this environment.
    /// </summary>
    internal procedure GetDestination(WebhookUrl: Text; var Known: Boolean; var TenantId: Text; var EnvironmentName: Text; var BcBaseUrl: Text; var DestinationCompanyName: Text): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Result: JsonToken;
        WebhookUrls: List of [Text];
        ResultText: Text;
    begin
        Known := false;
        TenantId := '';
        EnvironmentName := '';
        BcBaseUrl := '';
        DestinationCompanyName := '';
        if not IsAddressOfThisService(WebhookUrl) then
            exit(false);
        if not _Destinations.ContainsKey(WebhookUrl) then begin
            if _NotAnswered.Contains(WebhookUrl) then
                exit(false);
            WebhookUrls.Add(WebhookUrl);
            if not LoadMissingDestinations(WebhookUrls) then
                exit(false);
        end;
        _Destinations.Get(WebhookUrl, ResultText);
        Result.ReadFrom(ResultText);
        Known := JsonHelper.GetJBoolean(Result, 'known', false);
        if Known then begin
            TenantId := JsonHelper.GetJText(Result, 'tenantId', false);
            EnvironmentName := JsonHelper.GetJText(Result, 'environment', false);
            BcBaseUrl := JsonHelper.GetJText(Result, 'bcBaseUrl', false);
            DestinationCompanyName := JsonHelper.GetJText(Result, 'companyName', false);
        end;
        exit(true);
    end;

    /// <summary>Whether the address is a webhook address of the service that this environment uses.</summary>
    internal procedure IsAddressOfThisService(Url: Text): Boolean
    begin
        exit(StartsWith(Url, GetHttp().BaseUrl() + _WebhookPathTok));
    end;

    /// <summary>Whether the address is a webhook address of the production or the prelive service. Neither of the two knows the addresses of the other.</summary>
    internal procedure IsServiceAddress(Url: Text): Boolean
    var
        SpfyWHWorkerHttp: Codeunit "NPR Spfy WH Worker Http";
    begin
        exit(
            IsAddressOfThisService(Url) or
            StartsWith(Url, SpfyWHWorkerHttp.ProductionBaseUrl() + _WebhookPathTok) or
            StartsWith(Url, SpfyWHWorkerHttp.PreliveBaseUrl() + _WebhookPathTok));
    end;

    /// <summary>
    /// What is known about the destination of an address of the service that this environment does not use: the kind of environment that service delivers to.
    /// Which environment and company it is cannot be asked from here. Returns an empty text for any other address.
    /// </summary>
    internal procedure OtherServiceDestinationText(Url: Text): Text
    var
        SpfyWHWorkerHttp: Codeunit "NPR Spfy WH Worker Http";
        ProductionEnvironmentLbl: Label 'A production environment';
        SandboxOrServerLbl: Label 'A sandbox or a Business Central server';
    begin
        if IsAddressOfThisService(Url) then
            exit('');
        if StartsWith(Url, SpfyWHWorkerHttp.ProductionBaseUrl() + _WebhookPathTok) then
            exit(ProductionEnvironmentLbl);
        if StartsWith(Url, SpfyWHWorkerHttp.PreliveBaseUrl() + _WebhookPathTok) then
            exit(SandboxOrServerLbl);
        exit('');
    end;

    internal procedure ApiKeyMissing(): Boolean
    begin
        exit(GetHttp().ApiKeyMissing());
    end;

    /// <summary>
    /// What is wrong with the API key of the production service after the last request to its API, or an empty text: the key could not be read, or the service does not take it.
    /// No customer can cause or settle either of the two, and while it lasts the environment stays on the Azure Function without anyone seeing it.
    /// So the text is for the developers, in English.
    /// </summary>
    internal procedure KeyProblemOfProductionService(): Text
    var
        SpfyWHWorkerHttp: Codeunit "NPR Spfy WH Worker Http";
        KeyNotReadTok: Label 'The API key of the production Shopify webhook service could not be read from the Azure Key Vault (secret %1), so the Shopify webhook subscriptions of this environment stay on the Azure Function. This is a programming bug.', Locked = true;
        KeyNotTakenTok: Label 'The production Shopify webhook service does not take its API key from the Azure Key Vault (secret %1, status %2), so the Shopify webhook subscriptions of this environment stay on the Azure Function. This is a programming bug.', Locked = true;
    begin
        if IsOnPrem() or not GetHttp().UsesProductionService() then
            exit('');
        if ApiKeyMissing() then
            exit(StrSubstNo(KeyNotReadTok, SpfyWHWorkerHttp.ApiKeyName(true)));
        if _LastApiStatusCode = 401 then
            exit(StrSubstNo(KeyNotTakenTok, SpfyWHWorkerHttp.ApiKeyName(true), _LastApiStatusCode));
        exit('');
    end;

    /// <summary>Why the last call to the service gave no result.</summary>
    internal procedure LastErrorText(): Text
    begin
        if ApiKeyMissing() then
            exit(ApiKeyMissingErrorText());
        exit(_LastErrorText);
    end;

    /// <summary>Why the service could not be asked where addresses deliver to: the reason of the first request that gave no answer since LoadDestinations() was called.</summary>
    internal procedure DestinationsErrorText(): Text
    begin
        exit(_DestinationsErrorText);
    end;

    /// <summary>
    /// What to do when the API key of the service could not be read. Where keys can be typed in by hand (containers, and sandboxes with an app that was published from
    /// Visual Studio Code, which cannot read the Azure Key Vault), the text names the secret, the page to type it into, and where its value is kept.
    /// </summary>
    internal procedure ApiKeyMissingErrorText(): Text
    var
        AllObjWithCaption: Record AllObjWithCaption;
        SpfyWHWorkerHttp: Codeunit "NPR Spfy WH Worker Http";
        PageName: Text;
        KeyNotReadErr: Label 'Shopify webhooks need the API key of the Shopify webhook service, and it could not be read from the Azure Key Vault (secret %1).', Comment = '%1 - Name of the secret';
        TypeKeyInErr: Label 'Shopify webhooks need the API key of the Shopify webhook service, and this environment could not read it from the Azure Key Vault. Type the key in by hand: open the page "%1" and add a secret with the name %2. Its value is in Bitwarden, in the entry with the same name.', Comment = '%1 - Caption of the page for typing secrets in, %2 - Name of the secret, which is also the name of the Bitwarden entry';
    begin
        if GetHttp().UsesProductionService() then
            exit(StrSubstNo(KeyNotReadErr, SpfyWHWorkerHttp.ApiKeyName(true)));
        if AllObjWithCaption.Get(AllObjWithCaption."Object Type"::Page, Page::"NPR Sandbox Secret Injection") then
            PageName := AllObjWithCaption."Object Caption";
        exit(StrSubstNo(TypeKeyInErr, PageName, SpfyWHWorkerHttp.ApiKeyName(false)));
    end;

    local procedure RefusalText(StatusCode: Integer; ResponseBody: Text): Text
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Response: JsonToken;
        ErrorCode: Text;
        FieldName: Text;
        RefusedErr: Label 'The Shopify webhook service refused the request (status %1 %2).', Comment = '%1 - HTTP status code, %2 - Error code of the service';
        RefusedFieldErr: Label 'The Shopify webhook service does not accept the value of "%1".', Comment = '%1 - Name of the refused field, for example companyName';
        RefusedServerAddressErr: Label 'The Shopify webhook service does not accept the server address. It must start with https:// and name a host (not an IP address and not localhost), and it can have 250 characters at most.';
        RefusedUserNameErr: Label 'The Shopify webhook service does not accept the user name. It can have 100 characters at most, and no colon.';
        RefusedPasswordErr: Label 'The Shopify webhook service does not accept the password. It can have 100 characters at most.';
        NotReadyErr: Label 'The Shopify webhook service cannot give an answer right now (status %1 %2). Try again later.', Comment = '%1 - HTTP status code, %2 - Error code of the service';
    begin
        if Response.ReadFrom(ResponseBody) then begin
            ErrorCode := JsonHelper.GetJText(Response, 'error', false);
            FieldName := JsonHelper.GetJText(Response, 'field', false);
        end;
        if (StatusCode = 400) and (FieldName <> '') then
            case FieldName of
                'bcBaseUrl':
                    exit(RefusedServerAddressErr);
                'username':
                    exit(RefusedUserNameErr);
                'password':
                    exit(RefusedPasswordErr);
                else
                    exit(StrSubstNo(RefusedFieldErr, FieldName));
            end;
        if StatusCode >= 500 then
            exit(StrSubstNo(NotReadyErr, StatusCode, ErrorCode));
        exit(StrSubstNo(RefusedErr, StatusCode, ErrorCode));
    end;

    local procedure MaxAddressesPerRequest(): Integer
    begin
        exit(100);
    end;

    local procedure StartsWith(Value: Text; Prefix: Text): Boolean
    begin
        if (Prefix = '') or (StrLen(Value) < StrLen(Prefix)) then
            exit(false);
        exit(LowerCase(CopyStr(Value, 1, StrLen(Prefix))) = LowerCase(Prefix));
    end;
}
#endif
