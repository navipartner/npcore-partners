page 6151047 "NPR Spfy Card Details Sources"
{
    Extensible = false;
    Caption = 'Shopify Card Details Sources';
    PageType = List;
    SourceTable = "NPR Spfy Card Details Source";
    UsageCategory = None;
    DelayedInsert = true;

    layout
    {
        area(content)
        {
            repeater(General)
            {
                field("Store Code"; Rec."Store Code")
                {
                    ToolTip = 'Specifies the Shopify store whose payments are looked up.';
                    ApplicationArea = NPRShopify;
                }
                field("Payment Gateway"; Rec."Payment Gateway")
                {
                    ToolTip = 'Specifies the payment gateway exactly as Shopify names it on order transactions, for example Quickpay. Its payments without a card company are looked up at the provider.';
                    ApplicationArea = NPRShopify;
                }
                field(Provider; Rec.Provider)
                {
                    ToolTip = 'Specifies the payment service provider that holds the card details of the payments on this gateway.';
                    ApplicationArea = NPRShopify;
                }
                field(ApiKey; _ApiKey)
                {
                    Caption = 'API Key';
                    ToolTip = 'Specifies the API key of the merchant''s account at the provider. The key is stored encrypted and is never shown again. Clear the field to remove the key; disable the line first.';
                    ApplicationArea = NPRShopify;
                    ExtendedDatatype = Masked;

                    trigger OnValidate()
                    var
                        DisableFirstErr: Label 'Disable the line before you remove its API key.';
                    begin
                        if _ApiKey = ApiKeyPlaceholder() then
                            exit;
                        if not IsSavedAsShown() then begin
                            // A new line is given its key when it is inserted: a line never saved leaves no key behind, and modifying it
                            // here would write over a saved line with the same key fields.
                            _PendingApiKey := _ApiKey;
                            _HasPendingApiKey := _ApiKey <> '';
                            if _HasPendingApiKey then
                                _ApiKey := ApiKeyPlaceholder();
                            exit;
                        end;
                        if _ApiKey = '' then begin
                            if Rec.Enabled then
                                Error(DisableFirstErr);
                            Rec.DeleteApiKey();
                        end else
                            Rec.SetApiKey(_ApiKey);
                        Rec.Modify();
                        ShowApiKeyPlaceholder();
                    end;
                }
                field(Enabled; Rec.Enabled)
                {
                    ToolTip = 'Specifies whether payments on this gateway are looked up at the provider during the Shopify order import.';
                    ApplicationArea = NPRShopify;
                }
            }
        }
    }

    var
        [NonDebuggable]
        _ApiKey: Text;
        [NonDebuggable]
        _PendingApiKey: Text;
        _HasPendingApiKey: Boolean;

    trigger OnAfterGetRecord()
    begin
        ShowApiKeyPlaceholder();
    end;

    trigger OnNewRecord(BelowxRec: Boolean)
    begin
        _ApiKey := '';
        Clear(_PendingApiKey);
        _HasPendingApiKey := false;
    end;

    trigger OnInsertRecord(BelowxRec: Boolean): Boolean
    begin
        if _HasPendingApiKey then
            Rec.SetApiKey(_PendingApiKey);
        exit(true);
    end;

    trigger OnDeleteRecord(): Boolean
    var
        DisableBeforeDeleteErr: Label 'Disable the line before you delete it.';
    begin
        if Rec.Enabled then
            Error(DisableBeforeDeleteErr);
        exit(true);
    end;

    local procedure IsSavedAsShown(): Boolean
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
    begin
        if not CardDetailsSource.GetBySystemId(Rec.SystemId) then
            exit(false);
        exit((CardDetailsSource."Store Code" = Rec."Store Code") and (CardDetailsSource."Payment Gateway" = Rec."Payment Gateway"));
    end;

    local procedure ShowApiKeyPlaceholder()
    begin
        if Rec.HasApiKey() then
            _ApiKey := ApiKeyPlaceholder()
        else
            _ApiKey := '';
    end;

    local procedure ApiKeyPlaceholder(): Text
    begin
        exit('***');
    end;
}
