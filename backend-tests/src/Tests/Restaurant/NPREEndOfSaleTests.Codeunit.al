codeunit 85376 "NPR NPRE End Of Sale Tests"
{
    // [FEATURE] Waiter pad billing on end of sale

    Subtype = Test;

    var
        _RestaurantAPI: Codeunit "NPR NPRE Restaurant API";
        _POSPaymentMethod: Record "NPR POS Payment Method";
        _POSStore: Record "NPR POS Store";
        _POSUnit: Record "NPR POS Unit";
        _Assert: Codeunit "Assert";
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        _LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        _POSSession: Codeunit "NPR POS Session";
        _Initialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure AutoSaveUsesSeatingBeforePOSRestaurant()
    var
        OtherRestaurant: Record "NPR NPRE Restaurant";
        OtherProfile: Record "NPR NPRE Serv.Flow Profile";
        Location: Record "NPR NPRE Seating Location";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Setup: Codeunit "NPR POS Setup";
    begin
        // [SCENARIO] The seating's restaurant determines auto-save when a table is selected. Otherwise, the POS restaurant does.
        // [GIVEN] The POS restaurant auto-saves, another restaurant does not.
        InitializeFastFoodScenario(Seating, WaiterPad);
        _POSSession.GetSetup(Setup);
        _LibraryRestaurant.CreateServiceFlowProfile(OtherProfile);
        _LibraryRestaurant.SetAutoSaveToWaiterPadOnSaleEnd(OtherProfile.Code, false);
        _LibraryRestaurant.CreateRestaurant(OtherRestaurant, OtherProfile.Code);
        _LibraryRestaurant.CreateSeatingLocation(Location, OtherRestaurant.Code);
        _LibraryRestaurant.CreateSeating(Seating, Location.Code);

        // [THEN] The selected table takes precedence and changes are read on each call.
        _Assert.IsFalse(_RestaurantAPI.IsWaiterPadAutoSaveEnabled(Seating.Code, Setup), 'Use the table restaurant.');
        _Assert.IsTrue(_RestaurantAPI.IsWaiterPadAutoSaveEnabled('', Setup), 'Use the POS restaurant without a table.');
        _LibraryRestaurant.SetAutoSaveToWaiterPadOnSaleEnd(OtherProfile.Code, true);
        _Assert.IsTrue(_RestaurantAPI.IsWaiterPadAutoSaveEnabled(Seating.Code, Setup), 'Read the updated profile.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure AutoSaveUsesDefaultProfileWithoutRestaurant()
    var
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Setup: Codeunit "NPR POS Setup";
    begin
        // [SCENARIO] Auto-save follows the default service flow profile when neither the seating nor the POS has a restaurant.
        // [GIVEN] Neither the seating nor the POS has a restaurant.
        InitializeGlobalRestaurantSetupScenario(Seating, WaiterPad, '', '');
        _POSSession.GetSetup(Setup);
        RestaurantSetup.Get();

        // [THEN] Both paths inherit the default service flow profile.
        _Assert.IsTrue(_RestaurantAPI.IsWaiterPadAutoSaveEnabled(Seating.Code, Setup), 'Use the default for the seating.');
        _LibraryRestaurant.SetAutoSaveToWaiterPadOnSaleEnd(RestaurantSetup."Default Service Flow Profile", false);
        _Assert.IsFalse(_RestaurantAPI.IsWaiterPadAutoSaveEnabled('', Setup), 'Use the default for the POS.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleBillsOnlySelectedQuantityAfterRepeatedSave()
    var
        PostedLine: Record "NPR POS Entry Sales Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] Saving the same partial selection twice is idempotent.
        // [GIVEN] One of two units is saved to the pad.
        InitializeTableServiceScenario(Seating, Pad);
        CreateItemSaleLine(Item, 2);
        PreSetWaiterPadOnCurrentSale(Pad, Seating);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        Quantities.Add(SaleLine.SystemId, 1);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        FindWaiterPadItemLine(Pad."No.", Item."No.", PadLine);

        // [WHEN] The cashier saves the same selection and completes payment.
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        EndCurrentSale(POSEntry);

        // [THEN] The receipt covers both units and links to one billed unit on the pad.
        PostedLine.GetBySystemId(SaleLine.SystemId);
        _Assert.AreEqual(2, PostedLine.Quantity, 'Both units must be paid on the receipt.');
        PadLine.Get(PadLine."Waiter Pad No.", PadLine."Line No.");
        _Assert.AreEqual(1, PadLine.Quantity, 'Only the selected unit belongs to the pad.');
        _Assert.AreEqual(1, PadLine."Billed Quantity", 'End Sale must bill just the selected unit.');
        _Assert.AreEqual(1, PadLine."Billed Qty. (Base)", 'The billed base quantity must match the selected unit.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, PadLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OrdinaryRecalledDishBillsThePostedQuantityAfterAnIncrease()
    var
        Item: Record Item;
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
    begin
        // [SCENARIO] A normal recall uses standard billing after a quantity increase.
        // [GIVEN] The cashier recalls an ordinary dish and increases its quantity.
        InitializeTableServiceScenario(Seating, Pad);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(Pad);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        SaleLine.Validate(Quantity, 2);
        SaleLine.Modify(true);
        FindWaiterPadItemLine(Pad."No.", Item."No.", PadLine);

        // [WHEN] The sale is posted.
        EndCurrentSale(POSEntry);

        // [THEN] The pad bills the posted quantity and links to the receipt.
        PadLine.Get(PadLine."Waiter Pad No.", PadLine."Line No.");
        _Assert.AreEqual(2, PadLine."Billed Quantity", 'An ordinary transfer must keep the standard posted quantity.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, PadLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SelectionOnPartlyBilledPadPreservesTheFirstBillAndRemainingSale()
    var
        Item: Record Item;
        Seating: Record "NPR NPRE Seating";
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        FirstEntry: Record "NPR POS Entry";
        FirstLine: Record "NPR POS Sale Line";
        RecalledLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        // [SCENARIO] A partial bill protects the remaining order from selection changes.
        // [GIVEN] One unit has been billed and the remaining two have been recalled.
        InitializeTableServiceScenario(Seating, Pad);
        CreateItemSaleLine(Item, 3);
        SaveAndRecallWaiterPad(Pad);
        FindCurrentItemSaleLine(Item."No.", FirstLine);
        FirstLine.Validate(Quantity, 1);
        FirstLine.Modify(true);
        EndCurrentSale(FirstEntry);

        Pad.Get(Pad."No.");
        _LibraryRestaurant.LoadWaiterPadIntoCurrentPOSSale(_POSSession, Pad);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        FindCurrentItemSaleLine(Item."No.", RecalledLine);
        Quantities.Add(RecalledLine.SystemId, 1);
        Commit();

        // [WHEN] The cashier tries to save a selection on the same pad.
        asserterror _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] The first bill, its link and the remaining POS quantity are preserved.
        _Assert.ExpectedError('already contains billed items');
        FindWaiterPadItemLine(Pad."No.", Item."No.", PadLine);
        _Assert.AreEqual(3, PadLine.Quantity, 'The original order must remain intact.');
        _Assert.AreEqual(1, PadLine."Billed Quantity", 'The first bill must be preserved.');
        AssertExactWaiterPadLink(FirstEntry, FirstLine.SystemId, PadLine);
        RecalledLine.GetBySystemId(RecalledLine.SystemId);
        _Assert.AreEqual(2, RecalledLine.Quantity, 'Both unpaid units must remain on the sale.');
        _Assert.AreEqual(RecalledLine.SystemId, PadLine."Sale Line Retail ID", 'The recall link must be preserved.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SelectedReturnIsRejectedWithoutChangingThePad()
    var
        Item: Record Item;
        Pad: Record "NPR NPRE Waiter Pad";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        // [SCENARIO] A return cannot be saved as a positive order.
        // [GIVEN] The POS line is a return.
        InitializeTableServiceScenario(Seating, Pad);
        CreateItemSaleLine(Item, -1);
        PreSetWaiterPadOnCurrentSale(Pad, Seating);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        Quantities.Add(SaleLine.SystemId, -1);
        Commit();

        // [WHEN] The caller selects it for the pad.
        asserterror _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] The request fails without altering the empty pad or return.
        _Assert.ExpectedError('Invalid selected quantity -1 for POS line ' + Format(SaleLine.SystemId));
        _Assert.IsFalse(_RestaurantAPI.HasWaiterPadLines(Pad), 'A return cannot become a selected dish.');
        SaleLine.GetBySystemId(SaleLine.SystemId);
        _Assert.AreEqual(-1, SaleLine.Quantity, 'The original return must be preserved.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StaleSelectionPreservesPreviouslySelectedDish()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        // [SCENARIO] A stale line ID cannot replace an existing selection.
        // [GIVEN] A dish is already saved on the pad.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Quantities.Add(CreateGuid(), 1);
        Commit();

        // [WHEN] The caller submits an unknown POS line ID.
        asserterror _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] The original quantity and selection link survive the error.
        _Assert.ExpectedError('The selected items have changed');
        PadLine.Get(Pad."No.", PadLine."Line No.");
        PadLine.TestField(Quantity, 1);
        PadLine.TestField("Selected POS Line ID", SaleLine.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SelectionCannotFollowTheSameSaleToAnotherPad()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        OtherPad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        // [SCENARIO] A sale cannot carry its selection to a second pad.
        // [GIVEN] The preset pad changes after the first save.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Seating.Get(SalePOS."NPRE Pre-Set Seating Code");
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, OtherPad);
        PreSetWaiterPadOnCurrentSale(OtherPad, Seating);
        Quantities.Add(SaleLine.SystemId, 1);
        Commit();

        // [WHEN] The caller tries to save the same item on the new pad.
        asserterror _RestaurantAPI.SaveSelectedSaleLines(OtherPad, SalePOS, Quantities);

        // [THEN] The new pad stays empty and the original line keeps its link.
        _Assert.ExpectedError(Pad."No.");
        _Assert.IsFalse(_RestaurantAPI.HasWaiterPadLines(OtherPad), 'The second pad must remain empty.');
        PadLine.Get(Pad."No.", PadLine."Line No.");
        PadLine.TestField("Sale Line Retail ID", SaleLine.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleBillsOriginalSelectionAfterPadChange()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        OtherPad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] A preset pad change does not redirect billing.
        // [GIVEN] The sale points to a new pad after a dish was selected.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Seating.Get(SalePOS."NPRE Pre-Set Seating Code");
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, OtherPad);
        PreSetWaiterPadOnCurrentSale(OtherPad, Seating);

        // [WHEN] The cashier posts without saving the selection again.
        EndCurrentSale(POSEntry);

        // [THEN] The receipt links to the original dish and the new pad stays empty.
        PadLine.Get(Pad."No.", PadLine."Line No.");
        PadLine.TestField("Billed Quantity", 1);
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, PadLine);
        _Assert.IsFalse(_RestaurantAPI.HasWaiterPadLines(OtherPad), 'Changing the preset pad must not move the selected dish.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PartialSelectionReleasesOriginalSeatingAfterPadChange()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        OtherPad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        Seating: Record "NPR NPRE Seating";
        OtherSeating: Record "NPR NPRE Seating";
        SeatingLink: Record "NPR NPRE Seat.: WaiterPadLink";
        Item: Record Item;
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] A partial selection can finish on a different table.
        // [GIVEN] Two of three units were selected before switching tables.
        InitializeTableServiceScenario(Seating, Pad);
        CreateItemSaleLine(Item, 3);
        PreSetWaiterPadOnCurrentSale(Pad, Seating);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        Quantities.Add(SaleLine.SystemId, 2);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        _LibraryRestaurant.CreateSeating(OtherSeating, Seating."Seating Location");
        _LibraryRestaurant.CreateWaiterPadForSeating(OtherSeating.Code, OtherPad);
        PreSetWaiterPadOnCurrentSale(OtherPad, OtherSeating);
        SeatingLink.Get(Seating.Code, Pad."No.");
        SeatingLink.TestField(Closed, false);

        // [WHEN] The cashier finishes the sale.
        EndCurrentSale(POSEntry);

        // [THEN] The original pad bills two units and releases its seating.
        FindWaiterPadItemLine(Pad."No.", Item."No.", PadLine);
        PadLine.TestField("Billed Quantity", 2);
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, PadLine);
        AssertWaiterPadClosed(Pad);
        SeatingLink.Get(Seating.Code, Pad."No.");
        SeatingLink.TestField(Closed, true);
        AssertWaiterPadClosed(OtherPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SelectedLineRejectsChangedUnitOfMeasure()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Item: Record Item;
        ItemUnitOfMeasure: Record "Item Unit of Measure";
        Quantities: Dictionary of [Guid, Decimal];
        OriginalUnit: Code[10];
    begin
        // [SCENARIO] A selected quantity cannot be reinterpreted in another sales unit.
        // [GIVEN] The POS unit of measure changes after the first save.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        OriginalUnit := SaleLine."Unit of Measure Code";
        Item.Get(SaleLine."No.");
        _LibraryRestaurant.CreateItemSalesUnitOfMeasure(Item, ItemUnitOfMeasure, 3);
        SaleLine.Validate("Unit of Measure Code", ItemUnitOfMeasure.Code);
        SaleLine.Modify(true);
        Quantities.Add(SaleLine.SystemId, 1);
        Commit();

        // [WHEN] The caller resubmits the selection.
        asserterror _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] The save fails and the original pad unit, quantity and link remain intact.
        _Assert.ExpectedError(PadLine.FieldCaption("Unit of Measure Code"));
        PadLine.Get(Pad."No.", PadLine."Line No.");
        PadLine.TestField("Unit of Measure Code", OriginalUnit);
        PadLine.TestField("Quantity (Base)", 1);
        PadLine.TestField("Selected POS Line ID", SaleLine.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZeroedSelectionReleasesOriginalSeatingAfterPadChange()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        OtherPad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        Seating: Record "NPR NPRE Seating";
        OtherSeating: Record "NPR NPRE Seating";
        SeatingLink: Record "NPR NPRE Seat.: WaiterPadLink";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] Dropping the last selected item after a pad change frees the original table.
        // [GIVEN] The sale points to another table while the selection remains on the original pad.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Seating.Get(SalePOS."NPRE Pre-Set Seating Code");
        _LibraryRestaurant.CreateSeating(OtherSeating, Seating."Seating Location");
        _LibraryRestaurant.CreateWaiterPadForSeating(OtherSeating.Code, OtherPad);
        PreSetWaiterPadOnCurrentSale(OtherPad, OtherSeating);

        // [WHEN] The cashier sets the item to zero and posts without saving the selection again.
        ChangeQuantityAndEndSale(SaleLine, 0);

        // [THEN] The original pad is empty and both the pad and the seating link are closed.
        _Assert.IsFalse(_RestaurantAPI.HasWaiterPadLines(Pad), 'The original pad must have no items left.');
        AssertWaiterPadClosed(Pad);
        SeatingLink.Get(Seating.Code, Pad."No.");
        SeatingLink.TestField(Closed, true);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitSelectionWithoutPresetMatchBillsBothPads()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        FirstPad: Record "NPR NPRE Waiter Pad";
        SecondPad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        FirstLine: Record "NPR NPRE Waiter Pad Line";
        SecondLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        POSEntry: Record "NPR POS Entry";
        Sale: Codeunit "NPR POS Sale";
        PadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        // [SCENARIO] Another till can split the entire selection away from the preset pad.
        // [GIVEN] Each of two new pads holds one unit from the same POS line.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        SaleLine.Validate(Quantity, 2);
        SaleLine.Modify(true);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Quantities.Add(SaleLine.SystemId, 2);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        _LibraryRestaurant.CreateWaiterPadForSeating(SalePOS."NPRE Pre-Set Seating Code", FirstPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(SalePOS."NPRE Pre-Set Seating Code", SecondPad);
        FindWaiterPadItemLine(Pad."No.", SaleLine."No.", PadLine);
        PadPOSMgt.SplitWaiterPadLine(Pad, PadLine, 1, FirstPad);
        FindWaiterPadItemLine(Pad."No.", SaleLine."No.", PadLine);
        PadPOSMgt.SplitWaiterPadLine(Pad, PadLine, 1, SecondPad);
        _Assert.IsFalse(_RestaurantAPI.HasWaiterPadLines(Pad), 'The preset pad must be empty before posting.');

        // [WHEN] The original till finishes the sale without changing the preset pad.
        EndCurrentSale(POSEntry);

        // [THEN] Both pads are paid by the same receipt line and close.
        FindWaiterPadItemLine(FirstPad."No.", SaleLine."No.", FirstLine);
        FindWaiterPadItemLine(SecondPad."No.", SaleLine."No.", SecondLine);
        AssertSplitLine(FirstLine, 1);
        AssertSplitLine(SecondLine, 1);
        AssertSplitLinks(POSEntry, SaleLine.SystemId, 2, FirstLine, SecondLine);
        AssertWaiterPadClosed(FirstPad);
        AssertWaiterPadClosed(SecondPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitSelectionExcludesUnselectedQuantity()
    var
        PresetLine: Record "NPR NPRE Waiter Pad Line";
        OtherLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] End Sale bills only the selected units across the two pads, even when the customer pays for more.
        // [GIVEN] Two of three sold units are selected and split across two pads.
        CreateSplitSelection(3, SaleLine, PresetLine, OtherLine);

        // [WHEN] The cashier charges all three units.
        EndCurrentSale(POSEntry);

        // [THEN] The third unit stays off both pads.
        AssertSplitLine(PresetLine, 1);
        AssertSplitLine(OtherLine, 1);
        AssertSplitLinks(POSEntry, SaleLine.SystemId, 3, PresetLine, OtherLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitSelectionPrioritizesPresetWhenPaymentIsReduced()
    var
        OtherPad: Record "NPR NPRE Waiter Pad";
        Seating: Record "NPR NPRE Seating";
        FirstLine: Record "NPR NPRE Waiter Pad Line";
        OtherLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] End Sale bills the current preset pad first when the paid quantity is less than the split selection.
        // [GIVEN] The second pad becomes the preset after the split.
        CreateSplitSelection(2, SaleLine, FirstLine, OtherLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Seating.Get(SalePOS."NPRE Pre-Set Seating Code");
        OtherPad.Get(OtherLine."Waiter Pad No.");
        PreSetWaiterPadOnCurrentSale(OtherPad, Seating);

        // [WHEN] The cashier charges only one unit without saving the selection again.
        SaleLine.Validate(Quantity, 1);
        SaleLine.Modify(true);
        EndCurrentSale(POSEntry);

        // [THEN] Only the preset pad gets a payment and a receipt link.
        AssertSplitLine(OtherLine, 1);
        AssertSplitLine(FirstLine, 0);
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, OtherLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitSelectionBillsOnlyTheRemainingPayment()
    var
        PresetLine: Record "NPR NPRE Waiter Pad Line";
        OtherLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] The second pad receives only the fraction of the paid quantity left after billing the preset pad.
        // [GIVEN] Each pad has one selected unit.
        CreateSplitSelection(2, SaleLine, PresetLine, OtherLine);

        // [WHEN] The payment covers only half of the second unit.
        SaleLine.Validate(Quantity, 1.5);
        SaleLine.Modify(true);
        EndCurrentSale(POSEntry);

        // [THEN] The second pad receives just the balance of the posted quantity.
        AssertSplitLine(PresetLine, 1);
        AssertSplitLine(OtherLine, 0.5);
        AssertSplitLinks(POSEntry, SaleLine.SystemId, 1.5, PresetLine, OtherLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitSelectionSkipsAnAlreadyBilledLine()
    var
        PresetLine: Record "NPR NPRE Waiter Pad Line";
        OtherLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] End Sale links only the newly billed share of a split selection to the receipt.
        // [GIVEN] The preset pad's share has already been billed.
        CreateSplitSelection(2, SaleLine, PresetLine, OtherLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(PresetLine, 1);

        // [WHEN] The cashier pays the outstanding unit.
        SaleLine.Validate(Quantity, 1);
        SaleLine.Modify(true);
        EndCurrentSale(POSEntry);

        // [THEN] Only the newly paid line is linked to this receipt.
        AssertSplitLine(PresetLine, 1);
        AssertSplitLine(OtherLine, 1);
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, OtherLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitSelectionClosesAlreadyPaidOtherPadWithoutRelinking()
    var
        OtherPad: Record "NPR NPRE Waiter Pad";
        PresetLine: Record "NPR NPRE Waiter Pad Line";
        OtherLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] End Sale closes the fully paid second pad without linking it to the new receipt.
        // [GIVEN] The other pad is fully paid but still open.
        CreateSplitSelection(2, SaleLine, PresetLine, OtherLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(OtherLine, 1);
        OtherPad.Get(OtherLine."Waiter Pad No.");
        OtherPad.TestField(Closed, false);

        // [WHEN] The cashier charges the last unit on the preset pad.
        SaleLine.Validate(Quantity, 1);
        SaleLine.Modify(true);
        EndCurrentSale(POSEntry);

        // [THEN] The paid pad closes without a second charge or link.
        AssertSplitLine(PresetLine, 1);
        AssertSplitLine(OtherLine, 1);
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, PresetLine);
        AssertWaiterPadClosed(OtherPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitSelectionZeroClearsBothPads()
    var
        PresetLine: Record "NPR NPRE Waiter Pad Line";
        OtherLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
    begin
        // [SCENARIO] Setting the POS quantity to zero removes the unsent selection from both pads at End Sale.
        // [GIVEN] One unsent dish is split across two pads.
        CreateSplitSelection(2, SaleLine, PresetLine, OtherLine);

        // [WHEN] The cashier removes the entire quantity without another save.
        ChangeQuantityAndEndSale(SaleLine, 0);

        // [THEN] Neither pad retains the dish.
        _Assert.IsFalse(PresetLine.Get(PresetLine."Waiter Pad No.", PresetLine."Line No."), 'The preset share must be removed.');
        _Assert.IsFalse(OtherLine.Get(OtherLine."Waiter Pad No.", OtherLine."Line No."), 'The split share must be removed.');
    end;

    local procedure CreateSplitSelection(SoldQuantity: Decimal; var SaleLine: Record "NPR POS Sale Line"; var PresetLine: Record "NPR NPRE Waiter Pad Line"; var OtherLine: Record "NPR NPRE Waiter Pad Line")
    var
        Pad: Record "NPR NPRE Waiter Pad";
        OtherPad: Record "NPR NPRE Waiter Pad";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        PadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        CreateSaleWithSelectedDish(Pad, PresetLine, SaleLine);
        SaleLine.Validate(Quantity, SoldQuantity);
        SaleLine.Modify(true);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Quantities.Add(SaleLine.SystemId, 2);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        _LibraryRestaurant.CreateWaiterPadForSeating(SalePOS."NPRE Pre-Set Seating Code", OtherPad);
        PresetLine.Get(Pad."No.", PresetLine."Line No.");
        PadPOSMgt.SplitWaiterPadLine(Pad, PresetLine, 1, OtherPad);
        FindWaiterPadItemLine(OtherPad."No.", SaleLine."No.", OtherLine);
    end;

    local procedure AssertSplitLine(PadLine: Record "NPR NPRE Waiter Pad Line"; ExpectedBilled: Decimal)
    begin
        PadLine.Get(PadLine."Waiter Pad No.", PadLine."Line No.");
        PadLine.TestField(Quantity, 1);
        PadLine.TestField("Billed Quantity", ExpectedBilled);
        PadLine.TestField("Billed Qty. (Base)", ExpectedBilled);
        _Assert.IsTrue(IsNullGuid(PadLine."Sale Line Retail ID"), 'The original sale line must be detached.');
        _Assert.IsTrue(IsNullGuid(PadLine."Selected POS Line ID"), 'The selection must be released.');
    end;

    local procedure AssertSplitLinks(POSEntry: Record "NPR POS Entry"; SourceLineId: Guid; SoldQuantity: Decimal; FirstLine: Record "NPR NPRE Waiter Pad Line"; SecondLine: Record "NPR NPRE Waiter Pad Line")
    var
        PostedLine: Record "NPR POS Entry Sales Line";
        Link: Record "NPR POS Entry Waiter Pad Link";
    begin
        PostedLine.GetBySystemId(SourceLineId);
        PostedLine.TestField("POS Entry No.", POSEntry."Entry No.");
        PostedLine.TestField(Quantity, SoldQuantity);
        Link.SetRange("POS Entry No.", POSEntry."Entry No.");
        Link.SetRange("POS Entry Sales Line No.", PostedLine."Line No.");
        _Assert.AreEqual(2, Link.Count(), 'Each paid share must have one receipt link.');
        Link.Get(POSEntry."Entry No.", PostedLine."Line No.", FirstLine."Waiter Pad No.", FirstLine."Line No.");
        Link.Get(POSEntry."Entry No.", PostedLine."Line No.", SecondLine."Waiter Pad No.", SecondLine."Line No.");
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZeroedSelectionRemovesAttachedCommentBeforeRecall()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        Note: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        RemainingItem: Record Item;
        RemainingLine: Record "NPR NPRE Waiter Pad Line";
        AddOn: Record "NPR NpIa Item AddOn";
    begin
        // [SCENARIO] A comment must leave with its zeroed parent.
        // [GIVEN] The selected dish has an attached note and the pad holds another item.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _LibraryRestaurant.CreateItemAddon(AddOn);
        _LibraryRestaurant.AddWaiterPadAttachedComment(Pad."No.", 'No onions', PadLine, Note);
        Note."AddOn No." := AddOn."No.";
        Note."Sale Retail ID" := PadLine."Sale Retail ID";
        Note.Modify();
        CreateSaleItem(RemainingItem);
        _LibraryRestaurant.AddWaiterPadLine(Pad."No.", RemainingItem."No.", 1, 0, RemainingLine);

        // [WHEN] The cashier sets the selected quantity to zero and posts.
        ChangeQuantityAndEndSale(SaleLine, 0);

        // [THEN] The remaining item can be recalled without the orphaned note.
        Pad.Get(Pad."No.");
        Pad.TestField(Closed, false);
        _LibraryRestaurant.LoadWaiterPadIntoCurrentPOSSale(_POSSession, Pad);
        FindCurrentItemSaleLine(RemainingItem."No.", SaleLine);
        SaleLine.TestField(Quantity, 1);
        _Assert.IsFalse(Note.Get(Pad."No.", Note."Line No."), 'The removed dish must not leave an attached comment.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OverSelectionPreservesTheSavedQuantity()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        // [SCENARIO] The selection cannot exceed the POS quantity.
        // [GIVEN] One unit is already selected.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Quantities.Add(SaleLine.SystemId, SaleLine.Quantity + 1);
        Commit();

        // [WHEN] The caller requests more units than the sale contains.
        asserterror _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] The error preserves the previous quantity and link.
        _Assert.ExpectedError('The selected items have changed');
        PadLine.Get(Pad."No.", PadLine."Line No.");
        PadLine.TestField(Quantity, 1);
        PadLine.TestField("Selected POS Line ID", SaleLine.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PostingLessThanSelectedBillsOnlyThePaidSalesUnit()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        Item: Record Item;
        ItemUnitOfMeasure: Record "Item Unit of Measure";
        Quantities: Dictionary of [Guid, Decimal];
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] Billing respects the conversion between sales and base units.
        // [GIVEN] A selection uses a sales unit containing multiple base units.
        InitializeTableServiceScenario(Seating, Pad);
        CreateSaleItem(Item);
        _LibraryRestaurant.CreateItemSalesUnitOfMeasure(Item, ItemUnitOfMeasure, 3);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 4);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        SaleLine.Validate("Unit of Measure Code", ItemUnitOfMeasure.Code);
        SaleLine.Modify(true);
        PreSetWaiterPadOnCurrentSale(Pad, Seating);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        Quantities.Add(SaleLine.SystemId, 2);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        FindWaiterPadItemLine(Pad."No.", Item."No.", PadLine);
        PadLine.TestField("Quantity (Base)", 6);

        // [WHEN] The cashier reduces the quantity and posts without resaving.
        SaleLine.Validate(Quantity, 1);
        SaleLine.Modify(true);
        EndCurrentSale(POSEntry);

        // [THEN] The billed sales and base quantities agree with the receipt.
        PadLine.Get(Pad."No.", PadLine."Line No.");
        PadLine.TestField(Quantity, 2);
        PadLine.TestField("Billed Quantity", 1);
        PadLine.TestField("Billed Qty. (Base)", 3);
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, PadLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleRemovesZeroedSelectionWithoutResync()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
    begin
        // [SCENARIO] End Sale handles a zero quantity without a second save.
        // [GIVEN] An unsent dish is selected.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);

        // [WHEN] The cashier zeroes it and finishes the sale.
        ChangeQuantityAndEndSale(SaleLine, 0);

        // [THEN] The dish leaves the pad.
        _Assert.IsFalse(PadLine.Get(Pad."No.", PadLine."Line No."), 'The zeroed dish must be removed from the pad.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleReleasesReturnedSentDishWithoutResync()
    var
        KitchenOrder: Record "NPR NPRE Kitchen Order";
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
    begin
        // [SCENARIO] A returned dish must no longer be prepared.
        // [GIVEN] A selected dish has an active kitchen request.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _LibraryRestaurant.SendWaiterPadToKitchen(Pad);
        PadLine.CalcFields("Kitchen Order Sent");
        _Assert.IsTrue(PadLine."Kitchen Order Sent", 'The dish must be sent before the return.');

        _LibraryRestaurant.FindKitchenRequestsForPad(Pad."No.", KitchenRequest);
        KitchenRequest.FindFirst();

        // [WHEN] The cashier posts a return without saving again.
        ChangeQuantityAndEndSale(SaleLine, -1);

        // [THEN] The kitchen request is cancelled and the pad line is released without billing.
        KitchenRequest.Get(KitchenRequest."Request No.");
        KitchenRequest.TestField("Line Status", KitchenRequest."Line Status"::Cancelled);
        KitchenOrder.Get(KitchenRequest."Order ID");
        KitchenOrder.TestField("Order Status", KitchenOrder."Order Status"::Cancelled);

        PadLine.Get(Pad."No.", PadLine."Line No.");
        _Assert.AreEqual(0, PadLine.Quantity, 'The returned dish must no longer be ordered.');
        _Assert.AreEqual(0, PadLine."Billed Quantity", 'The return must not be billed on the pad.');
        _Assert.IsTrue(IsNullGuid(PadLine."Sale Line Retail ID"), 'The retained line must not reference the receipt line.');
        _Assert.IsTrue(IsNullGuid(PadLine."Selected POS Line ID"), 'The retained line must no longer be selected.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleReleasesZeroedSelectionOnClosedPad()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        Profile: Record "NPR NPRE Serv.Flow Profile";
        PadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
    begin
        // [SCENARIO] A zero quantity must not reopen a closed pad.
        // [GIVEN] The pad closes after the dish is sent.
        CreateSaleWithSelectedDish(Pad, PadLine, SaleLine);
        _LibraryRestaurant.GetPOSUnitServiceFlowProfile(_POSUnit, Profile);
        _LibraryRestaurant.SetServiceFlowWaiterPadClosing(Profile.Code, Profile."Close Waiter Pad On"::"Pre-Receipt", false);
        _LibraryRestaurant.SendWaiterPadToKitchen(Pad);
        Pad.Get(Pad."No.");
        _LibraryRestaurant.MarkWaiterPadPreReceiptPrinted(Pad);
        PadMgt.TryCloseWaiterPad(Pad, false, "NPR NPRE W/Pad Closing Reason"::Undefined);
        Pad.Get(Pad."No.");
        Pad.TestField(Closed, true);

        // [WHEN] The cashier zeroes the dish and posts without saving again.
        ChangeQuantityAndEndSale(SaleLine, 0);

        // [THEN] The pad stays closed and the historical line loses its selection links.
        Pad.Get(Pad."No.");
        Pad.TestField(Closed, true);
        PadLine.Get(Pad."No.", PadLine."Line No.");
        _Assert.AreEqual(1, PadLine.Quantity, 'End Sale must preserve the quantity on the closed pad.');
        _Assert.AreEqual(0, PadLine."Billed Quantity", 'The zeroed dish must not be billed.');
        _Assert.IsTrue(IsNullGuid(PadLine."Sale Line Retail ID"), 'The closed pad line must be detached from the receipt.');
        _Assert.IsTrue(IsNullGuid(PadLine."Selected POS Line ID"), 'The closed pad line must no longer be selected.');
    end;

    local procedure CreateSaleWithSelectedDish(var Pad: Record "NPR NPRE Waiter Pad"; var PadLine: Record "NPR NPRE Waiter Pad Line"; var SaleLine: Record "NPR POS Sale Line")
    var
        Dish: Record Item;
        OtherItem: Record Item;
        Seating: Record "NPR NPRE Seating";
        SalePOS: Record "NPR POS Sale";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        InitializeFastFoodScenario(Seating, Pad);
        CreateItemSaleLine(OtherItem, 2);
        CreateSaleItem(Dish);
        _LibraryRestaurant.SetupItemForKitchenOrders(Dish);
        _LibraryPOSMock.CreateItemLine(_POSSession, Dish."No.", 1);
        PreSetWaiterPadOnCurrentSale(Pad, Seating);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        FindCurrentItemSaleLine(Dish."No.", SaleLine);
        Quantities.Add(SaleLine.SystemId, 1);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        FindWaiterPadItemLine(Pad."No.", Dish."No.", PadLine);
    end;

    local procedure ChangeQuantityAndEndSale(var SaleLine: Record "NPR POS Sale Line"; NewQuantity: Decimal)
    var
        POSEntry: Record "NPR POS Entry";
        PostedLine: Record "NPR POS Entry Sales Line";
        Link: Record "NPR POS Entry Waiter Pad Link";
    begin
        SaleLine.GetBySystemId(SaleLine.SystemId);
        SaleLine.Validate(Quantity, NewQuantity);
        SaleLine.Modify(true);
        EndCurrentSale(POSEntry);

        PostedLine.GetBySystemId(SaleLine.SystemId);
        _Assert.AreEqual(POSEntry."Entry No.", PostedLine."POS Entry No.", 'The line must post on the original sale.');
        _Assert.AreEqual(NewQuantity, PostedLine.Quantity, 'The receipt must reflect the final POS quantity.');
        Link.SetRange("POS Entry No.", POSEntry."Entry No.");
        Link.SetRange("POS Entry Sales Line No.", PostedLine."Line No.");
        _Assert.IsTrue(Link.IsEmpty(), 'The invalidated selection must not create a billing link.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DeselectedSentDishPostsWithoutBillingItsRetainedPadLine()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        RemovedLine: Record "NPR NPRE Waiter Pad Line";
        SalePOS: Record "NPR POS Sale";
        SaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
        PostedLine: Record "NPR POS Entry Sales Line";
        Link: Record "NPR POS Entry Waiter Pad Link";
    begin
        // [SCENARIO] A cancelled kitchen line must not be billed.
        // [GIVEN] The cashier deselects a sent dish but keeps it in the basket.
        DeselectSentDish(Pad, RemovedLine, SalePOS, SaleLine);

        // [WHEN] The sale is posted.
        EndCurrentSale(POSEntry);

        // [THEN] The receipt includes the item without linking to the retained pad line.
        PostedLine.GetBySystemId(SaleLine.SystemId);
        _Assert.AreEqual(POSEntry."Entry No.", PostedLine."POS Entry No.", 'The dish must post on the original sale.');
        _Assert.AreEqual(SaleLine.Quantity, PostedLine.Quantity, 'The customer must pay for the dish.');
        RemovedLine.Get(RemovedLine."Waiter Pad No.", RemovedLine."Line No.");
        _Assert.AreEqual(0, RemovedLine."Billed Quantity", 'The removed dish must stay unbilled on the pad.');
        Link.SetRange("POS Entry No.", POSEntry."Entry No.");
        Link.SetRange("POS Entry Sales Line No.", PostedLine."Line No.");
        _Assert.IsTrue(Link.IsEmpty(), 'The posted dish must have no waiter-pad billing link.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReselectedSentDishKeepsItsKitchenRequestAndBillingLink()
    var
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        RequestNo: BigInteger;
        Pad: Record "NPR NPRE Waiter Pad";
        RemovedLine: Record "NPR NPRE Waiter Pad Line";
        Quantities: Dictionary of [Guid, Decimal];
        SelectedLine: Record "NPR NPRE Waiter Pad Line";
        SalePOS: Record "NPR POS Sale";
        SaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
    begin
        // [SCENARIO] Reselecting a sent dish reuses its kitchen request.
        // [GIVEN] A sent dish is deselected and its request is retained.
        DeselectSentDish(Pad, RemovedLine, SalePOS, SaleLine);
        _LibraryRestaurant.FindKitchenRequestsForPad(Pad."No.", KitchenRequest);
        KitchenRequest.FindFirst();
        RequestNo := KitchenRequest."Request No.";

        // [WHEN] The caller saves the dish twice after reselecting it.
        Quantities.Add(SaleLine.SystemId, SaleLine.Quantity);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] One line remains with the original request.
        SelectedLine.SetRange("Waiter Pad No.", Pad."No.");
        SelectedLine.SetRange("Sale Line Retail ID", SaleLine.SystemId);
        _Assert.AreEqual(1, SelectedLine.Count(), 'Reselecting and syncing again must create only one active pad line.');
        SelectedLine.FindFirst();
        _Assert.IsFalse(_LibraryRestaurant.SendWaiterPadToKitchen(Pad, false), 'Restoring the same dish must not dispatch another order.');
        KitchenRequest.Get(RequestNo);
        _Assert.AreNotEqual(KitchenRequest."Line Status"::Cancelled, KitchenRequest."Line Status", 'The original kitchen request must stay active.');
        SelectedLine.TestField("Line No.", RemovedLine."Line No.");

        // [WHEN] The cashier posts the sale.
        EndCurrentSale(POSEntry);

        // [THEN] The receipt links to the reselected line.
        SelectedLine.Get(Pad."No.", SelectedLine."Line No.");
        _Assert.AreEqual(SaleLine.Quantity, SelectedLine."Billed Quantity", 'Only the reselected line must be billed.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, SelectedLine);
    end;

    local procedure DeselectSentDish(var Pad: Record "NPR NPRE Waiter Pad"; var RemovedLine: Record "NPR NPRE Waiter Pad Line"; var SalePOS: Record "NPR POS Sale"; var SaleLine: Record "NPR POS Sale Line")
    var
        Item: Record Item;
        Seating: Record "NPR NPRE Seating";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        InitializeFastFoodScenario(Seating, Pad);
        CreateSaleItem(Item);
        _LibraryRestaurant.SetupItemForKitchenOrders(Item);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 2);
        PreSetWaiterPadOnCurrentSale(Pad, Seating);
        _POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        Quantities.Add(SaleLine.SystemId, SaleLine.Quantity);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        _LibraryRestaurant.SendWaiterPadToKitchen(Pad);
        FindWaiterPadItemLine(Pad."No.", Item."No.", RemovedLine);
        RemovedLine.CalcFields("Kitchen Order Sent");
        _Assert.IsTrue(RemovedLine."Kitchen Order Sent", 'The dish must have reached the kitchen before deselection.');

        Clear(Quantities);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        RemovedLine.Get(RemovedLine."Waiter Pad No.", RemovedLine."Line No.");
        _Assert.AreEqual(0, RemovedLine.Quantity, 'The sent dish must remain on the pad at zero quantity.');
        _Assert.IsTrue(IsNullGuid(RemovedLine."Sale Line Retail ID"), 'Deselection must release the live POS line.');
        SaleLine.GetBySystemId(SaleLine.SystemId);
        _Assert.AreEqual(2, SaleLine.Quantity, 'Deselection must preserve the original basket.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_FullBill_BillsEveryWaiterPadLineAndLinksItToThePostedLine()
    var
        FirstItem: Record Item;
        FirstSaleLine: Record "NPR POS Sale Line";
        FirstWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSEntry: Record "NPR POS Entry";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        Seating: Record "NPR NPRE Seating";
        SecondItem: Record Item;
        SecondSaleLine: Record "NPR POS Sale Line";
        SecondWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        // [SCENARIO] Paying an order in full bills every line of the waiter pad and closes it

        // [GIVEN] A waiter pad ordering 3 of one item and 1 of another, recalled onto a bill
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(FirstItem, 3);
        CreateItemSaleLine(SecondItem, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(FirstItem."No.", FirstSaleLine);
        FindCurrentItemSaleLine(SecondItem."No.", SecondSaleLine);
        FindWaiterPadItemLine(WaiterPad."No.", FirstItem."No.", FirstWaiterPadLine);
        FindWaiterPadItemLine(WaiterPad."No.", SecondItem."No.", SecondWaiterPadLine);

        // [WHEN] The bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] Both waiter-pad lines are billed for their whole ordered quantity
        FirstWaiterPadLine.Get(WaiterPad."No.", FirstWaiterPadLine."Line No.");
        SecondWaiterPadLine.Get(WaiterPad."No.", SecondWaiterPadLine."Line No.");
        _Assert.AreEqual(3, FirstWaiterPadLine."Billed Quantity", 'The first waiter-pad line was not billed in full.');
        _Assert.AreEqual(3, FirstWaiterPadLine."Billed Qty. (Base)", 'The first waiter-pad base quantity was not billed in full.');
        _Assert.AreEqual(1, SecondWaiterPadLine."Billed Quantity", 'The second waiter-pad line was not billed in full.');
        _Assert.AreEqual(1, SecondWaiterPadLine."Billed Qty. (Base)", 'The second waiter-pad base quantity was not billed in full.');

        // [THEN] Each posted line is linked to the waiter-pad line it billed, and to nothing else
        AssertExactWaiterPadLink(POSEntry, FirstSaleLine.SystemId, FirstWaiterPadLine);
        AssertExactWaiterPadLink(POSEntry, SecondSaleLine.SystemId, SecondWaiterPadLine);
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSWaiterPadLink.SetRange("Waiter Pad No.", WaiterPad."No.");
        _Assert.AreEqual(2, POSWaiterPadLink.Count(), 'The POS entry must contain exactly two waiter-pad links.');

        // [THEN] The waiter pad is closed as a finished sale
        AssertWaiterPadClosed(WaiterPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_PartialBill_BillsOnlyTheSoldQuantityAndKeepsThePadOpen()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] Billing fewer units than were ordered leaves the rest of the order on an open waiter pad

        // [GIVEN] A waiter pad ordering 3 units, of which only 1 is put on the bill
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 3);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        SaleLine.Validate(Quantity, 1);
        SaleLine.Modify(true);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);

        // [WHEN] The bill is paid
        EndCurrentSale(POSEntry);

        // [THEN] Only the billed unit is recorded, and the ordered quantity is untouched
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(3, WaiterPadLine.Quantity, 'Partial billing must not change the ordered waiter-pad quantity.');
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'The waiter-pad line must record the partial billed quantity.');
        _Assert.AreEqual(1, WaiterPadLine."Billed Qty. (Base)", 'The waiter-pad line must record the partial billed base quantity.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);

        // [THEN] The waiter pad stays open for the remaining units
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad.Closed, 'A partly billed waiter pad must remain open.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_SecondPartialBill_AccumulatesOnTopOfTheFirstAndClosesThePad()
    var
        FirstPOSEntry: Record "NPR POS Entry";
        FirstSaleLine: Record "NPR POS Sale Line";
        Item: Record Item;
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        SecondPOSEntry: Record "NPR POS Entry";
        SecondSaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] A split bill is paid over two separate sales that together settle the whole waiter pad

        // [GIVEN] A waiter pad ordering 3 units of which 1 has already been billed and paid
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 3);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(Item."No.", FirstSaleLine);
        FirstSaleLine.Validate(Quantity, 1);
        FirstSaleLine.Modify(true);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        EndCurrentSale(FirstPOSEntry);
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'Test prerequisite: the first partial bill must be recorded.');
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad.Closed, 'Test prerequisite: the waiter pad must still be open.');

        // [WHEN] The waiter pad is recalled and the remaining units are paid
        _LibraryRestaurant.LoadWaiterPadIntoCurrentPOSSale(_POSSession, WaiterPad);
        FindCurrentItemSaleLine(Item."No.", SecondSaleLine);
        _Assert.AreEqual(2, SecondSaleLine.Quantity, 'The second bill must load the remaining waiter-pad quantity.');
        EndCurrentSale(SecondPOSEntry);

        // [THEN] The billed quantity of the two bills adds up to the whole order
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(3, WaiterPadLine."Billed Quantity", 'The second bill must accumulate with the first bill.');
        _Assert.AreEqual(3, WaiterPadLine."Billed Qty. (Base)", 'The accumulated billed base quantity is incorrect.');

        // [THEN] Both bills are separate POS entries, each linked to the same waiter-pad line
        _Assert.AreNotEqual(FirstPOSEntry."Entry No.", SecondPOSEntry."Entry No.", 'The partial bills must create separate POS entries.');
        AssertExactWaiterPadLink(FirstPOSEntry, FirstSaleLine.SystemId, WaiterPadLine);
        AssertExactWaiterPadLink(SecondPOSEntry, SecondSaleLine.SystemId, WaiterPadLine);
        POSWaiterPadLink.SetRange("Waiter Pad No.", WaiterPad."No.");
        POSWaiterPadLink.SetRange("Waiter Pad Line No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(2, POSWaiterPadLink.Count(), 'The waiter-pad line must have exactly two billing links.');

        // [THEN] The fully settled waiter pad is closed
        AssertWaiterPadClosed(WaiterPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_ManyWaiterPadLines_BillsEachOfThemExactlyOnce()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        Seating: Record "NPR NPRE Seating";
        TempWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary;
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        LineIndex: Integer;
    begin
        // [SCENARIO] Every line of a larger order is billed once - none is skipped and none is billed twice

        // [GIVEN] A waiter pad with five item lines of differing quantities, recalled onto a bill
        InitializeTableServiceScenario(Seating, WaiterPad);
        for LineIndex := 1 to 5 do begin
            Clear(Item);
            CreateItemSaleLine(Item, LineIndex);
        end;
        SaveAndRecallWaiterPad(WaiterPad);
        CopyWaiterPadItemLines(WaiterPad."No.", TempWaiterPadLine);
        _Assert.AreEqual(5, TempWaiterPadLine.Count(), 'The arranged waiter pad must contain exactly five item lines.');

        // [WHEN] The bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] Every line is billed for exactly its ordered quantity and linked once
        TempWaiterPadLine.FindSet();
        repeat
            WaiterPadLine.Get(TempWaiterPadLine."Waiter Pad No.", TempWaiterPadLine."Line No.");
            _Assert.AreEqual(WaiterPadLine.Quantity, WaiterPadLine."Billed Quantity", 'A waiter-pad line was skipped or billed more than once.');
            AssertExactWaiterPadLink(POSEntry, TempWaiterPadLine."Sale Line Retail ID", WaiterPadLine);
        until TempWaiterPadLine.Next() = 0;
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSWaiterPadLink.SetRange("Waiter Pad No.", WaiterPad."No.");
        _Assert.AreEqual(5, POSWaiterPadLink.Count(), 'The POS entry must have exactly five waiter-pad links.');
        AssertWaiterPadClosed(WaiterPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_SharedSaleLineId_BillsOnlyTheFirstMatchingWaiterPadLine()
    var
        FirstWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        SecondWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        SplitWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] One posted sale line bills only the first matching waiter-pad line after a split

        // [GIVEN] A recalled line split across two pads retains the same sale-line ID on both halves
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 2);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, SplitWaiterPad);
        WaiterPadPOSMgt.SplitWaiterPadLine(WaiterPad, WaiterPadLine, 1, SplitWaiterPad);
        SaleLine.Validate(Quantity, 1);
        SaleLine.Modify(true);

        WaiterPadLine.Reset();
        WaiterPadLine.SetCurrentKey("Sale Line Retail ID");
        WaiterPadLine.SetRange("Sale Line Retail ID", SaleLine.SystemId);
        _Assert.AreEqual(2, WaiterPadLine.Count(), 'The split must leave two waiter-pad lines linked to one sale line.');
        WaiterPadLine.FindFirst();
        FirstWaiterPadLine := WaiterPadLine;
        WaiterPadLine.Next();
        SecondWaiterPadLine := WaiterPadLine;

        // [WHEN] One half is paid
        EndCurrentSale(POSEntry);

        // [THEN] The first match is billed and linked once; the other half remains unbilled
        FirstWaiterPadLine.Get(FirstWaiterPadLine."Waiter Pad No.", FirstWaiterPadLine."Line No.");
        SecondWaiterPadLine.Get(SecondWaiterPadLine."Waiter Pad No.", SecondWaiterPadLine."Line No.");
        _Assert.AreEqual(1, FirstWaiterPadLine."Billed Quantity", 'The first matching waiter-pad line must be billed.');
        _Assert.AreEqual(0, SecondWaiterPadLine."Billed Quantity", 'The same posted line must not bill a second waiter-pad line.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, FirstWaiterPadLine);
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        _Assert.AreEqual(1, POSWaiterPadLink.Count(), 'One posted sale line must create exactly one waiter-pad link.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DatabaseGuidFilter_OneThousandTerms_SelectsLastMatchingWaiterPadLine()
    var
        DecoyWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        FilterGuid: Guid;
        MatchingGuid: Guid;
        FilterString: Text;
        GuidIndex: Integer;
    begin
        // [SCENARIO] The database accepts the same 1,000-term GUID filter shape used by end-of-sale billing

        // [GIVEN] A waiter-pad line whose sale-line ID is the last of 1,000 GUIDs and a decoy outside the filter
        MatchingGuid := CreateGuid();
        WaiterPad.Init();
        WaiterPad."No." := CopyStr(Format(CreateGuid()), 1, MaxStrLen(WaiterPad."No."));
        WaiterPad.Insert();

        WaiterPadLine.Init();
        WaiterPadLine."Waiter Pad No." := WaiterPad."No.";
        WaiterPadLine."Line No." := 10000;
        WaiterPadLine."Register No." := 'FILTER';
        WaiterPadLine."Sale Line Retail ID" := MatchingGuid;
        WaiterPadLine.Insert();

        DecoyWaiterPadLine.Init();
        DecoyWaiterPadLine."Waiter Pad No." := WaiterPadLine."Waiter Pad No.";
        DecoyWaiterPadLine."Line No." := 20000;
        DecoyWaiterPadLine."Register No." := 'FILTER';
        DecoyWaiterPadLine."Sale Line Retail ID" := CreateGuid();
        DecoyWaiterPadLine.Insert();

        for GuidIndex := 1 to 1000 do begin
            if GuidIndex = 1000 then
                FilterGuid := MatchingGuid
            else
                FilterGuid := CreateGuid();
            if FilterString <> '' then
                FilterString += '|';
            FilterString += Format(FilterGuid);
        end;

        // [WHEN] The same filter shape used by end-of-sale billing is applied to the database table
        WaiterPadLine.Reset();
        WaiterPadLine.SetCurrentKey("Sale Line Retail ID");
        WaiterPadLine.SetFilter("Sale Line Retail ID", FilterString);

        // [THEN] The matching waiter-pad line is found without truncating the filter
        _Assert.AreEqual(1, WaiterPadLine.Count(), 'The 1,000-GUID filter must select only the matching waiter-pad line.');
        _Assert.IsTrue(WaiterPadLine.FindFirst(), 'The 1,000-GUID filter did not find the matching waiter-pad line.');
        _Assert.AreEqual(MatchingGuid, WaiterPadLine."Sale Line Retail ID", 'The 1,000-GUID filter found the wrong waiter-pad line.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_UoMFactorChangedAfterOrdering_BillsUsingTheHistoricalFactor()
    var
        Item: Record Item;
        ItemUnitOfMeasure: Record "Item Unit of Measure";
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] When the sales unit of measure is redefined between ordering and billing, the base quantity is what reconciles the two

        // [GIVEN] An order taken at 2 units per sales unit of measure
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateSaleItem(Item);
        _LibraryRestaurant.CreateItemSalesUnitOfMeasure(Item, ItemUnitOfMeasure, 2);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        SaleLine.Validate("Unit of Measure Code", ItemUnitOfMeasure.Code);
        SaleLine.Modify(true);
        SaveAndStartNewSale(WaiterPad);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        _Assert.AreEqual(2, WaiterPadLine."Qty. per Unit of Measure", 'The waiter-pad line must retain the original UOM factor.');

        // [GIVEN] The unit of measure is redefined to 3 units before the order is recalled
        _LibraryRestaurant.SetItemUnitOfMeasureFactor(ItemUnitOfMeasure, 3);
        _LibraryRestaurant.LoadWaiterPadIntoCurrentPOSSale(_POSSession, WaiterPad);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        _Assert.AreEqual(3, SaleLine."Qty. per Unit of Measure", 'The reloaded sale line must use the changed UOM factor.');
        _Assert.AreEqual(3, SaleLine."Quantity (Base)", 'The reloaded sale line base quantity is incorrect.');

        // [WHEN] The bill is paid
        EndCurrentSale(POSEntry);

        // [THEN] The waiter pad keeps its historical factor and converts the posted base quantity through it
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(2, WaiterPadLine."Qty. per Unit of Measure", 'Billing must not rewrite the waiter-pad historical UOM factor.');
        _Assert.AreEqual(3, WaiterPadLine."Billed Qty. (Base)", 'The posted base quantity must be accumulated on the waiter-pad line.');
        _Assert.AreEqual(1.5, WaiterPadLine."Billed Quantity", 'The billed quantity must be converted with the waiter-pad historical UOM factor.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_ZeroQuantityLine_IsLinkedButNotBilled()
    var
        PaidItem: Record Item;
        POSEntry: Record "NPR POS Entry";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        ZeroedItem: Record Item;
        ZeroedSaleLine: Record "NPR POS Sale Line";
    begin
        // [SCENARIO] A line whose quantity is taken down to zero before payment is recorded as handled without being billed

        // [GIVEN] A recalled waiter pad with a paid line and a second line zeroed out on the bill
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(PaidItem, 1);
        CreateItemSaleLine(ZeroedItem, 2);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(ZeroedItem."No.", ZeroedSaleLine);
        ZeroedSaleLine.Validate(Quantity, 0);
        ZeroedSaleLine.Modify(true);
        FindWaiterPadItemLine(WaiterPad."No.", ZeroedItem."No.", WaiterPadLine);

        // [WHEN] The bill is paid
        EndCurrentSale(POSEntry);

        // [THEN] The zeroed line is linked to its posted line but its billed quantity stays at zero
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(0, WaiterPadLine."Billed Quantity", 'A zero-quantity line must not be billed.');
        _Assert.AreEqual(0, WaiterPadLine."Billed Qty. (Base)", 'A zero-quantity line must not be billed in base quantity.');
        AssertExactWaiterPadLink(POSEntry, ZeroedSaleLine.SystemId, WaiterPadLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_ItemAddedStraightToTheBill_IsPostedWithoutAWaiterPadLink()
    var
        OrderedItem: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        Seating: Record "NPR NPRE Seating";
        WalkInItem: Record Item;
        WalkInSaleLine: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        // [SCENARIO] An item rung up straight onto the bill is sold normally but does not belong to the waiter pad

        // [GIVEN] A recalled waiter pad with one ordered item, plus an item added directly to the bill
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(OrderedItem, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        CreateItemSaleLine(WalkInItem, 1);
        FindCurrentItemSaleLine(WalkInItem."No.", WalkInSaleLine);

        // [WHEN] The bill is paid
        EndCurrentSale(POSEntry);

        // [THEN] The directly added item is posted but is linked to no waiter-pad line
        POSEntrySalesLine.GetBySystemId(WalkInSaleLine.SystemId);
        _Assert.AreEqual(POSEntry."Entry No.", POSEntrySalesLine."POS Entry No.", 'The directly added item was not posted with the bill.');
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSWaiterPadLink.SetRange("POS Entry Sales Line No.", POSEntrySalesLine."Line No.");
        _Assert.IsTrue(POSWaiterPadLink.IsEmpty(), 'An item added straight to the bill must not be linked to the waiter pad.');

        // [THEN] Only the ordered item is linked to the waiter pad
        POSWaiterPadLink.SetRange("POS Entry Sales Line No.");
        POSWaiterPadLink.SetRange("Waiter Pad No.", WaiterPad."No.");
        _Assert.AreEqual(1, POSWaiterPadLink.Count(), 'Only the recalled waiter-pad line may be linked to the POS entry.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_POSUnitWithoutARestaurant_PostsWithoutAnyWaiterPadWork()
    var
        Item: Record Item;
        NonRestaurantPOSUnit: Record "NPR POS Unit";
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] A sale on a POS unit that is not part of a restaurant posts as an ordinary sale

        // [GIVEN] A restaurant exists in the database, and a POS unit that is not attached to it
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateNonRestaurantPOSUnit(NonRestaurantPOSUnit);
        _POSSession.ClearAll();
        Clear(_POSSession);
        _LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, NonRestaurantPOSUnit, POSSale);
        CreateSaleItem(Item);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);
        FindCurrentItemSaleLine(Item."No.", SaleLine);

        // [WHEN] The sale is paid
        EndCurrentSale(POSEntry);

        // [THEN] The line is posted, and no waiter-pad link is produced anywhere on the entry
        POSEntrySalesLine.GetBySystemId(SaleLine.SystemId);
        _Assert.AreEqual(POSEntry."Entry No.", POSEntrySalesLine."POS Entry No.", 'The sale line was not posted.');
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        _Assert.IsTrue(POSWaiterPadLink.IsEmpty(), 'A sale on a non-restaurant POS unit must not create waiter-pad links.');

        // [THEN] The unrelated waiter pad is left untouched
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad.Closed, 'A sale on a non-restaurant POS unit must not close another unit''s waiter pad.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_FastFoodPadCreatedDuringTheSale_IsBilledAndClosed()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
    begin
        // [SCENARIO] In a fast-food flow the order is sent to the kitchen from the open sale, and paying it bills and closes the pad

        // [GIVEN] An open fast-food sale of a kitchen-routed item, pre-set to a waiter pad and seating
        InitializeFastFoodScenario(Seating, WaiterPad);
        CreateSaleItem(Item);
        _LibraryRestaurant.SetupItemForKitchenOrders(Item);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 2);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        PreSetWaiterPadOnCurrentSale(WaiterPad, Seating);

        // [GIVEN] The serving is requested, which moves the sale line onto the waiter pad
        _LibraryRestaurant.RunWaiterPadAction(_POSSession, WPadAction::"Request Next Serving", false);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        _Assert.AreEqual(SaleLine.SystemId, WaiterPadLine."Sale Line Retail ID", 'The fast-food waiter-pad line is not linked to the active POS sale line.');

        // [WHEN] The sale is paid
        EndCurrentSale(POSEntry);

        // [THEN] The waiter-pad line is billed, linked, and the pad is closed
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(2, WaiterPadLine."Billed Quantity", 'The fast-food waiter-pad line was not billed on end of sale.');
        _Assert.AreEqual(2, WaiterPadLine."Billed Qty. (Base)", 'The fast-food waiter-pad base quantity was not billed on end of sale.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);
        AssertWaiterPadClosed(WaiterPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_FastFoodKitchenOrder_QueuesTheKitchenOrderNoMessage()
    var
        Item: Record Item;
        KitchenOrder: Record "NPR NPRE Kitchen Order";
        KitchenReqSrcLink: Record "NPR NPRE Kitchen Req.Src. Link";
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        POSEntry: Record "NPR POS Entry";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        PostWorkflows: JsonObject;
        JToken: JsonToken;
        WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
    begin
        // [SCENARIO] A paid fast-food sale tells the cashier the display order no. of what went to the kitchen, the same number the customer sees

        // [GIVEN] A fast-food sale of a kitchen-routed item, sent to the kitchen and paid, in a restaurant whose display counter is at 700 today
        InitializeFastFoodScenario(Seating, WaiterPad);
        SetDisplayOrderCounter(Seating, 700, Today());
        CreateSaleItem(Item);
        _LibraryRestaurant.SetupItemForKitchenOrders(Item);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);
        PreSetWaiterPadOnCurrentSale(WaiterPad, Seating);
        _LibraryRestaurant.RunWaiterPadAction(_POSSession, WPadAction::"Request Next Serving", false);
        EndCurrentSale(POSEntry);

        // [WHEN] The end-of-sale post-workflows are collected
        CollectEndOfSalePostWorkflows(PostWorkflows);

        // [THEN] A message with the display order no. of the sent waiter pad's kitchen order is queued
        KitchenReqSrcLink.SetRange("Source Document Type", KitchenReqSrcLink."Source Document Type"::"Waiter Pad");
        KitchenReqSrcLink.SetRange("Source Document No.", WaiterPad."No.");
        KitchenReqSrcLink.FindFirst();
        KitchenRequest.Get(KitchenReqSrcLink."Request No.");
        KitchenOrder.Get(KitchenRequest."Order ID");
        _Assert.AreNotEqual(0, KitchenOrder."Display Order No.", 'The kitchen order did not get a display order no.');
        _Assert.AreNotEqual(Format(KitchenOrder."Order ID"), Format(KitchenOrder."Display Order No."), 'The display order no. must differ from the order id for this test to be meaningful.');
        _Assert.IsTrue(PostWorkflows.Get('SHOW_MESSAGE', JToken), 'The kitchen order no. message was not queued.');
        JToken.AsObject().Get('customParameters', JToken);
        JToken.AsObject().Get('message', JToken);
        _Assert.AreEqual(Format(KitchenOrder."Display Order No."), JToken.AsValue().AsText(), 'The queued message does not carry the display order no.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_RestaurantWithoutAutoSave_QueuesNoKitchenOrderNoMessage()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        Seating: Record "NPR NPRE Seating";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        PostWorkflows: JsonObject;
        WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
    begin
        // [SCENARIO] A restaurant that does not auto-save sales to waiter pads shows no kitchen order no.

        // [GIVEN] A restaurant without auto-save on sale end, and a waiter pad sent to the kitchen and paid
        InitializeFastFoodScenario(Seating, WaiterPad);
        _LibraryRestaurant.GetPOSUnitServiceFlowProfile(_POSUnit, ServiceFlowProfile);
        _LibraryRestaurant.SetAutoSaveToWaiterPadOnSaleEnd(ServiceFlowProfile.Code, false);
        CreateSaleItem(Item);
        _LibraryRestaurant.SetupItemForKitchenOrders(Item);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);
        PreSetWaiterPadOnCurrentSale(WaiterPad, Seating);
        _LibraryRestaurant.RunWaiterPadAction(_POSSession, WPadAction::"Request Next Serving", false);
        EndCurrentSale(POSEntry);

        // [WHEN] The end-of-sale post-workflows are collected
        CollectEndOfSalePostWorkflows(PostWorkflows);

        // [THEN] No kitchen order no. message is queued
        _Assert.IsFalse(PostWorkflows.Contains('SHOW_MESSAGE'), 'A restaurant without auto-save must not show the kitchen order no.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_FastFoodWithoutKitchenItems_QueuesNoKitchenOrderNoMessage()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        PostWorkflows: JsonObject;
    begin
        // [SCENARIO] A fast-food sale with nothing for the kitchen shows no kitchen order no.

        // [GIVEN] A fast-food sale of an item without kitchen routing, paid
        InitializeFastFoodScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        PreSetWaiterPadOnCurrentSale(WaiterPad, Seating);
        EndCurrentSale(POSEntry);

        // [WHEN] The end-of-sale post-workflows are collected
        CollectEndOfSalePostWorkflows(PostWorkflows);

        // [THEN] No kitchen order no. message is queued
        _Assert.IsFalse(PostWorkflows.Contains('SHOW_MESSAGE'), 'A sale with nothing for the kitchen must not show a kitchen order no.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_PreSetWaiterPadWithNothingOrdered_IsClosedAnyway()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        // [SCENARIO] A waiter pad that was opened but never ordered on is released when the sale it is attached to ends

        // [GIVEN] An empty waiter pad pre-set on a sale that bills an unrelated item
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        PreSetWaiterPadOnCurrentSale(WaiterPad, Seating);

        // [WHEN] The sale is paid
        EndCurrentSale(POSEntry);

        // [THEN] The empty waiter pad is closed as a finished sale
        AssertWaiterPadClosed(WaiterPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_SavedWaiterPadWithUnsupportedPayment_BillsLinkedLinesWithoutPreSetPad()
    var
        Item: Record Item;
        PaymentSaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] Finishing a sale that could not be cleared after saving to a waiter pad still bills its linked lines

        // [GIVEN] An item and a partial payment are saved to a waiter pad, so unsupported-line cleanup cannot clear the sale
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        InsertPartialPaymentLine(PaymentSaleLine);
        _Assert.IsFalse(
          _LibraryRestaurant.SaveCurrentPOSSaleToWaiterPad(_POSSession, WaiterPad, true),
          'Saving a sale with a payment line must leave the sale open.');

        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.AreEqual('', SalePOS."NPRE Pre-Set Waiter Pad No.", 'The save-to-waiter-pad flow must not pre-set the waiter pad on the sale.');
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        _Assert.AreEqual(SalePOS.SystemId, WaiterPadLine."Sale Retail ID", 'The waiter-pad line must remain linked to the open sale.');

        // [WHEN] The unsupported partial payment is removed and the remaining sale is paid
        PaymentSaleLine.Delete(true);
        EndCurrentSale(POSEntry);

        // [THEN] The header-level sale link admits billing even though no waiter pad was pre-set
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'The saved waiter-pad line was not billed.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);
        AssertWaiterPadClosed(WaiterPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_GlobalSetupWithPOSUnitProfile_BillsAndClosesPreSetWaiterPad()
    var
        ExistingPOSEntry: Record "NPR POS Entry";
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSRestaurantProfile: Record "NPR POS NPRE Rest. Profile";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
        ExistingReceiptNo: BigInteger;
        ReceiptNo: BigInteger;
    begin
        // [SCENARIO] A POS unit profile with no restaurant code uses global setup to bill and close a pre-set waiter pad

        // [GIVEN] Posted receipts already exist before the global restaurant fixture creates its POS unit
        ExistingPOSEntry."Document No." := '900000000000000000';
        ExistingPOSEntry.Insert(false);
        Evaluate(ExistingReceiptNo, ExistingPOSEntry."Document No.");
        Clear(ExistingPOSEntry);
        ExistingPOSEntry."Document No." := 'LEGACY-RECEIPT';
        ExistingPOSEntry.Insert(false);

        // [GIVEN] A POS unit profile with no restaurant code, global setup, and a recalled waiter pad
        _LibraryRestaurant.CreatePOSRestaurantProfile(POSRestaurantProfile, '');
        InitializeGlobalRestaurantSetupScenario(Seating, WaiterPad, POSRestaurantProfile.Code, '');
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        Evaluate(ReceiptNo, SalePOS."Sales Ticket No.");
        _Assert.IsTrue(ReceiptNo > ExistingReceiptNo, 'The fixture must allocate receipts above existing numeric receipt numbers.');
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);

        // [WHEN] The waiter-pad item is paid
        EndCurrentSale(POSEntry);

        // [THEN] The waiter-pad line is billed and linked using global restaurant settings
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'The global-setup waiter-pad line was not billed.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);

        // [THEN] The pre-set waiter pad closes and releases its seating
        AssertWaiterPadClosed(WaiterPad);
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsTrue(SeatingWaiterPadLink.Closed, 'The seating must be released when the pre-set waiter pad closes.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_GlobalSetupWithPOSStoreProfile_ClosesEmptyPreSetWaiterPad()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSRestaurantProfile: Record "NPR POS NPRE Rest. Profile";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] An inherited store profile with no restaurant code closes an empty pad using global setup

        // [GIVEN] A store profile with no restaurant code, no unit profile, and an empty pre-set pad
        _LibraryRestaurant.CreatePOSRestaurantProfile(POSRestaurantProfile, '');
        InitializeGlobalRestaurantSetupScenario(Seating, WaiterPad, '', POSRestaurantProfile.Code);
        _POSUnit.TestField("POS Restaurant Profile", '');
        _POSStore.TestField("POS Restaurant Profile", POSRestaurantProfile.Code);
        CreateItemSaleLine(Item, 1);
        PreSetWaiterPadOnCurrentSale(WaiterPad, Seating);
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        _Assert.IsTrue(WaiterPadLine.IsEmpty(), 'The pre-set pad must have no lines to close it during billing.');
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsFalse(SeatingWaiterPadLink.Closed, 'The seating must be occupied before the sale finishes.');

        // [WHEN] An unrelated item is paid through normal sale completion
        EndCurrentSale(POSEntry);

        // [THEN] The pre-set pad closes and releases its seating without creating billing links
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        AssertWaiterPadClosed(WaiterPad);
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsTrue(SeatingWaiterPadLink.Closed, 'The empty pre-set pad must release its seating.');
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        _Assert.IsTrue(POSWaiterPadLink.IsEmpty(), 'An empty pad must not create a waiter-pad billing link.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CancelSale_RecalledPad_PreservesBilledQuantityAndOtherSaleLines()
    var
        Item: Record Item;
        OtherSaleLine: Record "NPR NPRE Waiter Pad Line";
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        CancelSaleAction: Codeunit "NPR POSAction: Cancel Sale B";
        POSSale: Codeunit "NPR POS Sale";
        OtherSaleId: Guid;
        OtherSaleLineId: Guid;
    begin
        // [SCENARIO] Cancelling a recalled bill preserves billed quantities and lines owned by other sales

        // [GIVEN] A recalled pad line with one unit already billed and one still outstanding
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateSaleItem(Item);
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", Item."No.", 2, 0, WaiterPadLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, 1);
        _LibraryRestaurant.LoadWaiterPadIntoCurrentPOSSale(_POSSession, WaiterPad);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        // [GIVEN] Another sale owns a line added after recall, avoiding the other-sale recall confirmation
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", Item."No.", 1, 0, OtherSaleLine);
        OtherSaleId := CreateGuid();
        OtherSaleLineId := CreateGuid();
        OtherSaleLine."Sale Retail ID" := OtherSaleId;
        OtherSaleLine."Sale Line Retail ID" := OtherSaleLineId;
        OtherSaleLine.Modify(true);

        // [WHEN] The cancel-sale business action completes the POS sale
        _Assert.IsTrue(CancelSaleAction.CancelSale(), 'The cancel-sale action must finish the POS sale.');

        // [THEN] A cancellation entry is created without billing or linking any items
        POSEntry.GetBySystemId(SalePOS.SystemId);
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Cancelled Sale");
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Item);
        _Assert.IsTrue(POSEntrySalesLine.IsEmpty(), 'A cancelled sale must not post item lines.');
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        _Assert.IsTrue(POSWaiterPadLink.IsEmpty(), 'A cancelled sale must not create waiter-pad billing links.');
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, WaiterPadLine.Quantity, 'Cancellation must remove only the outstanding quantity.');
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'Cancellation must preserve the quantity already billed.');

        // [THEN] The other sale retains its line and keeps the pad open
        OtherSaleLine.Get(WaiterPad."No.", OtherSaleLine."Line No.");
        _Assert.AreEqual(1, OtherSaleLine.Quantity, 'Cancellation must leave the other sale quantity unchanged.');
        _Assert.AreEqual(0, OtherSaleLine."Billed Quantity", 'Cancellation must not bill the other sale line.');
        _Assert.AreEqual(OtherSaleId, OtherSaleLine."Sale Retail ID", 'Cancellation must preserve the other sale ownership.');
        _Assert.AreEqual(OtherSaleLineId, OtherSaleLine."Sale Line Retail ID", 'Cancellation must preserve the other sale line link.');
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad.Closed, 'The other sale still has outstanding quantity on the pad.');
        WaiterPad.TestField("Close Reason", WaiterPad."Close Reason"::Undefined);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ConfirmCancelSale')]
    procedure EndSale_AfterPartlyPaidLoginCancellationFails_BillsAndClosesWaiterPad()
    var
        Item: Record Item;
        PaymentSaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        ChangeViewAction: Codeunit "NPR POS Action: Change View-B";
        POSSale: Codeunit "NPR POS Sale";
        ViewType: Option Login,Sale,Payment,Balance,Locked;
    begin
        // [SCENARIO] Paying after a rejected login-view cancellation still settles the recalled waiter pad

        // [GIVEN] A recalled item priced at 10 with a partial payment of 1
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        InsertPartialPaymentLine(PaymentSaleLine);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        // [GIVEN] Attempting to log out commits the cleared header links before cancellation rejects the payment
        ChangeViewAction.ChangeView(ViewType::Sale, '');
        asserterror ChangeViewAction.ChangeView(ViewType::Login, '');
        _Assert.ExpectedError('It has been partly paid.');
        SalePOS.GetBySystemId(SalePOS.SystemId);
        SalePOS.TestField("NPRE Pre-Set Waiter Pad No.", '');
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.IsTrue(IsNullGuid(WaiterPadLine."Sale Retail ID"), 'Failed cancellation must leave the committed header link cleared.');
        _Assert.AreEqual(SaleLine.SystemId, WaiterPadLine."Sale Line Retail ID", 'Failed cancellation must retain the billable sale-line link.');
        _Assert.IsTrue(SaleLine.GetBySystemId(SaleLine.SystemId), 'Failed cancellation must preserve the item on the sale.');
        _Assert.IsTrue(PaymentSaleLine.GetBySystemId(PaymentSaleLine.SystemId), 'Failed cancellation must preserve the partial payment.');

        // [WHEN] Paying the remaining balance of 9 completes the surviving sale
        _Assert.IsTrue(
          _LibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, 9, ''),
          'The sale must finish after paying its remaining balance.');

        // [THEN] The paid item is billed and linked exactly once, and the pad releases its seating
        POSEntry.GetBySystemId(SalePOS.SystemId);
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'The waiter-pad item must be billed after the failed cancellation.');
        _Assert.AreEqual(1, WaiterPadLine."Billed Qty. (Base)", 'The waiter-pad base quantity must be billed after the failed cancellation.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);
        AssertWaiterPadClosed(WaiterPad);
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsTrue(SeatingWaiterPadLink.Closed, 'The paid waiter pad must release its seating.');
    end;

    [ConfirmHandler]
    procedure ConfirmCancelSale(Question: Text; var Reply: Boolean)
    begin
        Reply := true;
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSale_RecalledPad_ExportBillsAndClosesWaiterPad()
    var
        Customer: Record Customer;
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SalesHeader: Record "Sales Header";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        LibrarySales: Codeunit "Library - Sales";
        POSSale: Codeunit "NPR POS Sale";
        SalesDocumentExportMgt: Codeunit "NPR Sales Doc. Exp. Mgt.";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
    begin
        // [SCENARIO] Exporting a recalled bill to a sales order bills its waiter-pad item and closes the pad

        // [GIVEN] A recalled waiter-pad item and a customer for credit-sale export
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        LibrarySales.CreateCustomerWithAddress(Customer);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.IsTrue(
          SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false),
          'The customer must be attached before exporting a credit sale.');

        // [WHEN] The recalled bill is exported to a sales order through the normal export business function
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SalesDocumentExportMgt.SetDocumentTypeOrder();
        SalesDocumentExportMgt.ProcessPOSSale(POSSale);

        // [THEN] Credit-sale posting bills and links the waiter-pad item and closes the pad
        SalesDocumentExportMgt.GetCreatedSalesHeader(SalesHeader);
        SalesHeader.Get(SalesHeader."Document Type", SalesHeader."No.");
        SalesHeader.TestField("Document Type", SalesHeader."Document Type"::Order);
        SalesHeader.TestField("Sell-to Customer No.", Customer."No.");
        POSEntry.GetBySystemId(SalePOS.SystemId);
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Credit Sale");
        _Assert.IsFalse(SalePOS.Find(), 'Credit-sale export must end the POS sale.');
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'Credit-sale export must bill the recalled waiter-pad item.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);
        AssertWaiterPadClosed(WaiterPad);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_NoRestaurantProfileOrPreSetPad_BillsSaleLinkedWaiterPad()
    var
        Item: Record Item;
        PaymentSaleLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
        SaleLine: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] A saved waiter-pad item is billed without a restaurant profile or a pre-set pad

        // [GIVEN] A POS unit without a restaurant profile saves an item while a payment prevents sale cleanup
        InitializeGlobalRestaurantSetupScenario(Seating, WaiterPad, '', '');
        _POSUnit.TestField("POS Restaurant Profile", '');
        _POSStore.TestField("POS Restaurant Profile", '');
        CreateItemSaleLine(Item, 1);
        InsertPartialPaymentLine(PaymentSaleLine);
        _Assert.IsFalse(
          _LibraryRestaurant.SaveCurrentPOSSaleToWaiterPad(_POSSession, WaiterPad, true),
          'The partial payment must keep the saved sale open.');

        // [GIVEN] Only the live sale links identify the waiter-pad work; no pad is pre-set on the sale
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SalePOS.TestField("NPRE Pre-Set Waiter Pad No.", '');
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        FindWaiterPadItemLine(WaiterPad."No.", Item."No.", WaiterPadLine);
        WaiterPadLine.TestField("Sale Retail ID", SalePOS.SystemId);
        WaiterPadLine.TestField("Sale Line Retail ID", SaleLine.SystemId);
        _Assert.AreEqual(0, WaiterPadLine."Billed Quantity", 'The saved waiter-pad item must not already be billed.');

        // [WHEN] The partial payment is removed and the sale is paid normally
        PaymentSaleLine.Delete(true);
        EndCurrentSale(POSEntry);

        // [THEN] Sale-linked waiter-pad work is billed and closed even without a profile or pre-set pad
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, WaiterPadLine."Billed Quantity", 'The no-profile sale must bill its linked waiter-pad item.');
        _Assert.AreEqual(1, WaiterPadLine."Billed Qty. (Base)", 'The no-profile sale must bill its linked waiter-pad base quantity.');
        AssertExactWaiterPadLink(POSEntry, SaleLine.SystemId, WaiterPadLine);
        AssertWaiterPadClosed(WaiterPad);
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsTrue(SeatingWaiterPadLink.Closed, 'Closing the paid waiter pad must release its seating.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_NoProfileWithOnlySaleLineLink_SkipsWaiterPadProcessing()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        SaleLine: Record "NPR POS Sale Line";
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] A sale-line link alone does not enable waiter-pad processing without a profile or header link

        // [GIVEN] A profile-less POS sale has a matching waiter-pad line whose header link is cleared
        InitializeGlobalRestaurantSetupScenario(Seating, WaiterPad, '', '');
        _POSUnit.TestField("POS Restaurant Profile", '');
        _POSStore.TestField("POS Restaurant Profile", '');
        CreateItemSaleLine(Item, 1);
        FindCurrentItemSaleLine(Item."No.", SaleLine);
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", Item."No.", 1, 0, WaiterPadLine);
        WaiterPadLine."Sale Line Retail ID" := SaleLine.SystemId;
        WaiterPadLine.Modify(true);
        _Assert.IsTrue(IsNullGuid(WaiterPadLine."Sale Retail ID"), 'Test prerequisite: the waiter-pad line must have no sale-header link.');

        // [WHEN] The item is paid normally
        EndCurrentSale(POSEntry);

        // [THEN] The sale posts without billing or closing the waiter pad through its remaining line link
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        WaiterPadLine.Get(WaiterPad."No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(0, WaiterPadLine."Billed Quantity", 'A line link alone must not enable waiter-pad billing without a profile.');
        _Assert.AreEqual(0, WaiterPadLine."Billed Qty. (Base)", 'A line link alone must not enable waiter-pad base-quantity billing.');
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        _Assert.IsTrue(POSWaiterPadLink.IsEmpty(), 'The skipped waiter-pad line must not create a billing link.');
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad.Closed, 'The skipped waiter pad must remain open.');
        WaiterPad.TestField("Close Reason", WaiterPad."Close Reason"::Undefined);
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsFalse(SeatingWaiterPadLink.Closed, 'The skipped waiter pad must not release its seating.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_NoRestaurantProfile_LeavesEmptyPreSetWaiterPadOpen()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] Global setup and a pre-set pad do not enable restaurant processing on a POS without a profile

        // [GIVEN] A POS with no unit or store profile has an empty pre-set waiter pad
        InitializeGlobalRestaurantSetupScenario(Seating, WaiterPad, '', '');
        _POSUnit.TestField("POS Restaurant Profile", '');
        _POSStore.TestField("POS Restaurant Profile", '');
        CreateItemSaleLine(Item, 1);
        PreSetWaiterPadOnCurrentSale(WaiterPad, Seating);
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        _Assert.IsTrue(WaiterPadLine.IsEmpty(), 'The pre-set pad must have no lines.');
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsFalse(SeatingWaiterPadLink.Closed, 'The seating must be occupied before the sale finishes.');

        // [WHEN] The retail item is paid normally
        EndCurrentSale(POSEntry);

        // [THEN] The sale posts without closing the empty pad or releasing its seating
        POSEntry.TestField("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad.Closed, 'The no-profile sale must not close even an empty pre-set waiter pad.');
        WaiterPad.TestField("Close Reason", WaiterPad."Close Reason"::Undefined);
        SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.");
        _Assert.IsFalse(SeatingWaiterPadLink.Closed, 'The no-profile sale must not release the pre-set waiter-pad seating.');
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        _Assert.IsTrue(POSWaiterPadLink.IsEmpty(), 'The no-profile sale must not create waiter-pad billing links.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_DefaultAfterEndOfSale_LoadsNoOtherBillOfTheTable()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] Paying one bill of a table on a POS left on Default loads no other bill

        // [GIVEN] A table with two bills, the first one recalled, on a POS left on Default
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", Item."No.", 1, 0, NextWaiterPadLine);

        // [WHEN] The first bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] The new sale holds no bill
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SalePOS.TestField("NPRE Pre-Set Waiter Pad No.", '');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('NextWaiterPadLoadedMessage')]
    procedure EndSale_LoadNextWaiterPad_LoadsTheTablesNextBillOnTheSaleView()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSRestaurantProfile: Record "NPR POS NPRE Rest. Profile";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
        CurrentView: Codeunit "NPR POS View";
    begin
        // [SCENARIO] Paying one bill of a table brings up the table's next bill on the sale view

        // [GIVEN] A table with two bills, the first one recalled, on a POS set to load the next bill
        InitializeTableServiceScenario(Seating, WaiterPad);
        POSRestaurantProfile.Get(_POSUnit."POS Restaurant Profile");
        POSRestaurantProfile."After End-of-Sale" := POSRestaurantProfile."After End-of-Sale"::"Load Next Waiter Pad";
        POSRestaurantProfile.Modify();
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", Item."No.", 1, 0, NextWaiterPadLine);

        // [WHEN] The first bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] The next bill is loaded and the POS shows the sale view
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.AreEqual(NextWaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The table''s next waiter pad should be loaded after the sale.');
        _POSSession.GetCurrentView(CurrentView);
        _Assert.IsTrue(CurrentView.GetType() = Enum::"NPR View Type"::Sale, 'The POS should show the sale view.');
    end;

    [MessageHandler]
    procedure NextWaiterPadLoadedMessage(Message: Text[1024])
    begin
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_LoadNextPadForPayment_LoadsTheTablesNextBillOnThePaymentView()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSRestaurantProfile: Record "NPR POS NPRE Rest. Profile";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
        CurrentView: Codeunit "NPR POS View";
    begin
        // [SCENARIO] Paying one bill of a table brings up the table's next bill, ready to be paid

        // [GIVEN] A table with two bills, the first one recalled, on a POS set to stay on payment
        InitializeTableServiceScenario(Seating, WaiterPad);
        POSRestaurantProfile.Get(_POSUnit."POS Restaurant Profile");
        POSRestaurantProfile."After End-of-Sale" := POSRestaurantProfile."After End-of-Sale"::"Load Next Pad for Payment";
        POSRestaurantProfile.Modify();
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", Item."No.", 1, 0, NextWaiterPadLine);

        // [WHEN] The first bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] The next bill is loaded and the POS shows the payment view
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.AreEqual(NextWaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The table''s next waiter pad should be loaded after the sale.');
        _POSSession.GetCurrentView(CurrentView);
        _Assert.IsTrue(CurrentView.GetType() = Enum::"NPR View Type"::Payment, 'The POS should stay on the payment view.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_OnTheSplitBillView_LoadsTheTablesNextBillAndStaysOnTheView()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
        CurrentView: Codeunit "NPR POS View";
        Context: Codeunit "NPR POS JSON Helper";
        SplitBillB: Codeunit "NPR POSAction Split Bill-B";
        PostWorkflows: JsonObject;
    begin
        // [SCENARIO] Paying one bill on the split-bill view brings up the table's next bill on the same view

        // [GIVEN] A table with two bills, the first one recalled and shown on the split-bill view
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", Item."No.", 1, 0, NextWaiterPadLine);
        _POSSession.ChangeViewSplitBill();

        // [WHEN] The first bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] The next bill is loaded and the POS still shows the split-bill view
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.AreEqual(NextWaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The table''s next waiter pad should be loaded after the sale.');
        _POSSession.GetCurrentView(CurrentView);
        _Assert.IsTrue(CurrentView.GetType() = Enum::"NPR View Type"::SplitBill, 'The POS should stay on the split-bill view.');

        // [THEN] No change was given, so no change popup is queued
        SplitBillB.AddNextBillWorkflows(Context, PostWorkflows);
        _Assert.IsFalse(PostWorkflows.Contains('SPLIT_BILL_2'), 'A bill paid without change should not queue the change popup.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_OnTheSplitBillViewWithBillsClosedByHand_LoadsTheNextUnpaidBill()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] A paid bill that stays open is not loaded again; the table's next unpaid bill is

        // [GIVEN] Bills that are closed by hand, and a table with two of them, the first one on the split-bill view
        InitializeTableServiceScenario(Seating, WaiterPad);
        _LibraryRestaurant.GetPOSUnitServiceFlowProfile(_POSUnit, ServiceFlowProfile);
        _LibraryRestaurant.SetServiceFlowWaiterPadClosing(ServiceFlowProfile.Code, ServiceFlowProfile."Close Waiter Pad On"::Manual, true);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", Item."No.", 1, 0, NextWaiterPadLine);
        _POSSession.ChangeViewSplitBill();

        // [WHEN] The first bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] The first bill is still open, and the second one is loaded
        WaiterPad.Find();
        _Assert.IsFalse(WaiterPad.Closed, 'Test prerequisite: the paid waiter pad should stay open.');
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.AreEqual(NextWaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The table''s next unpaid waiter pad should be loaded after the sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_OnTheSplitBillViewWithABillHeldByAnotherSale_LoadsTheNextFreeBill()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        HeldWaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        HeldWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] A bill held by another sale does not hide the bills behind it

        // [GIVEN] A table with three bills: the first held by another sale, the second on the split-bill view, the third waiting
        InitializeTableServiceScenario(Seating, HeldWaiterPad);
        CreateItemSaleLine(Item, 1);
        _LibraryRestaurant.AddWaiterPadLine(HeldWaiterPad."No.", Item."No.", 1, 0, HeldWaiterPadLine);
        HeldWaiterPadLine."Sale Retail ID" := CreateGuid();
        HeldWaiterPadLine.Modify(true);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, WaiterPad);
        SaveAndRecallWaiterPad(WaiterPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", Item."No.", 1, 0, NextWaiterPadLine);
        _POSSession.ChangeViewSplitBill();

        // [WHEN] The second bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] The third bill is loaded
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.AreEqual(NextWaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The table''s next free waiter pad should be loaded after the sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_OnTheSplitBillViewLastBillPaid_LeavesTheView()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSale: Codeunit "NPR POS Sale";
        CurrentView: Codeunit "NPR POS View";
    begin
        // [SCENARIO] When the table's last bill is paid, no bill is loaded and the POS leaves the split-bill view

        // [GIVEN] Bills that are closed by hand, and a table with one bill on the split-bill view
        InitializeTableServiceScenario(Seating, WaiterPad);
        _LibraryRestaurant.GetPOSUnitServiceFlowProfile(_POSUnit, ServiceFlowProfile);
        _LibraryRestaurant.SetServiceFlowWaiterPadClosing(ServiceFlowProfile.Code, ServiceFlowProfile."Close Waiter Pad On"::Manual, true);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        _POSSession.ChangeViewSplitBill();

        // [WHEN] The bill is paid in full
        EndCurrentSale(POSEntry);

        // [THEN] The paid bill is still open, yet nothing is loaded and the POS is no longer on the split-bill view
        WaiterPad.Find();
        _Assert.IsFalse(WaiterPad.Closed, 'Test prerequisite: the paid waiter pad should stay open.');
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SalePOS.TestField("NPRE Pre-Set Waiter Pad No.", '');
        _POSSession.GetCurrentView(CurrentView);
        _Assert.IsFalse(CurrentView.GetType() = Enum::"NPR View Type"::SplitBill, 'The POS should leave the split-bill view.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('NextWaiterPadLoadedMessage')]
    procedure EndSale_OnTheSplitBillViewNextBillOutOfStock_ShowsTheNextBillOnTheSaleView()
    var
        Item: Record Item;
        OutOfStockItem: Record Item;
        POSEntry: Record "NPR POS Entry";
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
        CurrentView: Codeunit "NPR POS View";
    begin
        // [SCENARIO] With the stock check on, a next bill holding an item that is out of stock comes up on the sale view, not on the split-bill view

        // [GIVEN] A table with two bills, the first on the split-bill view, the second with an item that is out of stock and may not go negative
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        CreateSaleItem(OutOfStockItem);
        OutOfStockItem."Prevent Negative Inventory" := OutOfStockItem."Prevent Negative Inventory"::Yes;
        OutOfStockItem.Modify();
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", OutOfStockItem."No.", 1, 0, NextWaiterPadLine);
        _LibraryPOSMasterData.SetTestItemInventory(_POSUnit, true);
        _POSSession.ChangeViewSplitBill();

        // [WHEN] The first bill is paid in full
        EndCurrentSale(POSEntry);
        // the sale committed the setting
        _LibraryPOSMasterData.SetTestItemInventory(_POSUnit, false);
        Commit();

        // [THEN] The next bill is loaded, and the POS shows the sale view
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.AreEqual(NextWaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The table''s next waiter pad should be loaded after the sale.');
        _POSSession.GetCurrentView(CurrentView);
        _Assert.IsTrue(CurrentView.GetType() = Enum::"NPR View Type"::Sale, 'A bill that fails the stock check should come up on the sale view.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSale_OnTheSplitBillViewPaidWithChange_QueuesTheChangePopup()
    var
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        Seating: Record "NPR NPRE Seating";
        NextWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        NextWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        Context: Codeunit "NPR POS JSON Helper";
        POSSale: Codeunit "NPR POS Sale";
        SplitBillB: Codeunit "NPR POSAction Split Bill-B";
        PostWorkflows: JsonObject;
    begin
        // [SCENARIO] A bill paid with change on the split-bill view queues the popup that shows the change

        // [GIVEN] A table with two bills, the first one on the split-bill view
        InitializeTableServiceScenario(Seating, WaiterPad);
        CreateItemSaleLine(Item, 1);
        SaveAndRecallWaiterPad(WaiterPad);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, NextWaiterPad);
        _LibraryRestaurant.AddWaiterPadLine(NextWaiterPad."No.", Item."No.", 1, 0, NextWaiterPadLine);
        _POSSession.ChangeViewSplitBill();

        // [WHEN] The first bill is paid with 5 more than it costs
        EndCurrentSale(POSEntry, 5);

        // [THEN] The change is 5, and the popup is queued
        _POSSession.GetSale(POSSale);
        _Assert.AreEqual(5, SplitBillB.ChangeGiven(POSSale), 'The change of the paid bill should be 5.');
        SplitBillB.AddNextBillWorkflows(Context, PostWorkflows);
        _Assert.IsTrue(PostWorkflows.Contains('SPLIT_BILL_2'), 'A bill paid with change should queue the change popup.');
    end;

    local procedure InitializeTableServiceScenario(var Seating: Record "NPR NPRE Seating"; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _LibraryPOSMock.InitializeData(_Initialized, _POSUnit, _POSStore, _POSPaymentMethod);
        _LibraryRestaurant.SetupTableServiceRestaurant(_POSUnit, Seating, ServiceFlowProfile);
        _LibraryRestaurant.SetServiceFlowWaiterPadClosing(ServiceFlowProfile.Code, ServiceFlowProfile."Close Waiter Pad On"::Payment, true);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, WaiterPad);
        _LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
    end;

    local procedure InitializeFastFoodScenario(var Seating: Record "NPR NPRE Seating"; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _LibraryPOSMock.InitializeData(_Initialized, _POSUnit, _POSStore, _POSPaymentMethod);
        _LibraryRestaurant.SetupRestaurantForKitchenOrders(_POSUnit, Seating);
        _LibraryRestaurant.GetPOSUnitServiceFlowProfile(_POSUnit, ServiceFlowProfile);
        _LibraryRestaurant.SetServiceFlowWaiterPadClosing(ServiceFlowProfile.Code, ServiceFlowProfile."Close Waiter Pad On"::Payment, true);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, WaiterPad);
        _LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
    end;

    local procedure InitializeGlobalRestaurantSetupScenario(var Seating: Record "NPR NPRE Seating"; var WaiterPad: Record "NPR NPRE Waiter Pad"; POSUnitRestaurantProfileCode: Code[20]; POSStoreRestaurantProfileCode: Code[20])
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSRestaurantProfile: Record "NPR POS NPRE Rest. Profile";
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        SeatingLocation: Record "NPR NPRE Seating Location";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        POSSale: Codeunit "NPR POS Sale";
        POSSetup: Codeunit "NPR POS Setup";
    begin
        _LibraryPOSMock.InitializeData(_Initialized, _POSUnit, _POSStore, _POSPaymentMethod);
        _POSStore.GetProfile(POSPostingProfile);
        _LibraryPOSMasterData.CreatePOSStore(_POSStore, POSPostingProfile.Code);
        _POSStore."POS Restaurant Profile" := POSStoreRestaurantProfileCode;
        _POSStore.Modify(true);
        _LibraryPOSMasterData.CreatePOSUnit(_POSUnit, _POSStore.Code, POSPostingProfile.Code);
        _POSUnit."POS Restaurant Profile" := POSUnitRestaurantProfileCode;
        _POSUnit.Modify(true);
        SetReceiptNoSeriesAbovePostedReceipts(_POSUnit);
        _LibraryRestaurant.CreateRestaurantSetup(RestaurantSetup);
        _LibraryRestaurant.CreateServiceFlowProfile(ServiceFlowProfile);
        _LibraryRestaurant.SetServiceFlowWaiterPadClosing(ServiceFlowProfile.Code, ServiceFlowProfile."Close Waiter Pad On"::Payment, true);
        RestaurantSetup.Get();
        RestaurantSetup."Default Service Flow Profile" := ServiceFlowProfile.Code;
        RestaurantSetup.Modify(true);

        _LibraryRestaurant.CreateSeatingLocation(SeatingLocation, '');
        _LibraryRestaurant.CreateSeating(Seating, SeatingLocation.Code);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, WaiterPad);
        _LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        _POSSession.GetSetup(POSSetup);
        POSSetup.GetPOSRestProfile(POSRestaurantProfile);
        if POSUnitRestaurantProfileCode <> '' then
            POSRestaurantProfile.TestField(Code, POSUnitRestaurantProfileCode)
        else
            POSRestaurantProfile.TestField(Code, POSStoreRestaurantProfileCode);
        _Assert.AreEqual('', POSSetup.RestaurantCode(), 'Test prerequisite: the POS session must not resolve a restaurant code.');
    end;

    local procedure SetDisplayOrderCounter(Seating: Record "NPR NPRE Seating"; LastDisplayOrderNo: Integer; LastDisplayOrderDate: Date)
    var
        KitchenOrderCounter: Record "NPR NPRE Kitchen Order Counter";
        SeatingLocation: Record "NPR NPRE Seating Location";
    begin
        SeatingLocation.Get(Seating."Seating Location");
        if not KitchenOrderCounter.Get(SeatingLocation."Restaurant Code") then begin
            KitchenOrderCounter."Restaurant Code" := SeatingLocation."Restaurant Code";
            KitchenOrderCounter.Insert();
        end;
        KitchenOrderCounter."Last Display Order No." := LastDisplayOrderNo;
        KitchenOrderCounter."Last Display Order Date" := LastDisplayOrderDate;
        KitchenOrderCounter.Modify();
    end;

    local procedure SetReceiptNoSeriesAbovePostedReceipts(POSUnit: Record "NPR POS Unit")
    var
        NoSeriesLine: Record "No. Series Line";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSEntry: Record "NPR POS Entry";
        HighestReceiptNo: BigInteger;
        ReceiptNo: BigInteger;
    begin
        POSEntry.SetFilter("Document No.", '<>%1', '');
        if POSEntry.FindSet() then
            repeat
                if DelChr(POSEntry."Document No.", '=', '0123456789') = '' then begin
                    Evaluate(ReceiptNo, POSEntry."Document No.");
                    if ReceiptNo > HighestReceiptNo then
                        HighestReceiptNo := ReceiptNo;
                end;
            until POSEntry.Next() = 0;

        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        NoSeriesLine.SetRange("Series Code", POSAuditProfile."Sales Ticket No. Series");
        NoSeriesLine.FindFirst();
        // Recreate this unused sequence so its next value follows the new starting number.
        NoSeriesLine.Validate(Implementation, NoSeriesLine.Implementation::Normal);
        NoSeriesLine.Validate("Starting No.", Format(HighestReceiptNo + Random(1000), 0, 9));
        NoSeriesLine.Validate(Implementation, NoSeriesLine.Implementation::Sequence);
        NoSeriesLine.Modify(true);
    end;

    local procedure CreateNonRestaurantPOSUnit(var NonRestaurantPOSUnit: Record "NPR POS Unit")
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
    begin
        _POSStore.GetProfile(POSPostingProfile);
        _LibraryPOSMasterData.CreatePOSUnit(NonRestaurantPOSUnit, _POSStore.Code, POSPostingProfile.Code);
        _Assert.AreEqual('', NonRestaurantPOSUnit."POS Restaurant Profile", 'Test prerequisite: the POS unit must not belong to a restaurant.');
    end;

    local procedure PreSetWaiterPadOnCurrentSale(WaiterPad: Record "NPR NPRE Waiter Pad"; Seating: Record "NPR NPRE Seating")
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SalePOS."NPRE Pre-Set Waiter Pad No." := WaiterPad."No.";
        SalePOS."NPRE Pre-Set Seating Code" := Seating.Code;
        POSSale.Refresh(SalePOS);
        POSSale.Modify(true, false);
    end;

    local procedure CreateItemSaleLine(var Item: Record Item; Quantity: Decimal)
    begin
        CreateSaleItem(Item);
        _LibraryPOSMock.CreateItemLine(_POSSession, Item."No.", Quantity);
    end;

    local procedure InsertPartialPaymentLine(var PaymentSaleLine: Record "NPR POS Sale Line")
    var
        SalePOS: Record "NPR POS Sale";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetPaymentLine(POSPaymentLine);
        POSPaymentLine.GetPaymentLine(PaymentSaleLine);
        PaymentSaleLine."No." := _POSPaymentMethod.Code;
        PaymentSaleLine."Amount Including VAT" := 1;
        PaymentSaleLine.Amount := 1;
        _Assert.IsTrue(POSPaymentLine.InsertPaymentLine(PaymentSaleLine, 0), 'The partial payment line was not inserted.');

        PaymentSaleLine.Reset();
        PaymentSaleLine.SetRange("Register No.", SalePOS."Register No.");
        PaymentSaleLine.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        PaymentSaleLine.SetRange("Line Type", PaymentSaleLine."Line Type"::"POS Payment");
        PaymentSaleLine.SetRange("No.", _POSPaymentMethod.Code);
        PaymentSaleLine.FindLast();
    end;

    local procedure CreateSaleItem(var Item: Record Item)
    begin
        _LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        Item."Unit Price" := 10;
        Item.Modify();
    end;

    local procedure SaveAndRecallWaiterPad(var WaiterPad: Record "NPR NPRE Waiter Pad")
    begin
        SaveAndStartNewSale(WaiterPad);
        _LibraryRestaurant.LoadWaiterPadIntoCurrentPOSSale(_POSSession, WaiterPad);
    end;

    local procedure SaveAndStartNewSale(var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _Assert.IsTrue(
          _LibraryRestaurant.SaveCurrentPOSSaleToWaiterPad(_POSSession, WaiterPad, true),
          'The POS sale was not cleared after being saved to the waiter pad.');
        SalePOS.Find();
        SalePOS.Delete(true);

        _POSSession.ClearAll();
        Clear(_POSSession);
        _LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
    end;

    local procedure CopyWaiterPadItemLines(WaiterPadNo: Code[20]; var TempWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary)
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        TempWaiterPadLine.Reset();
        TempWaiterPadLine.DeleteAll();
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        WaiterPadLine.SetRange("Line Type", WaiterPadLine."Line Type"::Item);
        if not WaiterPadLine.FindSet() then
            exit;
        repeat
            TempWaiterPadLine := WaiterPadLine;
            TempWaiterPadLine.Insert();
        until WaiterPadLine.Next() = 0;
    end;

    local procedure FindCurrentItemSaleLine(ItemNo: Code[20]; var SaleLine: Record "NPR POS Sale Line")
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SaleLine.Reset();
        SaleLine.SetRange("Register No.", SalePOS."Register No.");
        SaleLine.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLine.SetRange("Line Type", SaleLine."Line Type"::Item);
        SaleLine.SetRange("No.", ItemNo);
        SaleLine.FindFirst();
    end;

    local procedure FindWaiterPadItemLine(WaiterPadNo: Code[20]; ItemNo: Code[20]; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        WaiterPadLine.Reset();
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        WaiterPadLine.SetRange("Line Type", WaiterPadLine."Line Type"::Item);
        WaiterPadLine.SetRange("No.", ItemNo);
        WaiterPadLine.FindFirst();
    end;

    local procedure EndCurrentSale(var POSEntry: Record "NPR POS Entry")
    begin
        EndCurrentSale(POSEntry, 0);
    end;

    local procedure EndCurrentSale(var POSEntry: Record "NPR POS Entry"; ChangeAmount: Decimal)
    var
        SalePOS: Record "NPR POS Sale";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        PaidAmount: Decimal;
        ReturnAmount: Decimal;
        SalesAmount: Decimal;
        SubTotal: Decimal;
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetPaymentLine(POSPaymentLine);
        POSPaymentLine.CalculateBalance(SalesAmount, PaidAmount, ReturnAmount, SubTotal);
        _Assert.IsTrue(
          _LibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, SalesAmount + ChangeAmount, ''),
          'The restaurant sale did not end.');
        POSEntry.GetBySystemId(SalePOS.SystemId);
    end;

    local procedure CollectEndOfSalePostWorkflows(var PostWorkflows: JsonObject)
    var
        Context: Codeunit "NPR POS JSON Helper";
        EndSaleEvents: Codeunit "NPR End Sale Events";
        FrontEnd: Codeunit "NPR POS Front End Management";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSetup: Codeunit "NPR POS Setup";
    begin
        _POSSession.GetSale(POSSale);
        _POSSession.GetSaleLine(POSSaleLine);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSetup(POSSetup);
        EndSaleEvents.OnAddPostWorkflowsToRun('', Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup, true, PostWorkflows);
    end;

    local procedure AssertExactWaiterPadLink(POSEntry: Record "NPR POS Entry"; SourceSaleLineSystemId: Guid; WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        POSWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
    begin
        POSEntrySalesLine.GetBySystemId(SourceSaleLineSystemId);
        _Assert.AreEqual(POSEntry."Entry No.", POSEntrySalesLine."POS Entry No.", 'The posted source line belongs to another POS entry.');

        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSWaiterPadLink.SetRange("POS Entry Sales Line No.", POSEntrySalesLine."Line No.");
        _Assert.AreEqual(1, POSWaiterPadLink.Count(), 'The posted source line must have exactly one waiter-pad link.');

        POSWaiterPadLink.Reset();
        POSWaiterPadLink.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSWaiterPadLink.SetRange("Waiter Pad No.", WaiterPadLine."Waiter Pad No.");
        POSWaiterPadLink.SetRange("Waiter Pad Line No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(1, POSWaiterPadLink.Count(), 'The waiter-pad line must have exactly one link in the POS entry.');

        _Assert.IsTrue(
          POSWaiterPadLink.Get(POSEntry."Entry No.", POSEntrySalesLine."Line No.", WaiterPadLine."Waiter Pad No.", WaiterPadLine."Line No."),
          'The posted source line is not linked to the expected waiter-pad line.');
    end;

    local procedure AssertWaiterPadClosed(var WaiterPad: Record "NPR NPRE Waiter Pad")
    begin
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsTrue(WaiterPad.Closed, 'The waiter pad must be closed when its sale finishes.');
        _Assert.AreEqual("NPR NPRE W/Pad Closing Reason"::"Finished Sale", WaiterPad."Close Reason", 'The waiter pad close reason is incorrect.');
    end;
}
