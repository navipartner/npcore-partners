page 6184830 "NPR DK Cert Upload Step"
{
    Caption = 'DK Certificate Upload';
    PageType = CardPart;
    SourceTable = "NPR DK Fiscalization Setup";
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
                    DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
                begin
                    if not DKAuditMgt.ImportCertificate(Rec."Signing Certificate Password") then
                        exit;
                    RefreshSigningCertificateThumbprint();
                    CurrPage.Update(false);
                end;
            }
            action(ArchiveSigningCertificate)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Archive Signing Certificate';
                Image = Archive;
                ToolTip = 'Archives the public part of the current signing certificate, so that the sales signed with it are still exported with their certificate after it is replaced. Archive the certificate before you change the password or upload a new certificate.';

                trigger OnAction()
                var
                    ArchivedMsg: Label 'The signing certificate with thumbprint %1 is archived.', Comment = '%1 = certificate thumbprint';
                begin
                    _DKFiscalizationSetup.Get();
                    _DKFiscalizationSetup.ArchiveSigningCertificate(Rec."Signing Certificate Password");
                    Message(ArchivedMsg, _DKFiscalizationSetup."Signing Certificate Thumbprint");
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

    internal procedure CopyRealToTemp()
    begin
        if _RealCopied then
            exit;
        _RealCopied := true;
        if not _DKFiscalizationSetup.Get() then
            exit;
        Rec.TransferFields(_DKFiscalizationSetup);
        if not Rec.Insert() then
            Rec.Modify();
    end;

    internal procedure SaveCertificatePasswordCorrection()
    begin
        if not Rec.FindFirst() then
            exit;
        if not _DKFiscalizationSetup.Get() then
            exit;
        _DKFiscalizationSetup.SaveSigningCertificatePasswordCorrection(Rec."Signing Certificate Password");
    end;

    local procedure RefreshSigningCertificateThumbprint()
    begin
        if not _DKFiscalizationSetup.Get() then
            exit;
        Rec."Signing Certificate Thumbprint" := _DKFiscalizationSetup."Signing Certificate Thumbprint";
        if not Rec.Modify() then
            Rec.Insert();
    end;

    local procedure CheckIsDataPopulated(): Boolean
    begin
        if not _DKFiscalizationSetup.Get() then
            exit(false);
        _DKFiscalizationSetup.CalcFields("Signing Certificate");
        exit((_DKFiscalizationSetup."Signing Certificate Password" <> '') and (_DKFiscalizationSetup."Signing Certificate Thumbprint" <> '') and _DKFiscalizationSetup."Signing Certificate".HasValue());
    end;

    internal procedure IsDataPopulated(): Boolean
    begin
        exit(CheckIsDataPopulated());
    end;

    var
        _DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        _RealCopied: Boolean;
}
