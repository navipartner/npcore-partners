codeunit 6184666 "NPR DK Re-gen. Audit Signat."
{
    Access = Internal;

    trigger OnRun()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        POSAuditLogMgt: Codeunit "NPR POS Audit Log Mgt.";
        QualifyingUnitFound: Boolean;
        SaleFound: Boolean;
        RecreatedCount: Integer;
        Selected: Integer;
        ChooseMsg: Label 'Choose one of the following options:';
        OptionsLbl: Label 'Recreate all transactions for signing, Cancel';
        RecreatedMsg: Label 'Number of POS units with recreated signatures: %1', Comment = '%1 = number of POS units';
        NothingRecreatedErr: Label 'No signatures were recreated. No %1 has a %2 with %3 %4 and %5 turned on.', Comment = '%1 = POS Unit table caption, %2 = POS Audit Profile table caption, %3 = Audit Handler field caption, %4 = DK audit handler code, %5 = Audit Log Enabled field caption';
        NoSalesToRecreateErr: Label 'No signatures were recreated. No %1 with %2 %3 and %4 turned on has a %5 with %6 %7.', Comment = '%1 = POS Unit table caption, %2 = Audit Handler field caption, %3 = DK audit handler code, %4 = Audit Log Enabled field caption, %5 = POS Entry table caption, %6 = Entry Type field caption, %7 = Direct Sale entry type';
        SignedByOtherHandlerErr: Label 'No signatures were recreated. Every %1 with %2 %3 of the %4 records with %5 %6 and %7 turned on is already signed by another audit handler.', Comment = '%1 = POS Entry table caption, %2 = Entry Type field caption, %3 = Direct Sale entry type, %4 = POS Unit table caption, %5 = Audit Handler field caption, %6 = DK audit handler code, %7 = Audit Log Enabled field caption';
    begin
        Selected := 2;
        if GuiAllowed then
            Selected := Dialog.StrMenu(OptionsLbl, 2, ChooseMsg);

        if (Selected = 2) or (Selected = 0) then
            exit;

        POSUnit.SetLoadFields("POS Audit Profile");
        if POSUnit.FindSet() then
            repeat
                if DKAuditMgt.IsDKAuditEnabled(POSUnit."POS Audit Profile") and POSAuditLogMgt.IsEnabled(POSUnit."POS Audit Profile") then begin
                    QualifyingUnitFound := true;
                    if RecreatePOSUnitSignatures(POSUnit."No.", SaleFound) > 0 then
                        RecreatedCount += 1;
                end;
            until POSUnit.Next() = 0;

        if not QualifyingUnitFound then
            Error(NothingRecreatedErr, POSUnit.TableCaption(), POSAuditProfile.TableCaption(), POSAuditProfile.FieldCaption("Audit Handler"), DKAuditMgt.HandlerCode(), POSAuditProfile.FieldCaption("Audit Log Enabled"));
        if not SaleFound then
            Error(NoSalesToRecreateErr, POSUnit.TableCaption(), POSAuditProfile.FieldCaption("Audit Handler"), DKAuditMgt.HandlerCode(), POSAuditProfile.FieldCaption("Audit Log Enabled"), POSEntry.TableCaption(), POSEntry.FieldCaption("Entry Type"), POSEntry."Entry Type"::"Direct Sale");
        if RecreatedCount = 0 then
            Error(SignedByOtherHandlerErr, POSEntry.TableCaption(), POSEntry.FieldCaption("Entry Type"), POSEntry."Entry Type"::"Direct Sale", POSUnit.TableCaption(), POSAuditProfile.FieldCaption("Audit Handler"), DKAuditMgt.HandlerCode(), POSAuditProfile.FieldCaption("Audit Log Enabled"));

        if GuiAllowed then
            Message(RecreatedMsg, RecreatedCount);
    end;

    local procedure RecreatePOSUnitSignatures(POSUnitNo: Code[10]; var SaleFound: Boolean) RecreatedEntries: Integer
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSEntry: Record "NPR POS Entry";
        SalespersonPurchaser: Record "Salesperson/Purchaser";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        POSAuditLogMgt: Codeunit "NPR POS Audit Log Mgt.";
        DirectSaleEndLbl: Label 'POS Direct Sale Ended';
    begin
        POSEntry.SetRange("POS Unit No.", POSUnitNo);
        POSEntry.SetRange("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        POSEntry.SetLoadFields("POS Unit No.", "Salesperson Code", "Fiscal No.", "Entry Date", "Starting Time");
        if not POSEntry.FindSet() then
            exit;
        SaleFound := true;

        POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
        POSAuditLog.SetFilter("External Implementation", '%1|%2', DKAuditMgt.HandlerCode(), '');
        repeat
            POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
            POSAuditLog.DeleteAll(false);
        until POSEntry.Next() = 0;

        POSEntry.FindSet();
        repeat
            POSAuditLog.Reset();
            POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
            POSAuditLog.SetRange("Action Type", POSAuditLog."Action Type"::DIRECT_SALE_END);
            if POSAuditLog.IsEmpty() then begin
                if not SalespersonPurchaser.Get(POSEntry."Salesperson Code") then begin
                    SalespersonPurchaser.Init();
                    SalespersonPurchaser.Code := POSEntry."Salesperson Code";
                    SalespersonPurchaser.Insert();
                end;
                POSAuditLogMgt.CreateEntry(POSEntry.RecordId, POSAuditLog."Action Type"::GRANDTOTAL, POSEntry."Entry No.", POSEntry."Fiscal No.", POSEntry."POS Unit No.");
                POSAuditLogMgt.CreateEntryExtended(POSEntry.RecordId, POSAuditLog."Action Type"::DIRECT_SALE_END, POSEntry."Entry No.", POSEntry."Fiscal No.", POSEntry."POS Unit No.", DirectSaleEndLbl, '');
                POSAuditLog.Reset();
                POSAuditLog.SetRange("Acted on POS Entry No.", POSEntry."Entry No.");
                POSAuditLog.ModifyAll("Log Timestamp", CreateDateTime(POSEntry."Entry Date", POSEntry."Starting Time"));
                RecreatedEntries += 1;
            end;
        until POSEntry.Next() = 0;
    end;
}
