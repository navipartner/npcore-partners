codeunit 6184671 "NPR DK SAF-T Cash Export Check"
{
    Access = Internal;
    TableNo = "NPR DK SAF-T Cash Exp. Header";

    trigger OnRun()
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        ErrorMessageManagement: Codeunit "Error Message Management";
    begin
        Rec.TestField("Starting Date");
        Rec.TestField("Ending Date");
        DKFiscalizationSetup.Get();
        If DKFiscalizationSetup."SAF-T Contact No." = '' then
            ErrorMessageManagement.LogErrorMessage(
                0, StrSubstNo(FieldValueIsNotSpecifiedErr, DKFiscalizationSetup.FieldCaption("SAF-T Contact No.")),
                DKFiscalizationSetup, DKFiscalizationSetup.FieldNo("SAF-T Contact No."), '');
    end;

    var
        _HasPublicCertificateByThumbprint: Dictionary of [Text, Boolean];
        FieldValueIsNotSpecifiedErr: Label '%1 is not specified';

    internal procedure GetSKATValidationWarnings(SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header"; var Warnings: List of [Text])
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        GenSAFTCashFile: Codeunit "NPR DK Gen. SAF-T Cash File";
        VATCodeIsZeroRated: Dictionary of [Code[20], Boolean];
        ReportedVATCodes: List of [Code[20]];
        ReportedVATSetups: List of [Text];
        IsDKAudited: Boolean;
    begin
        if not DKFiscalizationSetup.Get() then
            exit;

        if not POSUnit.FindSet() then
            exit;
        repeat
            // The file holds the fiscal sales of every POS unit, so the VAT codes are checked on all of them. Only DK audited units sign their sales.
            IsDKAudited := DKAuditMgt.IsDKAuditEnabled(POSUnit."POS Audit Profile");
            POSEntry.SetCurrentKey("POS Store Code", "POS Unit No.");
            POSEntry.SetRange("POS Store Code", POSUnit."POS Store Code");
            POSEntry.SetRange("POS Unit No.", POSUnit."No.");
            POSEntry.SetRange("Entry Date", SAFTExportHeader."Starting Date", SAFTExportHeader."Ending Date");
            POSEntry.SetFilter("Entry Type", '%1|%2', POSEntry."Entry Type"::"Credit Sale", POSEntry."Entry Type"::"Direct Sale");
            POSEntry.SetFilter("Fiscal No.", '<>%1', '');
            if POSEntry.IsEmpty() then
                CheckZReportsWithoutSales(POSUnit, SAFTExportHeader, Warnings)
            else begin
                CheckBalancedByMasterUnit(POSUnit, Warnings);
                CheckSalesDatedBeforeAnEarlierZReport(POSUnit, POSEntry, GenSAFTCashFile, Warnings);
            end;
            if POSEntry.FindSet() then
                repeat
                    if IsDKAudited then begin
                        CheckSignature(POSEntry, DKFiscalizationSetup, Warnings);
                        CheckPaymentReferences(POSEntry, GenSAFTCashFile, Warnings);
                    end;
                    CheckVATCodes(POSEntry, VATCodeIsZeroRated, ReportedVATCodes, ReportedVATSetups, Warnings);
                until POSEntry.Next() = 0;
        until POSUnit.Next() = 0;
    end;

    local procedure CheckBalancedByMasterUnit(POSUnit: Record "NPR POS Unit"; var Warnings: List of [Text])
    var
        POSEndOfDayProfile: Record "NPR POS End of Day Profile";
        BalancedByMasterLbl: Label '%1 %2 is balanced by master %1 %3 (%4 %5). The SAF-T file has no Z report for %2, and the Z report of %3 leaves out the sales of %2.', Comment = '%1 = POS Unit table caption, %2 = POS unit no., %3 = master POS unit no., %4 = POS End of Day Profile table caption, %5 = end of day profile code';
    begin
        if POSUnit."POS End of Day Profile" = '' then
            exit;
        POSEndOfDayProfile.SetLoadFields("End of Day Type", "Master POS Unit No.");
        if not POSEndOfDayProfile.Get(POSUnit."POS End of Day Profile") then
            exit;
        if POSEndOfDayProfile."End of Day Type" <> POSEndOfDayProfile."End of Day Type"::MASTER_SLAVE then
            exit;
        if POSEndOfDayProfile."Master POS Unit No." in ['', POSUnit."No."] then
            exit;
        Warnings.Add(StrSubstNo(BalancedByMasterLbl, POSUnit.TableCaption(), POSUnit."No.", POSEndOfDayProfile."Master POS Unit No.", POSEndOfDayProfile.TableCaption(), POSEndOfDayProfile.Code));
    end;

    local procedure CheckSalesDatedBeforeAnEarlierZReport(POSUnit: Record "NPR POS Unit"; var POSEntry: Record "NPR POS Entry"; var GenSAFTCashFile: Codeunit "NPR DK Gen. SAF-T Cash File"; var Warnings: List of [Text])
    var
        LatePOSEntry: Record "NPR POS Entry";
        LastPOSEntry: Record "NPR POS Entry";
        ZReport: Record "NPR POS Workshift Checkpoint";
        ReportedEntries: List of [Integer];
        ReportDate: Date;
        ReportTime: Time;
        SaleDatedBeforeZReportLbl: Label '%1 %2 on %3 %4 is dated %5 %6 but was registered after the Z report of %7 %8. SKAT''s validator counts a sale in the Z report its date and time fall under, so the Z report totals in the SAF-T file will not match the cash transactions.', Comment = '%1 = POS Entry table caption, %2 = fiscal number, %3 = POS Unit table caption, %4 = POS unit no., %5 = sale date, %6 = sale time, %7 = Z report date, %8 = Z report time';
    begin
        LastPOSEntry.CopyFilters(POSEntry);
        LastPOSEntry.SetLoadFields("Entry No.");
        if not LastPOSEntry.FindLast() then
            exit;

        GenSAFTCashFile.SetClosedZReportFilters(ZReport, POSUnit."No.");
        ZReport.SetFilter("POS Entry No.", '<>%1&<%2', 0, LastPOSEntry."Entry No.");
        ZReport.SetFilter("Created At", '>=%1', CreateDateTime(POSEntry.GetRangeMin("Entry Date") - 1, 0T));
        ZReport.SetLoadFields("POS Entry No.", "Created At");
        if not ZReport.FindSet() then
            exit;

        LatePOSEntry.CopyFilters(POSEntry);
        LatePOSEntry.SetCurrentKey("POS Store Code", "POS Unit No.");
        LatePOSEntry.SetLoadFields("Entry No.", "Entry Type", "Fiscal No.", "Entry Date", "Starting Time");
        repeat
            GenSAFTCashFile.GetZReportDateTime(ZReport, ReportDate, ReportTime);
            LatePOSEntry.SetRange("Entry No.", ZReport."POS Entry No." + 1, LastPOSEntry."Entry No.");
            LatePOSEntry.SetFilter("Entry Date", '%1..%2', POSEntry.GetRangeMin("Entry Date"), ReportDate);
            if LatePOSEntry.FindSet() then
                repeat
                    if (LatePOSEntry."Entry Date" < ReportDate) or (LatePOSEntry."Starting Time" <= ReportTime) then
                        if not ReportedEntries.Contains(LatePOSEntry."Entry No.") and not GenSAFTCashFile.IsPayInOrPayOutEntry(LatePOSEntry) then begin
                            ReportedEntries.Add(LatePOSEntry."Entry No.");
                            Warnings.Add(StrSubstNo(SaleDatedBeforeZReportLbl,
                                LatePOSEntry.TableCaption(), LatePOSEntry."Fiscal No.", POSUnit.TableCaption(), POSUnit."No.",
                                LatePOSEntry."Entry Date", LatePOSEntry."Starting Time", ReportDate, ReportTime));
                        end;
                until LatePOSEntry.Next() = 0;
        until ZReport.Next() = 0;
    end;

    local procedure CheckZReportsWithoutSales(POSUnit: Record "NPR POS Unit"; SAFTExportHeader: Record "NPR DK SAF-T Cash Exp. Header"; var Warnings: List of [Text])
    var
        ZReport: Record "NPR POS Workshift Checkpoint";
        ZReportsWithoutSalesLbl: Label '%1 %2 has %3 Z reports between %4 and %5 but no sales. SKAT''s validator rejects every Z report after the first one on a %1 without cash transactions.', Comment = '%1 = POS Unit table caption, %2 = POS unit no., %3 = number of Z reports, %4 = starting date, %5 = ending date';
        ZReportCount: Integer;
    begin
        ZReport.SetCurrentKey("POS Unit No.", Open, Type);
        ZReport.SetRange("POS Unit No.", POSUnit."No.");
        ZReport.SetRange(Open, false);
        ZReport.SetRange(Type, ZReport.Type::ZREPORT);
        ZReport.SetFilter("POS Entry No.", '<>%1', 0);
        ZReport.SetRange("Created At", CreateDateTime(SAFTExportHeader."Starting Date", 0T), CreateDateTime(SAFTExportHeader."Ending Date", 235959T));
        ZReportCount := ZReport.Count();
        if ZReportCount < 2 then
            exit;
        Warnings.Add(StrSubstNo(ZReportsWithoutSalesLbl, POSUnit.TableCaption(), POSUnit."No.", ZReportCount, SAFTExportHeader."Starting Date", SAFTExportHeader."Ending Date"));
    end;

    local procedure CheckSignature(POSEntry: Record "NPR POS Entry"; DKFiscalizationSetup: Record "NPR DK Fiscalization Setup"; var Warnings: List of [Text])
    var
        POSAuditLog: Record "NPR POS Audit Log";
        NotSignedLbl: Label '%1 %2 has no digital signature.', Comment = '%1 = POS Entry table caption, %2 = fiscal number';
        ReplacedCertificateLbl: Label '%1 %2 was signed with the certificate with thumbprint %3, which is no longer in %4 and was not archived before it was replaced, so the certificate cannot be exported with it.', Comment = '%1 = POS Entry table caption, %2 = fiscal number, %3 = certificate thumbprint, %4 = DK Fiscalization Setup table caption';
        UnreadableCertificateLbl: Label '%1 %2 was signed with the certificate with thumbprint %3 in %4, but the %5 cannot be read with the %6, so the export will fail. Correct the %6 before you export.', Comment = '%1 = POS Entry table caption, %2 = fiscal number, %3 = certificate thumbprint, %4 = DK Fiscalization Setup table caption, %5 = Signing Certificate field caption, %6 = Signing Certificate Password field caption';
        MissingCertificateLbl: Label '%1 %2 was signed with the certificate with thumbprint %3, but %4 has no %5 and the certificate is not archived, so the certificate cannot be exported with it.', Comment = '%1 = POS Entry table caption, %2 = fiscal number, %3 = certificate thumbprint, %4 = DK Fiscalization Setup table caption, %5 = Signing Certificate field caption';
    begin
        POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
        POSAuditLog.SetFilter("Action Type", '%1|%2', POSAuditLog."Action Type"::DIRECT_SALE_END, POSAuditLog."Action Type"::CREDIT_SALE_END);
        POSAuditLog.SetLoadFields("Certificate Thumbprint");
        POSAuditLog.SetAutoCalcFields("Electronic Signature");
        if not POSAuditLog.FindFirst() then begin
            Warnings.Add(StrSubstNo(NotSignedLbl, POSEntry.TableCaption(), POSEntry."Fiscal No."));
            exit;
        end;
        if not POSAuditLog."Electronic Signature".HasValue() then begin
            Warnings.Add(StrSubstNo(NotSignedLbl, POSEntry.TableCaption(), POSEntry."Fiscal No."));
            exit;
        end;
        if HasPublicCertificate(POSAuditLog."Certificate Thumbprint") then
            exit;
        if POSAuditLog."Certificate Thumbprint" = DKFiscalizationSetup."Signing Certificate Thumbprint" then begin
            DKFiscalizationSetup.CalcFields("Signing Certificate");
            if DKFiscalizationSetup."Signing Certificate".HasValue() then
                Warnings.Add(StrSubstNo(UnreadableCertificateLbl, POSEntry.TableCaption(), POSEntry."Fiscal No.", POSAuditLog."Certificate Thumbprint", DKFiscalizationSetup.TableCaption(), DKFiscalizationSetup.FieldCaption("Signing Certificate"), DKFiscalizationSetup.FieldCaption("Signing Certificate Password")))
            else
                Warnings.Add(StrSubstNo(MissingCertificateLbl, POSEntry.TableCaption(), POSEntry."Fiscal No.", POSAuditLog."Certificate Thumbprint", DKFiscalizationSetup.TableCaption(), DKFiscalizationSetup.FieldCaption("Signing Certificate")));
        end else
            Warnings.Add(StrSubstNo(ReplacedCertificateLbl, POSEntry.TableCaption(), POSEntry."Fiscal No.", POSAuditLog."Certificate Thumbprint", DKFiscalizationSetup.TableCaption()));
    end;

    local procedure HasPublicCertificate(CertificateThumbprint: Text): Boolean
    var
        DKFiscalizationSetup: Record "NPR DK Fiscalization Setup";
        PublicCertificate: Text;
        HasCertificate: Boolean;
    begin
        if _HasPublicCertificateByThumbprint.Get(CertificateThumbprint, HasCertificate) then
            exit(HasCertificate);
        if DKFiscalizationSetup.Get() then
            HasCertificate := DKFiscalizationSetup.GetPublicSigningCertificate(CertificateThumbprint, PublicCertificate);
        _HasPublicCertificateByThumbprint.Add(CertificateThumbprint, HasCertificate);
        exit(HasCertificate);
    end;

    local procedure CheckPaymentReferences(POSEntry: Record "NPR POS Entry"; var GenSAFTCashFile: Codeunit "NPR DK Gen. SAF-T Cash File"; var Warnings: List of [Text])
    var
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
        MissingPaymentReferenceLbl: Label '%1 %2 has a %3 payment without the payment terminal reference.', Comment = '%1 = POS Entry table caption, %2 = fiscal number, %3 = POS payment method code';
    begin
        POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntryPaymentLine.SetLoadFields("POS Payment Method Code");
        if POSEntryPaymentLine.FindSet() then
            repeat
                if GenSAFTCashFile.IsPaymentReferenceRequired(POSEntryPaymentLine."POS Payment Method Code") then
                    if GenSAFTCashFile.GetEFTTransactionID(POSEntry, POSEntryPaymentLine) = '' then
                        Warnings.Add(StrSubstNo(MissingPaymentReferenceLbl, POSEntry.TableCaption(), POSEntry."Fiscal No.", POSEntryPaymentLine."POS Payment Method Code"));
            until POSEntryPaymentLine.Next() = 0;
    end;

    local procedure CheckVATCodes(POSEntry: Record "NPR POS Entry"; var VATCodeIsZeroRated: Dictionary of [Code[20], Boolean]; var ReportedVATCodes: List of [Code[20]]; var ReportedVATSetups: List of [Text]; var Warnings: List of [Text])
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
    begin
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetFilter(Type, '<>%1&<>%2', POSEntrySalesLine.Type::Comment, POSEntrySalesLine.Type::Rounding);
        POSEntrySalesLine.SetLoadFields("VAT Identifier", "VAT %", "VAT Bus. Posting Group", "VAT Prod. Posting Group");
        if POSEntrySalesLine.FindSet() then
            repeat
                if POSEntrySalesLine."VAT Identifier" <> '' then
                    CheckVATCodeRate(POSEntrySalesLine, VATCodeIsZeroRated, ReportedVATCodes, Warnings)
                else
                    // Customer deposits and vouchers have no VAT setup, so only lines taxed through a VAT posting setup need a VAT identifier.
                    if POSEntrySalesLine."VAT Prod. Posting Group" <> '' then
                        CheckVATIdentifierIsSet(POSEntrySalesLine, ReportedVATSetups, Warnings);
            until POSEntrySalesLine.Next() = 0;
    end;

    local procedure CheckVATCodeRate(POSEntrySalesLine: Record "NPR POS Entry Sales Line"; var VATCodeIsZeroRated: Dictionary of [Code[20], Boolean]; var ReportedVATCodes: List of [Code[20]]; var Warnings: List of [Text])
    var
        VATCodeWithSeveralRatesLbl: Label '%1 %2 is used for both zero-rated and VAT-liable lines, so the SAF-T file cannot map it to one standard VAT code. Give each VAT rate its own %1.', Comment = '%1 = VAT Identifier field caption, %2 = VAT identifier';
        IsZeroRated: Boolean;
    begin
        // SKAT's standard VAT codes are 1 (25 %) and 0 (0 %), and Business Central only keeps one VAT % per VAT identifier within a VAT business posting group.
        IsZeroRated := POSEntrySalesLine."VAT %" = 0;
        if not VATCodeIsZeroRated.ContainsKey(POSEntrySalesLine."VAT Identifier") then begin
            VATCodeIsZeroRated.Add(POSEntrySalesLine."VAT Identifier", IsZeroRated);
            exit;
        end;
        if (VATCodeIsZeroRated.Get(POSEntrySalesLine."VAT Identifier") <> IsZeroRated) and not ReportedVATCodes.Contains(POSEntrySalesLine."VAT Identifier") then begin
            ReportedVATCodes.Add(POSEntrySalesLine."VAT Identifier");
            Warnings.Add(StrSubstNo(VATCodeWithSeveralRatesLbl, POSEntrySalesLine.FieldCaption("VAT Identifier"), POSEntrySalesLine."VAT Identifier"));
        end;
    end;

    local procedure CheckVATIdentifierIsSet(POSEntrySalesLine: Record "NPR POS Entry Sales Line"; var ReportedVATSetups: List of [Text]; var Warnings: List of [Text])
    var
        VATPostingSetup: Record "VAT Posting Setup";
        VATSetupWithoutIdentifierLbl: Label 'Lines with %1 %2 and %3 %4 have no %5, so the SAF-T file cannot declare their VAT code. Set a %5 on that %6.', Comment = '%1 = VAT Bus. Posting Group field caption, %2 = VAT business posting group, %3 = VAT Prod. Posting Group field caption, %4 = VAT product posting group, %5 = VAT Identifier field caption, %6 = VAT Posting Setup table caption';
        VATSetupKey: Text;
    begin
        // The line gets no vatCode, and when no exported line has one, the mandatory vatCodeDetails section is left out of the file.
        VATSetupKey := POSEntrySalesLine."VAT Bus. Posting Group" + '|' + POSEntrySalesLine."VAT Prod. Posting Group";
        if ReportedVATSetups.Contains(VATSetupKey) then
            exit;
        ReportedVATSetups.Add(VATSetupKey);
        Warnings.Add(StrSubstNo(VATSetupWithoutIdentifierLbl,
            POSEntrySalesLine.FieldCaption("VAT Bus. Posting Group"), POSEntrySalesLine."VAT Bus. Posting Group",
            POSEntrySalesLine.FieldCaption("VAT Prod. Posting Group"), POSEntrySalesLine."VAT Prod. Posting Group",
            POSEntrySalesLine.FieldCaption("VAT Identifier"), VATPostingSetup.TableCaption()));
    end;
}
