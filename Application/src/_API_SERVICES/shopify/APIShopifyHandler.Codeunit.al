codeunit 6184895 "NPR API Shopify Handler" implements "NPR API Request Handler"
{
    Access = Internal;

    procedure Handle(var Request: Codeunit "NPR API Request"): Codeunit "NPR API Response"
    var
        APIShopifyStore: Codeunit "NPR API Shopify Store";
    begin
        case true of
            Request.Match('POST', '/shopify/store'):
                exit(APIShopifyStore.UpsertStore(Request));
        end;
    end;
}
