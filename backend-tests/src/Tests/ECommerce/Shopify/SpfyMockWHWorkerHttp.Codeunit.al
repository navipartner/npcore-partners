#if not BC17
codeunit 85748 "NPR Spfy Mock WH Worker Http" implements "NPR Spfy IWebhook Worker Http"
{
    Access = Internal;

    // Test double for the HTTP client of the Shopify webhook service. It answers the two API calls of the service from what the test set up,
    // and records every request, so a test can tell what Business Central asked and how often. A failure is simulated the way the real client
    // reports one: Post() returns false and the reason is in GetLastErrorText(). ThrowOnPost() is for an error that no code expects.
    // A test notification gets through unless the test says otherwise. The mock keeps the addresses they were sent to apart from the API requests.
    // A real test notification arrives through the web service of the company, so the mock also counts the ones that were sent while that web service was not published.

    var
        _Destinations: Dictionary of [Text, Text];
        _AppsWithSecret: List of [Text];
        _FailingPaths: List of [Text];
        _Requests: List of [Text];
        _TestNotifications: List of [Text];
        _TestNotificationBody: Text;
        _WebhookUrl: Text;
        _ErrorToThrow: Text;
        _RefusalBody: Text;
        _RefusalStatus: Integer;
        _TestNotificationsToRefuse: Integer;
        _TestNotificationsWithoutWebService: Integer;
        _TestNotificationStatus: Integer;
        _ApiKeyMissing: Boolean;
        _CannotTellWhatIsChecked: Boolean;
        _MarksNothingAsVerified: Boolean;
        _ProductionService: Boolean;
        _SimulateMissingApiKey: Boolean;
        _BaseUrlTok: Label 'https://shopify-webhook.test', Locked = true;
        _CreatePathTok: Label '/api/webhook-urls', Locked = true;
        _DescribePathTok: Label '/api/webhook-urls/describe', Locked = true;

    procedure BaseUrl(): Text
    begin
        exit(_BaseUrlTok);
    end;

    procedure Post(Path: Text; RequestBody: Text; var StatusCode: Integer; var ResponseBody: Text): Boolean
    var
        MissingKeyErr: Label 'Mock webhook service: the API key could not be read.', Locked = true;
        TransportErr: Label 'Mock webhook service simulated transport failure.', Locked = true;
    begin
        _Requests.Add(Path + ' ' + RequestBody);
        StatusCode := 0;
        ResponseBody := '';
        _ApiKeyMissing := false;
        if _ErrorToThrow <> '' then
            Error(_ErrorToThrow);

        if _SimulateMissingApiKey then begin
            _ApiKeyMissing := true;
            if SetSimulatedError(MissingKeyErr) then;
            exit(false);
        end;
        if _FailingPaths.Contains(Path) then begin
            if SetSimulatedError(TransportErr) then;
            exit(false);
        end;
        if _RefusalStatus <> 0 then begin
            StatusCode := _RefusalStatus;
            ResponseBody := _RefusalBody;
            exit(true);
        end;

        StatusCode := 200;
        case Path of
            _CreatePathTok:
                if _CannotTellWhatIsChecked and RequestBody.Contains('"shopifyClientId"') then begin
                    StatusCode := 502;
                    ResponseBody := '{"error":"upstream_unreachable"}';
                end else
                    ResponseBody := CreateAnswer(RequestBody);
            _DescribePathTok:
                ResponseBody := DescribeAnswer(RequestBody);
            else begin
                StatusCode := 404;
                ResponseBody := '{"error":"not_found"}';
            end;
        end;
        exit(true);
    end;

    procedure PostTestNotification(WebhookUrl: Text; Topic: Text; var StatusCode: Integer; var ResponseBody: Text): Boolean
    begin
        _TestNotifications.Add(Topic + ' ' + WebhookUrl);
        if not ListenerWebServiceIsPublished() then
            _TestNotificationsWithoutWebService += 1;
        _ApiKeyMissing := false;
        if _TestNotificationsToRefuse > 0 then begin
            _TestNotificationsToRefuse -= 1;
            StatusCode := _TestNotificationStatus;
            ResponseBody := _TestNotificationBody;
            exit(true);
        end;
        StatusCode := 200;
        ResponseBody := '{"status":"forwarded"}';
        exit(true);
    end;

    procedure ApiKeyMissing(): Boolean
    begin
        exit(_ApiKeyMissing);
    end;

    procedure UsesProductionService(): Boolean
    begin
        exit(_ProductionService);
    end;

    /// <summary>Makes the mock stand for the service of production environments, where the signature check is offered.</summary>
    procedure SetProductionService()
    begin
        _ProductionService := true;
    end;

    /// <summary>
    /// The service cannot find out from now on which Shopify apps it holds a client secret of. Like the real one, it then gives no address that holds
    /// the client ID of a Shopify app, and still tells where such an address delivers to, without saying whether its notifications are checked.
    /// </summary>
    procedure SetCannotTellWhatIsChecked()
    begin
        _CannotTellWhatIsChecked := true;
    end;

    /// <summary>Makes the mock stand for a version of the service that does not mark the notifications it verified, and does not say that it does.</summary>
    procedure SetMarksNothingAsVerified()
    begin
        _MarksNothingAsVerified := true;
    end;

    /// <summary>Makes the service hold the client secret of a Shopify app, so that it can check the signatures of that app's notifications.</summary>
    procedure AddAppWithSecret(ShopifyClientId: Text)
    begin
        if not _AppsWithSecret.Contains(ShopifyClientId) then
            _AppsWithSecret.Add(ShopifyClientId);
    end;

    /// <summary>The address the service gives when it is asked for one that holds the client ID of a Shopify app.</summary>
    procedure CheckedWebhookUrl(ShopifyClientId: Text): Text
    begin
        exit(ServiceUrl('SEALED-CHECKED-' + ShopifyClientId));
    end;

    /// <summary>The address the service gives for a company on a Business Central server when it is to sign in there with the given user.</summary>
    procedure OnPremWebhookUrl(UserName: Text): Text
    begin
        exit(ServiceUrl('SEALED-ONPREM-' + UserName));
    end;

    /// <summary>An address of the mock service with the given token.</summary>
    procedure ServiceUrl(Token: Text): Text
    begin
        exit(_BaseUrlTok + '/webhook?token=' + Token);
    end;

    /// <summary>The address the service gives when it is asked for one.</summary>
    procedure WebhookUrl(): Text
    begin
        if _WebhookUrl = '' then
            _WebhookUrl := ServiceUrl('SEALED-THIS-COMPANY');
        exit(_WebhookUrl);
    end;

    /// <summary>Makes the service know an address as one that delivers to a company in Business Central online.</summary>
    procedure AddDestination(Url: Text; TenantId: Text; EnvironmentName: Text; DestinationCompanyName: Text)
    var
        Destination: JsonObject;
        DestinationText: Text;
    begin
        Destination.Add('url', Url);
        Destination.Add('known', true);
        Destination.Add('tenantId', TenantId);
        Destination.Add('environment', EnvironmentName);
        Destination.Add('companyName', DestinationCompanyName);
        Destination.Add('signatureCheck', false);
        Destination.WriteTo(DestinationText);
        _Destinations.Set(Url, DestinationText);
    end;

    /// <summary>Makes the service know an address as one that delivers to a company on a Business Central server.</summary>
    procedure AddOnPremDestination(Url: Text; BcBaseUrl: Text; DestinationCompanyName: Text)
    var
        Destination: JsonObject;
        DestinationText: Text;
    begin
        Destination.Add('url', Url);
        Destination.Add('known', true);
        Destination.Add('bcBaseUrl', BcBaseUrl);
        Destination.Add('companyName', DestinationCompanyName);
        Destination.Add('signatureCheck', false);
        Destination.WriteTo(DestinationText);
        _Destinations.Set(Url, DestinationText);
    end;

    /// <summary>Every call fails without an answer from now on.</summary>
    procedure SetUnreachable()
    begin
        FailPath(_CreatePathTok);
        FailPath(_DescribePathTok);
    end;

    /// <summary>Asking where addresses deliver to fails without an answer from now on; asking for an address still works.</summary>
    procedure FailDescribe()
    begin
        FailPath(_DescribePathTok);
    end;

    /// <summary>Calls that got no answer or were refused are answered as usual again from now on.</summary>
    procedure AnswerAgain()
    begin
        Clear(_FailingPaths);
        _RefusalStatus := 0;
        _RefusalBody := '';
    end;

    /// <summary>Every call fails because the API key cannot be read.</summary>
    procedure SimulateMissingApiKey()
    begin
        _SimulateMissingApiKey := true;
    end;

    /// <summary>Every call ends with this error from now on, the way a programming bug ends it: nothing is returned to the caller.</summary>
    procedure ThrowOnPost(ErrorText: Text)
    begin
        _ErrorToThrow := ErrorText;
    end;

    /// <summary>Every call is answered with this status and body from now on.</summary>
    procedure SetRefusal(StatusCode: Integer; ResponseBody: Text)
    begin
        _RefusalStatus := StatusCode;
        _RefusalBody := ResponseBody;
    end;

    /// <summary>The next test notifications, as many as given, are answered with this status and body: the service could not pass them on to the company.</summary>
    procedure RefuseTestNotifications(HowMany: Integer; StatusCode: Integer; ResponseBody: Text)
    begin
        _TestNotificationsToRefuse := HowMany;
        _TestNotificationStatus := StatusCode;
        _TestNotificationBody := ResponseBody;
    end;

    procedure CountTestNotifications(): Integer
    begin
        exit(_TestNotifications.Count());
    end;

    /// <summary>Number of test notifications that were sent while the web service that takes them was not published. A real one of these would not arrive.</summary>
    procedure CountTestNotificationsWithoutWebService(): Integer
    begin
        exit(_TestNotificationsWithoutWebService);
    end;

    local procedure ListenerWebServiceIsPublished(): Boolean
    var
        TenantWebService: Record "Tenant Web Service";
    begin
        if not TenantWebService.Get(TenantWebService."Object Type"::Codeunit, 'ShopifyWebhook') then
            exit(false);
        exit(TenantWebService.Published);
    end;

    /// <summary>Topic and address of the first test notification, separated by a space, or '' if there was none.</summary>
    procedure GetTestNotification(): Text
    begin
        if _TestNotifications.Count() = 0 then
            exit('');
        exit(_TestNotifications.Get(1));
    end;

    /// <summary>Number of requests to the API of the service. Test notifications are not counted.</summary>
    procedure RequestCount(): Integer
    begin
        exit(_Requests.Count());
    end;

    procedure CountCreateRequests(): Integer
    begin
        exit(CountRequestsTo(_CreatePathTok));
    end;

    procedure CountDescribeRequests(): Integer
    begin
        exit(CountRequestsTo(_DescribePathTok));
    end;

    /// <summary>Body of the first request that asked for an address, or '' if there was none.</summary>
    procedure GetCreateRequest(): Text
    begin
        exit(GetRequestTo(_CreatePathTok));
    end;

    /// <summary>Body of the first request that asked where addresses deliver to, or '' if there was none.</summary>
    procedure GetDescribeRequest(): Text
    begin
        exit(GetRequestTo(_DescribePathTok));
    end;

    local procedure FailPath(Path: Text)
    begin
        if not _FailingPaths.Contains(Path) then
            _FailingPaths.Add(Path);
    end;

    local procedure CountRequestsTo(Path: Text) MatchCount: Integer
    var
        Request: Text;
    begin
        foreach Request in _Requests do
            if Request.StartsWith(Path + ' ') then
                MatchCount += 1;
    end;

    local procedure GetRequestTo(Path: Text): Text
    var
        Request: Text;
    begin
        foreach Request in _Requests do
            if Request.StartsWith(Path + ' ') then
                exit(CopyStr(Request, StrLen(Path) + 2));
        exit('');
    end;

    local procedure CreateAnswer(RequestBody: Text) AnswerText: Text
    var
        Answer: JsonObject;
        Request: JsonObject;
        Url: Text;
        SignatureCheck: Boolean;
    begin
        // Like the service, the mock gives a destination on a Business Central server and each Shopify app an address of their own,
        // and knows afterwards where an address it gave delivers to.
        Request.ReadFrom(RequestBody);
        case true of
            Request.Contains('bcBaseUrl'):
                begin
                    Url := OnPremWebhookUrl(TextOf(Request, 'username'));
                    AddOnPremDestination(Url, TextOf(Request, 'bcBaseUrl'), TextOf(Request, 'companyName'));
                end;
            Request.Contains('shopifyClientId'):
                begin
                    Url := CheckedWebhookUrl(TextOf(Request, 'shopifyClientId'));
                    SignatureCheck := _AppsWithSecret.Contains(TextOf(Request, 'shopifyClientId'));
                end;
            else
                Url := WebhookUrl();
        end;
        Answer.Add('url', Url);
        Answer.Add('signatureCheck', SignatureCheck);
        if not _MarksNothingAsVerified then
            Answer.Add('reportsVerification', true);
        Answer.WriteTo(AnswerText);
    end;

    local procedure TextOf(Object: JsonObject; PropertyName: Text): Text
    var
        Property: JsonToken;
    begin
        if not Object.Get(PropertyName, Property) then
            exit('');
        exit(Property.AsValue().AsText());
    end;

    local procedure DescribeAnswer(RequestBody: Text) AnswerText: Text
    var
        Answer: JsonObject;
        Request: JsonObject;
        Result: JsonObject;
        Results: JsonArray;
        UrlToken: JsonToken;
        Urls: JsonToken;
        Url: Text;
    begin
        Request.ReadFrom(RequestBody);
        Request.Get('urls', Urls);
        foreach UrlToken in Urls.AsArray() do begin
            Url := UrlToken.AsValue().AsText();
            Clear(Result);
            if _Destinations.ContainsKey(Url) then begin
                Result.ReadFrom(_Destinations.Get(Url));
                if _CannotTellWhatIsChecked and Url.Contains('SEALED-CHECKED-') then
                    Result.Remove('signatureCheck');
            end else begin
                Result.Add('url', Url);
                Result.Add('known', false);
            end;
            Results.Add(Result);
        end;
        Answer.Add('results', Results);
        Answer.WriteTo(AnswerText);
    end;

    [TryFunction]
    local procedure SetSimulatedError(ErrorText: Text)
    begin
        Error(ErrorText);
    end;
}
#endif
