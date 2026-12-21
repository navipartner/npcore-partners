page 6151066 "NPR DK Archived Signing Certs."
{
    ApplicationArea = NPRRetail;
    Caption = 'DK Archived Signing Certificates';
    DeleteAllowed = false;
    Editable = false;
    Extensible = false;
    InsertAllowed = false;
    ModifyAllowed = false;
    PageType = List;
    SourceTable = "NPR DK Archived Signing Cert.";
    UsageCategory = None;

    layout
    {
        area(Content)
        {
            repeater(Certificates)
            {
                field(Thumbprint; Rec.Thumbprint)
                {
                    ApplicationArea = NPRRetail;
                    ToolTip = 'Specifies the thumbprint of the archived signing certificate. Sales signed with this certificate are exported with its public certificate.';
                }
                field(ArchivedAt; Rec.SystemCreatedAt)
                {
                    ApplicationArea = NPRRetail;
                    Caption = 'Archived At';
                    ToolTip = 'Specifies when the signing certificate was archived.';
                }
            }
        }
    }
}
