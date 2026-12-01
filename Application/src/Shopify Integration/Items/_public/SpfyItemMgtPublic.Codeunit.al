#if not BC17
codeunit 6184705 "NPR Spfy Item Mgt. Public"
{
    Access = Public;

    procedure SetShopifyDescription(var SpfyStoreItemLink: Record "NPR Spfy Store-Item Link"; NewShopifyDescription: Text)
    begin
        SpfyStoreItemLink.SetShopifyDescription(NewShopifyDescription);
    end;

    procedure GetShopifyDescription(var SpfyStoreItemLink: Record "NPR Spfy Store-Item Link"): Text
    begin
        exit(SpfyStoreItemLink.GetShopifyDescription());
    end;
}
#endif
