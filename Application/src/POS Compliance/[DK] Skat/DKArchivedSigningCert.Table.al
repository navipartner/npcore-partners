table 6150762 "NPR DK Archived Signing Cert."
{
    Access = Internal;
    Caption = 'DK Archived Signing Certificate';
    DataClassification = CustomerContent;
    DrillDownPageId = "NPR DK Archived Signing Certs.";
    LookupPageId = "NPR DK Archived Signing Certs.";

    fields
    {
        field(1; Thumbprint; Text[250])
        {
            Caption = 'Thumbprint';
            DataClassification = CustomerContent;
        }
        field(2; "Public Certificate"; Blob)
        {
            Caption = 'Public Certificate';
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(PK; Thumbprint)
        {
            Clustered = true;
        }
    }
}
