codeunit 85684 "NPR SE CC Setup Check Tests"
{
    // [FEATURE] SE CleanCash POS login setup check: each registreringsenhet closes its own day, because the X and Z report grand totals are kept per POS unit (COM-1975)
    Subtype = Test;

    var
        _POSUnit: Record "NPR POS Unit";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";
        _Initialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LoginIsBlockedForAMasterSlaveEndOfDayProfile()
    var
        POSEndOfDayProfile: Record "NPR POS End of Day Profile";
    begin
        // [SCENARIO] A slave unit never gets its own Z report and the master's Z report includes the slaves' sales, so the grand totals cannot be kept per unit
        // [GIVEN] A CleanCash POS unit with a MASTER_SLAVE end of day profile
        Initialize();
        SetupUnit(true, POSEndOfDayProfile."End of Day Type"::MASTER_SLAVE);

        // [WHEN] The POS is started on the unit
        StartPOS();

        // [THEN] The POS refuses to start on the end of day type
        _Assert.IsTrue(_POSSession.GetErrorOnInitialize(), 'The POS must not start for a CleanCash unit with a MASTER_SLAVE end of day profile');
        _Assert.ExpectedTestFieldError(POSEndOfDayProfile.FieldCaption("End of Day Type"), Format(POSEndOfDayProfile."End of Day Type"::INDIVIDUAL));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LoginIsAllowedForAnIndividualEndOfDayProfile()
    var
        POSEndOfDayProfile: Record "NPR POS End of Day Profile";
    begin
        // [SCENARIO] A unit that closes its own day passes the end of day check
        // [GIVEN] A CleanCash POS unit with an INDIVIDUAL end of day profile
        Initialize();
        SetupUnit(true, POSEndOfDayProfile."End of Day Type"::INDIVIDUAL);

        // [WHEN] The POS is started on the unit
        StartPOS();

        // [THEN] The POS starts
        _Assert.IsFalse(_POSSession.GetErrorOnInitialize(), StrSubstNo('The POS must start for a CleanCash unit with an INDIVIDUAL end of day profile. Error: %1', GetLastErrorText()));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LoginIsNotCheckedForAUnitWithoutCleanCash()
    var
        POSEndOfDayProfile: Record "NPR POS End of Day Profile";
    begin
        // [SCENARIO] Units outside CleanCash keep using MASTER_SLAVE end of day
        // [GIVEN] A POS unit with a MASTER_SLAVE end of day profile and an audit profile without the CleanCash handler
        Initialize();
        SetupUnit(false, POSEndOfDayProfile."End of Day Type"::MASTER_SLAVE);

        // [WHEN] The POS is started on the unit
        StartPOS();

        // [THEN] The POS starts
        _Assert.IsFalse(_POSSession.GetErrorOnInitialize(), StrSubstNo('The POS must start for a unit without CleanCash. Error: %1', GetLastErrorText()));
    end;

    local procedure Initialize()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        _POSSession.ClearAll();
        Clear(_POSSession);
        ClearLastError();

        if _Initialized then
            exit;

        NPRLibraryPOSMasterData.CreatePOSSetup(POSSetup);
        NPRLibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        NPRLibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        NPRLibraryPOSMasterData.CreatePOSUnit(_POSUnit, POSStore.Code, POSPostingProfile.Code);
        _Initialized := true;
        Commit();
    end;

    local procedure SetupUnit(CleanCash: Boolean; EndOfDayType: Option)
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSEndOfDayProfile: Record "NPR POS End of Day Profile";
        CleanCashXCCSP: Codeunit "NPR CleanCash XCCSP Protocol";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        NPRLibraryPOSMasterData.CreatePOSAuditProfile(POSAuditProfile);
        if CleanCash then
            POSAuditProfile."Audit Handler" := CopyStr(UpperCase(CleanCashXCCSP.HandlerCode()), 1, MaxStrLen(POSAuditProfile."Audit Handler"));
        POSAuditProfile.Modify();

        POSEndOfDayProfile.Init();
        POSEndOfDayProfile.Code := CopyStr(DelChr(Format(CreateGuid()), '=', '{}-'), 1, MaxStrLen(POSEndOfDayProfile.Code));
        POSEndOfDayProfile."End of Day Type" := EndOfDayType;
        POSEndOfDayProfile.Insert();

        _POSUnit.Get(_POSUnit."No.");
        _POSUnit."POS Audit Profile" := POSAuditProfile.Code;
        _POSUnit."POS End of Day Profile" := POSEndOfDayProfile.Code;
        _POSUnit.Modify();
        Commit();
    end;

    local procedure StartPOS()
    var
        UserSetup: Record "User Setup";
        POSBackgroundTaskAPI: Codeunit "NPR POS Background Task API";
        POSBackgroundTaskManager: Codeunit "NPR POS Backgr. Task Manager";
    begin
        // Same steps as the POS page (NPR POS (Dragonglass)), which shows GetLastErrorText right after the session constructor when the setup check fails
        if not UserSetup.Get(UserId) then begin
            UserSetup."User ID" := CopyStr(UserId, 1, MaxStrLen(UserSetup."User ID"));
            UserSetup.Insert();
        end;
        UserSetup."NPR POS Unit No." := _POSUnit."No.";
        UserSetup.Modify();

        POSBackgroundTaskAPI.Initialize(POSBackgroundTaskManager);
        _POSSession.Constructor(POSBackgroundTaskAPI);
    end;
}
