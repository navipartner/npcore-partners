#if not BC17
codeunit 6248241 "NPR Spfy App Request WS"
{
    Access = Public;

    procedure UpsertShopifyStore(json: Text): Text
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        SpfyAppRequestParser: Codeunit "NPR Spfy App Request Parser";
        SuccessMsg: Label 'Shopify store upserted successfully.';
    begin
        SpfyAppRequestParser.SetRequest(Enum::"NPR Spfy App Request Type"::UpsertShopifyStore, json);
        SpfyAppRequestParser.Run(SpfyAppRequest);

        ProcessAppRequest(SpfyAppRequest);

        exit(SuccessMsg);
    end;

    internal procedure ProcessAppRequest(var SpfyAppRequest: Record "NPR Spfy App Request")
    begin
        if not TryProcessAppRequest(SpfyAppRequest) then
            Error(SpfyAppRequest.GetErrorMessage());
    end;

    /// <summary>
    /// Processes a committed app request and stores any failure on it. Returns false when the request ends in Error.
    /// </summary>
    internal procedure TryProcessAppRequest(var SpfyAppRequest: Record "NPR Spfy App Request"): Boolean
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        ClearLastError();
        SpfyAppRequest.SetRecFilter();
        if Codeunit.Run(Codeunit::"NPR Spfy App Request Handler", SpfyAppRequest) then
            exit(true);

        Sentry.AddLastErrorIfProgrammingBug();
        SpfyAppRequest.Find();
        if SpfyAppRequest.Status = SpfyAppRequest.Status::New then begin
            SpfyAppRequest.Status := SpfyAppRequest.Status::Error;
            SpfyAppRequest.SetErrorMessage(GetLastErrorText());
            SpfyAppRequest.Modify(true);
            Commit();
        end;
        exit(SpfyAppRequest.Status <> SpfyAppRequest.Status::Error);
    end;

    internal procedure RegisterShopifyAppRequestListenerWebservice()
    var
        TenantWebService: Record "Tenant Web Service";
        WebServiceManagement: Codeunit "Web Service Management";
        ServiceNameTok: Label 'ShopifyAppRequest', Locked = true, MaxLength = 240;
    begin
        WebServiceManagement.CreateTenantWebService(TenantWebService."Object Type"::Codeunit, Codeunit::"NPR Spfy App Request WS", ServiceNameTok, true);
    end;
}
#endif