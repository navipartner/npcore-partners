#if not BC17
report 6014473 "NPR Spfy WH OnPrem Input"
{
    Caption = 'Shopify Webhook Handler Sign-in';
    UsageCategory = None;
    ProcessingOnly = true;
    Extensible = false;

    requestpage
    {
        layout
        {
            area(content)
            {
                group(SignIn)
                {
                    Caption = 'Sign-in';
                    InstructionalText = 'The NaviPartner Shopify webhook handler signs in to this Business Central server with this user and password each time it passes on a notification from Shopify. The user needs the permission set NPR Spfy Webhook.';

                    field(BcBaseUrl; _BcBaseUrl)
                    {
                        ApplicationArea = NPRShopify;
                        Caption = 'Server Address';
                        ToolTip = 'Specifies the address of this Business Central server as it is reached from the internet, up to the part before /ODataV4. It must start with https:// and name a host, not an IP address.';
                        ShowMandatory = true;

                        trigger OnValidate()
                        begin
                            _BcBaseUrl := CopyStr(_BcBaseUrl.TrimEnd('/'), 1, MaxStrLen(_BcBaseUrl));
                        end;
                    }
                    field(UserName; _UserName)
                    {
                        ApplicationArea = NPRShopify;
                        Caption = 'User Name';
                        ToolTip = 'Specifies the user that the webhook handler signs in with.';
                        ShowMandatory = true;
                    }
                    field(Password; _Password)
                    {
                        ApplicationArea = NPRShopify;
                        Caption = 'Password';
                        ToolTip = 'Specifies the password, or the web service access key, of the user.';
                        ExtendedDatatype = Masked;
                        ShowMandatory = true;
                    }
                }
            }
        }

        trigger OnOpenPage()
        begin
            _BcBaseUrl := CopyStr(DefaultBcBaseUrl(), 1, MaxStrLen(_BcBaseUrl));
            _UserName := CopyStr(UserId(), 1, MaxStrLen(_UserName));
        end;

        trigger OnQueryClosePage(CloseAction: Action): Boolean
        var
            EnterAllValuesMsg: Label 'Enter the server address, the user name and the password.';
        begin
            if CloseAction <> Action::OK then
                exit(true);
            if (_BcBaseUrl = '') or (_UserName = '') or (_Password = '') then begin
                Message(EnterAllValuesMsg);
                exit(false);
            end;
            exit(true);
        end;
    }

    var
        _BcBaseUrl: Text[250];
        _UserName: Text[100];
        _Password: Text[100];

    internal procedure GetBcBaseUrl(): Text
    begin
        exit(_BcBaseUrl);
    end;

    internal procedure GetUserName(): Text
    begin
        exit(_UserName);
    end;

    [NonDebuggable]
    internal procedure GetPassword(): Text
    begin
        exit(_Password);
    end;

    local procedure DefaultBcBaseUrl(): Text
    var
        ODataUrl: Text;
        Position: Integer;
        ODataPathTok: Label '/odatav4', Locked = true;
    begin
        ODataUrl := GetUrl(ClientType::ODataV4);
        Position := LowerCase(ODataUrl).IndexOf(ODataPathTok);
        if Position = 0 then
            exit('');
        exit(CopyStr(ODataUrl, 1, Position - 1));
    end;
}
#endif
