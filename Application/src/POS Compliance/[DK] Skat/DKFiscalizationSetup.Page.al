page 6151325 "NPR DK Fiscalization Setup"
{
    ApplicationArea = NPRRetail;
    Caption = 'DK Fiscalization Setup';
    ContextSensitiveHelpPage = 'docs/fiscalization/denmark/how-to/setup/';
    DeleteAllowed = false;
    Extensible = false;
    InsertAllowed = false;
    PageType = Card;
    SourceTable = "NPR DK Fiscalization Setup";
    UsageCategory = Administration;

    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'General Settings';

                field("Enable DK Fiscal"; Rec."Enable DK Fiscal")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the value of the Enable DK Fiscalization field.';
                    trigger OnValidate()
                    begin
                        if xRec."Enable DK Fiscal" <> Rec."Enable DK Fiscal" then
                            EnabledValueChanged := true;
                    end;
                }
            }
            group(SignCertificate)
            {
                Caption = 'Sign Certificate';
                field("Signing Certificate Password"; Rec."Signing Certificate Password")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the Password for the certificate that should be uploaded.';
                }
                field("Signing Certificate Thumbprint"; Rec."Signing Certificate Thumbprint")
                {
                    ApplicationArea = NPRRetail;
                    Editable = false;
                    ToolTip = 'Specifies the Signing Certificate Thumbprint.';
                }
            }
            group(SAFTCash)
            {
                field("SAF-T Audit File Sender"; Rec."SAF-T Audit File Sender")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the SAF-T Audit File Sender.';
                }
                field("SAF-T Contact No."; Rec."SAF-T Contact No.")
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the SAF-T Export contact person.';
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
                Promoted = true;
                PromotedCategory = Process;
                PromotedIsBig = true;
                PromotedOnly = true;
                ToolTip = 'Click here to Upload Certificate.';

                trigger OnAction()
                var
                    DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
                begin
                    DKAuditMgt.ImportCertificate();
                end;
            }
            action(ArchiveSigningCertificate)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Archive Signing Certificate';
                Image = Archive;
                Promoted = true;
                PromotedCategory = Process;
                PromotedOnly = true;
                ToolTip = 'Archives the public part of the current signing certificate, so that the sales signed with it are still exported with their certificate after it is replaced. Archive the certificate before you change the password or upload a new certificate.';

                trigger OnAction()
                var
                    ArchivedMsg: Label 'The signing certificate with thumbprint %1 is archived.', Comment = '%1 = certificate thumbprint';
                begin
                    Rec.ArchiveSigningCertificate();
                    CurrPage.Update(false);
                    Message(ArchivedMsg, Rec."Signing Certificate Thumbprint");
                end;
            }
        }
        area(Navigation)
        {
            action(ArchivedSigningCertificates)
            {
                ApplicationArea = NPRRetail;
                Caption = 'Archived Signing Certificates';
                Image = Archive;
                RunObject = page "NPR DK Archived Signing Certs.";
                ToolTip = 'View the archived signing certificates. Sales signed with an archived certificate are exported with its public certificate after it has been replaced.';
            }
            action(POSPaymentMethodMapping)
            {
                ApplicationArea = NPRRetail;
                Caption = 'POS Payment Method Mapping';
                Image = Payment;
                RunObject = page "NPR DK POS Paym. Meth. Mapping";
                ToolTip = 'Specifies which means of payment each POS Payment Method is reported as in the SAF-T Cash Register file.';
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

    trigger OnClosePage()
    var
        ApplicationAreaMgmtFacade: Codeunit "Application Area Mgmt. Facade";
    begin
        if EnabledValueChanged then
            ApplicationAreaMgmtFacade.RefreshExperienceTierCurrentCompany();
    end;

    var
        EnabledValueChanged: Boolean;
}