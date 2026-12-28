codeunit 6060010 "NPR SAF-T Cash Export Check"
{
    Access = Internal;
    TableNo = "NPR SAF-T Cash Export Header";

    trigger OnRun()
    var
        CompanyInformation: Record "Company Information";
        NOFiscalizationSetup: Record "NPR NO Fiscalization Setup";
        SAFTExportMgt: Codeunit "NPR SAF-T Cash Export Mgt.";
        ErrorMessageManagement: Codeunit "Error Message Management";
    begin
        Rec.TestField("Starting Date");
        Rec.TestField("Ending Date");
        SAFTExportMgt.CheckNoFilesInFolder(Rec);
        NOFiscalizationSetup.Get();
        If NOFiscalizationSetup."SAF-T Contact No." = '' then
            ErrorMessageManagement.LogErrorMessage(
                0, StrSubstNo(FieldValueIsNotSpecifiedErr, NOFiscalizationSetup.FieldCaption("SAF-T Contact No.")),
                NOFiscalizationSetup, NOFiscalizationSetup.FieldNo("SAF-T Contact No."), '');
        CompanyInformation.Get();
        if CompanyInformation."VAT Registration No." = '' then
            ErrorMessageManagement.LogErrorMessage(
                0, StrSubstNo(FieldValueIsNotSpecifiedErr, CompanyInformation.FieldCaption("VAT Registration No.")),
                CompanyInformation, CompanyInformation.FieldNo("VAT Registration No."), '');
    end;

    var
        FieldValueIsNotSpecifiedErr: Label '%1 is not specified';

    internal procedure GetUnsignedSaleWarnings(StartingDate: Date; EndingDate: Date; MaxWarnings: Integer; var Warnings: List of [Text]; var UnsignedSaleCount: Integer)
    var
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        FirstEntryNo: Integer;
        IsSigned: Boolean;
        IsSignedByEntryNo: Dictionary of [Integer, Boolean];
        NotSignedLbl: Label '%1 %2 has no digital signature.', Comment = '%1 = POS Entry table caption, %2 = fiscal number';
    begin
        POSUnit.SetLoadFields("POS Store Code", "POS Audit Profile");
        if not POSUnit.FindSet() then
            exit;
        repeat
            if IsSignatureExpected(POSUnit."POS Audit Profile") then begin
                POSEntry.SetCurrentKey("POS Store Code", "POS Unit No.");
                POSEntry.SetLoadFields("Fiscal No.");
                POSEntry.SetRange("POS Store Code", POSUnit."POS Store Code");
                POSEntry.SetRange("POS Unit No.", POSUnit."No.");
                POSEntry.SetRange("Entry Date", StartingDate, EndingDate);
                POSEntry.SetRange("Entry Type", POSEntry."Entry Type"::"Direct Sale");
                POSEntry.SetFilter("Fiscal No.", '<>%1', '');
                if POSEntry.FindFirst() then begin
                    FirstEntryNo := POSEntry."Entry No.";
                    POSEntry.FindLast();
                    GetLoggedSales(POSUnit."No.", FirstEntryNo, POSEntry."Entry No.", IsSignedByEntryNo);
                    POSEntry.FindSet();
                    repeat
                        if not IsSignedByEntryNo.Get(POSEntry."Entry No.", IsSigned) then
                            IsSigned := false;
                        if not IsSigned then begin
                            UnsignedSaleCount += 1;
                            if UnsignedSaleCount <= MaxWarnings then
                                Warnings.Add(StrSubstNo(NotSignedLbl, POSEntry.TableCaption(), POSEntry."Fiscal No."));
                        end;
                    until POSEntry.Next() = 0;
                end;
            end;
        until POSUnit.Next() = 0;
    end;

    local procedure IsSignatureExpected(POSAuditProfileCode: Code[20]): Boolean
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
    begin
        POSAuditProfile.SetLoadFields("Audit Handler");
        if not POSAuditProfile.Get(POSAuditProfileCode) then
            exit(true);
        exit(POSAuditProfile."Audit Handler" in ['', NOAuditMgt.HandlerCode()]);
    end;

    local procedure GetLoggedSales(POSUnitNo: Code[10]; FirstEntryNo: Integer; LastEntryNo: Integer; var IsSignedByEntryNo: Dictionary of [Integer, Boolean])
    var
        POSAuditLog: Record "NPR POS Audit Log";
    begin
        Clear(IsSignedByEntryNo);
        POSAuditLog.SetCurrentKey("Acted on POS Entry No.");
        POSAuditLog.SetLoadFields("Acted on POS Entry No.");
        POSAuditLog.SetAutoCalcFields("Electronic Signature");
        POSAuditLog.SetRange("Acted on POS Unit No.", POSUnitNo);
        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        POSAuditLog.SetRange("Acted on POS Entry No.", FirstEntryNo, LastEntryNo);
        if POSAuditLog.FindSet() then
            repeat
                if not IsSignedByEntryNo.ContainsKey(POSAuditLog."Acted on POS Entry No.") then
                    IsSignedByEntryNo.Add(POSAuditLog."Acted on POS Entry No.", POSAuditLog."Electronic Signature".HasValue());
            until POSAuditLog.Next() = 0;
    end;
}