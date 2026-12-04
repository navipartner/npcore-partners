// [FEATURE] [Ticketing] [Upgrade] [Reservation Expiry]
codeunit 85671 "NPR TM ExpiryJobUpgradeTest"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        ExpiryJobCategoryTok: Label 'TM-EXPIRY', Locked = true;
        UpgradeStepTok: Label 'EnsureReservationExpiryJob', Locked = true;
        HoldFlagsLbl: Label '%1 | %2', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenOldSwitchOffAndNoExpiryJob_WhenUpgradeRuns_ThenOneExpiryJobIsCreated()
    var
        JobQueueEntry: Record "Job Queue Entry";
        UPGTicket: Codeunit "NPR UPGTicket";
        OneMinute: Duration;
    begin
        // [SCENARIO] The upgrade creates the one expiry job entry, not manually held, in a company whose Ticket Setup has the old switch off and no expiry job.
        // [GIVEN] S5.a: Ticket Setup with the old switch off and no expiry job entry
        PrepareCompany(false);

        // [WHEN] The per-company upgrade step runs
        UPGTicket.EnsureReservationExpiryJob();

        // [THEN] Exactly one expiry job entry exists with the standard definition and no manual hold
        _Assert.AreEqual(1, CountExpiryJobEntries(), 'S5.a: expiry job entries');
        FindExpiryJobEntry(JobQueueEntry);
        _Assert.AreEqual(ExpiryJobCategoryTok, JobQueueEntry."Job Queue Category Code", 'S5.a: job queue category of the expiry job');
        _Assert.AreEqual(1, JobQueueEntry."No. of Minutes between Runs", 'S5.a: minutes between runs of the expiry job');
        _Assert.AreEqual(000100T, JobQueueEntry."Starting Time", 'S5.a: starting time of the expiry job');
        _Assert.AreEqual(235800T, JobQueueEntry."Ending Time", 'S5.a: ending time of the expiry job');
        OneMinute := 60 * 1000;
        _Assert.AreEqual(OneMinute, JobQueueEntry."Job Timeout", 'S5.a: job timeout of the expiry job');
        _Assert.IsTrue(JobQueueEntry."NPR NP Protected Job", 'S5.a: the expiry job is protected');
        _Assert.IsFalse(JobQueueEntry."NPR Manually Set On Hold", 'S5.a: NPR Manually Set On Hold of the expiry job');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenManuallyHeldExpiryJob_WhenUpgradeRuns_ThenManualHoldIsCleared()
    var
        JobQueueEntry: Record "Job Queue Entry";
        UPGTicket: Codeunit "NPR UPGTicket";
    begin
        // [SCENARIO] The upgrade clears the manual hold of the one expiry job entry in a company whose Ticket Setup has the old switch on.
        // [GIVEN] S5.b: Ticket Setup with the old switch on and 1 expiry job entry On Hold with NPR Manually Set On Hold true
        PrepareCompany(true);
        InsertExpiryJobEntry(JobQueueEntry.Status::"On Hold", true, JobQueueEntry);

        // [WHEN] The per-company upgrade step runs
        UPGTicket.EnsureReservationExpiryJob();

        // [THEN] Exactly one expiry job entry exists and it is not manually held
        _Assert.AreEqual(1, CountExpiryJobEntries(), 'S5.b: expiry job entries');
        JobQueueEntry.Get(JobQueueEntry.ID);
        _Assert.IsFalse(JobQueueEntry."NPR Manually Set On Hold", 'S5.b: NPR Manually Set On Hold of the expiry job');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenReadyExpiryJob_WhenUpgradeRuns_ThenNoSecondExpiryJobIsCreated()
    var
        JobQueueEntry: Record "Job Queue Entry";
        UPGTicket: Codeunit "NPR UPGTicket";
    begin
        // [SCENARIO] The upgrade leaves the one Ready expiry job entry alone and adds no second entry.
        // [GIVEN] S5.c: Ticket Setup and 1 expiry job entry, Ready, with NPR Manually Set On Hold false
        PrepareCompany(false);
        InsertExpiryJobEntry(JobQueueEntry.Status::Ready, false, JobQueueEntry);

        // [WHEN] The per-company upgrade step runs
        UPGTicket.EnsureReservationExpiryJob();

        // [THEN] Exactly one expiry job entry exists and it is not manually held
        _Assert.AreEqual(1, CountExpiryJobEntries(), 'S5.c: expiry job entries');
        JobQueueEntry.Get(JobQueueEntry.ID);
        _Assert.IsFalse(JobQueueEntry."NPR Manually Set On Hold", 'S5.c: NPR Manually Set On Hold of the expiry job');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenNoTicketSetup_WhenUpgradeRuns_ThenNoExpiryJobIsCreated()
    var
        TicketSetup: Record "NPR TM Ticket Setup";
        UPGTicket: Codeunit "NPR UPGTicket";
    begin
        // [SCENARIO] The upgrade creates no expiry job entry in a company without Ticket Setup.
        // [GIVEN] S5.d: no Ticket Setup row and no expiry job entry
        PrepareCompany(false);
        TicketSetup.Get();
        TicketSetup.Delete();

        // [WHEN] The per-company upgrade step runs
        UPGTicket.EnsureReservationExpiryJob();

        // [THEN] No expiry job entry exists
        _Assert.AreEqual(0, CountExpiryJobEntries(), 'S5.d: expiry job entries');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GivenUpgradeRanAndJobHeldByHand_WhenUpgradeRunsAgain_ThenManualHoldStays()
    var
        JobQueueEntry: Record "Job Queue Entry";
        UPGTicket: Codeunit "NPR UPGTicket";
        HeldAfterFirstRun: Boolean;
    begin
        // [SCENARIO] A later upgrade run keeps a manual hold that a user set after the first run cleared it.
        // [GIVEN] S5.e: the S5.b company before its upgrade: Ticket Setup with the old switch on and 1 expiry job entry On Hold with NPR Manually Set On Hold true
        PrepareCompany(true);
        InsertExpiryJobEntry(JobQueueEntry.Status::"On Hold", true, JobQueueEntry);

        // [WHEN] The per-company upgrade step runs, a user then sets the expiry job entry On Hold by hand, and the step runs again, as in a later release
        UPGTicket.EnsureReservationExpiryJob();
        JobQueueEntry.Get(JobQueueEntry.ID);
        HeldAfterFirstRun := JobQueueEntry."NPR Manually Set On Hold";
        JobQueueEntry.Status := JobQueueEntry.Status::"On Hold";
        JobQueueEntry."NPR Manually Set On Hold" := true;
        JobQueueEntry.Modify();
        UPGTicket.EnsureReservationExpiryJob();

        // [THEN] The first run cleared the manual hold and the second run keeps the hold the user set
        JobQueueEntry.Get(JobQueueEntry.ID);
        _Assert.AreEqual(
            StrSubstNo(HoldFlagsLbl, false, true),
            StrSubstNo(HoldFlagsLbl, HeldAfterFirstRun, JobQueueEntry."NPR Manually Set On Hold"),
            'S5.e: NPR Manually Set On Hold after the first run | after the second run');
    end;

    // Plain Modify of the switch: its OnValidate asks a Confirm when the switch turns on.
    local procedure PrepareCompany(OldSwitch: Boolean)
    var
        TicketSetup: Record "NPR TM Ticket Setup";
    begin
        if (not TicketSetup.Get()) then begin
            TicketSetup.Init();
            TicketSetup.Insert();
        end;
        TicketSetup.ExpireReservationWithJobQueue := OldSwitch;
        TicketSetup.Modify();

        RemoveEnsureExpiryJobTag();
        DeleteExpiryJobEntries();
    end;

    local procedure RemoveEnsureExpiryJobTag()
    var
        UpgradeTagDefinitions: Codeunit "NPR Upgrade Tag Definitions";
        UpgradeTags: RecordRef;
        Tag: Text[250];
    begin
        Tag := UpgradeTagDefinitions.GetUpgradeTag(Codeunit::"NPR UPGTicket", UpgradeStepTok);

        // Table 9999 "Upgrade Tags" is internal to the System Application: field 1 is Tag, field 3 is Company
        UpgradeTags.Open(9999);
        UpgradeTags.Field(1).SetRange(Tag);
        UpgradeTags.Field(3).SetRange(CompanyName());
        if (not UpgradeTags.IsEmpty()) then
            UpgradeTags.DeleteAll();
        UpgradeTags.Close();
    end;

    local procedure SetExpiryJobFilter(var JobQueueEntry: Record "Job Queue Entry")
    begin
        JobQueueEntry.SetRange("Object Type to Run", JobQueueEntry."Object Type to Run"::Codeunit);
        JobQueueEntry.SetRange("Object ID to Run", Codeunit::"NPR TMReservationExpirationJob");
    end;

    local procedure DeleteExpiryJobEntries()
    var
        JobQueueEntry: Record "Job Queue Entry";
    begin
        SetExpiryJobFilter(JobQueueEntry);
        if (not JobQueueEntry.IsEmpty()) then
            JobQueueEntry.DeleteAll();
    end;

    local procedure CountExpiryJobEntries(): Integer
    var
        JobQueueEntry: Record "Job Queue Entry";
    begin
        SetExpiryJobFilter(JobQueueEntry);
        exit(JobQueueEntry.Count());
    end;

    local procedure FindExpiryJobEntry(var JobQueueEntry: Record "Job Queue Entry")
    begin
        SetExpiryJobFilter(JobQueueEntry);
        JobQueueEntry.FindFirst();
    end;

    // An expiry job entry written directly, with Status and the manual hold flag set by plain assignment (SetStatus would clear the flag).
    local procedure InsertExpiryJobEntry(EntryStatus: Option; ManuallyOnHold: Boolean; var JobQueueEntry: Record "Job Queue Entry")
    begin
        Clear(JobQueueEntry);
        JobQueueEntry.ID := CreateGuid();
        JobQueueEntry."Object Type to Run" := JobQueueEntry."Object Type to Run"::Codeunit;
        JobQueueEntry."Object ID to Run" := Codeunit::"NPR TMReservationExpirationJob";
        JobQueueEntry."Job Queue Category Code" := ExpiryJobCategoryTok;
        JobQueueEntry."Recurring Job" := true;
        JobQueueEntry."No. of Minutes between Runs" := 1;
        JobQueueEntry.Status := EntryStatus;
        JobQueueEntry."NPR Manually Set On Hold" := ManuallyOnHold;
        JobQueueEntry.Insert(false);
    end;
}
