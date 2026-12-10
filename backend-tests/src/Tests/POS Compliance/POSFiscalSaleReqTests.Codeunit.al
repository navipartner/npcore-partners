codeunit 85709 "NPR POS Fiscal Sale Req. Tests"
{
    SubType = Test;

    var
        _POSUnit: Record "NPR POS Unit";
        _Assert: Codeunit Assert;
        _Initialized: Boolean;
        AuditLogRequiredErr: Label 'You cannot start a sale on POS unit %1 because %2 %3 has %4 %5, which requires %6 to be turned on.', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandlersThatSignThroughAuditLogBlockSaleStartWhenAuditLogDisabled()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        AuditHandler: Code[20];
        SaleStartedErr: Label 'A sale could start with %1 %2 and %3 turned off.', Locked = true;
    begin
        // [SCENARIO] Every audit handler that creates its fiscal record or signature while the POS audit log is inserted refuses to start a sale when Audit Log Enabled is turned off, because the insert is skipped and the sale would end unfiscalized or fail after payment.
        Initialize();

        foreach AuditHandler in HandlersThatNeedAuditLog() do begin
            // [GIVEN] An audit profile with the handler and Audit Log Enabled turned off
            SetAuditProfile(POSAuditProfile, AuditHandler, false);

            // [WHEN] Checking whether a sale can start
            ClearLastError();
            if TryCheckSaleRequirements() then
                Error(SaleStartedErr, POSAuditProfile.FieldCaption("Audit Handler"), AuditHandler, POSAuditProfile.FieldCaption("Audit Log Enabled"));

            // [THEN] The sale is refused with an error that names the profile, the handler and the field
            _Assert.ExpectedError(StrSubstNo(AuditLogRequiredErr, _POSUnit."No.", POSAuditProfile.TableCaption(), POSAuditProfile.Code, POSAuditProfile.FieldCaption("Audit Handler"), AuditHandler, POSAuditProfile.FieldCaption("Audit Log Enabled")));
        end;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandlersThatSignThroughAuditLogAllowSaleStartWhenAuditLogEnabled()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        AuditHandler: Code[20];
        SaleRefusedErr: Label 'A sale could not start with %1 %2: %3', Locked = true;
    begin
        // [SCENARIO] The same handlers still start a sale when Audit Log Enabled is turned on.
        Initialize();

        foreach AuditHandler in HandlersThatNeedAuditLog() do begin
            // [GIVEN] An audit profile with the handler and Audit Log Enabled turned on
            SetAuditProfile(POSAuditProfile, AuditHandler, true);

            // [WHEN] Checking whether a sale can start
            // [THEN] No error is raised
            if not TryCheckSaleRequirements() then
                Error(SaleRefusedErr, POSAuditProfile.FieldCaption("Audit Handler"), AuditHandler, GetLastErrorText());
        end;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandlersThatDoNotUseAuditLogAllowSaleStartWhenAuditLogDisabled()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        AuditHandler: Code[20];
        SaleRefusedErr: Label 'A sale could not start with %1 ''%2'' and %3 turned off: %4', Locked = true;
    begin
        // [SCENARIO] Handlers that never rely on the POS audit log insert, and profiles without a handler, keep starting sales with Audit Log Enabled turned off.
        Initialize();

        foreach AuditHandler in HandlersThatDoNotNeedAuditLog() do begin
            // [GIVEN] An audit profile with the handler and Audit Log Enabled turned off
            SetAuditProfile(POSAuditProfile, AuditHandler, false);

            // [WHEN] Checking whether a sale can start
            // [THEN] No error is raised
            if not TryCheckSaleRequirements() then
                Error(SaleRefusedErr, POSAuditProfile.FieldCaption("Audit Handler"), AuditHandler, POSAuditProfile.FieldCaption("Audit Log Enabled"), GetLastErrorText());
        end;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandlersThatSignThroughAuditLogRefuseTurningAuditLogOff()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        AuditHandler: Code[20];
        TurnedOffErr: Label 'Audit Log Enabled could be turned off with %1 %2.', Locked = true;
        CannotTurnOffErr: Label 'You cannot turn off %1 on %2 %3 because %4 %5 needs it to fiscalize sales.', Locked = true;
    begin
        // [SCENARIO] Audit Log Enabled cannot be turned off on a profile whose handler creates its fiscal record or signature while the POS audit log is inserted, so a sale that is already open cannot end unfiscalized.
        Initialize();

        foreach AuditHandler in HandlersThatNeedAuditLog() do begin
            // [GIVEN] An audit profile with the handler and Audit Log Enabled turned on
            SetAuditProfile(POSAuditProfile, AuditHandler, true);

            // [WHEN] Turning Audit Log Enabled off
            ClearLastError();
            if TryTurnOffAuditLog(POSAuditProfile) then
                Error(TurnedOffErr, POSAuditProfile.FieldCaption("Audit Handler"), AuditHandler);

            // [THEN] The change is refused with an error that names the field, the profile and the handler
            _Assert.ExpectedError(StrSubstNo(CannotTurnOffErr, POSAuditProfile.FieldCaption("Audit Log Enabled"), POSAuditProfile.TableCaption(), POSAuditProfile.Code, POSAuditProfile.FieldCaption("Audit Handler"), AuditHandler));
        end;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HandlersThatDoNotUseAuditLogAllowTurningAuditLogOff()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        AuditHandler: Code[20];
        RefusedErr: Label 'Audit Log Enabled could not be turned off with %1 ''%2'': %3', Locked = true;
    begin
        // [SCENARIO] Handlers that never rely on the POS audit log insert, and profiles without a handler, still let Audit Log Enabled be turned off.
        Initialize();

        foreach AuditHandler in HandlersThatDoNotNeedAuditLog() do begin
            // [GIVEN] An audit profile with the handler and Audit Log Enabled turned on
            SetAuditProfile(POSAuditProfile, AuditHandler, true);

            // [WHEN] Turning Audit Log Enabled off
            // [THEN] No error is raised
            if not TryTurnOffAuditLog(POSAuditProfile) then
                Error(RefusedErr, POSAuditProfile.FieldCaption("Audit Handler"), AuditHandler, GetLastErrorText());
        end;
    end;

    local procedure HandlersThatNeedAuditLog() AuditHandlers: List of [Code[20]]
    var
        ATAuditMgt: Codeunit "NPR AT Audit Mgt.";
        BEAuditMgt: Codeunit "NPR BE Audit Mgt.";
        BGSISAuditMgt: Codeunit "NPR BG SIS Audit Mgt.";
        CROAuditMgt: Codeunit "NPR CRO Audit Mgt.";
        DEAuditMgt: Codeunit "NPR DE Audit Mgt.";
        DKAuditMgt: Codeunit "NPR DK Audit Mgt.";
        ESAuditMgt: Codeunit "NPR ES Audit Mgt.";
        FRAuditMgt: Codeunit "NPR FR Audit Mgt.";
        HULAuditMgt: Codeunit "NPR HU L Audit Mgt.";
        ITAuditMgt: Codeunit "NPR IT Audit Mgt.";
        NOAuditMgt: Codeunit "NPR NO Audit Mgt.";
        RSAuditMgt: Codeunit "NPR RS Audit Mgt.";
        SIAuditMgt: Codeunit "NPR SI Audit Mgt.";
    begin
        AuditHandlers.Add(CopyStr(ATAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(BEAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(BGSISAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(CROAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(DEAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(DKAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(ESAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(FRAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(HULAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(ITAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(NOAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(RSAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(SIAuditMgt.HandlerCode(), 1, 20));
    end;

    local procedure HandlersThatDoNotNeedAuditLog() AuditHandlers: List of [Code[20]]
    var
        CleanCashXCCSPProtocol: Codeunit "NPR CleanCash XCCSP Protocol";
        HUMSAuditMgt: Codeunit "NPR HU MS Audit Mgt.";
        KSAAuditMgt: Codeunit "NPR KSA Audit Mgt.";
        PLDigmatixAuditMgt: Codeunit "NPR PL Digmatix Audit Mgt.";
        ROAuditMgt: Codeunit "NPR RO Audit Mgt.";
    begin
        AuditHandlers.Add('');
        AuditHandlers.Add(CopyStr(CleanCashXCCSPProtocol.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(HUMSAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(KSAAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(PLDigmatixAuditMgt.HandlerCode(), 1, 20));
        AuditHandlers.Add(CopyStr(ROAuditMgt.HandlerCode(), 1, 20));
    end;

    local procedure SetAuditProfile(var POSAuditProfile: Record "NPR POS Audit Profile"; AuditHandler: Code[20]; AuditLogEnabled: Boolean)
    var
        LibraryUtility: Codeunit "Library - Utility";
    begin
        POSAuditProfile.Init();
        POSAuditProfile.Code := LibraryUtility.GenerateRandomCode20(POSAuditProfile.FieldNo(Code), Database::"NPR POS Audit Profile");
        POSAuditProfile."Audit Handler" := AuditHandler;
        POSAuditProfile."Audit Log Enabled" := AuditLogEnabled;
        POSAuditProfile.Insert();

        _POSUnit."POS Audit Profile" := POSAuditProfile.Code;
    end;

    [TryFunction]
    local procedure TryCheckSaleRequirements()
    var
        POSFiscalPermCheck: Codeunit "NPR POS Fiscal Perm. Check";
    begin
        POSFiscalPermCheck.CheckSaleRequirements(_POSUnit);
    end;

    [TryFunction]
    local procedure TryTurnOffAuditLog(var POSAuditProfile: Record "NPR POS Audit Profile")
    begin
        POSAuditProfile.Validate("Audit Log Enabled", false);
    end;

    local procedure Initialize()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        if _Initialized then
            exit;

        LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        LibraryPOSMasterData.CreatePOSUnit(_POSUnit, POSStore.Code, POSPostingProfile.Code);

        _Initialized := true;
        Commit();
    end;
}
