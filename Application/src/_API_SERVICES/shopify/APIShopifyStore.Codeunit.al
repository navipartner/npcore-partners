codeunit 6184898 "NPR API Shopify Store"
{
    Access = Internal;

    /// <summary>
    /// POST /shopify/store: registers a Shopify store or updates its access token, the same as the ShopifyAppRequest web service.
    /// Bad input answers 400 invalid_input before anything is stored. A failure while the store is saved answers 409,
    /// which the caller may retry; a raised error would reach it as BC's 400, and the API cannot send a 5xx.
    /// </summary>
    procedure UpsertStore(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        SpfyAppRequest: Record "NPR Spfy App Request";
        SpfyAppRequestParser: Codeunit "NPR Spfy App Request Parser";
        SpfyAppRequestWS: Codeunit "NPR Spfy App Request WS";
        Json: Codeunit "NPR JSON Builder";
        Body: JsonObject;
        ShopDomain: Text;
        AccessToken: Text;
        Payload: Text;
    begin
        if not Request.BodyJson().IsObject() then
            exit(Response.RespondBadRequest("NPR API Error Code"::invalid_input, 'Body must be a JSON object'));
        Body := Request.BodyJson().AsObject();
        if not GetRequiredText(Body, 'shopDomain', ShopDomain, Response) then
            exit(Response);
        if not GetRequiredText(Body, 'accessToken', AccessToken, Response) then
            exit(Response);
        if not ValidateShopDomain(ShopDomain, Response) then
            exit(Response);
        if not ValidateAccessTokenLength(AccessToken, Response) then
            exit(Response);

        Body.WriteTo(Payload);
        SpfyAppRequestParser.SetRequest(Enum::"NPR Spfy App Request Type"::UpsertShopifyStore, Payload);
        SpfyAppRequestParser.Run(SpfyAppRequest);
        if not SpfyAppRequestWS.TryProcessAppRequest(SpfyAppRequest) then
            exit(Response.CreateErrorResponse("NPR API Error Code"::generic_error, SpfyAppRequest.GetErrorMessage(), "NPR API HTTP Status Code"::Conflict));

        exit(Response.RespondOK(Json.AddProperty('message', 'Shopify store upserted successfully.')));
    end;

    local procedure GetRequiredText(Body: JsonObject; Name: Text; var Value: Text; var Response: Codeunit "NPR API Response"): Boolean
    var
        Token: JsonToken;
    begin
        if Body.Get(Name, Token) then
            if Token.IsValue() then
                if not Token.AsValue().IsNull() then begin
                    Value := Token.AsValue().AsText();
                    if Value.Trim() <> '' then
                        exit(true);
                end;
        Response := Response.RespondBadRequest("NPR API Error Code"::invalid_input, StrSubstNo('%1 is required', Name));
        exit(false);
    end;

    local procedure ValidateShopDomain(ShopDomain: Text; var Response: Codeunit "NPR API Response"): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        if StrLen(ShopDomain) > MaxStrLen(ShopifyStore."Shopify Url") then begin
            Response := Response.RespondBadRequest("NPR API Error Code"::invalid_input, StrSubstNo('shopDomain must be at most %1 characters', MaxStrLen(ShopifyStore."Shopify Url")));
            exit(false);
        end;
        ClearLastError();
        if TryValidateShopDomain(CopyStr(ShopDomain, 1, MaxStrLen(ShopifyStore."Shopify Url"))) then
            exit(true);
        Response := Response.RespondBadRequest("NPR API Error Code"::invalid_input, GetLastErrorText());
        exit(false);
    end;

    [TryFunction]
    local procedure TryValidateShopDomain(ShopDomain: Text[250])
    var
        TempShopifyStore: Record "NPR Spfy Store" temporary;
    begin
        TempShopifyStore.Validate("Shopify Url", ShopDomain);
    end;

    local procedure ValidateAccessTokenLength(AccessToken: Text; var Response: Codeunit "NPR API Response"): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        if StrLen(AccessToken) <= MaxStrLen(ShopifyStore."Shopify Access Token") then
            exit(true);
        Response := Response.RespondBadRequest("NPR API Error Code"::invalid_input, StrSubstNo('accessToken must be at most %1 characters', MaxStrLen(ShopifyStore."Shopify Access Token")));
        exit(false);
    end;
}
