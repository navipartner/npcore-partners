page 6184827 "NPR NO Cert Upload Step"
{
    Caption = 'NO Certificate Upload';
    PageType = CardPart;
    SourceTable = "NPR NO Fiscalization Setup";
    SourceTableTemporary = true;
    Extensible = false;
    UsageCategory = None;
    layout
    {
        area(Content)
        {
            group(SignCertificate)
            {
                Caption = 'Sign Certificate';
                field("Signing Certificate Password"; Rec."Signing Certificate Password")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Provide the password for the signing certificate.';
                }
                field("Signing Certificate Thumbprint"; Rec."Signing Certificate Thumbprint")
                {
                    ApplicationArea = NPRRetail;
                    Editable = false;
                    ToolTip = 'The thumbprint of the signing certificate.';
                }
            }
        }
    }
    actions
    {
        area(Processing)
        {
            action(UploadCertificate)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Upload Certificate';
                Image = ImportCodes;
                ToolTip = 'Click here to Upload Certificate.';

                trigger OnAction()
                var
                    NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
                begin
                    if NOAuditMgt.ImportCertificate(Rec."Signing Certificate Password") then
                        CopyRealToTemp();
                end;
            }
        }
    }

    trigger OnOpenPage()
    begin
        if not Rec.Get() then begin
            Rec.Init();
            Rec.Insert();
        end;
    end;

    [NonDebuggable]
    internal procedure CopyRealToTemp()
    var
        TypedPassword: Text[250];
    begin
        if not _NOFiscalizationSetup.Get() then
            exit;
        TypedPassword := Rec."Signing Certificate Password";
        Rec.TransferFields(_NOFiscalizationSetup);
        Rec."Signing Certificate Password" := TypedPassword;
        if not Rec.Insert() then
            Rec.Modify();
    end;

    local procedure CheckIsDataPopulated(): Boolean
    var
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        exit(NOAuditMgt.IsSigningCertificateUsable());
    end;

    internal procedure IsDataPopulated(): Boolean
    begin
        exit(CheckIsDataPopulated());
    end;

    var
        _NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
}
