codeunit 6184893 "NPR API Shopify Resolver" implements "NPR API Module Resolver"
{
    Access = Internal;

    procedure Resolve(var Request: Codeunit "NPR API Request"): Interface "NPR API Request Handler"
    var
        APIShopifyHandler: Codeunit "NPR API Shopify Handler";
    begin
        exit(APIShopifyHandler);
    end;

    procedure GetRequiredPermissionSet(): Text
    begin
        exit('NPR API Shopify');
    end;
}
