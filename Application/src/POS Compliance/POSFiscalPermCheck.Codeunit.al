codeunit 6184621 "NPR POS Fiscal Perm. Check"
{
    Access = Internal;

    var
        _Requirements: Dictionary of [Integer, Boolean];
        _AuditLogRequired: Boolean;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Sale", 'OnBeforeInitSale', '', false, false)]
    local procedure OnBeforeInitSale(SaleHeader: Record "NPR POS Sale"; FrontEnd: Codeunit "NPR POS Front End Management")
    var
        POSUnit: Record "NPR POS Unit";
        POSSession: Codeunit "NPR POS Session";
        POSSetup: Codeunit "NPR POS Setup";
    begin
        FrontEnd.GetSession(POSSession);
        POSSession.GetSetup(POSSetup);
        POSSetup.GetPOSUnit(POSUnit);
        CheckSaleRequirements(POSUnit);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Session", 'OnBeforeResumeTransaction', '', false, false)]
    local procedure OnBeforeResumeTransaction(POSUnit: Record "NPR POS Unit")
    begin
        CheckSaleRequirements(POSUnit);
    end;

    internal procedure CheckSaleRequirements(POSUnit: Record "NPR POS Unit")
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSFiscalPermCheck: Codeunit "NPR POS Fiscal Perm. Check";
    begin
        if not POSAuditProfile.Get(POSUnit."POS Audit Profile") then
            exit;
        if POSAuditProfile."Audit Handler" = '' then
            exit;

        OnAddSaleRequiredPermissions(POSAuditProfile."Audit Handler", POSFiscalPermCheck);
        POSFiscalPermCheck.CheckAuditLogRequirement(POSUnit."No.", POSAuditProfile);
        POSFiscalPermCheck.CheckRequirements(POSUnit."No.");
    end;

    internal procedure RequireAuditLog()
    begin
        _AuditLogRequired := true;
    end;

    internal procedure CheckAuditLogCanBeTurnedOff(POSAuditProfile: Record "NPR POS Audit Profile")
    var
        POSFiscalPermCheck: Codeunit "NPR POS Fiscal Perm. Check";
        CannotTurnOffErr: Label 'You cannot turn off %1 on %2 %3 because %4 %5 needs it to fiscalize sales.', Comment = '%1 = Audit Log Enabled field caption, %2 = POS Audit Profile table caption, %3 = POS Audit Profile code, %4 = Audit Handler field caption, %5 = Audit Handler';
    begin
        if POSAuditProfile."Audit Log Enabled" then
            exit;
        if POSAuditProfile."Audit Handler" = '' then
            exit;

        OnAddSaleRequiredPermissions(POSAuditProfile."Audit Handler", POSFiscalPermCheck);
        if not POSFiscalPermCheck.IsAuditLogRequired() then
            exit;

        Error(CannotTurnOffErr, POSAuditProfile.FieldCaption("Audit Log Enabled"), POSAuditProfile.TableCaption(), POSAuditProfile.Code, POSAuditProfile.FieldCaption("Audit Handler"), POSAuditProfile."Audit Handler");
    end;

    internal procedure IsAuditLogRequired(): Boolean
    begin
        exit(_AuditLogRequired);
    end;

    internal procedure CheckAuditLogRequirement(POSUnitNo: Code[10]; POSAuditProfile: Record "NPR POS Audit Profile")
    var
        AuditLogRequiredErr: Label 'You cannot start a sale on POS unit %1 because %2 %3 has %4 %5, which requires %6 to be turned on.', Comment = '%1 = POS Unit No., %2 = POS Audit Profile table caption, %3 = POS Audit Profile code, %4 = Audit Handler field caption, %5 = Audit Handler, %6 = Audit Log Enabled field caption';
    begin
        if not _AuditLogRequired then
            exit;
        if POSAuditProfile."Audit Log Enabled" then
            exit;

        Error(AuditLogRequiredErr, POSUnitNo, POSAuditProfile.TableCaption(), POSAuditProfile.Code, POSAuditProfile.FieldCaption("Audit Handler"), POSAuditProfile."Audit Handler", POSAuditProfile.FieldCaption("Audit Log Enabled"));
    end;

    internal procedure AddRead(TableNo: Integer)
    begin
        if not _Requirements.ContainsKey(TableNo) then
            _Requirements.Add(TableNo, false);
    end;

    internal procedure AddWrite(TableNo: Integer)
    begin
        if _Requirements.ContainsKey(TableNo) then
            _Requirements.Set(TableNo, true)
        else
            _Requirements.Add(TableNo, true);
    end;

    internal procedure CheckRequirements(POSUnitNo: Code[10])
    var
        TypeHelper: Codeunit "Type Helper";
        RecRef: RecordRef;
        MissingPermissions: TextBuilder;
        TableNo: Integer;
        MissingPermissionsErr: Label 'You cannot start a sale on POS unit %1 because your user is missing permissions that the fiscalization needs to complete the sale. Ask your administrator to grant:%2', Comment = '%1 = POS Unit No., %2 = List of missing permissions, one per line';
        MissingReadLbl: Label 'Read permission on %1', Comment = '%1 = Table caption';
        MissingWriteLbl: Label 'Read, Insert, Modify and Delete permissions on %1', Comment = '%1 = Table caption';
    begin
        foreach TableNo in _Requirements.Keys() do begin
            RecRef.Open(TableNo);
            if _Requirements.Get(TableNo) then begin
                if not (RecRef.ReadPermission() and RecRef.WritePermission()) then
                    MissingPermissions.Append(TypeHelper.LFSeparator() + StrSubstNo(MissingWriteLbl, RecRef.Caption()));
            end else
                if not RecRef.ReadPermission() then
                    MissingPermissions.Append(TypeHelper.LFSeparator() + StrSubstNo(MissingReadLbl, RecRef.Caption()));
            RecRef.Close();
        end;

        if MissingPermissions.Length() > 0 then
            Error(MissingPermissionsErr, POSUnitNo, MissingPermissions.ToText());
    end;

    [InternalEvent(false)]
    local procedure OnAddSaleRequiredPermissions(AuditHandler: Code[20]; var POSFiscalPermCheck: Codeunit "NPR POS Fiscal Perm. Check")
    begin
    end;
}
