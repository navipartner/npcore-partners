codeunit 85415 "NPR NPRE Seating Status Tests"
{
    // [FEATURE] Seating status lifecycle: moving a table between statuses and keeping the Blocked flag in step
    Subtype = Test;

    var
        _RestaurantAPI: Codeunit "NPR NPRE Restaurant API";
        _Restaurant: Record "NPR NPRE Restaurant";
        _SeatingLocation: Record "NPR NPRE Seating Location";
        _ServFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        _Assert: Codeunit Assert;
        _LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        _RestaurantInitialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SeatingMovedToBlockedAndBack_StatusSet_BlockedFlagFollowsTheStatusCode()
    var
        Seating: Record "NPR NPRE Seating";
        SeatingMgt: Codeunit "NPR NPRE Seating Mgt.";
    begin
        // [SCENARIO] The Blocked flag a table is filtered on is derived from the status code, so the two cannot drift apart
        // [GIVEN] A restaurant setup naming a blocked status code, and a seating that is currently ready
        Initialize();
        CreateReadySeating(Seating);

        // [WHEN] The seating is moved to the blocked status
        SeatingMgt.SetSeatingIsBlocked(Seating.Code);

        // [THEN] It is flagged as blocked
        Seating.Get(Seating.Code);
        _Assert.AreEqual(
            _LibraryRestaurant.SeatingStatusBlocked(), Seating.Status, 'The seating should carry the blocked status code.');
        _Assert.IsTrue(Seating.Blocked, 'A seating in the blocked status should be flagged as blocked.');

        // [WHEN] It is moved back to ready
        SeatingMgt.SetSeatingIsReady(Seating.Code);

        // [THEN] The flag is cleared again
        Seating.Get(Seating.Code);
        _Assert.AreEqual(
            _LibraryRestaurant.SeatingStatusReady(), Seating.Status, 'The seating should carry the ready status code.');
        _Assert.IsFalse(Seating.Blocked, 'A seating returned to the ready status should no longer be flagged as blocked.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SeatingAlreadyInStatus_SetToTheSameStatus_ReportsNoChange()
    var
        Seating: Record "NPR NPRE Seating";
        xSeating: Record "NPR NPRE Seating";
        SeatingMgt: Codeunit "NPR NPRE Seating Mgt.";
    begin
        // [SCENARIO] Re-stating the status a table already has is not a change, so callers do not write or notify for nothing
        // [GIVEN] A seating already in the ready status
        Initialize();
        CreateReadySeating(Seating);
        Seating.Get(Seating.Code);
        xSeating := Seating;

        // [WHEN] It is set to the ready status again
        // [THEN] The setter reports that nothing changed
        _Assert.IsFalse(
            SeatingMgt.SetSeatingStatus(Seating, xSeating, _LibraryRestaurant.SeatingStatusReady()),
            'Setting a seating to the status it already has should report no change.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BlockedSeating_StatusCleared_BlockedFlagIsLeftBehind()
    var
        Seating: Record "NPR NPRE Seating";
        xSeating: Record "NPR NPRE Seating";
        SeatingMgt: Codeunit "NPR NPRE Seating Mgt.";
    begin
        // [SCENARIO] Clearing the status of a blocked table leaves it flagged blocked with no status to explain why
        //
        // [!] This pins current behaviour rather than endorsing it. SetSeatingStatus only recomputes Blocked when the
        //     new status code is non-blank, so a seating cleared back to a blank status keeps whatever flag it had.
        //     A table in that state is filtered out as blocked while its status shows nothing.
        // [GIVEN] A seating in the blocked status
        Initialize();
        CreateReadySeating(Seating);
        SeatingMgt.SetSeatingIsBlocked(Seating.Code);
        Seating.Get(Seating.Code);
        xSeating := Seating;

        // [WHEN] Its status is cleared
        _Assert.IsTrue(
            SeatingMgt.SetSeatingStatus(Seating, xSeating, ''),
            'Clearing a non-blank status should report a change.');
        Seating.Modify();

        // [THEN] The status is gone but the flag remains
        Seating.Get(Seating.Code);
        _Assert.AreEqual('', Seating.Status, 'The seating status should have been cleared.');
        _Assert.IsTrue(Seating.Blocked, 'Clearing the status does not recompute the Blocked flag, so it survives.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NonBlockedSeatingsUseLocationCodeAndFallbackCaption()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        NamedSeating: Record "NPR NPRE Seating";
        NumberedSeating: Record "NPR NPRE Seating";
        BlockedSeating: Record "NPR NPRE Seating";
        OtherSeating: Record "NPR NPRE Seating";
        OtherLocation: Record "NPR NPRE Seating Location";
        SeatingMgt: Codeunit "NPR NPRE Seating Mgt.";
        Seatings: Dictionary of [Code[20], Text];
    begin
        // [SCENARIO] Occupancy does not exclude a table from the list.
        // [GIVEN] The location contains an occupied table, a free numbered table and a blocked table.
        Initialize();
        CreateReadySeating(NamedSeating);
        _RestaurantAPI.CreateWaiterPad(NamedSeating.Code, '', Pad);
        CreateReadySeating(NumberedSeating);
        NumberedSeating.Description := '';
        NumberedSeating."Seating No." := '18';
        NumberedSeating.Modify();
        CreateReadySeating(BlockedSeating);
        SeatingMgt.SetSeatingIsBlocked(BlockedSeating.Code);
        _LibraryRestaurant.CreateSeatingLocation(OtherLocation, _Restaurant.Code);
        _LibraryRestaurant.CreateSeating(OtherSeating, OtherLocation.Code);

        // [WHEN] The caller lists the location without a code filter.
        _RestaurantAPI.GetNonBlockedSeatings(_SeatingLocation, Seatings, '');

        // [THEN] Both unblocked tables have captions and other locations are excluded.
        _Assert.AreEqual(NamedSeating.Description, Seatings.Get(NamedSeating.Code), 'An occupied table must be included with its description.');
        _Assert.AreEqual(NumberedSeating."Seating No.", Seatings.Get(NumberedSeating.Code), 'An unnamed table should use its seating number.');
        _Assert.IsFalse(Seatings.ContainsKey(BlockedSeating.Code), 'Blocked tables must be excluded.');
        _Assert.IsFalse(Seatings.ContainsKey(OtherSeating.Code), 'Tables at another location must be excluded.');

        // [WHEN] The caller filters by seating code.
        _RestaurantAPI.GetNonBlockedSeatings(_SeatingLocation, Seatings, NamedSeating.Code);

        // [THEN] Only the requested table can match and blocked tables remain excluded.
        _Assert.AreEqual(1, Seatings.Count(), 'Filtering by seating code must return only the requested table.');
        _Assert.IsTrue(Seatings.ContainsKey(NamedSeating.Code), 'The requested table must be returned.');
        _RestaurantAPI.GetNonBlockedSeatings(_SeatingLocation, Seatings, BlockedSeating.Code);
        _Assert.AreEqual(0, Seatings.Count(), 'Requesting a blocked table by code must return no tables.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateForSeatingLinksThePadAndOccupiesTheTable()
    var
        Seating: Record "NPR NPRE Seating";
        Pad: Record "NPR NPRE Waiter Pad";
        Link: Record "NPR NPRE Seat.: WaiterPadLink";
    begin
        // [SCENARIO] Creating a pad occupies its table.
        // [GIVEN] The table is ready.
        Initialize();
        CreateReadySeating(Seating);

        // [WHEN] The caller creates a pad for that table.
        _RestaurantAPI.CreateWaiterPad(Seating.Code, '', Pad);

        // [THEN] The new pad has an open primary link and the table is occupied.
        Pad.Get(Pad."No.");
        Link.Get(Seating.Code, Pad."No.");
        _Assert.IsTrue(Link.Primary, 'The table must be the primary seating of the new pad.');
        _Assert.IsFalse(Link.Closed, 'The new seating link must be open.');
        Seating.Get(Seating.Code);
        _Assert.AreEqual(_LibraryRestaurant.SeatingStatusOccupied(), Seating.Status, 'Creating the pad must occupy the table.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateForSeatingRejectsBlockedTable()
    var
        Seating: Record "NPR NPRE Seating";
        Pad: Record "NPR NPRE Waiter Pad";
        Link: Record "NPR NPRE Seat.: WaiterPadLink";
        SeatingMgt: Codeunit "NPR NPRE Seating Mgt.";
    begin
        // [SCENARIO] A blocked table cannot receive a new pad.
        // [GIVEN] The table has been blocked.
        Initialize();
        CreateReadySeating(Seating);
        SeatingMgt.SetSeatingIsBlocked(Seating.Code);

        // [WHEN] The caller requests a new pad for it.
        asserterror _RestaurantAPI.CreateWaiterPad(Seating.Code, '', Pad);

        // [THEN] Creation fails without leaving a seating link.
        _Assert.ExpectedError(Seating.FieldCaption(Blocked));
        Link.SetRange("Seating Code", Seating.Code);
        _Assert.IsTrue(Link.IsEmpty(), 'A blocked table must not acquire a waiter-pad link.');
    end;

    local procedure CreateReadySeating(var Seating: Record "NPR NPRE Seating")
    var
        SeatingMgt: Codeunit "NPR NPRE Seating Mgt.";
    begin
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        SeatingMgt.SetSeatingIsReady(Seating.Code);
        Seating.Get(Seating.Code);
    end;

    local procedure Initialize()
    var
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
    begin
        if _RestaurantInitialized then
            exit;
        _LibraryRestaurant.CreateRestaurantSetup(RestaurantSetup);
        _LibraryRestaurant.CreateMealFlowStatuses();

        // Without these the restaurant setup carries no status codes and every status setter is a silent no-op.
        _LibraryRestaurant.CreateSeatingFlowStatuses();
        _LibraryRestaurant.CreateServiceFlowProfile(_ServFlowProfile);
        _LibraryRestaurant.CreateRestaurant(_Restaurant, _ServFlowProfile.Code);
        _LibraryRestaurant.CreateSeatingLocation(_SeatingLocation, _Restaurant.Code);
        _RestaurantInitialized := true;
        Commit();
    end;
}
