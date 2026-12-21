table 6150746 "NPR DK Fiscalization Setup"
{
    Access = Internal;
    Caption = 'DK Fiscalization Setup';
    DataClassification = CustomerContent;
    DrillDownPageId = "NPR DK Fiscalization Setup";
    LookupPageId = "NPR DK Fiscalization Setup";

    fields
    {
        field(1; "Primary Key"; Code[10])
        {
            Caption = 'Primary Key';
            DataClassification = CustomerContent;
        }
        field(2; "Enable DK Fiscal"; Boolean)
        {
            Caption = 'Enable DK Fiscalization';
            DataClassification = CustomerContent;
        }
        field(10; "Signing Certificate"; Blob)
        {
            Caption = 'Signing Certificate';
            DataClassification = CustomerContent;
        }
        field(11; "Signing Certificate Password"; Text[250])
        {
            Caption = 'Signing Certificate Password';
            DataClassification = CustomerContent;
            ExtendedDatatype = Masked;

            trigger OnValidate()
            var
                DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
            begin
                if not DKFiscalizationSetup.Get() then
                    exit;
                if DKFiscalizationSetup."Signing Certificate Password" <> "Signing Certificate Password" then
                    CheckSigningCertificateArchived("Signing Certificate Password", true);
            end;
        }
        field(12; "Signing Certificate Thumbprint"; Text[250])
        {
            Caption = 'Signing Certificate Thumbprint';
            DataClassification = CustomerContent;
        }
        field(50; "SAF-T Audit File Sender"; Code[20])
        {
            Caption = 'SAF-T Audit File Sender';
            DataClassification = CustomerContent;
            TableRelation = Vendor;
        }
        field(51; "SAF-T Contact No."; Code[20])
        {
            Caption = 'SAF-T Contact No.';
            DataClassification = CustomerContent;
            TableRelation = Employee;
        }
    }

    keys
    {
        key(PK; "Primary Key")
        {
            Clustered = true;
        }
    }

    internal procedure ArchiveSigningCertificate()
    begin
        ArchiveSigningCertificate('');
    end;

    internal procedure ArchiveSigningCertificate(OtherPassword: Text)
    var
        DKArchivedSigningCert: Record "NPR DK Archived Signing Cert.";
        OutStr: OutStream;
        PublicCertificate: Text;
        NoCertificateErr: Label 'There is no %1 in %2 to archive.', Comment = '%1 = Signing Certificate field caption, %2 = DK Fiscalization Setup table caption';
        CannotReadErr: Label 'The %1 with thumbprint %2 cannot be read with the %3, so it cannot be archived. %4', Comment = '%1 = Signing Certificate field caption, %2 = certificate thumbprint, %3 = Signing Certificate Password field caption, %4 = error text';
    begin
        Get();
        CalcFields("Signing Certificate");
        if ("Signing Certificate Thumbprint" = '') or (not "Signing Certificate".HasValue()) then
            Error(NoCertificateErr, FieldCaption("Signing Certificate"), TableCaption());
        if DKArchivedSigningCert.Get("Signing Certificate Thumbprint") then
            exit;
        if not ReadPublicCertificate("Signing Certificate Password", PublicCertificate) then
            if (OtherPassword = '') or (not ReadPublicCertificate(OtherPassword, PublicCertificate)) then
                Error(CannotReadErr, FieldCaption("Signing Certificate"), "Signing Certificate Thumbprint", FieldCaption("Signing Certificate Password"), GetLastErrorText());
        DKArchivedSigningCert.Init();
        DKArchivedSigningCert.Thumbprint := "Signing Certificate Thumbprint";
        DKArchivedSigningCert."Public Certificate".CreateOutStream(OutStr, TextEncoding::UTF8);
        OutStr.WriteText(PublicCertificate);
        DKArchivedSigningCert.Insert();
    end;

    internal procedure SaveSigningCertificatePasswordCorrection(NewPassword: Text[250]): Boolean
    var
        PublicCertificate: Text;
    begin
        if (NewPassword = '') or (NewPassword = "Signing Certificate Password") then
            exit(false);
        CalcFields("Signing Certificate");
        if not "Signing Certificate".HasValue() then
            exit(false);
        if not ReadPublicCertificate(NewPassword, PublicCertificate) then
            exit(false);
        "Signing Certificate Password" := NewPassword;
        Modify();
        exit(true);
    end;

    internal procedure IsSigningCertificateArchived(CertificateThumbprint: Text): Boolean
    var
        DKArchivedSigningCert: Record "NPR DK Archived Signing Cert.";
    begin
        if (CertificateThumbprint = '') or (StrLen(CertificateThumbprint) > MaxStrLen(DKArchivedSigningCert.Thumbprint)) then
            exit(false);
        DKArchivedSigningCert.SetRange(Thumbprint, CertificateThumbprint);
        exit(not DKArchivedSigningCert.IsEmpty());
    end;

    internal procedure GetPublicSigningCertificate(CertificateThumbprint: Text; var PublicCertificate: Text): Boolean
    var
        DKArchivedSigningCert: Record "NPR DK Archived Signing Cert.";
        InStr: InStream;
    begin
        PublicCertificate := '';
        if (CertificateThumbprint = '') or (StrLen(CertificateThumbprint) > MaxStrLen(DKArchivedSigningCert.Thumbprint)) then
            exit(false);
        DKArchivedSigningCert.SetAutoCalcFields("Public Certificate");
        if DKArchivedSigningCert.Get(CertificateThumbprint) then begin
            DKArchivedSigningCert."Public Certificate".CreateInStream(InStr, TextEncoding::UTF8);
            InStr.ReadText(PublicCertificate);
            exit(PublicCertificate <> '');
        end;

        if CertificateThumbprint <> "Signing Certificate Thumbprint" then
            exit(false);
        CalcFields("Signing Certificate");
        if not "Signing Certificate".HasValue() then
            exit(false);
        exit(ReadPublicCertificate("Signing Certificate Password", PublicCertificate));
    end;

    internal procedure CheckSigningCertificateArchived(NewPassword: Text; AcceptNewPassword: Boolean)
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        PublicCertificate: Text;
        NotArchivedErr: Label 'The %1 with thumbprint %2 is not archived. Archive it with the Archive Signing Certificate action in %3 before you change the %4 or upload a new certificate, so that the sales signed with it are still exported with their certificate.', Comment = '%1 = Signing Certificate field caption, %2 = certificate thumbprint, %3 = DK Fiscalization Setup table caption, %4 = Signing Certificate Password field caption';
        CannotArchiveQst: Label 'The %1 with thumbprint %2 cannot be read with the current %3, so it cannot be archived. If it is replaced, the sales signed with it are exported without their certificate.\Do you want to continue?', Comment = '%1 = Signing Certificate field caption, %2 = certificate thumbprint, %3 = Signing Certificate Password field caption';
    begin
        if not DKFiscalizationSetup.Get() then
            exit;
        DKFiscalizationSetup.CalcFields("Signing Certificate");
        if (DKFiscalizationSetup."Signing Certificate Thumbprint" = '') or (not DKFiscalizationSetup."Signing Certificate".HasValue()) then
            exit;
        if DKFiscalizationSetup.IsSigningCertificateArchived(DKFiscalizationSetup."Signing Certificate Thumbprint") then
            exit;
        if DKFiscalizationSetup.ReadPublicCertificate(DKFiscalizationSetup."Signing Certificate Password", PublicCertificate) then
            Error(NotArchivedErr, FieldCaption("Signing Certificate"), DKFiscalizationSetup."Signing Certificate Thumbprint", TableCaption(), FieldCaption("Signing Certificate Password"));
        if NewPassword <> '' then
            if DKFiscalizationSetup.ReadPublicCertificate(NewPassword, PublicCertificate) then begin
                if AcceptNewPassword then
                    exit;
                Error(NotArchivedErr, FieldCaption("Signing Certificate"), DKFiscalizationSetup."Signing Certificate Thumbprint", TableCaption(), FieldCaption("Signing Certificate Password"));
            end;
        if not Confirm(CannotArchiveQst, false, FieldCaption("Signing Certificate"), DKFiscalizationSetup."Signing Certificate Thumbprint", FieldCaption("Signing Certificate Password")) then
            Error('');
    end;

    internal procedure ReadPublicCertificate(Password: SecretText; var PublicCertificate: Text): Boolean
    var
        InStr: InStream;
        Certificate: Text;
    begin
        PublicCertificate := '';
        "Signing Certificate".CreateInStream(InStr, TextEncoding::UTF8);
        InStr.ReadText(Certificate);
        if not TryVerifyCertificate(Certificate, Password) then
            exit(false);
        PublicCertificate := Certificate;
        exit(PublicCertificate <> '');
    end;

    [TryFunction]
    [NonDebuggable]
    local procedure TryVerifyCertificate(var Certificate: Text; Password: SecretText)
    var
        X509Certificate2: Codeunit X509Certificate2;
    begin
        if not X509Certificate2.VerifyCertificate(Certificate, Password, Enum::"X509 Content Type"::Cert) then
            Error('');
    end;
}