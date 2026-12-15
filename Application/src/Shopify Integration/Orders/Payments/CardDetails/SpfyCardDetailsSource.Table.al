table 6150752 "NPR Spfy Card Details Source"
{
    Access = Internal;
    Caption = 'Shopify Card Details Source';
    DataClassification = CustomerContent;
    LookupPageId = "NPR Spfy Card Details Sources";
    DrillDownPageId = "NPR Spfy Card Details Sources";

    fields
    {
        field(1; "Store Code"; Code[20])
        {
            Caption = 'Shopify Store Code';
            DataClassification = CustomerContent;
            TableRelation = "NPR Spfy Store".Code;
            NotBlank = true;
        }
        field(2; "Payment Gateway"; Text[250])
        {
            Caption = 'Payment Gateway';
            DataClassification = CustomerContent;
            NotBlank = true;
        }
        field(10; Provider; Enum "NPR Spfy Card Details Provider")
        {
            Caption = 'Provider';
            DataClassification = CustomerContent;
        }
        field(20; Enabled; Boolean)
        {
            Caption = 'Enabled';
            DataClassification = CustomerContent;

            trigger OnValidate()
            begin
                // A new source is checked when it is inserted, after the key entered with it is stored.
                if Enabled and IsStored() and not HasApiKey() then
                    Error(_ApiKeyMissingErr, TableCaption());
            end;
        }
        field(30; "API Key Storage Key"; Guid)
        {
            Caption = 'API Key Storage Key';
            DataClassification = SystemMetadata;
            Editable = false;
        }
    }

    keys
    {
        key(PK; "Store Code", "Payment Gateway")
        {
            Clustered = true;
        }
    }

    trigger OnInsert()
    var
        ExistingSource: Record "NPR Spfy Card Details Source";
    begin
        // A source that repeats an existing one fails on insert; storing its key first would orphan the key.
        if ExistingSource.Get("Store Code", "Payment Gateway") then begin
            ClearPendingApiKey();
            exit;
        end;
        if _HasPendingApiKey then
            StoreApiKey(_PendingApiKey);
        ClearPendingApiKey();
        if Enabled and not HasApiKey() then
            Error(_ApiKeyMissingErr, TableCaption());
    end;

    trigger OnDelete()
    begin
        DeleteApiKey();
    end;

    var
        [NonDebuggable]
        _PendingApiKey: SecretText;
        _HasPendingApiKey: Boolean;
        _ApiKeyMissingErr: Label 'Set the API key before you enable the %1.', Comment = '%1 = table caption';

    /// <summary>
    /// Stores the key of a saved source. A source not inserted yet holds the key until its insert, so a line that is never saved
    /// leaves no key behind.
    /// </summary>
    internal procedure SetApiKey(NewApiKey: SecretText)
    begin
        if not IsStored() then begin
            _PendingApiKey := NewApiKey;
            _HasPendingApiKey := true;
            exit;
        end;
        StoreApiKey(NewApiKey);
    end;

    local procedure IsStored(): Boolean
    var
        StoredSource: Record "NPR Spfy Card Details Source";
    begin
        exit(StoredSource.GetBySystemId(SystemId));
    end;

    local procedure StoreApiKey(NewApiKey: SecretText)
    begin
        if IsNullGuid("API Key Storage Key") then
            "API Key Storage Key" := CreateGuid();

        if EncryptionEnabled() then
            IsolatedStorage.SetEncrypted("API Key Storage Key", NewApiKey, DataScope::Company)
        else
            IsolatedStorage.Set("API Key Storage Key", NewApiKey, DataScope::Company);
    end;

    local procedure ClearPendingApiKey()
    begin
        Clear(_PendingApiKey);
        _HasPendingApiKey := false;
    end;

    internal procedure DeleteApiKey()
    begin
        ClearPendingApiKey();
        if IsNullGuid("API Key Storage Key") then
            exit;
        if IsolatedStorage.Contains("API Key Storage Key", DataScope::Company) then
            IsolatedStorage.Delete("API Key Storage Key", DataScope::Company);
    end;

    internal procedure HasApiKey(): Boolean
    begin
        if _HasPendingApiKey then
            exit(true);
        if IsNullGuid("API Key Storage Key") then
            exit(false);
        exit(IsolatedStorage.Contains("API Key Storage Key", DataScope::Company));
    end;

    internal procedure GetApiKey() ApiKey: SecretText
    var
        ApiKeyMissingErr: Label 'No API key is set for %1 %2, %3 "%4" in %5.', Comment = '%1 = Store Code field caption, %2 = Shopify store code, %3 = Payment Gateway field caption, %4 = payment gateway, %5 = table caption';
    begin
        if _HasPendingApiKey then
            exit(_PendingApiKey);
        if not HasApiKey() then
            Error(ApiKeyMissingErr, FieldCaption("Store Code"), "Store Code", FieldCaption("Payment Gateway"), "Payment Gateway", TableCaption());
        IsolatedStorage.Get("API Key Storage Key", DataScope::Company, ApiKey);
    end;
}
