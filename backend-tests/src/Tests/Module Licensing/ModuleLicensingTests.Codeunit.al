// Drives the internal parse/persist/invalidate/stats logic of "NPR License Mgt." with seeded data - no HTTP, no
// real User records (license users are seeded with direct field assignment + Insert(false) to bypass OnValidate).
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 85301 "NPR Module Licensing Tests"
{
    // [FEATURE] Module licensing: parsing portal pools, suspending and reactivating seats, usage and stats, and portal URLs (no HTTP)

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Initialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_MultiModule_BothPoolsMapped()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] A response with a pos and a kds pool yields two temp rows mapped to the right module/term.
        Initialize();
        Json := WrapValue(
            PoolJson('11111111-1111-1111-1111-111111111111', 'pos', 'months01', 5, 'active') + ',' +
            PoolJson('22222222-2222-2222-2222-222222222222', 'kds', 'months12', 2, 'active'));

        Assert.IsTrue(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse should succeed');
        Assert.AreEqual(2, TempPool.Count(), 'two pools expected');

        TempPool.SetRange(Module, TempPool.Module::POS);
        Assert.AreEqual(1, TempPool.Count(), 'one POS pool expected');
        TempPool.FindFirst();
        Assert.AreEqual(TempPool."License Term"::months01, TempPool."License Term", 'POS license term');

        TempPool.SetRange(Module, TempPool.Module::KDS);
        Assert.AreEqual(1, TempPool.Count(), 'one KDS pool expected');
        TempPool.FindFirst();
        Assert.AreEqual(TempPool."License Term"::months12, TempPool."License Term", 'KDS license term');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_ForwardTolerance_UnknownModuleAndTypeSkipped()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] An unknown module slug (wms) and an unrepresentable license term (months03) are skipped; the
        // valid pool still parses. Guards against rejecting the whole response and against the dropped POS-only filter.
        Initialize();
        Json := WrapValue(
            PoolJson('11111111-1111-1111-1111-111111111111', 'pos', 'months01', 5, 'active') + ',' +
            PoolJson('22222222-2222-2222-2222-222222222222', 'wms', 'months12', 9, 'active') + ',' +
            PoolJson('33333333-3333-3333-3333-333333333333', 'pos', 'months03', 9, 'active'));

        Assert.IsTrue(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse should succeed');
        Assert.AreEqual(1, TempPool.Count(), 'only the valid pos/months01 pool should remain');
        TempPool.FindFirst();
        Assert.AreEqual(TempPool.Module::POS, TempPool.Module, 'remaining pool module');
        Assert.AreEqual(TempPool."License Term"::months01, TempPool."License Term", 'remaining pool term');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_UnknownStatusKept_EmptyEnumRawTextStored()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] A non-key descriptive field (status) with an unknown value keeps the row: enum -> empty, raw
        // string preserved in Status (API).
        Initialize();
        Json := WrapValue(PoolJson('11111111-1111-1111-1111-111111111111', 'pos', 'months01', 5, 'frozen'));

        Assert.IsTrue(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse should succeed');
        Assert.AreEqual(1, TempPool.Count(), 'pool kept despite unknown status');
        TempPool.FindFirst();
        Assert.AreEqual(TempPool.Status::_, TempPool.Status, 'enum falls back to empty');
        Assert.AreEqual('frozen', TempPool."Status (API)", 'raw status preserved');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_NewSkuSlugs_MappedCaseInsensitive()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] The three new SKU slugs map to their enum values; slug casing from the portal does not matter.
        Initialize();
        Json := WrapValue(
            PoolJson('11111111-1111-1111-1111-111111111111', 'retail-without-pos', 'months12', 1, 'active') + ',' +
            PoolJson('22222222-2222-2222-2222-222222222222', 'Attraction-POS', 'months12', 2, 'active') + ',' +
            PoolJson('33333333-3333-3333-3333-333333333333', 'attraction-without-pos', 'months01', 3, 'active'));

        Assert.IsTrue(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse should succeed');
        Assert.AreEqual(3, TempPool.Count(), 'three pools expected');

        TempPool.SetRange(Module, TempPool.Module::RetailWithoutPOS);
        Assert.AreEqual(1, TempPool.Count(), 'retail-without-pos mapped');
        TempPool.SetRange(Module, TempPool.Module::AttractionPOS);
        Assert.AreEqual(1, TempPool.Count(), 'attraction-pos mapped case-insensitively');
        TempPool.SetRange(Module, TempPool.Module::AttractionWithoutPOS);
        Assert.AreEqual(1, TempPool.Count(), 'attraction-without-pos mapped');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_ExternalAccountantSlug_Mapped()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] The portal slug external-accountant maps to the External Accountant SKU (CORE-2722).
        Initialize();
        Json := WrapValue(PoolJson('11111111-1111-1111-1111-111111111111', 'external-accountant', 'months12', 3, 'active'));

        Assert.IsTrue(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse should succeed');
        Assert.AreEqual(1, TempPool.Count(), 'one pool expected');
        TempPool.FindFirst();
        Assert.AreEqual(TempPool.Module::ExternalAccountant, TempPool.Module, 'external-accountant mapped');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Persist_StalePoolDeleted()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        LicensePool: Record "NPR License Pool";
        Assert: Codeunit Assert;
        PoolA: Guid;
        PoolB: Guid;
    begin
        // [SCENARIO] PersistPools deletes pools the API no longer returns.
        Initialize();
        PoolA := '11111111-1111-1111-1111-111111111111';
        PoolB := '22222222-2222-2222-2222-222222222222';

        SeedTempPool(TempPool, PoolA, TempPool.Module::POS, TempPool."License Term"::months12, 3);
        SeedTempPool(TempPool, PoolB, TempPool.Module::KDS, TempPool."License Term"::months12, 1);
        LicenseMgt.PersistPools(TempPool);
        Assert.AreEqual(2, LicensePool.Count(), 'two pools persisted');

        TempPool.DeleteAll();
        SeedTempPool(TempPool, PoolA, TempPool.Module::POS, TempPool."License Term"::months12, 3);
        LicenseMgt.PersistPools(TempPool);
        Assert.AreEqual(1, LicensePool.Count(), 'stale pool deleted');
        LicensePool.FindFirst();
        Assert.AreEqual(PoolA, LicensePool."Pool Id", 'surviving pool is the one still returned');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Invalidate_ExcessActiveUserSuspended()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        OlderUser: Guid;
        NewerUser: Guid;
    begin
        // [SCENARIO] Allowance = 1 for (POS, months12) with 2 active users: the newer activation is suspended,
        // grouped per (Module, License Term); the oldest is kept.
        Initialize();
        SeedRealPoolToday(TempModulePOS(), TempTermMonths12(), 1);
        OlderUser := '11111111-1111-1111-1111-111111111111';
        NewerUser := '22222222-2222-2222-2222-222222222222';
        SeedActiveUser(OlderUser, TempModulePOS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));
        SeedActiveUser(NewerUser, TempModulePOS(), TempTermMonths12(), CreateDateTime(20260102D, 080000T));

        LicenseMgt.InvalidateLicensedUsers();

        LicenseUser.Get(OlderUser, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'oldest active user kept');
        LicenseUser.Get(NewerUser, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::SuspendedAutomatically, LicenseUser.Status, 'excess user suspended');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Stats_CurrentPeriodOnly_DateDriven()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempStats: Record "NPR License Stats" temporary;
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] Effectiveness is decided by date (validSince/validUntil): a pool effective today (total 1) counts,
        // a future-dated pool (total 5) does not. Stats total for (POS, months12) = 1.
        Initialize();
        SeedRealPool(TempModulePOS(), TempTermMonths12(), 1, Today() - 1, Today() + 1);
        SeedRealPool(TempModulePOS(), TempTermMonths12(), 5, Today() + 10, Today() + 40);

        LicenseMgt.GetLicenseStats(TempStats);

        TempStats.SetRange(Module, TempStats.Module::POS);
        TempStats.SetRange("License Term", TempStats."License Term"::months12);
        Assert.IsTrue(TempStats.FindFirst(), 'a stats row for POS/months12 expected');
        Assert.AreEqual(1, TempStats."Total Licenses", 'only the current-period pool counts');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Stats_UsageComputed()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempStats: Record "NPR License Stats" temporary;
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] Total/Used/Remaining/Usage % computed per (Module, License Term).
        Initialize();
        SeedRealPoolToday(TempModulePOS(), TempTermMonths12(), 4);
        SeedActiveUser('11111111-1111-1111-1111-111111111111', TempModulePOS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));

        LicenseMgt.GetLicenseStats(TempStats);

        TempStats.SetRange(Module, TempStats.Module::POS);
        TempStats.SetRange("License Term", TempStats."License Term"::months12);
        Assert.IsTrue(TempStats.FindFirst(), 'a stats row expected');
        Assert.AreEqual(4, TempStats."Total Licenses", 'total');
        Assert.AreEqual(1, TempStats."Used Licenses", 'used');
        Assert.AreEqual(3, TempStats.Remaining, 'remaining');
        Assert.AreEqual(25, TempStats."Usage %", 'usage percent');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Usage_AllModulesReported_ZeroWhenNoUsers()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
        UsageArray: JsonArray;
    begin
        // [SCENARIO] With no active users, every known module is still reported with activeSeats = 0 so the
        // portal can clear stale counts.
        Initialize();

        LicenseMgt.BuildUsageArray(UsageArray);

        Assert.AreEqual(7, UsageArray.Count(), 'all seven SKU modules reported');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'pos'), 'pos zero');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'kds'), 'kds zero');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'scanner'), 'scanner zero');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'retail-without-pos'), 'retail-without-pos zero');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'attraction-pos'), 'attraction-pos zero');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'attraction-without-pos'), 'attraction-without-pos zero');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'external-accountant'), 'external-accountant zero');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Usage_ActiveCountReported()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
        UsageArray: JsonArray;
    begin
        // [SCENARIO] One active POS user -> pos activeSeats = 1, other modules still reported as 0.
        Initialize();
        SeedActiveUser('11111111-1111-1111-1111-111111111111', TempModulePOS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));

        LicenseMgt.BuildUsageArray(UsageArray);

        Assert.AreEqual(1, ActiveSeatsOf(UsageArray, 'pos'), 'one active pos seat');
        Assert.AreEqual(0, ActiveSeatsOf(UsageArray, 'kds'), 'kds zero');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Reactivate_HeadroomRestoresMostRecentFirst()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        OldestUser: Guid;
        MiddleUser: Guid;
        NewestUser: Guid;
    begin
        // [SCENARIO] Allowance 2, one active + two already auto-suspended users (distinct suspend timestamps): the
        // single headroom seat is filled by the MOST-RECENTLY-suspended user, leaving the older suspension in place.
        // The pre-suspended state is seeded directly with explicit timestamps so the MRU-first order is driven by
        // data, not by the sub-millisecond timing of a suspend loop (the Status OnValidate overwrites
        // "Status Changed At" with CurrentDateTime(), so two suspensions in one loop can tie). Suspend-newest-first is
        // already covered by Invalidate_ExcessActiveUserSuspended.
        Initialize();
        SeedRealPoolToday(TempModulePOS(), TempTermMonths12(), 2);
        OldestUser := '11111111-1111-1111-1111-111111111111';
        MiddleUser := '22222222-2222-2222-2222-222222222222';
        NewestUser := '33333333-3333-3333-3333-333333333333';
        SeedActiveUser(OldestUser, TempModulePOS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));
        SeedUserWithStatus(MiddleUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::SuspendedAutomatically, CreateDateTime(20260102D, 080000T));
        SeedUserWithStatus(NewestUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::SuspendedAutomatically, CreateDateTime(20260103D, 080000T));

        LicenseMgt.InvalidateLicensedUsers();

        LicenseUser.Get(OldestUser, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'oldest stays active');
        LicenseUser.Get(MiddleUser, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::SuspendedAutomatically, LicenseUser.Status, 'middle stays suspended (only 1 headroom)');
        LicenseUser.Get(NewestUser, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'most-recently-suspended reactivated first');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Reactivate_NeverTouchesDisabledManually()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        DisabledUser: Guid;
    begin
        // [SCENARIO] A DisabledManually user is never auto-reactivated, even with ample headroom (pool total 5).
        Initialize();
        SeedRealPoolToday(TempModulePOS(), TempTermMonths12(), 5);
        DisabledUser := '11111111-1111-1111-1111-111111111111';
        SeedUserWithStatus(DisabledUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::DisabledManually, CreateDateTime(20260101D, 080000T));

        LicenseMgt.InvalidateLicensedUsers();

        LicenseUser.Get(DisabledUser, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::DisabledManually, LicenseUser.Status, 'manually disabled user must not be auto-reactivated');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Invalidate_TwoGroups_NoneSuspended()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        PosUserA: Guid;
        PosUserB: Guid;
        KdsUserA: Guid;
        KdsUserB: Guid;
    begin
        // [SCENARIO] Two groups (POS, KDS) each at allowance 2 with 2 active users each: none suspended. Exercises the
        // per-(Module, License Term) AssignedCount reset - a leak there would carry POS's running count into KDS and
        // wrongly suspend the second group's users.
        Initialize();
        SeedRealPoolToday(TempModulePOS(), TempTermMonths12(), 2);
        SeedRealPoolToday(TempModuleKDS(), TempTermMonths12(), 2);
        PosUserA := '11111111-1111-1111-1111-111111111111';
        PosUserB := '22222222-2222-2222-2222-222222222222';
        KdsUserA := '33333333-3333-3333-3333-333333333333';
        KdsUserB := '44444444-4444-4444-4444-444444444444';
        SeedActiveUser(PosUserA, TempModulePOS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));
        SeedActiveUser(PosUserB, TempModulePOS(), TempTermMonths12(), CreateDateTime(20260102D, 080000T));
        SeedActiveUser(KdsUserA, TempModuleKDS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));
        SeedActiveUser(KdsUserB, TempModuleKDS(), TempTermMonths12(), CreateDateTime(20260102D, 080000T));

        LicenseMgt.InvalidateLicensedUsers();

        LicenseUser.Get(PosUserA, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'POS user A active');
        LicenseUser.Get(PosUserB, TempModulePOS());
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'POS user B active');
        LicenseUser.Get(KdsUserA, TempModuleKDS());
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'KDS user A active');
        LicenseUser.Get(KdsUserB, TempModuleKDS());
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'KDS user B active');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Rename_ActiveLicenseToOtherModule_Blocked()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        ActiveUser: Guid;
    begin
        // [SCENARIO] An active license cannot be moved to another module.
        Initialize();

        // [GIVEN] An active POS license
        ActiveUser := '11111111-1111-1111-1111-111111111111';
        SeedActiveUser(ActiveUser, TempModulePOS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));
        LicenseUser.Get(ActiveUser, TempModulePOS());

        // [WHEN] The license is renamed to the KDS module
        asserterror LicenseUser.Rename(ActiveUser, TempModuleKDS());

        // [THEN] The rename is rejected
        Assert.ExpectedError('You cannot change the user or module of an active or automatically suspended license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Rename_ActiveLicenseToOtherUser_Blocked()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        ActiveUser: Guid;
        OtherUser: Guid;
    begin
        // [SCENARIO] An active license cannot be moved to another user, even though the page has already reset the
        // in-memory status to Pending by the time the rename runs.
        Initialize();

        // [GIVEN] An active POS license, with the in-memory status reset as the "User Security ID" OnValidate does on the page
        ActiveUser := '11111111-1111-1111-1111-111111111111';
        OtherUser := '22222222-2222-2222-2222-222222222222';
        SeedActiveUser(ActiveUser, TempModulePOS(), TempTermMonths12(), CreateDateTime(20260101D, 080000T));
        LicenseUser.Get(ActiveUser, TempModulePOS());
        LicenseUser.Status := LicenseUser.Status::Pending;

        // [WHEN] The license is renamed to another user
        asserterror LicenseUser.Rename(OtherUser, TempModulePOS());

        // [THEN] The rename is rejected
        Assert.ExpectedError('You cannot change the user or module of an active or automatically suspended license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Rename_SuspendedAutomaticallyLicenseToOtherModule_Blocked()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        SuspendedUser: Guid;
    begin
        // [SCENARIO] An automatically suspended license cannot be moved to another module, as the license sync would
        // reactivate it there without an activation step.
        Initialize();

        // [GIVEN] An automatically suspended POS license
        SuspendedUser := '11111111-1111-1111-1111-111111111111';
        SeedUserWithStatus(SuspendedUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::SuspendedAutomatically, CreateDateTime(20260101D, 080000T));
        LicenseUser.Get(SuspendedUser, TempModulePOS());

        // [WHEN] The license is renamed to the KDS module
        asserterror LicenseUser.Rename(SuspendedUser, TempModuleKDS());

        // [THEN] The rename is rejected
        Assert.ExpectedError('You cannot change the user or module of an active or automatically suspended license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Rename_SuspendedAutomaticallyLicenseToOtherUser_Blocked()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        SuspendedUser: Guid;
        OtherUser: Guid;
    begin
        // [SCENARIO] An automatically suspended license cannot be moved to another user, even though the page has
        // already reset the in-memory status to Pending by the time the rename runs.
        Initialize();

        // [GIVEN] An automatically suspended POS license, with the in-memory status reset as the "User Security ID" OnValidate does on the page
        SuspendedUser := '11111111-1111-1111-1111-111111111111';
        OtherUser := '22222222-2222-2222-2222-222222222222';
        SeedUserWithStatus(SuspendedUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::SuspendedAutomatically, CreateDateTime(20260101D, 080000T));
        LicenseUser.Get(SuspendedUser, TempModulePOS());
        LicenseUser.Status := LicenseUser.Status::Pending;

        // [WHEN] The license is renamed to another user
        asserterror LicenseUser.Rename(OtherUser, TempModulePOS());

        // [THEN] The rename is rejected
        Assert.ExpectedError('You cannot change the user or module of an active or automatically suspended license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ChangeTerm_SuspendedAutomaticallyLicense_Blocked()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        SuspendedUser: Guid;
    begin
        // [SCENARIO] An automatically suspended license cannot be moved to another license term, as the license sync
        // would reactivate it in the new (Module, License Term) group without an activation step.
        Initialize();

        // [GIVEN] An automatically suspended POS license on the 1-year term
        SuspendedUser := '11111111-1111-1111-1111-111111111111';
        SeedUserWithStatus(SuspendedUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::SuspendedAutomatically, CreateDateTime(20260101D, 080000T));
        LicenseUser.Get(SuspendedUser, TempModulePOS());

        // [WHEN] The license term is changed to 1 month
        asserterror LicenseUser.Validate("License Term", "NPR License Term"::months01);

        // [THEN] The change is rejected
        Assert.ExpectedError('You cannot change the license term of an active or automatically suspended license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Rename_InactiveLicense_Allowed()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        DisabledUser: Guid;
        PendingUser: Guid;
    begin
        // [SCENARIO] Disabled and pending licenses are never reactivated automatically, so they can still be moved to another module.
        Initialize();

        // [GIVEN] A manually disabled and a pending POS license
        DisabledUser := '11111111-1111-1111-1111-111111111111';
        PendingUser := '22222222-2222-2222-2222-222222222222';
        SeedUserWithStatus(DisabledUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::DisabledManually, CreateDateTime(20260101D, 080000T));
        SeedUserWithStatus(PendingUser, TempModulePOS(), TempTermMonths12(), LicenseUser.Status::Pending, CreateDateTime(20260101D, 080000T));

        // [WHEN] Both licenses are renamed to the KDS module
        LicenseUser.Get(DisabledUser, TempModulePOS());
        LicenseUser.Rename(DisabledUser, TempModuleKDS());
        LicenseUser.Get(PendingUser, TempModulePOS());
        LicenseUser.Rename(PendingUser, TempModuleKDS());

        // [THEN] Both licenses exist only under the new module
        Assert.IsFalse(LicenseUser.Get(DisabledUser, TempModulePOS()), 'old key of the disabled license must be gone');
        Assert.IsTrue(LicenseUser.Get(DisabledUser, TempModuleKDS()), 'disabled license renamed to the new module');
        Assert.IsFalse(LicenseUser.Get(PendingUser, TempModulePOS()), 'old key of the pending license must be gone');
        Assert.IsTrue(LicenseUser.Get(PendingUser, TempModuleKDS()), 'pending license renamed to the new module');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_ValidityDatesParsed()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] validSince/validUntil ISO date strings are parsed into the Date fields, guarding the NPR Json
        // Parser Date overloads against regression. PoolJson hardcodes 2020-01-01 / 2099-12-31.
        Initialize();
        Json := WrapValue(PoolJson('11111111-1111-1111-1111-111111111111', 'pos', 'months01', 5, 'active'));

        Assert.IsTrue(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse should succeed');
        Assert.AreEqual(1, TempPool.Count(), 'one pool expected');
        TempPool.FindFirst();
        Assert.AreEqual(20200101D, TempPool."Valid Since Date", 'valid since date parsed');
        Assert.AreEqual(20991231D, TempPool."Valid Until Date", 'valid until date parsed');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_UnparseableValidUntil_FailsWholeSync()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] An unparseable validUntil fails the whole parse rather than silently blanking the date, so the
        // caller keeps last-known-good pools instead of dropping the pool and auto-suspending all its users.
        Initialize();
        Json := WrapValue(PoolJsonWithValidity('11111111-1111-1111-1111-111111111111', 'pos', 'months01', 5, 'active',
            '"validSince":"2020-01-01","validUntil":"INVALID",'));

        Assert.IsFalse(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse must fail on unparseable validUntil');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Parse_MissingValidSince_FailsWholeSync()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        TempPool: Record "NPR License Pool" temporary;
        Assert: Codeunit Assert;
        Json: Text;
    begin
        // [SCENARIO] A missing validSince fails the parse instead of defaulting to 0D, which would pass the "<= today"
        // gate and silently over-grant (pool treated as valid since forever).
        Initialize();
        Json := WrapValue(PoolJsonWithValidity('11111111-1111-1111-1111-111111111111', 'pos', 'months01', 5, 'active',
            '"validUntil":"2099-12-31",'));

        Assert.IsFalse(LicenseMgt.ParsePoolsJsonToTemp(Json, TempPool), 'parse must fail on missing validSince');
    end;

    // INF-1040: URL path segments. The tenant id is passed as a short opaque literal on purpose - it is a GUID and
    // is never encoded; only the environment and company segments are.

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Endpoint_CompanyNameWithSpace_PercentEncoded()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] A space in the company name must reach the portal as %20. The old query-string encoder produced
        // 'Contoso+USA', which the portal read as a literal '+' and answered with 422.
        Initialize();

        Assert.AreEqual('/tenants/T1/environments/Production/companies/Contoso%20USA/usage',
            LicenseMgt.BuildCompanyEndpoint('T1', 'Production', 'Contoso USA', '/usage'),
            'space in company name must be %20');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Endpoint_ReservedCharsInCompanyName_Escaped()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] '+', '%' and '/' are data inside the segment, not syntax. '+' in particular must NOT survive as a
        // literal '+' - that is the character the old encoder overloaded to mean space.
        Initialize();

        Assert.AreEqual('/tenants/T1/environments/Production/companies/A%2B%20Retail',
            LicenseMgt.BuildCompanyEndpoint('T1', 'Production', 'A+ Retail', ''),
            'plus must be %2B');
        Assert.AreEqual('/tenants/T1/environments/Production/companies/100%25%20Off',
            LicenseMgt.BuildCompanyEndpoint('T1', 'Production', '100% Off', ''),
            'percent must be %25');
        // %2F verified on the wire: the prelive Cloudflare Worker logged .../companies/Contoso%20A%2FS/usage verbatim, HTTP 200.
        Assert.AreEqual('/tenants/T1/environments/Production/companies/Contoso%20A%2FS',
            LicenseMgt.BuildCompanyEndpoint('T1', 'Production', 'Contoso A/S', ''),
            'slash must be %2F so it cannot split the path');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Endpoint_EnvironmentNameWithSpace_PercentEncoded()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] The environment segment has the same flaw as the company segment and is encoded the same way.
        // 'My Sandbox' is defensive only - BC restricts environment names to alpha/numeric/_/-, so a space cannot occur in practice.
        Initialize();

        Assert.AreEqual('/tenants/T1/environments/My%20Sandbox',
            LicenseMgt.BuildEnvironmentEndpoint('T1', 'My Sandbox', ''),
            'space in environment name must be %20');
        Assert.AreEqual('/tenants/T1/environments/My%20Sandbox/companies/Contoso%20USA/licenses/current',
            LicenseMgt.BuildCompanyEndpoint('T1', 'My Sandbox', 'Contoso USA', '/licenses/current'),
            'both dynamic segments are encoded');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Endpoint_PlainNames_NotOverEncoded()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] Names that need no encoding must pass through byte-for-byte - guards against a future switch to
        // an encoder that mangles the common case.
        Initialize();

        Assert.AreEqual('/tenants/T1/environments/Production/companies/Contoso',
            LicenseMgt.BuildCompanyEndpoint('T1', 'Production', 'Contoso', ''),
            'unreserved characters must not be touched');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Endpoint_BuilderPaths_Shaped()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] The five paths the codeunit builds through these two helpers (it also issues three inline, at four
        // call sites, that interpolate only the tenant id). Pins each helper's skeleton - not the call sites' suffixes.
        Initialize();

        Assert.AreEqual('/tenants/T1/environments/My%20Sandbox',
            LicenseMgt.BuildEnvironmentEndpoint('T1', 'My Sandbox', ''), 'EnvironmentExists path');
        Assert.AreEqual('/tenants/T1/environments/My%20Sandbox/companies',
            LicenseMgt.BuildEnvironmentEndpoint('T1', 'My Sandbox', '/companies'), 'CreateCompany path');
        Assert.AreEqual('/tenants/T1/environments/My%20Sandbox/companies/Contoso%20USA',
            LicenseMgt.BuildCompanyEndpoint('T1', 'My Sandbox', 'Contoso USA', ''), 'CompanyExists path');
        Assert.AreEqual('/tenants/T1/environments/My%20Sandbox/companies/Contoso%20USA/usage',
            LicenseMgt.BuildCompanyEndpoint('T1', 'My Sandbox', 'Contoso USA', '/usage'), 'ReportUsageToApi path');
        Assert.AreEqual('/tenants/T1/environments/My%20Sandbox/companies/Contoso%20USA/licenses/current',
            LicenseMgt.BuildCompanyEndpoint('T1', 'My Sandbox', 'Contoso USA', '/licenses/current'), 'GetCurrentPoolsFromApi path');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Activate_ExternalAccountantWithoutPlan_Refused()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        UserId: Guid;
    begin
        // [SCENARIO] An External Accountant seat is refused for a user without Microsoft's External Accountant plan
        // (CORE-2722), also where the pool check is skipped (this container).
        // [GIVEN] A pending External Accountant seat for a user with no plan
        Initialize();
        UserId := CreateGuid();
        SeedUserWithStatus(UserId, "NPR License Module"::ExternalAccountant, TempTermMonths12(), "NPR License User Status"::Pending, CurrentDateTime());
        LicenseUser.Get(UserId, "NPR License Module"::ExternalAccountant);
        // [WHEN] Activating it
        asserterror LicenseUser.Validate(Status, LicenseUser.Status::Active);
        // [THEN] The plan error names what is missing
        Assert.ExpectedError('only for users who have the Microsoft External Accountant license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Activate_ExternalAccountantWithPlanAndPaidPlan_Allowed()
    var
        LicenseUser: Record "NPR License User";
        LibraryPermissions: Codeunit "Library - Permissions";
        PlanIds: Codeunit "Plan Ids";
        Assert: Codeunit Assert;
        UserId: Guid;
    begin
        // [SCENARIO] The External Accountant plan alone decides: a paid BC plan beside it does not stop the seat
        // (Customer Portal QUESTIONS.md Q-131).
        // [GIVEN] A user with the External Accountant and the Essential plan, and a pending External Accountant seat
        Initialize();
        UserId := CreateGuid();
        LibraryPermissions.AddUserToPlan(UserId, PlanIds.GetExternalAccountantPlanId());
        LibraryPermissions.AddUserToPlan(UserId, PlanIds.GetEssentialPlanId());
        SeedUserWithStatus(UserId, "NPR License Module"::ExternalAccountant, TempTermMonths12(), "NPR License User Status"::Pending, CurrentDateTime());
        LicenseUser.Get(UserId, "NPR License Module"::ExternalAccountant);
        // [WHEN] Activating it
        LicenseUser.Validate(Status, LicenseUser.Status::Active);
        // [THEN] It is active
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'seat activated');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Activate_ExternalAccountantPlanOnOtherUser_Refused()
    var
        LicenseUser: Record "NPR License User";
        LibraryPermissions: Codeunit "Library - Permissions";
        PlanIds: Codeunit "Plan Ids";
        Assert: Codeunit Assert;
        PlanHolderId: Guid;
        SeatUserId: Guid;
    begin
        // [SCENARIO] The plan is read for the seat's own user: another user's External Accountant plan does not count.
        // [GIVEN] One user with the External Accountant plan, and a pending External Accountant seat for another user
        Initialize();
        PlanHolderId := CreateGuid();
        SeatUserId := CreateGuid();
        LibraryPermissions.AddUserToPlan(PlanHolderId, PlanIds.GetExternalAccountantPlanId());
        SeedUserWithStatus(SeatUserId, "NPR License Module"::ExternalAccountant, TempTermMonths12(), "NPR License User Status"::Pending, CurrentDateTime());
        LicenseUser.Get(SeatUserId, "NPR License Module"::ExternalAccountant);
        // [WHEN] Activating it
        asserterror LicenseUser.Validate(Status, LicenseUser.Status::Active);
        // [THEN] The plan error names what is missing
        Assert.ExpectedError('only for users who have the Microsoft External Accountant license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Activate_OtherSkuWithoutPlan_Allowed()
    var
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        UserId: Guid;
    begin
        // [SCENARIO] Only the External Accountant SKU looks at the plan.
        // [GIVEN] A pending Attraction without POS seat for a user with no plan
        Initialize();
        UserId := CreateGuid();
        SeedUserWithStatus(UserId, "NPR License Module"::AttractionWithoutPOS, TempTermMonths12(), "NPR License User Status"::Pending, CurrentDateTime());
        LicenseUser.Get(UserId, "NPR License Module"::AttractionWithoutPOS);
        // [WHEN] Activating it
        LicenseUser.Validate(Status, LicenseUser.Status::Active);
        // [THEN] It is active
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'seat activated');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Activate_ExternalAccountantPlanOnly_Allowed()
    var
        LicenseUser: Record "NPR License User";
        LibraryPermissions: Codeunit "Library - Permissions";
        PlanIds: Codeunit "Plan Ids";
        Assert: Codeunit Assert;
        UserId: Guid;
    begin
        // [SCENARIO] Microsoft's External Accountant plan alone is enough: no paid BC plan is needed beside it.
        // [GIVEN] A user with only the External Accountant plan, and a pending External Accountant seat
        Initialize();
        UserId := CreateGuid();
        LibraryPermissions.AddUserToPlan(UserId, PlanIds.GetExternalAccountantPlanId());
        SeedUserWithStatus(UserId, "NPR License Module"::ExternalAccountant, TempTermMonths12(), "NPR License User Status"::Pending, CurrentDateTime());
        LicenseUser.Get(UserId, "NPR License Module"::ExternalAccountant);
        // [WHEN] Activating it
        LicenseUser.Validate(Status, LicenseUser.Status::Active);
        // [THEN] It is active
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'seat activated');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Activate_ExternalAccountantWithPaidPlanOnly_Refused()
    var
        LicenseUser: Record "NPR License User";
        LibraryPermissions: Codeunit "Library - Permissions";
        PlanIds: Codeunit "Plan Ids";
        Assert: Codeunit Assert;
        UserId: Guid;
    begin
        // [SCENARIO] A paid BC plan does not stand in for Microsoft's External Accountant plan.
        // [GIVEN] A user with only the Essential plan, and a pending External Accountant seat
        Initialize();
        UserId := CreateGuid();
        LibraryPermissions.AddUserToPlan(UserId, PlanIds.GetEssentialPlanId());
        SeedUserWithStatus(UserId, "NPR License Module"::ExternalAccountant, TempTermMonths12(), "NPR License User Status"::Pending, CurrentDateTime());
        LicenseUser.Get(UserId, "NPR License Module"::ExternalAccountant);
        // [WHEN] Activating it
        asserterror LicenseUser.Validate(Status, LicenseUser.Status::Active);
        // [THEN] The plan error names what is missing
        Assert.ExpectedError('only for users who have the Microsoft External Accountant license');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure Reactivate_ExternalAccountantWithoutPlan_ComesBack()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        LicenseCapabilityMgt: Codeunit "NPR License Capability Mgt.";
        LicenseUser: Record "NPR License User";
        Assert: Codeunit Assert;
        Modules: List of [Enum "NPR License Module"];
        PlanLost: Guid;
    begin
        // [SCENARIO] A seat comes back after an automatic suspension like a seat of any other SKU: the plan is checked
        // only when a seat is activated. So the user who keeps the UI of the seat also holds its place in the pool.
        // [GIVEN] One free External Accountant seat, and an auto-suspended seat for a user without the plan
        Initialize();
        SeedRealPoolToday("NPR License Module"::ExternalAccountant, TempTermMonths12(), 1);
        PlanLost := CreateGuid();
        SeedUserWithStatus(PlanLost, "NPR License Module"::ExternalAccountant, TempTermMonths12(), LicenseUser.Status::SuspendedAutomatically, CreateDateTime(20260103D, 080000T));
        // [WHEN] The pools are applied
        LicenseMgt.InvalidateLicensedUsers();
        // [THEN] The seat is active again, so it fills the pool
        LicenseUser.Get(PlanLost, "NPR License Module"::ExternalAccountant);
        Assert.AreEqual(LicenseUser.Status::Active, LicenseUser.Status, 'user without the plan reactivated');
        // [THEN] The seat counts for the user's UI
        LicenseCapabilityMgt.GetModulesCountingForUI(PlanLost, Modules);
        Assert.IsTrue(Modules.Contains("NPR License Module"::ExternalAccountant), 'External Accountant counts for the UI');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BackOfficeNotice_PlanHolder_NamesExternalAccountant()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        LibraryPermissions: Codeunit "Library - Permissions";
        PlanIds: Codeunit "Plan Ids";
        Assert: Codeunit Assert;
        UserId: Guid;
        NoticeText: Text;
        AskForAccountantSeat: Text;
    begin
        // [SCENARIO] A user with Microsoft's External Accountant plan and no Back Office seat is told to ask for the
        // External Accountant seat first, and for a paid SKU only as the fallback.
        // [GIVEN] A tenant with External Accountant seats, and a user with the plan
        Initialize();
        SeedRealPoolToday("NPR License Module"::ExternalAccountant, TempTermMonths12(), 1);
        UserId := CreateGuid();
        LibraryPermissions.AddUserToPlan(UserId, PlanIds.GetExternalAccountantPlanId());
        // [WHEN] The notice text is built
        NoticeText := LicenseMgt.BackOfficeNotLicensedText(UserId);
        // [THEN] It asks for the External Accountant seat, then names the paid SKUs
        // The instruction itself, not the plan name "Microsoft External Accountant license" earlier in the text.
        AskForAccountantSeat := 'assign you the ' + Format("NPR License Module"::ExternalAccountant) + ' license';
        Assert.IsTrue(StrPos(NoticeText, AskForAccountantSeat) > 0, 'asks for the External Accountant seat');
        // Every paid SKU is named, after the External Accountant instruction.
        AssertNamesPaidSkusAfter(NoticeText, StrPos(NoticeText, AskForAccountantSeat));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BackOfficeNotice_PlanHolderWithoutSeats_NamesOnlyPaidSkus()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        LibraryPermissions: Codeunit "Library - Permissions";
        PlanIds: Codeunit "Plan Ids";
        Assert: Codeunit Assert;
        UserId: Guid;
        NoticeText: Text;
    begin
        // [SCENARIO] A plan holder is not sent to External Accountant when the tenant has no such seats: the admin
        // could not assign one.
        // [GIVEN] A tenant with seats of another SKU only, and a user with the plan
        Initialize();
        SeedRealPoolToday(TempModulePOS(), TempTermMonths12(), 1);
        UserId := CreateGuid();
        LibraryPermissions.AddUserToPlan(UserId, PlanIds.GetExternalAccountantPlanId());
        // [WHEN] The notice text is built
        NoticeText := LicenseMgt.BackOfficeNotLicensedText(UserId);
        // [THEN] External Accountant is not named as a seat to ask for; the four paid SKUs are named
        Assert.AreEqual(0, StrPos(NoticeText, Format("NPR License Module"::ExternalAccountant)), 'does not name External Accountant');
        AssertNamesPaidSkusAfter(NoticeText, 0);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BackOfficeNotice_NoPlan_NamesOnlyPaidSkus()
    var
        LicenseMgt: Codeunit "NPR License Mgt.";
        Assert: Codeunit Assert;
        NoticeText: Text;
    begin
        // [SCENARIO] A user without the plan never sees External Accountant named: it would not work for them.
        Initialize();
        NoticeText := LicenseMgt.BackOfficeNotLicensedText(CreateGuid());
        Assert.AreEqual(0, StrPos(NoticeText, Format("NPR License Module"::ExternalAccountant)), 'does not name External Accountant');
        AssertNamesPaidSkusAfter(NoticeText, 0);
    end;

    // ----------------------------------------------------------------- Helpers

    local procedure Initialize()
    var
        LicensePool: Record "NPR License Pool";
        LicenseUser: Record "NPR License User";
    begin
        LicensePool.DeleteAll(false);
        LicenseUser.DeleteAll(false);
        if _Initialized then
            exit;
        _Initialized := true;
    end;

    local procedure WrapValue(Inner: Text): Text
    begin
        exit('{"value":[' + Inner + ']}');
    end;

    local procedure PoolJson(Id: Text; ModuleSlug: Text; LicType: Text; Total: Integer; Status: Text): Text
    begin
        exit(PoolJsonWithValidity(Id, ModuleSlug, LicType, Total, Status, '"validSince":"2020-01-01","validUntil":"2099-12-31",'));
    end;

    local procedure PoolJsonWithValidity(Id: Text; ModuleSlug: Text; LicType: Text; Total: Integer; Status: Text; ValidityFragment: Text): Text
    begin
        exit(StrSubstNo(
            '{"pool":{"id":"%1","module":"%2","licenseType":"%3","name":"Test pool","totalLicenses":%4,' +
            '"tenantId":"00000000-0000-0000-0000-000000000001","environmentName":"prod","companyName":"CRONUS",' +
            '"status":"%5","renewalMonth":1,"renewalDay":1,"periodMonths":12,' +
            '%6' +
            '"createdAt":"2026-01-01T00:00:00.000Z","updatedAt":"2026-01-01T00:00:00.000Z"}}',
            Id, ModuleSlug, LicType, Total, Status, ValidityFragment));
    end;

    local procedure SeedTempPool(var TempPool: Record "NPR License Pool" temporary; PoolId: Guid; Module: Enum "NPR License Module"; LicType: Enum "NPR License Term"; Total: Integer)
    begin
        TempPool.Init();
        TempPool."Pool Id" := PoolId;
        TempPool.Module := Module;
        TempPool."License Term" := LicType;
        TempPool."Total Licenses" := Total;
        TempPool."Valid Since Date" := Today() - 1;
        TempPool."Valid Until Date" := Today() + 1;
        TempPool.Insert();
    end;

    local procedure SeedRealPoolToday(Module: Enum "NPR License Module"; LicType: Enum "NPR License Term"; Total: Integer)
    begin
        SeedRealPool(Module, LicType, Total, Today() - 1, Today() + 1);
    end;

    local procedure SeedRealPool(Module: Enum "NPR License Module"; LicType: Enum "NPR License Term"; Total: Integer; ValidSince: Date; ValidUntil: Date)
    var
        LicensePool: Record "NPR License Pool";
    begin
        LicensePool.Init();
        LicensePool."Pool Id" := CreateGuid();
        LicensePool.Module := Module;
        LicensePool."License Term" := LicType;
        LicensePool."Total Licenses" := Total;
        LicensePool."Valid Since Date" := ValidSince;
        LicensePool."Valid Until Date" := ValidUntil;
        LicensePool.Status := LicensePool.Status::Active; // GetAllowanceDictionary/GetLicenseStats filter Status = Active
        LicensePool.Insert();
    end;

    local procedure SeedActiveUser(UserId: Guid; Module: Enum "NPR License Module"; LicType: Enum "NPR License Term"; ChangedAt: DateTime)
    var
        LicenseUser: Record "NPR License User";
    begin
        // Direct field assignment + Insert(false) bypasses the User Security ID OnValidate (which requires a real
        // User record) and the Status OnValidate, so logic can be tested without seeding the User table.
        LicenseUser.Init();
        LicenseUser."User Security ID" := UserId;
        LicenseUser.Module := Module;
        LicenseUser."License Term" := LicType;
        LicenseUser.Status := LicenseUser.Status::Active;
        LicenseUser."Status Changed At" := ChangedAt;
        LicenseUser.Insert(false);
    end;

    local procedure SeedUserWithStatus(UserId: Guid; Module: Enum "NPR License Module"; LicType: Enum "NPR License Term"; Status: Enum "NPR License User Status"; ChangedAt: DateTime)
    var
        LicenseUser: Record "NPR License User";
    begin
        // Same direct-assignment + Insert(false) bypass as SeedActiveUser, but with a caller-supplied Status so tests
        // can seed non-Active states (e.g. DisabledManually) without tripping the Status OnValidate.
        LicenseUser.Init();
        LicenseUser."User Security ID" := UserId;
        LicenseUser.Module := Module;
        LicenseUser."License Term" := LicType;
        LicenseUser.Status := Status;
        LicenseUser."Status Changed At" := ChangedAt;
        LicenseUser.Insert(false);
    end;

    local procedure TempModulePOS(): Enum "NPR License Module"
    begin
        exit("NPR License Module"::POS);
    end;

    local procedure TempModuleKDS(): Enum "NPR License Module"
    begin
        exit("NPR License Module"::KDS);
    end;

    local procedure TempTermMonths12(): Enum "NPR License Term"
    begin
        exit("NPR License Term"::months12);
    end;

    local procedure AssertNamesPaidSkusAfter(NoticeText: Text; After: Integer)
    begin
        AssertNamesSkuAfter(NoticeText, "NPR License Module"::POS, After);
        AssertNamesSkuAfter(NoticeText, "NPR License Module"::RetailWithoutPOS, After);
        AssertNamesSkuAfter(NoticeText, "NPR License Module"::AttractionPOS, After);
        AssertNamesSkuAfter(NoticeText, "NPR License Module"::AttractionWithoutPOS, After);
    end;

    local procedure AssertNamesSkuAfter(NoticeText: Text; Sku: Enum "NPR License Module"; After: Integer)
    var
        Assert: Codeunit Assert;
    begin
        Assert.IsTrue(StrPos(NoticeText, Format(Sku)) > After, 'names ' + Format(Sku));
    end;

    local procedure ActiveSeatsOf(UsageArray: JsonArray; ModuleSlug: Text): Integer
    var
        Token: JsonToken;
        Obj: JsonObject;
        ModuleToken: JsonToken;
        SeatsToken: JsonToken;
    begin
        foreach Token in UsageArray do begin
            Obj := Token.AsObject();
            if Obj.Get('module', ModuleToken) then
                if ModuleToken.AsValue().AsText() = ModuleSlug then begin
                    Obj.Get('activeSeats', SeatsToken);
                    exit(SeatsToken.AsValue().AsInteger());
                end;
        end;
        exit(-1); // slug not present -> force an assert failure
    end;
}
#endif
