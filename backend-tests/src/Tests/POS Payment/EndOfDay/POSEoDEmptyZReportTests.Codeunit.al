codeunit 85683 "NPR POS EoD Empty Z Rep. Tests"
{
    Subtype = Test;

    var
        _Initialized: Boolean;
        _Item: Record Item;
        _POSStore: Record "NPR POS Store";
        _Assert: Codeunit Assert;
        _LibraryFeatureFlags: Codeunit "NPR Library - Feature Flags";
        _POSSession: Codeunit "NPR POS Session";
        _EodWorkshiftMode: Option XREPORT,ZREPORT,CLOSEWORKSHIFT;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptyZReportKeepsZeroTotalSale()
    var
        POSUnit: Record "NPR POS Unit";
        SaleEntry: Record "NPR POS Entry";
        BalancingEntry: Record "NPR POS Entry";
        WorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint";
        CheckpointEntryNo: Integer;
        BalancingEntryNo: Integer;
        PreviousFlagValue: Boolean;
        SaleDescription: Text;
    begin
        // [SCENARIO] COM-1977: a Z report with nothing to count must not turn the last completed sale into the balancing entry
        // [GIVEN] A POS unit whose last POS entry is a zero-total sale without any payment
        Initialize();
        PreviousFlagValue := _LibraryFeatureFlags.EnableFeatureFlag(EmptyZReportFlagName());
        CreatePOSUnit(POSUnit);
        DoZeroTotalSale(POSUnit, SaleEntry);
        SaleDescription := SaleEntry.Description;

        // [GIVEN] A Z report checkpoint without any payment bin checkpoint
        CheckpointEntryNo := CreateZReportCheckpointWithoutBinCheckpoints(POSUnit);

        // [WHEN] The balancing entry is created
        BalancingEntryNo := CreateBalancingEntry(POSUnit, CheckpointEntryNo);

        // [THEN] The sale keeps its entry type and description
        SaleEntry.Find();
        _Assert.AreEqual(SaleEntry."Entry Type"::"Direct Sale", SaleEntry."Entry Type", 'The completed sale must keep its entry type.');
        _Assert.AreEqual(SaleDescription, SaleEntry.Description, 'The completed sale must keep its description.');

        // [THEN] A separate system entry after the sale becomes the balancing entry of the Z report
        _Assert.IsTrue(BalancingEntryNo > SaleEntry."Entry No.", 'The Z report needs its own entry after the sale.');
        BalancingEntry.Get(BalancingEntryNo);
        _Assert.AreEqual(BalancingEntry."Entry Type"::Balancing, BalancingEntry."Entry Type", 'Wrong entry type on the balancing entry.');
        _Assert.IsTrue(BalancingEntry."System Entry", 'The empty Z report entry must stay a hidden system entry, as on master.');
        _Assert.AreEqual(POSUnit."No.", BalancingEntry."POS Unit No.", 'Wrong POS unit on the balancing entry.');

        WorkshiftCheckpoint.Get(CheckpointEntryNo);
        _Assert.AreEqual(BalancingEntryNo, WorkshiftCheckpoint."POS Entry No.", 'The checkpoint must point at the balancing entry.');
        _Assert.IsFalse(WorkshiftCheckpoint.Open, 'The Z report checkpoint must be closed.');

        _LibraryFeatureFlags.SetFeatureFlag(EmptyZReportFlagName(), PreviousFlagValue);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptyZReportReusesBalancingBeginMarker()
    var
        POSUnit: Record "NPR POS Unit";
        SaleEntry: Record "NPR POS Entry";
        MarkerEntry: Record "NPR POS Entry";
        POSEntry: Record "NPR POS Entry";
        POSCreateEntry: Codeunit "NPR POS Create Entry";
        CheckpointEntryNo: Integer;
        MarkerEntryNo: Integer;
        BalancingEntryNo: Integer;
        PreviousFlagValue: Boolean;
    begin
        // [SCENARIO] COM-1977: when the last entry is the V3 balancing-begin system entry, that entry still becomes the balancing entry
        // [GIVEN] A POS unit with a zero-total sale followed by the balancing-begin marker that V3 inserts
        Initialize();
        PreviousFlagValue := _LibraryFeatureFlags.EnableFeatureFlag(EmptyZReportFlagName());
        CreatePOSUnit(POSUnit);
        DoZeroTotalSale(POSUnit, SaleEntry);
        MarkerEntryNo := POSCreateEntry.InsertUnitCloseBeginEntry(POSUnit."No.", '');
        Commit();

        // [GIVEN] A Z report checkpoint without any payment bin checkpoint
        CheckpointEntryNo := CreateZReportCheckpointWithoutBinCheckpoints(POSUnit);

        // [WHEN] The balancing entry is created
        BalancingEntryNo := CreateBalancingEntry(POSUnit, CheckpointEntryNo);

        // [THEN] The marker becomes the balancing entry and no further entry is created
        _Assert.AreEqual(MarkerEntryNo, BalancingEntryNo, 'The balancing-begin marker should be the balancing entry.');
        MarkerEntry.Get(MarkerEntryNo);
        _Assert.AreEqual(MarkerEntry."Entry Type"::Balancing, MarkerEntry."Entry Type", 'Wrong entry type on the marker.');
        _Assert.IsTrue(MarkerEntry."System Entry", 'The reused marker must stay a hidden system entry, as on master.');
        POSEntry.SetRange("POS Unit No.", POSUnit."No.");
        POSEntry.FindLast();
        _Assert.AreEqual(MarkerEntryNo, POSEntry."Entry No.", 'No extra entry should be created after the marker.');

        // [THEN] The sale is untouched
        SaleEntry.Find();
        _Assert.AreEqual(SaleEntry."Entry Type"::"Direct Sale", SaleEntry."Entry Type", 'The completed sale must keep its entry type.');

        _LibraryFeatureFlags.SetFeatureFlag(EmptyZReportFlagName(), PreviousFlagValue);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptyZReportKeepsPreviousBalancingEntry()
    var
        POSUnit: Record "NPR POS Unit";
        SaleEntry: Record "NPR POS Entry";
        PreviousBalancingEntry: Record "NPR POS Entry";
        POSCreateEntry: Codeunit "NPR POS Create Entry";
        CheckpointEntryNo: Integer;
        BalancingEntryNo: Integer;
        PreviousFlagValue: Boolean;
        PreviousDescription: Text;
    begin
        // [SCENARIO] COM-1977: an empty Z report right after another Z report must not rewrite the earlier Z report's balancing entry
        // [GIVEN] A POS unit whose last POS entry is the balancing entry of an earlier Z report
        Initialize();
        PreviousFlagValue := _LibraryFeatureFlags.EnableFeatureFlag(EmptyZReportFlagName());
        CreatePOSUnit(POSUnit);
        DoZeroTotalSale(POSUnit, SaleEntry);
        PreviousBalancingEntry.Get(POSCreateEntry.InsertUnitCloseBeginEntry(POSUnit."No.", ''));
        PreviousBalancingEntry."Entry Type" := PreviousBalancingEntry."Entry Type"::Balancing;
        PreviousBalancingEntry.Description := 'Earlier Z report';
        PreviousBalancingEntry.Modify();
        PreviousDescription := PreviousBalancingEntry.Description;
        Commit();

        // [GIVEN] A Z report checkpoint without any payment bin checkpoint
        CheckpointEntryNo := CreateZReportCheckpointWithoutBinCheckpoints(POSUnit);

        // [WHEN] The balancing entry is created
        BalancingEntryNo := CreateBalancingEntry(POSUnit, CheckpointEntryNo);

        // [THEN] The new Z report gets its own entry and the earlier balancing entry is unchanged
        _Assert.IsTrue(BalancingEntryNo > PreviousBalancingEntry."Entry No.", 'The Z report needs its own entry.');
        PreviousBalancingEntry.Find();
        _Assert.AreEqual(PreviousDescription, PreviousBalancingEntry.Description, 'The earlier balancing entry must keep its description.');

        _LibraryFeatureFlags.SetFeatureFlag(EmptyZReportFlagName(), PreviousFlagValue);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptyZReportKeepsLoginEntry()
    var
        POSUnit: Record "NPR POS Unit";
        SaleEntry: Record "NPR POS Entry";
        LoginEntry: Record "NPR POS Entry";
        POSCreateEntry: Codeunit "NPR POS Create Entry";
        CheckpointEntryNo: Integer;
        BalancingEntryNo: Integer;
        PreviousFlagValue: Boolean;
        LoginDescription: Text;
    begin
        // [SCENARIO] COM-1977: an empty Z report must not rewrite a login entry, which has its own audit log entry
        // [GIVEN] A POS unit whose last POS entry is a login entry
        Initialize();
        PreviousFlagValue := _LibraryFeatureFlags.EnableFeatureFlag(EmptyZReportFlagName());
        CreatePOSUnit(POSUnit);
        DoZeroTotalSale(POSUnit, SaleEntry);
        LoginEntry.Get(POSCreateEntry.InsertUnitLoginEntry(POSUnit."No.", ''));
        LoginDescription := LoginEntry.Description;
        Commit();

        // [GIVEN] A Z report checkpoint without any payment bin checkpoint
        CheckpointEntryNo := CreateZReportCheckpointWithoutBinCheckpoints(POSUnit);

        // [WHEN] The balancing entry is created
        BalancingEntryNo := CreateBalancingEntry(POSUnit, CheckpointEntryNo);

        // [THEN] The Z report gets its own entry and the login entry is unchanged
        _Assert.IsTrue(BalancingEntryNo > LoginEntry."Entry No.", 'The Z report needs its own entry.');
        LoginEntry.Find();
        _Assert.AreEqual(LoginEntry."Entry Type"::Other, LoginEntry."Entry Type", 'The login entry must keep its entry type.');
        _Assert.AreEqual(LoginDescription, LoginEntry.Description, 'The login entry must keep its description.');

        _LibraryFeatureFlags.SetFeatureFlag(EmptyZReportFlagName(), PreviousFlagValue);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptyZReportFlagOffReusesLastEntry()
    var
        POSUnit: Record "NPR POS Unit";
        SaleEntry: Record "NPR POS Entry";
        WorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint";
        CheckpointEntryNo: Integer;
        BalancingEntryNo: Integer;
        PreviousFlagValue: Boolean;
    begin
        // [SCENARIO] COM-1977: with the feature flag turned off, an empty Z report keeps the old behaviour and reuses the last POS entry
        // [GIVEN] The feature flag is off
        Initialize();
        PreviousFlagValue := _LibraryFeatureFlags.EnableFeatureFlag(EmptyZReportFlagName());
        _LibraryFeatureFlags.SetFeatureFlag(EmptyZReportFlagName(), false);

        // [GIVEN] A POS unit whose last POS entry is a zero-total sale without any payment
        CreatePOSUnit(POSUnit);
        DoZeroTotalSale(POSUnit, SaleEntry);

        // [GIVEN] A Z report checkpoint without any payment bin checkpoint
        CheckpointEntryNo := CreateZReportCheckpointWithoutBinCheckpoints(POSUnit);

        // [WHEN] The balancing entry is created
        BalancingEntryNo := CreateBalancingEntry(POSUnit, CheckpointEntryNo);

        // [THEN] The last entry becomes the balancing entry, as before the fix
        _Assert.AreEqual(SaleEntry."Entry No.", BalancingEntryNo, 'With the flag off the last POS entry should be reused.');
        SaleEntry.Find();
        _Assert.AreEqual(SaleEntry."Entry Type"::Balancing, SaleEntry."Entry Type", 'With the flag off the last POS entry should become the balancing entry.');
        WorkshiftCheckpoint.Get(CheckpointEntryNo);
        _Assert.AreEqual(BalancingEntryNo, WorkshiftCheckpoint."POS Entry No.", 'The checkpoint must point at the balancing entry.');

        _LibraryFeatureFlags.SetFeatureFlag(EmptyZReportFlagName(), PreviousFlagValue);
    end;

    local procedure EmptyZReportFlagName(): Text[50]
    begin
        exit('emptyZReportOwnBalancingEntry');
    end;

    local procedure CreateZReportCheckpointWithoutBinCheckpoints(POSUnit: Record "NPR POS Unit") CheckpointEntryNo: Integer
    var
        BinCheckpoint: Record "NPR POS Payment Bin Checkp.";
        POSWorkshiftCheckpoint: Codeunit "NPR POS Workshift Checkpoint";
    begin
        POSUnit.Find();
        CheckpointEntryNo := POSWorkshiftCheckpoint.CreateCheckpointWorker(_EodWorkshiftMode::ZREPORT, POSUnit."No.", POSUnit.Status);
        BinCheckpoint.SetRange("Workshift Checkpoint Entry No.", CheckpointEntryNo);
        _Assert.RecordIsEmpty(BinCheckpoint);
    end;

    local procedure CreateBalancingEntry(POSUnit: Record "NPR POS Unit"; CheckpointEntryNo: Integer) BalancingEntryNo: Integer
    var
        POSWorkshiftCheckpoint: Codeunit "NPR POS Workshift Checkpoint";
    begin
        BalancingEntryNo := POSWorkshiftCheckpoint.CreateBalancingEntry(_EodWorkshiftMode::ZREPORT, POSUnit."No.", CheckpointEntryNo, 0);
        _Assert.AreNotEqual(0, BalancingEntryNo, 'The Z report should return a balancing entry.');
    end;

    local procedure DoZeroTotalSale(POSUnit: Record "NPR POS Unit"; var SaleEntry: Record "NPR POS Entry")
    var
        SalePOS: Record "NPR POS Sale";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
    begin
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
        NPRLibraryPOSMock.CreateItemLine(_POSSession, _Item."No.", 1);
        _Assert.IsTrue(NPRLibraryPOSMock.EndSale(_POSSession), 'The zero-total sale should end without payment.');

        SaleEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        SaleEntry.FindFirst();
        _Assert.AreEqual(SaleEntry."Entry Type"::"Direct Sale", SaleEntry."Entry Type", 'The sale should be a direct sale.');
        _Assert.AreEqual(0, SaleEntry."Amount Incl. Tax", 'The sale should have a zero total.');

        SaleEntry.Reset();
        SaleEntry.SetRange("POS Unit No.", POSUnit."No.");
        SaleEntry.FindLast();
        _Assert.AreEqual(SalePOS."Sales Ticket No.", SaleEntry."Document No.", 'The sale should be the last POS entry of the unit.');

        _POSSession.ClearAll();
        Clear(_POSSession);
        Commit();
    end;

    local procedure CreatePOSUnit(var POSUnit: Record "NPR POS Unit")
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSPostingProfile: Record "NPR POS Posting Profile";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        POSPostingProfile.Get(_POSStore."POS Posting Profile");
        NPRLibraryPOSMasterData.CreatePOSUnit(POSUnit, _POSStore.Code, POSPostingProfile.Code);
        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        POSAuditProfile."Sales Ticket No. Series" := CreateUniqueNoSeries();
        POSAuditProfile.Modify();
        Commit();
    end;

    local procedure CreateUniqueNoSeries(): Code[20]
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
        LibraryUtility: Codeunit "Library - Utility";
    begin
        NoSeries.Init();
        NoSeries.Code := LibraryUtility.GenerateGUID();
        NoSeries."Default Nos." := true;
        NoSeries.Insert();
        NoSeriesLine.Init();
        NoSeriesLine."Series Code" := NoSeries.Code;
        NoSeriesLine."Starting No." := CopyStr(NoSeries.Code + '000001', 1, MaxStrLen(NoSeriesLine."Starting No."));
        NoSeriesLine.Open := true;
        NoSeriesLine.Insert();
        exit(NoSeries.Code);
    end;

    local procedure Initialize()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSUnit: Record "NPR POS Unit";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        _POSSession.ClearAll();
        Clear(_POSSession);

        if not _Initialized then begin
            NPRLibraryPOSMasterData.CreatePOSSetup(POSSetup);
            NPRLibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
            NPRLibraryPOSMasterData.CreatePOSStore(_POSStore, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreatePOSUnit(POSUnit, _POSStore.Code, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item, POSUnit, _POSStore);
            _Item."Unit Price" := 0;
            _Item.Modify();
            _Initialized := true;
        end;

        Commit();
    end;
}
