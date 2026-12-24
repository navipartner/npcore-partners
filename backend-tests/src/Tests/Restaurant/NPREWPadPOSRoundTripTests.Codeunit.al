codeunit 85405 "NPR NPRE W/Pad RoundTripTests"
{
    // [FEATURE] Waiter pad and POS sale round-trip: saving a sale onto a pad and recalling a pad into a sale
    Subtype = Test;

    var
        _RestaurantAPI: Codeunit "NPR NPRE Restaurant API";
        _POSStore: Record "NPR POS Store";
        _POSUnit: Record "NPR POS Unit";
        _Restaurant: Record "NPR NPRE Restaurant";
        _Seating: Record "NPR NPRE Seating";
        _SeatingLocation: Record "NPR NPRE Seating Location";
        _ServFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        _ItemAddOn: Record "NPR NpIa Item AddOn";
        _Assert: Codeunit Assert;
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        _LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        _ConfirmCallCount: Integer;
        _ConfirmReply: Boolean;
        _POSInitialized: Boolean;
        _RestaurantInitialized: Boolean;
        _LastMessage: Text;
        MainCourseStepTok: Label 'MAIN', Locked = true;
        AttachedEntryTxt: Label '%1 > %2', Locked = true, Comment = '%1 = line description, %2 = description of the line it is attached to';
        CommentEntryTxt: Label '%1 (No. "%2", indentation %3)', Locked = true, Comment = '%1 = comment entry, %2 = No., %3 = indentation';
        MissingParentTxt: Label '(missing)', Locked = true;
        RowMismatchTxt: Label '%1: expected <%2>, actual <%3>. ', Locked = true, Comment = '%1 = scenario row, %2 = expected value, %3 = actual value';
        SnapshotEntryTxt: Label '%1|%2|%3|%4|%5|%6|%7; ', Locked = true, Comment = '%1 = line no., %2 = line type, %3 = No., %4 = description, %5 = attached to line no., %6 = indentation, %7 = quantity';

    #region POS sale to waiter pad

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithTwoLines_SavedToPad_LinesMatch()
    var
        FirstItem: Record Item;
        SecondItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] A POS sale is parked onto the table's bill
        // [GIVEN] A POS sale carrying two item lines and an open waiter pad
        Initialize();
        CreateItem(FirstItem);
        CreateItem(SecondItem);
        StartSaleWithLines(POSSession, SalePOS, FirstItem."No.", 2, SecondItem."No.", 3);
        CreatePad(WaiterPad);

        // [WHEN] The sale is saved onto the pad
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The pad carries both lines with their item, quantity and unit of measure
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        _Assert.AreEqual(2, WaiterPadLine.Count(), 'Both sale lines should have been saved onto the waiter pad.');
        FindPadLineForItem(WaiterPad."No.", FirstItem."No.", WaiterPadLine);
        _Assert.AreEqual(2, WaiterPadLine.Quantity, 'The first line should keep its quantity.');
        _Assert.AreEqual(FirstItem."Base Unit of Measure", WaiterPadLine."Unit of Measure Code", 'The first line should keep its unit of measure.');
        FindPadLineForItem(WaiterPad."No.", SecondItem."No.", WaiterPadLine);
        _Assert.AreEqual(3, WaiterPadLine.Quantity, 'The second line should keep its quantity.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleSavedToPad_CleanupRequested_SaleEmptiedAndUnlinked()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CleanupSuccessful: Boolean;
    begin
        // [SCENARIO] Saving a sale to a pad clears the register so the next guest can be served
        // [GIVEN] A sale that was recalled from a pad, so it holds a line and is pre-set to that pad
        //         The recall leg is what sets "NPRE Pre-Set Waiter Pad No." - without it the unlink assertion below
        //         would pass against a field that was never populated in the first place.
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.Find();
        _Assert.AreEqual(
            WaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The recall should have pre-set the sale to the pad.');

        // [WHEN] The sale is saved back with cleanup requested
        CleanupSuccessful := WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] Cleanup succeeded, the sale has no lines left and no longer points at the pad
        _Assert.IsTrue(CleanupSuccessful, 'Cleanup should succeed when every sale line is supported.');
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'A cleaned up sale should have no lines left.');
        SalePOS.Find();
        _Assert.AreEqual('', SalePOS."NPRE Pre-Set Waiter Pad No.", 'A cleaned up sale should no longer be pre-set to the waiter pad.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithUnsupportedLine_SavedToPad_CleanupRefused()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CleanupSuccessful: Boolean;
    begin
        // [SCENARIO] A sale holding something a waiter pad cannot carry is left alone rather than silently emptied
        // [GIVEN] A sale with a supported item line and one line of an unsupported type
        Initialize();
        CreateItem(Item);
        StartSaleWithLines(POSSession, SalePOS, Item."No.", 1, '', 0);
        AddUnsupportedSaleLine(SalePOS);
        CreatePad(WaiterPad);

        // [WHEN] The sale is saved with cleanup requested
        CleanupSuccessful := WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] Cleanup is refused and the whole sale is left intact - the unsupported line and the item line with it
        _Assert.IsFalse(CleanupSuccessful, 'Cleanup should be refused while unsupported lines remain on the sale.');
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetFilter("Line Type", '<>%1&<>%2', SaleLinePOS."Line Type"::Item, SaleLinePOS."Line Type"::Comment);
        _Assert.IsFalse(SaleLinePOS.IsEmpty(), 'The unsupported line should be left on the sale.');

        // The item line matters more than the unsupported one: a partial cleanup would take the guest's food off the
        // register while refusing to finish, which is the loss this refusal exists to prevent.
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        SaleLinePOS.SetRange("No.", Item."No.");
        _Assert.IsFalse(SaleLinePOS.IsEmpty(), 'A refused cleanup should leave the supported item line on the sale too.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SentLineDeletedInPOS_SaleSavedBack_PadLineKeptAtZero()
    var
        Item: Record Item;
        OtherItem: Record Item;
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        OtherPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        RequestNo: BigInteger;
    begin
        // [SCENARIO] Removing a dish the kitchen already started must reach the kitchen, not vanish silently
        // [GIVEN] A pad with a sent dish and a second line, recalled into a sale where the sent dish is then deleted
        Initialize();
        CreateRoutedItem(Item);
        CreateItem(OtherItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        AddPadLine(WaiterPad, OtherItem."No.", 1, OtherPadLine);
        SendPadToKitchen(WaiterPad);
        RequestNo := GetOnlyKitchenRequestNo(WaiterPad."No.");
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        // The recall modifies the sale header, so the local copy has to be refreshed before it is written to again.
        SalePOS.Find();
        DeleteSaleLineForItem(SalePOS, Item."No.");

        // [WHEN] The sale is saved back onto the pad
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The pad line survives with nothing outstanding and its kitchen request is cancelled
        WaiterPadLine.Find();
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'A line already sent to the kitchen should be reduced to zero rather than deleted.');
        KitchenRequest.Get(RequestNo);
        _Assert.AreEqual(KitchenRequest."Line Status"::Cancelled, KitchenRequest."Line Status", 'Removing the dish in POS should cancel the kitchen request.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnsentLineDeletedInPOS_SaleSavedBack_PadLineRemoved()
    var
        Item: Record Item;
        OtherItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        OtherPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] Removing a dish nobody has started simply takes it off the bill
        // [GIVEN] A pad with an unsent, unbilled line and a second line, recalled into a sale where the first is deleted
        Initialize();
        CreateItem(Item);
        CreateItem(OtherItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        AddPadLine(WaiterPad, OtherItem."No.", 1, OtherPadLine);
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        // The recall modifies the sale header, so the local copy has to be refreshed before it is written to again.
        SalePOS.Find();
        DeleteSaleLineForItem(SalePOS, Item."No.");

        // [WHEN] The sale is saved back onto the pad
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The deleted line is gone from the pad and the other one remains
        WaiterPadLine.Reset();
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        WaiterPadLine.SetRange("No.", Item."No.");
        _Assert.IsTrue(WaiterPadLine.IsEmpty(), 'An unsent, unbilled line removed in POS should be deleted from the pad.');
        WaiterPadLine.SetRange("No.", OtherItem."No.");
        _Assert.IsFalse(WaiterPadLine.IsEmpty(), 'The line that was not removed should still be on the pad.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadWithPrintedPreReceipt_NewLinesSaved_PreReceiptInvalidated()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] Adding to the bill after the pre-receipt was printed invalidates it
        // [GIVEN] A pad whose pre-receipt has been printed, and a sale with a new line
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        WaiterPad."Pre-receipt Printed" := true;
        WaiterPad.Modify();
        StartSaleWithLines(POSSession, SalePOS, Item."No.", 1, '', 0);

        // [WHEN] The sale is saved onto the pad
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The pre-receipt is marked as no longer valid
        WaiterPad.Find();
        _Assert.IsFalse(WaiterPad."Pre-receipt Printed", 'Adding lines should invalidate a previously printed pre-receipt.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadWithCommentLine_Recalled_CommentReachesTheSale()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CommentTok: Label 'No onions', Locked = true;
    begin
        // [SCENARIO] A kitchen note held on the pad reaches the register when the bill is recalled
        //            Only the recall leg is covered here - the comment is written straight onto the pad rather than
        //            saved down from a sale, so this does not pin the save direction.
        // [GIVEN] A pad holding an item line and a comment line attached to it
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        _LibraryRestaurant.AddWaiterPadCommentLine(WaiterPad."No.", CommentTok, WaiterPadLine."Line No.", WaiterPadLine);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The comment line is on the sale
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Comment);
        _Assert.IsTrue(SaleLinePOS.FindFirst(), 'The comment line should be recalled onto the sale.');
        _Assert.AreEqual(CommentTok, SaleLinePOS.Description, 'The comment text should survive the round-trip.');
    end;

    #endregion

    #region Waiter pad to POS sale

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalled_SaleHeaderPreset()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] Recalling a bill tells the register which table and party it belongs to
        // [GIVEN] A pad for four guests on a seating, carrying one line
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        WaiterPad."Number of Guests" := 4;
        WaiterPad.Modify();

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The sale header carries the pad, its seating and the party size
        SalePOS.Find();
        _Assert.AreEqual(WaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The sale should be pre-set to the recalled waiter pad.');
        _Assert.AreEqual(_Seating.Code, SalePOS."NPRE Pre-Set Seating Code", 'The sale should be pre-set to the pad''s seating.');
        _Assert.AreEqual(4, SalePOS."NPRE Number of Guests", 'The sale should carry the pad''s party size.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ConfirmHandler')]
    procedure PadWithLineClaimedByAnotherSale_RecallConfirmed_OnlyFreeLinesTaken()
    var
        Item: Record Item;
        OtherSalePOS: Record "NPR POS Sale";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        FirstLine: Record "NPR NPRE Waiter Pad Line";
        SecondLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] A bill partly loaded on another register warns the waiter, then hands over only what is free
        // [GIVEN] A pad with two lines, one of them bound to a different sale
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, FirstLine);
        AddPadLine(WaiterPad, Item."No.", 1, SecondLine);

        // The claiming sale has to be a genuinely different one. GetSaleFromWaiterPadToPOS excludes the current sale
        // from its "claimed elsewhere" filter, so binding the line to the sale being recalled into would skip the
        // whole confirm branch and leave this scenario untested.
        StartEmptySale(POSSession, OtherSalePOS);
        StartEmptySale(POSSession, SalePOS);
        SecondLine."Sale Retail ID" := OtherSalePOS.SystemId;
        SecondLine.Modify();
        _ConfirmReply := true;

        // [WHEN] The pad is recalled and the waiter accepts the warning
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The waiter was warned, and only the free line was copied across
        _Assert.AreEqual(1, _ConfirmCallCount, 'Recalling a pad with a line held by another sale should warn the waiter.');
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        _Assert.AreEqual(1, SaleLinePOS.Count(), 'Only the unclaimed pad line should be recalled.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ConfirmHandler')]
    procedure PadWithLineClaimedByAnotherSale_RecallDeclined_NothingTaken()
    var
        Item: Record Item;
        OtherSalePOS: Record "NPR POS Sale";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        FirstLine: Record "NPR NPRE Waiter Pad Line";
        SecondLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] Declining the warning abandons the recall rather than taking half the bill
        // [GIVEN] A pad with two lines, one of them bound to a different sale
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, FirstLine);
        AddPadLine(WaiterPad, Item."No.", 1, SecondLine);
        StartEmptySale(POSSession, OtherSalePOS);
        StartEmptySale(POSSession, SalePOS);
        SecondLine."Sale Retail ID" := OtherSalePOS.SystemId;
        SecondLine.Modify();
        _ConfirmReply := false;

        // [WHEN] The pad is recalled and the waiter declines the warning
        asserterror WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The recall is abandoned and the sale is left empty
        //         The confirm count is the assertion with teeth here. ExpectedErrorCode narrows the bare asserterror to
        //         the Error('') the decline raises, but the empty-sale check is partly true by construction: asserterror
        //         rolls the statement back, so nothing the recall did would have survived regardless.
        _Assert.ExpectedErrorCode('Dialog');
        _Assert.AreEqual(1, _ConfirmCallCount, 'The waiter should have been warned before the recall was abandoned.');
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'Declining the warning should leave the sale untouched.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ConfirmHandler')]
    procedure PadWithOnlyDishClaimedByAnotherSale_RecalledAndSaved_DishNotSentToKitchen()
    var
        Item: Record Item;
        OtherSalePOS: Record "NPR POS Sale";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A waiter who opens a bill another sale holds, and leaves again, does not send that sale's dish
        // [GIVEN] Auto-Send Kitchen Order = Yes, and a pad whose only dish is not sent yet and bound to a different sale
        Initialize();
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        StartEmptySale(POSSession, OtherSalePOS);
        WaiterPadLine."Sale Retail ID" := OtherSalePOS.SystemId;
        WaiterPadLine.Modify();

        // [WHEN] The pad is recalled, the waiter accepts the warning, and the sale is saved
        _ConfirmReply := true;
        RecallPad(WaiterPad, POSSession, SalePOS);
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The dish is not sent
        WaiterPadLine.CalcFields("Kitchen Order Sent");
        _Assert.IsFalse(WaiterPadLine."Kitchen Order Sent", 'Leaving the pad should not send a dish another sale holds.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadLineInNonBaseUnitOfMeasure_Recalled_UnitOfMeasureKept()
    var
        Item: Record Item;
        ItemUnitOfMeasure: Record "Item Unit of Measure";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] Recalling a bottle-sized line must not silently turn it back into glasses
        // [GIVEN] A pad line in a non-base unit of measure holding six base units
        Initialize();
        CreateItem(Item);
        _LibraryRestaurant.CreateItemUnitOfMeasure(Item, ItemUnitOfMeasure, 6);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        WaiterPadLine.Validate("Unit of Measure Code", ItemUnitOfMeasure.Code);
        WaiterPadLine.Validate(Quantity, 1);
        WaiterPadLine.Modify(true);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The recalled sale line keeps that unit of measure and its conversion
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        _Assert.IsTrue(SaleLinePOS.FindFirst(), 'The pad line should have been recalled.');
        _Assert.AreEqual(ItemUnitOfMeasure.Code, SaleLinePOS."Unit of Measure Code", 'Recall should keep the pad line''s unit of measure, not reset it to the item base unit.');
        _Assert.AreEqual(6, SaleLinePOS."Qty. per Unit of Measure", 'Recall should keep the unit of measure conversion.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure AddOnLineWithDiscount_Recalled_DiscountKept()
    var
        AddOnItem: Record Item;
        DishItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        AddOnLine: Record "NPR NPRE Waiter Pad Line";
        DishLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CustomDiscountPct: Decimal;
    begin
        // [SCENARIO] A discount written on a pad line survives being recalled into a sale
        //            Scoped to the discount round-tripping, and no further. The attached-line protection only gates
        //            discount *recalculation*, and this fixture gives the add-on item no competing price or discount
        //            rule for recall to apply - so detaching the line would leave this assertion passing. It does not
        //            distinguish an attached line from a standalone one, and the pad line is hand-built so it carries
        //            no amount either. The amount half is covered by AddOnBuiltInPOS_SavedAndRecalled_AmountNotReprised,
        //            which builds its line from a real POS sale; the repricing half is the same gap #9949 has below.
        // [GIVEN] A dish with an attached add-on line carrying a discount
        Initialize();
        CreateItem(DishItem);
        CreateItem(AddOnItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, DishItem."No.", 1, DishLine);
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", AddOnItem."No.", 1, DishLine."Line No.", AddOnLine);

        AddOnLine.Validate("Discount %", 10);
        AddOnLine.Modify(true);
        AddOnLine.Find();
        CustomDiscountPct := AddOnLine."Discount %";

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The recalled add-on line keeps its discount
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("No.", AddOnItem."No.");
        _Assert.IsTrue(SaleLinePOS.FindFirst(), 'The add-on line should have been recalled.');
        _Assert.AreEqual(CustomDiscountPct, SaleLinePOS."Discount %", 'Recall should keep the discount the add-on was given.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleAlreadyHoldingAPad_SecondPadRecalled_Rejected()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        FirstWaiterPad: Record "NPR NPRE Waiter Pad";
        SecondWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] One register cannot hold two tables' bills at once
        // [GIVEN] A sale already recalled from one pad, and a second pad
        Initialize();
        CreateItem(Item);
        CreatePad(FirstWaiterPad);
        AddPadLine(FirstWaiterPad, Item."No.", 1, WaiterPadLine);
        CreatePad(SecondWaiterPad);
        AddPadLine(SecondWaiterPad, Item."No.", 1, WaiterPadLine);
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(FirstWaiterPad, POSSession);

        // [WHEN] A second pad is recalled into the same sale
        asserterror WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(SecondWaiterPad, POSSession);

        // [THEN] The attempt is rejected
        _Assert.ExpectedErrorCode('TestField');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure AddOnBuiltInPOS_SavedAndRecalled_AmountNotReprised()
    var
        AddOnItem: Record Item;
        DishItem: Record Item;
        ItemAddOn: Record "NPR NpIa Item AddOn";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        AddOnUnitPrice: Decimal;
        PadAmountInclVAT: Decimal;
    begin
        // [SCENARIO] An add-on priced by its add-on configuration is billed at that price after a round-trip,
        //            rather than being repriced from the item card
        //
        // NOTE ON WHAT THIS DOES NOT PIN. Mutation testing on 2026-09-02 showed this test still passes when the
        // attached-line protection in GetSaleLineFromWaiterPadToPOS - the SetSkipCalcDiscount / "Manual Item Sales
        // Price" block that is the #9949 fix - is disabled. The amount survives here by direct assignment, so the
        // protection never has to do anything in this fixture. Detecting its removal needs a competing price or
        // discount rule on the add-on item that recall would otherwise apply. Until that is added, treat this as
        // covering "the amount round-trips", not "the #9949 fix is in place".
        // [GIVEN] A dish and an attached add-on built in the POS at a price of its own, saved onto a pad
        Initialize();
        CreateItem(DishItem);
        CreateItem(AddOnItem);
        _LibraryRestaurant.CreateItemAddon(ItemAddOn);
        AddOnUnitPrice := 17;
        // Guard against a vacuous pass: if the add-on happened to be priced at its item card price, repricing on
        // recall would be indistinguishable from preserving it.
        _Assert.AreNotEqual(AddOnUnitPrice, AddOnItem."Unit Price", 'The add-on price under test must differ from the item card price for this scenario to mean anything.');
        StartSaleWithLines(POSSession, SalePOS, DishItem."No.", 1, AddOnItem."No.", 1);
        AttachSaleLineAsAddOn(SalePOS, DishItem."No.", AddOnItem."No.", ItemAddOn."No.", AddOnUnitPrice);
        CreatePad(WaiterPad);
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // The pad line now holds the amounts the POS calculated, which is what a real add-on line looks like.
        FindPadLineForItem(WaiterPad."No.", AddOnItem."No.", WaiterPadLine);
        PadAmountInclVAT := WaiterPadLine."Amount Incl. VAT";
        _Assert.AreNotEqual(0, PadAmountInclVAT, 'The saved add-on line should carry the amount the POS calculated.');
        _Assert.AreNotEqual(0, WaiterPadLine."Attached to Line No.", 'The saved add-on line should stay attached to its dish.');

        // [WHEN] The pad is recalled into a fresh sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The recalled add-on bills the same amount it was saved at
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("No.", AddOnItem."No.");
        _Assert.IsTrue(SaleLinePOS.FindFirst(), 'The add-on line should have been recalled.');
        _Assert.AreEqual(PadAmountInclVAT, SaleLinePOS."Amount Including VAT", 'Recall should bill the add-on at the amount it was sold for, not reprice it from the item card.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleLineWithPOSInfo_SavedAndRecalled_POSInfoSurvives()
    var
        Item: Record Item;
        POSInfo: Record "NPR POS Info";
        POSInfoTransaction: Record "NPR POS Info Transaction";
        POSInfoWaiterPadLink: Record "NPR POS Info NPRE Waiter Pad";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        POSInfoValueTok: Label 'Allergy: shellfish', Locked = true;
    begin
        // [SCENARIO] Information captured against a sale line survives being parked on the bill and picked up again
        // [GIVEN] A sale line carrying a POS Info value
        Initialize();
        CreateItem(Item);
        CreatePOSInfo(POSInfo);
        StartSaleWithLines(POSSession, SalePOS, Item."No.", 1, '', 0);
        FindSaleLineForItem(SalePOS, Item."No.", SaleLinePOS);
        AddPOSInfoToSaleLine(SaleLinePOS, POSInfo.Code, POSInfoValueTok);
        CreatePad(WaiterPad);

        // [WHEN] The sale is saved onto the pad
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The pad line carries the POS Info
        FindPadLineForItem(WaiterPad."No.", Item."No.", WaiterPadLine);
        POSInfoWaiterPadLink.SetRange("Waiter Pad No.", WaiterPad."No.");
        POSInfoWaiterPadLink.SetRange("Waiter Pad Line No.", WaiterPadLine."Line No.");
        POSInfoWaiterPadLink.SetRange("POS Info Code", POSInfo.Code);
        _Assert.IsTrue(POSInfoWaiterPadLink.FindFirst(), 'The POS Info should have been saved onto the waiter pad line.');
        _Assert.AreEqual(POSInfoValueTok, POSInfoWaiterPadLink."POS Info", 'The saved POS Info should keep its value.');

        // [WHEN] The pad is recalled into a fresh sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The POS Info is back on the recalled sale line, exactly once
        FindSaleLineForItem(SalePOS, Item."No.", SaleLinePOS);
        POSInfoTransaction.SetRange("Register No.", SaleLinePOS."Register No.");
        POSInfoTransaction.SetRange("Sales Ticket No.", SaleLinePOS."Sales Ticket No.");
        POSInfoTransaction.SetRange("Sales Line No.", SaleLinePOS."Line No.");
        POSInfoTransaction.SetRange("POS Info Code", POSInfo.Code);
        _Assert.AreEqual(1, POSInfoTransaction.Count(), 'The recalled sale line should carry the POS Info exactly once.');
        POSInfoTransaction.FindFirst();
        _Assert.AreEqual(POSInfoValueTok, POSInfoTransaction."POS Info", 'The recalled POS Info should keep its value.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SentLineRemovedAndSaved_PadRecalled_RemovedLineNotOnSale()
    var
        Item: Record Item;
        OtherItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OtherPadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] A dish removed after it was sent to the kitchen is not shown again when the table is recalled
        // [GIVEN] A pad with a sent dish and a second dish, where the sent dish was deleted in POS and the sale saved back
        Initialize();
        CreateRoutedItem(Item);
        CreateItem(OtherItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        AddPadLine(WaiterPad, OtherItem."No.", 1, OtherPadLine);
        SendPadToKitchen(WaiterPad);
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.Find();
        DeleteSaleLineForItem(SalePOS, Item."No.");
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);
        WaiterPadLine.Find();
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'Test prerequisite: the removed dish should be kept on the pad at quantity 0.');

        // [WHEN] The pad is recalled into a new sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] Only the dish that still has to be paid is on the sale
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        _Assert.AreEqual(1, SaleLinePOS.Count(), 'Only the dish that still has to be paid should be recalled.');
        FindSaleLineForItem(SalePOS, OtherItem."No.", SaleLinePOS);

        // [THEN] The removed dish stays on the pad at 0, held by the sale without a sale line of its own
        WaiterPadLine.Find();
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'The removed dish should stay on the pad at quantity 0.');
        _Assert.AreEqual(SalePOS.SystemId, WaiterPadLine."Sale Retail ID", 'The hidden line should be held by the sale the pad was recalled into.');
        _Assert.IsTrue(IsNullGuid(WaiterPadLine."Sale Line Retail ID"), 'The hidden line should have no POS sale line.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadWithBillingEdgeCases_Recalled_OnlyLinesLeftToBillShown()
    var
        PaidItem: Record Item;
        PartlyPaidItem: Record Item;
        ReturnItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CommentTok: Label 'Birthday table', Locked = true;
    begin
        // [SCENARIO] Only lines with something left to bill reach the sale, and a comment on no dish always does
        // [GIVEN] A pad with a paid line, a partly paid line, a line with a negative quantity and a comment on no dish
        Initialize();
        CreateItem(PaidItem);
        CreateItem(PartlyPaidItem);
        CreateItem(ReturnItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, PaidItem."No.", 1, WaiterPadLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, 1);
        AddPadLine(WaiterPad, PartlyPaidItem."No.", 2, WaiterPadLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, 1);
        AddPadLine(WaiterPad, ReturnItem."No.", -1, WaiterPadLine);
        _LibraryRestaurant.AddWaiterPadCommentLine(WaiterPad."No.", CommentTok, 0, WaiterPadLine);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The paid line stays off the sale
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("No.", PaidItem."No.");
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'A line that is paid in full should not be recalled.');

        // [THEN] The other lines come back with what is left to bill, and so does the comment
        FindSaleLineForItem(SalePOS, PartlyPaidItem."No.", SaleLinePOS);
        _Assert.AreEqual(1, SaleLinePOS.Quantity, 'A partly paid line should be recalled with the quantity still to pay.');
        FindSaleLineForItem(SalePOS, ReturnItem."No.", SaleLinePOS);
        _Assert.AreEqual(-1, SaleLinePOS.Quantity, 'A line with a negative quantity is not settled and should be recalled.');
        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Comment);
        _Assert.AreEqual(1, SaleLinePOS.Count(), 'A comment on no dish should always be recalled.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ZeroDishWithAddOnChainToBill_PadRecalled_WholeChainOnSale()
    var
        AddOnItem: Record Item;
        DishItem: Record Item;
        SubAddOnItem: Record Item;
        ItemAddOn: Record "NPR NpIa Item AddOn";
        SalePOS: Record "NPR POS Sale";
        AddOnSaleLinePOS: Record "NPR POS Sale Line";
        DishSaleLinePOS: Record "NPR POS Sale Line";
        SubAddOnSaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        AddOnLine: Record "NPR NPRE Waiter Pad Line";
        DishLine: Record "NPR NPRE Waiter Pad Line";
        SubAddOnLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] A dish at 0 stays on the sale while an add-on further down its chain still has to be paid
        // [GIVEN] A dish at 0 with an add-on at 0, and under that add-on a second add-on still to pay
        Initialize();
        CreateItem(DishItem);
        CreateItem(AddOnItem);
        CreateItem(SubAddOnItem);
        _LibraryRestaurant.CreateItemAddon(ItemAddOn);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, DishItem."No.", 0, DishLine);
        AddAddOnPadLine(WaiterPad, AddOnItem."No.", 0, DishLine."Line No.", ItemAddOn."No.", AddOnLine);
        AddAddOnPadLine(WaiterPad, SubAddOnItem."No.", 1, AddOnLine."Line No.", ItemAddOn."No.", SubAddOnLine);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The whole chain is on the sale, each add-on attached to the line above it
        FindSaleLineForItem(SalePOS, DishItem."No.", DishSaleLinePOS);
        FindSaleLineForItem(SalePOS, AddOnItem."No.", AddOnSaleLinePOS);
        FindSaleLineForItem(SalePOS, SubAddOnItem."No.", SubAddOnSaleLinePOS);
        _Assert.AreEqual(DishSaleLinePOS."Line No.", AppliesToSaleLineNo(AddOnSaleLinePOS), 'The add-on should be attached to the dish on the sale.');
        _Assert.AreEqual(AddOnSaleLinePOS."Line No.", AppliesToSaleLineNo(SubAddOnSaleLinePOS), 'The second add-on should be attached to the first add-on on the sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CommentOnPaidDish_RecalledAndSavedBack_HiddenAndKept()
    var
        OpenItem: Record Item;
        PaidItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        CommentLine: Record "NPR NPRE Waiter Pad Line";
        OpenLine: Record "NPR NPRE Waiter Pad Line";
        PaidLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CommentTok: Label 'No onions', Locked = true;
    begin
        // [SCENARIO] A comment goes with its dish: hidden while the dish is paid, and still on the pad for the kitchen
        // [GIVEN] A paid dish with a comment numbered before it, and a dish still to pay
        Initialize();
        CreateItem(PaidItem);
        CreateItem(OpenItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, PaidItem."No.", 1, PaidLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(PaidLine, 1);
        AddCommentNumberedBefore(PaidLine, CommentTok, CommentLine);
        AddPadLine(WaiterPad, OpenItem."No.", 1, OpenLine);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] Only the dish still to pay is on the sale
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        _Assert.AreEqual(1, SaleLinePOS.Count(), 'Neither the paid dish nor its comment should be recalled.');
        FindSaleLineForItem(SalePOS, OpenItem."No.", SaleLinePOS);

        // [WHEN] The sale is saved back onto the pad
        SalePOS.Find();
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The comment is still on the pad
        _Assert.IsTrue(CommentLine.Find(), 'Saving the sale back should not delete a comment the recall hid.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptySelectionOnBilledPadIsRejected()
    var
        PaidItem: Record Item;
        ZeroQtyItem: Record Item;
        OpenItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        PaidLine: Record "NPR NPRE Waiter Pad Line";
        CommentLine: Record "NPR NPRE Waiter Pad Line";
        ZeroQtyLine: Record "NPR NPRE Waiter Pad Line";
        OpenLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CommentTok: Label 'No onions', Locked = true;
    begin
        // [SCENARIO] An empty selection cannot reset a partly billed pad.
        // [GIVEN] The last open item was deleted from a recalled sale with a paid dish.
        Initialize();
        CreatePad(WaiterPad);
        CreateItem(PaidItem);
        AddPadLine(WaiterPad, PaidItem."No.", 1, PaidLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(PaidLine, 1);
        SetPadLinePrice(PaidLine, 20);
        AddCommentNumberedBefore(PaidLine, CommentTok, CommentLine);
        CreateItem(ZeroQtyItem);
        AddPadLine(WaiterPad, ZeroQtyItem."No.", 0, ZeroQtyLine);
        CreateItem(OpenItem);
        AddPadLine(WaiterPad, OpenItem."No.", 1, OpenLine);

        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.GetBySystemId(SalePOS.SystemId);
        DeleteSaleLineForItem(SalePOS, OpenItem."No.");
        Commit();

        // [WHEN] The caller saves an empty selection.
        asserterror SaveCurrentSelection(WaiterPad, SalePOS);

        // [THEN] The save fails without removing comments, hidden lines or open quantities.
        _Assert.ExpectedError('already contains billed items');
        _Assert.IsTrue(CommentLine.Get(CommentLine."Waiter Pad No.", CommentLine."Line No."), 'The paid dish must retain its hidden kitchen note.');
        _Assert.AreEqual(CommentTok, CommentLine.Description, 'The kitchen note must retain its text.');
        _Assert.AreEqual(PaidLine."Line No.", CommentLine."Attached to Line No.", 'The note must stay attached to the paid dish.');
        _Assert.IsTrue(ZeroQtyLine.Get(ZeroQtyLine."Waiter Pad No.", ZeroQtyLine."Line No."), 'The unsent zero-quantity dish hidden on recall must survive.');
        PaidLine.Get(PaidLine."Waiter Pad No.", PaidLine."Line No.");
        _Assert.AreEqual(1, PaidLine."Billed Quantity", 'The paid dish must retain its billed quantity.');
        _Assert.AreEqual(20, PaidLine."Amount Incl. VAT", 'The rejected selection must preserve the paid amount.');
        OpenLine.Get(OpenLine."Waiter Pad No.", OpenLine."Line No.");
        _Assert.AreEqual(1, OpenLine.Quantity, 'The rejected selection must preserve the open dish.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaveSelectionPreservesHiddenZeroQuantityDishAndNote()
    var
        ZeroQtyItem: Record Item;
        OpenItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLine: Record "NPR POS Sale Line";
        Pad: Record "NPR NPRE Waiter Pad";
        ZeroQtyLine: Record "NPR NPRE Waiter Pad Line";
        CommentLine: Record "NPR NPRE Waiter Pad Line";
        OpenLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        PadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CommentTok: Label 'No onions', Locked = true;
    begin
        // [SCENARIO] Saving visible items preserves hidden order history.
        // [GIVEN] A pad has an open item and a zero-quantity dish with a note.
        Initialize();
        CreatePad(Pad);
        CreateItem(ZeroQtyItem);
        AddPadLine(Pad, ZeroQtyItem."No.", 0, ZeroQtyLine);
        AddCommentNumberedBefore(ZeroQtyLine, CommentTok, CommentLine);
        CreateItem(OpenItem);
        AddPadLine(Pad, OpenItem."No.", 1, OpenLine);
        StartEmptySale(POSSession, SalePOS);
        PadPOSMgt.GetSaleFromWaiterPadToPOS(Pad, POSSession);
        SalePOS.GetBySystemId(SalePOS.SystemId);
        FindSaleLineForItem(SalePOS, OpenItem."No.", SaleLine);

        // [WHEN] The caller saves the recalled selection.
        SaveCurrentSelection(Pad, SalePOS);

        // [THEN] The hidden dish and note retain their link alongside the open item.
        ZeroQtyLine.Get(Pad."No.", ZeroQtyLine."Line No.");
        ZeroQtyLine.TestField(Quantity, 0);
        CommentLine.Get(Pad."No.", CommentLine."Line No.");
        CommentLine.TestField("Attached to Line No.", ZeroQtyLine."Line No.");
        CommentLine.TestField(Description, CommentTok);
        OpenLine.Get(Pad."No.", OpenLine."Line No.");
        OpenLine.TestField("Selected POS Line ID", SaleLine.SystemId);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptySaleSyncDefersCancellationAndKeepsPadOpenForNewItems()
    var
        Item: Record Item;
        ReplacementItem: Record Item;
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        SalePOS: Record "NPR POS Sale";
        SeatingLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        StoredPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        TempItems: Record "NPR NPRE W.Pad.Line Out.Buffer" temporary;
        CategoryByItem: Dictionary of [Code[20], Code[20]];
        PadIds: List of [Guid];
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        RequestNo: BigInteger;
    begin
        // [SCENARIO] Emptying a sale allows a replacement order on the same pad.
        // [GIVEN] The cashier deletes the last sent dish after recall.
        Initialize();
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        RequestNo := GetOnlyKitchenRequestNo(WaiterPad."No.");
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.GetBySystemId(SalePOS.SystemId);
        DeleteSaleLineForItem(SalePOS, Item."No.");
        WaiterPad.Get(WaiterPad."No.");
        WaiterPad."Pre-receipt Printed" := true;
        WaiterPad.Modify();

        // [WHEN] The caller synchronizes an empty selection.
        SaveCurrentSelection(WaiterPad, SalePOS);

        // [THEN] The pre-receipt is invalidated and the kitchen request stays active.
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad."Pre-receipt Printed", 'Removing the last sent dish must invalidate its pre-receipt.');
        _Assert.IsFalse(WaiterPad.Closed, 'The pad must stay open until the kitchen receives the cancellation.');
        SeatingLink.SetRange("Waiter Pad No.", WaiterPad."No.");
        SeatingLink.SetRange("Seating Code", _Seating.Code);
        SeatingLink.FindFirst();
        _Assert.IsFalse(SeatingLink.Closed, 'Sync must keep the pad linked to its seating.');
        WaiterPadLine.Get(WaiterPadLine."Waiter Pad No.", WaiterPadLine."Line No.");
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'The removed dish must stay on the pad at zero quantity.');
        KitchenRequest.Get(RequestNo);
        _Assert.AreNotEqual(KitchenRequest."Line Status"::Cancelled, KitchenRequest."Line Status", 'Sync must defer the kitchen cancellation.');

        // [WHEN] The cancellation is sent to the kitchen.
        SendPadToKitchen(WaiterPad);

        // [THEN] The request is cancelled and the pad remains open.
        KitchenRequest.Get(RequestNo);
        _Assert.AreEqual(KitchenRequest."Line Status"::Cancelled, KitchenRequest."Line Status", 'Sending the changes must cancel the original request.');
        StoredPad.Get(WaiterPad."No.");
        _Assert.IsFalse(StoredPad.Closed, 'Removing the last dish must leave the pad open for the next order.');
        SeatingLink.Get(_Seating.Code, WaiterPad."No.");
        _Assert.IsFalse(SeatingLink.Closed, 'Removing the last dish must keep the seating occupied.');
        SalePOS.GetBySystemId(SalePOS.SystemId);
        _Assert.AreEqual(WaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The sale must still belong to the pad.');

        // [WHEN] The caller saves and sends a replacement item.
        CreateRoutedItem(ReplacementItem);
        _LibraryPOSMock.CreateItemLine(POSSession, ReplacementItem."No.", 1);
        SaveCurrentSelection(WaiterPad, SalePOS);
        SendPadToKitchen(WaiterPad);

        // [THEN] Ordered items reflect the replacement and respect the pad filter.
        PadIds.Add(WaiterPad.SystemId);
        _RestaurantAPI.GetOrderedItems(PadIds, TempItems, CategoryByItem);
        TempItems.SetRange("No.", ReplacementItem."No.");
        _Assert.IsFalse(TempItems.IsEmpty(), 'The replacement dish must appear among the ordered items for the same pad.');
        Clear(PadIds);
        _RestaurantAPI.GetOrderedItems(PadIds, TempItems, CategoryByItem);
        _Assert.IsTrue(TempItems.IsEmpty(), 'An empty request must clear the previous batch and return no items.');
        _Assert.AreEqual(0, CategoryByItem.Count(), 'An empty request must clear item categories.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LastAddOnRemovalIsDeferredUntilKitchenSend()
    var
        Dish: Record Item;
        AddOn: Record Item;
        Pad: Record "NPR NPRE Waiter Pad";
        DishLine: Record "NPR NPRE Waiter Pad Line";
        AddOnLine: Record "NPR NPRE Waiter Pad Line";
        Modifier: Record "NPR NPRE Kitchen Req. Modif.";
        Station: Record "NPR NPRE Kitchen Req. Station";
        Sale: Record "NPR POS Sale";
        POSSession: Codeunit "NPR POS Session";
        RequestNo: BigInteger;
    begin
        // [SCENARIO] Kitchen modifiers change only on an explicit send.
        // [GIVEN] A kitchen station has acknowledged the only add-on.
        Initialize();
        CreateRoutedItem(Dish);
        CreateItem(AddOn);
        CreatePad(Pad);
        AddPadLine(Pad, Dish."No.", 1, DishLine);
        AddAddOnPadLine(Pad, AddOn."No.", 1, DishLine."Line No.", _ItemAddOn."No.", AddOnLine);
        SendPadToKitchen(Pad);
        RequestNo := GetOnlyKitchenRequestNo(Pad."No.");
        Modifier.SetRange("Request No.", RequestNo);
        _Assert.AreEqual(1, Modifier.Count(), 'The dish must start with exactly one kitchen modifier.');
        Modifier.FindFirst();
        _Assert.AreEqual(AddOn."No.", Modifier."No.", 'The modifier must be the add-on that will be removed.');
        Station.SetRange("Request No.", RequestNo);
        Station.FindFirst();
        Station."Qty. Change Not Accepted" := false;
        Station.Modify();

        // [WHEN] The caller removes the add-on and saves the dish.
        RecallPad(Pad, POSSession, Sale);
        DeleteSaleLineForItem(Sale, AddOn."No.");
        SaveCurrentSelection(Pad, Sale);

        // [THEN] The pad changes while the kitchen retains the modifier.
        FindPadLineForItem(Pad."No.", Dish."No.", DishLine);
        _Assert.AreEqual(1, DishLine.Quantity, 'The dish quantity must stay unchanged.');
        AddOnLine.SetRange("Waiter Pad No.", Pad."No.");
        AddOnLine.SetRange("No.", AddOn."No.");
        AddOnLine.SetFilter(Quantity, '<>0');
        _Assert.IsTrue(AddOnLine.IsEmpty(), 'The pad must reflect the removal before sending.');
        _Assert.IsTrue(Modifier.GetBySystemId(Modifier.SystemId), 'Sync must keep the original kitchen modifier.');
        Station.Get(RequestNo, Station."Line No.");
        _Assert.IsFalse(Station."Qty. Change Not Accepted", 'Sync must leave the kitchen station acknowledged.');

        // [WHEN] The caller sends the changes.
        _Assert.IsTrue(SendPadToKitchen(Pad), 'Removing only the last modifier must report a kitchen update.');

        // [THEN] The modifier disappears and the station receives the update.
        _Assert.IsTrue(Modifier.IsEmpty(), 'The explicit send must remove the last kitchen modifier.');
        Station.Get(RequestNo, Station."Line No.");
        _Assert.IsTrue(Station."Qty. Change Not Accepted", 'The explicit send must notify the station.');

        Station."Qty. Change Not Accepted" := false;
        Station.Modify();

        // [WHEN] The same order is sent again after acknowledgement.
        _Assert.IsFalse(SendPadToKitchen(Pad), 'Retrying an unchanged sale must report no kitchen update.');

        // [THEN] The station gets no duplicate change.
        Station.Get(RequestNo, Station."Line No.");
        _Assert.IsFalse(Station."Qty. Change Not Accepted", 'A retry must leave the acknowledged station unchanged.');
        _Assert.AreEqual(RequestNo, GetOnlyKitchenRequestNo(Pad."No."), 'The send and retry must keep the original request.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleSyncRejectsDifferentWaiterPad()
    var
        Item: Record Item;
        Sale: Record "NPR POS Sale";
        Pad: Record "NPR NPRE Waiter Pad";
        OtherPad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A selection belongs to the preset pad.
        // [GIVEN] The sale was recalled from one of two pads.
        Initialize();
        CreateItem(Item);
        CreatePad(Pad);
        CreatePad(OtherPad);
        AddPadLine(Pad, Item."No.", 2, PadLine);
        RecallPad(Pad, POSSession, Sale);
        Commit();

        // [WHEN] The caller targets the other pad.
        asserterror SaveCurrentSelection(OtherPad, Sale);

        // [THEN] The request fails without changing either pad.
        _Assert.ExpectedError(Sale.FieldCaption("NPRE Pre-Set Waiter Pad No."));
        _Assert.IsFalse(_RestaurantAPI.HasWaiterPadLines(OtherPad), 'The other pad must not receive a copy of the sale.');
        PadLine.Get(PadLine."Waiter Pad No.", PadLine."Line No.");
        _Assert.AreEqual(2, PadLine.Quantity, 'The original pad must retain its quantity.');
        _Assert.AreEqual(Sale.SystemId, PadLine."Sale Retail ID", 'The original pad must retain the sale link.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleSyncRejectsMissingSaleIdBeforeCleaningPad()
    var
        Item: Record Item;
        EmptySale: Record "NPR POS Sale";
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        // [SCENARIO] Clearing a selection requires a persisted sale.
        // [GIVEN] An empty sale has a pad number but no SystemId.
        Initialize();
        CreateItem(Item);
        CreatePad(Pad);
        AddPadLine(Pad, Item."No.", 2, PadLine);
        _Assert.IsTrue(IsNullGuid(PadLine."Sale Retail ID"), 'The pad line must have no sale link.');
        EmptySale."NPRE Pre-Set Waiter Pad No." := Pad."No.";
        Commit();

        // [WHEN] The caller saves an empty selection.
        asserterror SaveCurrentSelection(Pad, EmptySale);

        // [THEN] Validation fails before removing any pad lines.
        _Assert.ExpectedError(EmptySale.FieldCaption(SystemId));
        PadLine.Get(PadLine."Waiter Pad No.", PadLine."Line No.");
        _Assert.AreEqual(2, PadLine.Quantity, 'The unlinked pad line must survive the rejected sync.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EmptySaleSyncKeepsEmptyPadOpen()
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] An empty selection does not close a new pad.
        // [GIVEN] An empty pad has been recalled.
        Initialize();
        CreatePad(WaiterPad);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] The caller synchronizes the empty sale.
        SaveCurrentSelection(WaiterPad, SalePOS);

        // [THEN] The pad remains open.
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsFalse(WaiterPad.Closed, 'Syncing an empty sale must keep the empty pad open.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadWithOnlyHiddenLines_RecalledAndCancelled_PadClosed()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] A table with nothing left to bill opens as an empty sale, and cancelling that sale frees the table
        // [GIVEN] A pad whose only dish was sent to the kitchen and then taken down to 0
        Initialize();
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        WaiterPadLine.Find();
        WaiterPadLine.Validate(Quantity, 0);
        WaiterPadLine.Modify(true);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The sale has no lines but still belongs to the table
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'A table with nothing left to bill should be recalled into an empty sale.');
        SalePOS.Find();
        _Assert.AreEqual(WaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The empty sale should still be pre-set to the table''s waiter pad.');

        // [WHEN] The sale is cancelled
        WaiterPad.Find();
        WaiterPadPOSMgt.CleanupWaiterPadOnSaleCancel(SalePOS, WaiterPad);

        // [THEN] The pad is closed by the cancelled sale
        WaiterPad.Find();
        _Assert.IsTrue(WaiterPad.Closed, 'Cancelling the sale should close a pad with nothing left to bill.');
        _Assert.AreEqual(WaiterPad."Close Reason"::"Cancelled Sale", WaiterPad."Close Reason", 'The pad should record that a cancelled sale closed it.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadWithOnlyHiddenLines_RecalledAndSaved_HeaderPOSInfoAndLinesIntact()
    var
        Item: Record Item;
        POSInfo: Record "NPR POS Info";
        POSInfoTransaction: Record "NPR POS Info Transaction";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        CommentLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        CommentTok: Label 'No onions', Locked = true;
        POSInfoValueTok: Label 'Table for six', Locked = true;
    begin
        // [SCENARIO] A table with nothing left to bill can be opened and put back without losing or leaking anything
        // [GIVEN] A pad holding header POS Info and only a dish at 0 with a comment on it
        Initialize();
        CreateItem(Item);
        CreatePOSInfo(POSInfo);
        CreatePad(WaiterPad);
        AddPadHeaderPOSInfo(WaiterPad, POSInfo.Code, POSInfoValueTok);
        AddPadLine(WaiterPad, Item."No.", 0, WaiterPadLine);
        _LibraryRestaurant.AddWaiterPadCommentLine(WaiterPad."No.", CommentTok, WaiterPadLine."Line No.", CommentLine);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The header POS Info is on the sale, and nothing was written without a register
        POSInfoTransaction.SetRange("POS Info Code", POSInfo.Code);
        POSInfoTransaction.SetRange("Register No.", '');
        _Assert.IsTrue(POSInfoTransaction.IsEmpty(), 'Recalling the pad should not write POS Info without a register number.');
        FilterSaleHeaderPOSInfo(SalePOS, POSInfo.Code, POSInfoTransaction);
        _Assert.IsTrue(POSInfoTransaction.FindFirst(), 'The pad''s header POS Info should be on the recalled sale.');
        _Assert.AreEqual(POSInfoValueTok, POSInfoTransaction."POS Info", 'The header POS Info should keep its value.');

        // [WHEN] The sale is saved back onto the pad
        SalePOS.Find();
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The header POS Info is off the sale again
        _Assert.IsTrue(POSInfoTransaction.IsEmpty(), 'Saving the sale back should take the pad''s header POS Info off the sale.');

        // [THEN] The pad lines are untouched and released from the sale
        WaiterPadLine.Find();
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'The dish should stay on the pad at quantity 0.');
        _Assert.IsTrue(IsNullGuid(WaiterPadLine."Sale Retail ID"), 'Saving with cleanup should release the dish from the sale.');
        _Assert.IsTrue(CommentLine.Find(), 'Saving the sale back should not delete the comment the recall hid.');
        _Assert.IsTrue(IsNullGuid(CommentLine."Sale Retail ID"), 'Saving with cleanup should release the comment from the sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure HiddenDishOnPad_LastVisibleDishDeletedAndSaved_KitchenRequestCancelled()
    var
        Item: Record Item;
        RemovedItem: Record Item;
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        RemovedPadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        RequestNo: BigInteger;
    begin
        // [SCENARIO] Deleting the last dish shown for a table reaches the kitchen, also when the table holds a dish removed earlier
        // [GIVEN] A pad with a removed dish at 0 and a sent dish, recalled into a sale where the sent dish is then deleted
        Initialize();
        CreateItem(RemovedItem);
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, RemovedItem."No.", 0, RemovedPadLine);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        RequestNo := GetOnlyKitchenRequestNo(WaiterPad."No.");
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.Find();
        DeleteSaleLineForItem(SalePOS, Item."No.");

        // [WHEN] The sale, now without lines, is saved back onto the pad
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);

        // [THEN] The deleted dish is reduced to 0 and its kitchen request is cancelled
        WaiterPadLine.Find();
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'Deleting the last shown dish should reduce it to 0 on the pad.');
        KitchenRequest.Get(RequestNo);
        _Assert.AreEqual(KitchenRequest."Line Status"::Cancelled, KitchenRequest."Line Status", 'Deleting the last shown dish should cancel its kitchen request.');

        // [THEN] The dish removed earlier is still on the pad
        _Assert.IsTrue(RemovedPadLine.Find(), 'The dish removed earlier should stay on the pad.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishSentAndDeletedInPOS_SaleSaved_KitchenRequestCancelledAndPadOpen()
    var
        Item: Record Item;
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        RequestNo: BigInteger;
    begin
        // [SCENARIO] Deleting the only dish of a table takes it off the bill and out of the kitchen
        // [GIVEN] A pad with one sent dish, recalled into a sale where that dish is then deleted
        Initialize();
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        RequestNo := GetOnlyKitchenRequestNo(WaiterPad."No.");
        RecallPad(WaiterPad, POSSession, SalePOS);
        DeleteSaleLineForItem(SalePOS, Item."No.");

        // [WHEN] The sale, now without lines, is saved back onto the pad
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The dish is reduced to 0 and its kitchen request is cancelled
        WaiterPadLine.Find();
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'Deleting the only dish should reduce it to 0 on the pad.');
        KitchenRequest.Get(RequestNo);
        _Assert.AreEqual(KitchenRequest."Line Status"::Cancelled, KitchenRequest."Line Status", 'Deleting the only dish should cancel its kitchen request.');

        // [THEN] The pad stays open for the next order
        WaiterPad.Find();
        _Assert.IsFalse(WaiterPad.Closed, 'Deleting the only dish should leave the pad open.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishNotSentDeletedInPOS_SaleSavedAndPadRecalled_SaleEmpty()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] The only dish of a bill, deleted before it was sent, does not come back when the bill is opened again
        // [GIVEN] A pad with one dish that was not sent, recalled into a sale where that dish is deleted and the sale saved back
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);
        DeleteSaleLineForItem(SalePOS, Item."No.");
        SaveSaleToPad(SalePOS, WaiterPad);

        // [WHEN] The pad is recalled again
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] The sale is on the pad and has no lines
        _Assert.AreEqual(WaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The recall should have pre-set the sale to the pad.');
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'The deleted dish should not come back on the sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishDeletedInPOSAfterThePadClosed_SaleSaved_SaleLeavesThePad()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
    begin
        // [SCENARIO] A waiter who deletes the only dish after the pre-receipt closed the bill can still go back to the tables
        // [GIVEN] Close Waiter Pad On = Pre-Receipt, and a pad with one sent dish, closed by a pre-receipt printed from the sale
        Initialize();
        ConfigurePadClosing("NPR NPRE Serv.Flow Close W/Pad"::"Pre-Receipt", false);
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        RecallPad(WaiterPad, POSSession, SalePOS);
        _LibraryRestaurant.RunWaiterPadAction(POSSession, WPadAction::"Print Pre-Receipt", false);
        WaiterPad.Find();
        _Assert.IsTrue(WaiterPad.Closed, 'The pre-receipt should have closed the pad.');

        // [WHEN] The dish is deleted in the sale and the sale is saved
        DeleteSaleLineForItem(SalePOS, Item."No.");
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The sale is off the pad, and the closed pad keeps its dish
        _Assert.AreEqual('', SalePOS."NPRE Pre-Set Waiter Pad No.", 'The sale should have left the closed pad.');
        WaiterPadLine.Find();
        _Assert.AreEqual(1, WaiterPadLine.Quantity, 'A closed pad should keep the dish it was closed with.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishDeletedInPOS_PreReceiptPrinted_PadStaysOpen()
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        // [SCENARIO] Printing a pre-receipt right after the only dish was deleted does not close the pad under the open sale
        // [GIVEN] Close Waiter Pad On = Payment, only when fully paid. A pad without anything left to pay counts as fully paid
        Initialize();
        ConfigurePadClosing("NPR NPRE Serv.Flow Close W/Pad"::Payment, true);

        // [WHEN] The only dish is deleted in the sale and the pre-receipt is printed from that sale
        PrintPreReceiptAfterDeletingOnlyDish(0, WaiterPad);

        // [THEN] The pad is still open for the next dish
        _Assert.IsFalse(WaiterPad.Closed, 'The pre-receipt should not close an emptied pad while a sale is still on it.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnpaidRestOfOnlyDishDeletedInPOS_PreReceiptPrinted_PadStaysOpen()
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        // [SCENARIO] Printing a pre-receipt after the unpaid rest of a bill was deleted does not close the pad under the open sale
        // [GIVEN] Close Waiter Pad On = Payment, only when fully paid
        Initialize();
        ConfigurePadClosing("NPR NPRE Serv.Flow Close W/Pad"::Payment, true);

        // [WHEN] The unpaid rest of the only dish is deleted in the sale and the pre-receipt is printed from that sale
        PrintPreReceiptAfterDeletingOnlyDish(1, WaiterPad);

        // [THEN] The pad is still open for the next dish
        _Assert.IsFalse(WaiterPad.Closed, 'The pre-receipt should not close a paid pad while a sale is still on it.');

        // [THEN] The same goes for Close Waiter Pad On = Payment if Served
        ConfigurePadClosing("NPR NPRE Serv.Flow Close W/Pad"::"Payment if Served", true);
        PrintPreReceiptAfterDeletingOnlyDish(1, WaiterPad);
        _Assert.IsFalse(WaiterPad.Closed, 'The pre-receipt should not close a paid and served pad while a sale is still on it.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishDeletedAndSaleLeftThePad_PreReceiptPrinted_PadCloses()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
    begin
        // [SCENARIO] An emptied pad that no sale is on closes on the pre-receipt, also when the POS has another sale open
        // [GIVEN] A pad whose only dish was deleted in a sale that has since left the pad
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);
        DeleteSaleLineForItem(SalePOS, Item."No.");
        SaveSaleToPad(SalePOS, WaiterPad);

        // [WHEN] The pre-receipt is printed
        RestaurantPrint.PrintWaiterPadPreReceiptPressed(WaiterPad);

        // [THEN] The pad is closed
        WaiterPad.Find();
        _Assert.IsTrue(WaiterPad.Closed, 'The pre-receipt should close an emptied pad that no sale is on.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishDeletedInSaleThenParked_PreReceiptPrinted_PadStaysOpen()
    var
        Item: Record Item;
        POSSavedSaleEntry: Record "NPR POS Saved Sale Entry";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        SavePOSSale: Codeunit "NPR POS Action: SavePOSSvSl B";
        POSSession: Codeunit "NPR POS Session";
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
        WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
    begin
        // [SCENARIO] A parked sale still holds its emptied pad, so a pre-receipt does not close that pad
        // [GIVEN] A pad whose only dish was deleted in the sale and in the kitchen, and that sale is then parked
        Initialize();
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        RecallPad(WaiterPad, POSSession, SalePOS);
        DeleteSaleLineForItem(SalePOS, Item."No.");
        _LibraryRestaurant.RunWaiterPadAction(POSSession, WPadAction::"Send Kitchen Order", false);
        SavePOSSale.SaveSale(POSSavedSaleEntry);

        // [WHEN] The pre-receipt is printed
        WaiterPad.Find();
        RestaurantPrint.PrintWaiterPadPreReceiptPressed(WaiterPad);

        // [THEN] The pad is still open for the parked sale
        WaiterPad.Find();
        _Assert.IsFalse(WaiterPad.Closed, 'The pre-receipt should not close an emptied pad that a parked sale still holds.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishDeletedInPOS_PreReceiptPrintedUnderPreReceiptProfile_PadCloses()
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        // [SCENARIO] A restaurant that closes its pads on the pre-receipt keeps doing so for an emptied pad
        // [GIVEN] Close Waiter Pad On = Pre-Receipt
        Initialize();
        ConfigurePadClosing("NPR NPRE Serv.Flow Close W/Pad"::"Pre-Receipt", false);

        // [WHEN] The only dish is deleted in the sale and the pre-receipt is printed from that sale
        PrintPreReceiptAfterDeletingOnlyDish(0, WaiterPad);

        // [THEN] The pad is closed, as the profile asks for
        _Assert.IsTrue(WaiterPad.Closed, 'The pre-receipt should close the pad when the profile closes pads on the pre-receipt.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OnlyDishDeletedInPOSAndSaleLeftThePad_KitchenServesIt_PadStaysOpen()
    var
        Item: Record Item;
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        KitchenOrderMgt: Codeunit "NPR NPRE Kitchen Order Mgt.";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] The kitchen serves a dish it was not told is deleted, and the emptied pad stays open for the next dish
        // [GIVEN] A pad with one sent dish, deleted in a sale that has left the pad without telling the kitchen
        Initialize();
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        RecallPad(WaiterPad, POSSession, SalePOS);
        DeleteSaleLineForItem(SalePOS, Item."No.");
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true, true);

        // [WHEN] The kitchen marks the dish as served
        KitchenRequest.Get(GetOnlyKitchenRequestNo(WaiterPad."No."));
        KitchenOrderMgt.SetRequestLineAsServed(KitchenRequest);

        // [THEN] The pad is still open for the next dish
        WaiterPad.Find();
        _Assert.IsFalse(WaiterPad.Closed, 'Serving a deleted dish should not close the pad it was deleted from.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PaidPadOpenedInPOS_KitchenServesAndRevokesTheLastDish_PadClosesAndReopens()
    var
        Item: Record Item;
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        KitchenOrderMgt: Codeunit "NPR NPRE Kitchen Order Mgt.";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A paid pad closes when its last dish is served, also while a waiter has it open on the POS, and reopens when that is revoked
        // [GIVEN] Close Waiter Pad On = Payment if Served, and a paid pad with one dish the kitchen has not served, opened in a sale
        Initialize();
        ConfigurePadClosing("NPR NPRE Serv.Flow Close W/Pad"::"Payment if Served", true);
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        WaiterPadLine.Find();
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, 1);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] The kitchen marks the dish as served
        KitchenRequest.Get(GetOnlyKitchenRequestNo(WaiterPad."No."));
        KitchenOrderMgt.SetRequestLineAsServed(KitchenRequest);

        // [THEN] The pad is closed, since no later step would close it
        WaiterPad.Find();
        _Assert.IsTrue(WaiterPad.Closed, 'Serving the last dish should close a paid pad.');

        // [WHEN] The kitchen revokes the serving
        KitchenOrderMgt.RevokeServingForRequestLine(KitchenRequest, true);

        // [THEN] The pad is open again, since its dish still has to be served
        WaiterPad.Find();
        _Assert.IsFalse(WaiterPad.Closed, 'Revoking the serving should reopen a pad that still has dishes.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ServedDishCancelledWithItsSale_KitchenRevokesAndServesAgain_PadStaysClosed()
    var
        Item: Record Item;
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        KitchenOrderMgt: Codeunit "NPR NPRE Kitchen Order Mgt.";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] The kitchen corrects "served" on a dish of a cancelled pad, and the table does not stay occupied
        // [GIVEN] A pad whose only dish was served, closed by cancelling its sale
        Initialize();
        CreateRoutedItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SendPadToKitchen(WaiterPad);
        KitchenRequest.Get(GetOnlyKitchenRequestNo(WaiterPad."No."));
        KitchenOrderMgt.SetRequestLineAsServed(KitchenRequest);
        RecallPad(WaiterPad, POSSession, SalePOS);
        WaiterPadPOSMgt.CleanupWaiterPadOnSaleCancel(SalePOS, WaiterPad);
        WaiterPad.Find();
        _Assert.IsTrue(WaiterPad.Closed, 'Cancelling the sale should have closed the emptied pad.');

        // [WHEN] The kitchen revokes the serving and marks the dish as served again
        KitchenRequest.Find();
        KitchenOrderMgt.RevokeServingForRequestLine(KitchenRequest, true);
        KitchenOrderMgt.SetRequestLineAsServed(KitchenRequest);

        // [THEN] The pad is closed
        WaiterPad.Find();
        _Assert.IsTrue(WaiterPad.Closed, 'A cancelled pad should not be left open by the kitchen.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RemovedAndPaidDishes_PadRecalledAndSaved_PreReceiptTotalOnlyOpenDish()
    var
        OpenItem: Record Item;
        PaidItem: Record Item;
        RemovedItem: Record Item;
        TempRestaurantPrintHeader: Record "NPR NPRE Rest. Print Header" temporary;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OpenLine: Record "NPR NPRE Waiter Pad Line";
        PaidLine: Record "NPR NPRE Waiter Pad Line";
        RemovedLine: Record "NPR NPRE Waiter Pad Line";
        KitchenPrintMgt: Codeunit "NPR NPRE Kitchen Print Mgt";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] The pre-receipt of a reopened table charges only the dishes still to pay
        // [GIVEN] A pad with a removed dish and a paid dish that both still carry their old amounts, and a dish still to pay
        Initialize();
        CreateItem(RemovedItem);
        CreateItem(PaidItem);
        CreateItem(OpenItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, RemovedItem."No.", 0, RemovedLine);
        SetPadLinePrice(RemovedLine, 15);
        AddPadLine(WaiterPad, PaidItem."No.", 1, PaidLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(PaidLine, 1);
        SetPadLinePrice(PaidLine, 20);
        AddPadLine(WaiterPad, OpenItem."No.", 1, OpenLine);
        SetPadLinePrice(OpenLine, 12);

        // [WHEN] The pad is recalled and saved back, as Print Pre-Receipt does before it prints
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.Find();
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, false);

        // [THEN] The pre-receipt total is the amount of the dish still to pay
        OpenLine.Find();
        _Assert.AreNotEqual(0, OpenLine."Amount Incl. VAT", 'Test prerequisite: the dish still to pay should carry an amount.');
        KitchenPrintMgt.GetPrintHeader(WaiterPad."No.", false, TempRestaurantPrintHeader);
        _Assert.AreEqual(OpenLine."Amount Incl. VAT", TempRestaurantPrintHeader."Total Amount Incl. VAT", 'The pre-receipt total should not include dishes that were removed or already paid.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PaidDish_PadRecalledWithoutSaving_StoredAmountKept()
    var
        OpenItem: Record Item;
        PaidItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OpenLine: Record "NPR NPRE Waiter Pad Line";
        PaidLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] Opening a table and leaving without saving does not change what is stored on its waiter pad
        // [GIVEN] A pad with a paid dish that still carries its amount, and a dish still to pay
        Initialize();
        CreateItem(PaidItem);
        CreateItem(OpenItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, PaidItem."No.", 1, PaidLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(PaidLine, 1);
        SetPadLinePrice(PaidLine, 20);
        AddPadLine(WaiterPad, OpenItem."No.", 1, OpenLine);

        // [WHEN] The pad is recalled into a sale and nothing is saved back
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The paid dish keeps its stored amount
        PaidLine.Find();
        _Assert.AreEqual(20, PaidLine."Amount Incl. VAT", 'Opening a table without saving should not change the stored amount of a paid dish.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SentDishDeletedAndSavedInSameSale_PreReceiptTotalOnlyOpenDish()
    var
        Item: Record Item;
        OtherItem: Record Item;
        TempRestaurantPrintHeader: Record "NPR NPRE Rest. Print Header" temporary;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OtherPadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        KitchenPrintMgt: Codeunit "NPR NPRE Kitchen Print Mgt";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] Removing a sent dish and printing the pre-receipt in the same sale does not charge the removed dish
        // [GIVEN] A pad with a sent dish and a second dish, both priced, recalled into a sale where the sent dish is deleted
        Initialize();
        CreateRoutedItem(Item);
        CreateItem(OtherItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        SetPadLinePrice(WaiterPadLine, 15);
        AddPadLine(WaiterPad, OtherItem."No.", 1, OtherPadLine);
        SetPadLinePrice(OtherPadLine, 12);
        SendPadToKitchen(WaiterPad);
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.Find();
        DeleteSaleLineForItem(SalePOS, Item."No.");

        // [WHEN] The sale is saved back without leaving it, as Print Pre-Receipt does before it prints
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, false);

        // [THEN] The removed dish stays on the pad at 0 without its amount, and the pre-receipt total is the other dish only
        WaiterPadLine.Find();
        _Assert.AreEqual(0, WaiterPadLine.Quantity, 'Test prerequisite: the removed dish should be kept on the pad at quantity 0.');
        _Assert.AreEqual(0, WaiterPadLine."Amount Incl. VAT", 'A dish removed in the sale should not keep its amount on the pad.');
        OtherPadLine.Find();
        KitchenPrintMgt.GetPrintHeader(WaiterPad."No.", false, TempRestaurantPrintHeader);
        _Assert.AreEqual(OtherPadLine."Amount Incl. VAT", TempRestaurantPrintHeader."Total Amount Incl. VAT", 'The pre-receipt total should not include the dish removed in the same sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OverBilledLines_PadRecalled_NotRecalledAsRefunds()
    var
        OpenItem: Record Item;
        OverBilledItem: Record Item;
        ZeroedPaidItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        // [SCENARIO] A line paid more than it was ordered is settled and must not come back as a refund
        // [GIVEN] A pad with a paid line an earlier save set to 0 ordered, a line paid twice for one ordered, and a dish still to pay
        Initialize();
        CreateItem(ZeroedPaidItem);
        CreateItem(OverBilledItem);
        CreateItem(OpenItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, ZeroedPaidItem."No.", 0, WaiterPadLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, 1);
        AddPadLine(WaiterPad, OverBilledItem."No.", 1, WaiterPadLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, 2);
        AddPadLine(WaiterPad, OpenItem."No.", 1, WaiterPadLine);

        // [WHEN] The pad is recalled into a sale
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] Nothing is recalled as a refund, and only the dish still to pay is on the sale
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetFilter(Quantity, '<0');
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'A line paid more than it was ordered should not be recalled as a refund.');
        SaleLinePOS.SetRange(Quantity);
        _Assert.AreEqual(1, SaleLinePOS.Count(), 'Only the dish still to pay should be recalled.');
        FindSaleLineForItem(SalePOS, OpenItem."No.", SaleLinePOS);
    end;

    #endregion

    #region Switching bills

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalled_SwitchedToAnotherPad_SaleHoldsTheOtherPadAndTheFirstPadIsReleased()
    var
        BeerItem: Record Item;
        DishItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        BeerPad: Record "NPR NPRE Waiter Pad";
        DishPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] Switching bills puts the bill on the register away and loads the other one
        // [GIVEN] Two pads on one seating, one with DISH and one with BEER, and the DISH pad recalled into a sale
        Initialize();
        CreateItem(DishItem);
        CreateItem(BeerItem);
        CreatePad(DishPad);
        AddPadLine(DishPad, DishItem."No.", 1, WaiterPadLine);
        CreatePad(BeerPad);
        AddPadLine(BeerPad, BeerItem."No.", 1, WaiterPadLine);
        RecallPad(DishPad, POSSession, SalePOS);

        // [WHEN] The register switches to the BEER pad
        SwitchBill(POSSession, BeerPad."No.");

        // [THEN] The sale is pre-set to the BEER pad and holds BEER, not DISH
        SalePOS.Get(SalePOS."Register No.", SalePOS."Sales Ticket No.");
        _Assert.AreEqual(BeerPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The sale should be pre-set to the pad it switched to.');
        FindSaleLineForItem(SalePOS, BeerItem."No.", SaleLinePOS);
        SaleLinePOS.SetRange("No.", DishItem."No.");
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'The line of the first pad should have left the sale.');

        // [THEN] The DISH pad keeps its line, no longer claimed by the sale
        FindPadLineForItem(DishPad."No.", DishItem."No.", WaiterPadLine);
        _Assert.AreEqual(1, WaiterPadLine.Quantity, 'The first pad should keep its line.');
        _Assert.IsTrue(IsNullGuid(WaiterPadLine."Sale Retail ID"), 'The line of the first pad should no longer be claimed by the sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalled_SwitchedToAClosedPad_SaleStaysOnTheFirstPad()
    var
        BeerItem: Record Item;
        DishItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        BeerPad: Record "NPR NPRE Waiter Pad";
        DishPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
    begin
        // [SCENARIO] A bill that was closed meanwhile cannot be switched to, the bill on the register stays
        // [GIVEN] Two pads on one seating, the DISH pad recalled into a sale, and the BEER pad closed
        Initialize();
        CreateItem(DishItem);
        CreateItem(BeerItem);
        CreatePad(DishPad);
        AddPadLine(DishPad, DishItem."No.", 1, WaiterPadLine);
        CreatePad(BeerPad);
        AddPadLine(BeerPad, BeerItem."No.", 1, WaiterPadLine);
        RecallPad(DishPad, POSSession, SalePOS);
        WaiterPadMgt.TryCloseWaiterPad(BeerPad, true, "NPR NPRE W/Pad Closing Reason"::"Finished Sale");

        // [WHEN] The register switches to the closed BEER pad
        SwitchBill(POSSession, BeerPad."No.");

        // [THEN] The sale is still on the DISH pad and holds DISH
        SalePOS.Get(SalePOS."Register No.", SalePOS."Sales Ticket No.");
        _Assert.AreEqual(DishPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The sale should stay on the pad it was on.');
        FindSaleLineForItem(SalePOS, DishItem."No.", SaleLinePOS);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalledWithUnsupportedLine_SwitchedToAnotherPad_Rejected()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        OtherPad: Record "NPR NPRE Waiter Pad";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A bill with a payment on it cannot be put away, so switching to another bill is refused
        // [GIVEN] A pad recalled into a sale that also holds a line a pad cannot store, and a second pad
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        CreatePad(OtherPad);
        RecallPad(WaiterPad, POSSession, SalePOS);
        AddUnsupportedSaleLine(SalePOS);

        // [WHEN] The pad already on the register is picked again, then the other pad
        SwitchBill(POSSession, WaiterPad."No.");
        asserterror SwitchBill(POSSession, OtherPad."No.");

        // [THEN] Picking the same pad does nothing, and switching to the other pad is refused
        _Assert.ExpectedError('cannot be stored on a waiter pad');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalled_SwitchedToAPadWithAnItemOutOfStock_ShowsItOnTheSaleViewAndStoresTheItemOnce()
    var
        DishItem: Record Item;
        OutOfStockItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        DishPad: Record "NPR NPRE Waiter Pad";
        OutOfStockPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        CurrentView: Codeunit "NPR POS View";
    begin
        // [SCENARIO] With the stock check on, switching to a bill holding an item that is out of stock brings it up on the sale view, not on the split-bill view
        // [GIVEN] The DISH pad on the split-bill view, and a second pad with an item that is out of stock and may not go negative
        Initialize();
        CreateItem(DishItem);
        CreateItem(OutOfStockItem);
        OutOfStockItem."Prevent Negative Inventory" := OutOfStockItem."Prevent Negative Inventory"::Yes;
        OutOfStockItem.Modify();
        CreatePad(DishPad);
        AddPadLine(DishPad, DishItem."No.", 1, WaiterPadLine);
        CreatePad(OutOfStockPad);
        AddPadLine(OutOfStockPad, OutOfStockItem."No.", 1, WaiterPadLine);
        RecallPad(DishPad, POSSession, SalePOS);
        _LibraryPOSMasterData.SetTestItemInventory(_POSUnit, true);
        POSSession.ChangeViewSplitBill();

        // [WHEN] The register switches to the second pad
        SwitchBill(POSSession, OutOfStockPad."No.");
        // the switch committed the setting
        _LibraryPOSMasterData.SetTestItemInventory(_POSUnit, false);
        Commit();

        // [THEN] The second pad is loaded, and the POS shows the sale view
        SalePOS.Get(SalePOS."Register No.", SalePOS."Sales Ticket No.");
        _Assert.AreEqual(OutOfStockPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The pad that was picked should be loaded.');
        POSSession.GetCurrentView(CurrentView);
        _Assert.IsTrue(CurrentView.GetType() = Enum::"NPR View Type"::Sale, 'A bill that fails the stock check should come up on the sale view.');

        // [THEN] Saving the sale to its pad does not store the item a second time
        RunSplitBillAction(POSSession, 'Cards');
        WaiterPadLine.SetRange("Waiter Pad No.", OutOfStockPad."No.");
        _Assert.AreEqual(1, WaiterPadLine.Count(), 'The item should be on the pad once.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('KeepMessage')]
    procedure PadRecalledOnASpanishPOS_SwitchedToAPadAboveTheLimit_WarnsThatCustomerInformationIsNeeded()
    var
        BeerItem: Record Item;
        DishItem: Record Item;
        ESFiscalizationSetup: Record "NPR ES Fiscalization Setup";
        POSAuditProfile: Record "NPR POS Audit Profile";
        SalePOS: Record "NPR POS Sale";
        BeerPad: Record "NPR NPRE Waiter Pad";
        DishPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        ESAuditMgt: Codeunit "NPR ES Audit Mgt.";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] On a Spanish POS, switching to a bill above the simplified invoice limit warns that customer information is needed
        // [GIVEN] The DISH pad recalled into a sale, the BEER pad, and the Spanish audit handler with a limit of 0
        Initialize();
        CreateItem(DishItem);
        CreateItem(BeerItem);
        CreatePad(DishPad);
        AddPadLine(DishPad, DishItem."No.", 1, WaiterPadLine);
        CreatePad(BeerPad);
        AddPadLine(BeerPad, BeerItem."No.", 1, WaiterPadLine);
        RecallPad(DishPad, POSSession, SalePOS);
        if not ESFiscalizationSetup.Get() then
            ESFiscalizationSetup.Insert();
        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Handler" := ESAuditMgt.HandlerCode();
        POSAuditProfile.Modify();

        // [WHEN] The register switches to the BEER pad
        SwitchBill(POSSession, BeerPad."No.");
        // the switch committed the setting
        POSAuditProfile."Audit Handler" := '';
        POSAuditProfile.Modify();
        Commit();

        // [THEN] The warning is shown
        _Assert.ExpectedMessage('personal information will be required', _LastMessage);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleNotOnAPad_SwitchedToAPad_Rejected()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A sale that is not on a bill would lose its lines, so switching to a bill is refused
        // [GIVEN] A sale with one line that was never saved to a pad, and a pad
        Initialize();
        CreateItem(Item);
        StartSaleWithLines(POSSession, SalePOS, Item."No.", 1, '', 0);
        CreatePad(WaiterPad);

        // [WHEN] The register switches to the pad
        asserterror SwitchBill(POSSession, WaiterPad."No.");

        // [THEN] The switch is refused
        _Assert.ExpectedError('Save this sale to a waiter pad');
    end;

    #endregion

    #region Moving lines from the register

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalled_LineMovedToANewPad_SaleKeepsTheRestAndTheNewPadHoldsTheLine()
    var
        BeerItem: Record Item;
        DishItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        BeerLine: Record "NPR NPRE Waiter Pad Line";
        DishLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A line picked on the register is split off to a new bill and the rest stays loaded
        // [GIVEN] A pad with DISH and BEER recalled into a sale
        Initialize();
        CreateItem(DishItem);
        CreateItem(BeerItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, DishItem."No.", 1, DishLine);
        AddPadLine(WaiterPad, BeerItem."No.", 1, BeerLine);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] BEER is moved to a bill that does not exist yet
        MoveLineToNewBill(POSSession, BeerLine);

        // [THEN] The sale is still on the first pad and holds DISH, not BEER
        SalePOS.Get(SalePOS."Register No.", SalePOS."Sales Ticket No.");
        _Assert.AreEqual(WaiterPad."No.", SalePOS."NPRE Pre-Set Waiter Pad No.", 'The sale should stay on the pad the line was moved from.');
        FindSaleLineForItem(SalePOS, DishItem."No.", SaleLinePOS);
        SaleLinePOS.SetRange("No.", BeerItem."No.");
        _Assert.IsTrue(SaleLinePOS.IsEmpty(), 'The moved line should have left the sale.');

        // [THEN] BEER sits on a new pad
        BeerLine.Reset();
        BeerLine.SetFilter("Waiter Pad No.", '<>%1', WaiterPad."No.");
        BeerLine.SetRange("No.", BeerItem."No.");
        BeerLine.SetRange(Quantity, 1);
        _Assert.IsTrue(BeerLine.FindFirst(), 'The moved line should sit on a new pad.');
        _Assert.IsTrue(IsNullGuid(BeerLine."Sale Retail ID"), 'The moved line should not be claimed by the sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalled_OnlyLineMovedToANewPad_SaleFollowsToTheNewPadAndTheFirstPadCloses()
    var
        DishItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        DishLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] Moving every line off the loaded bill closes it and loads the new bill instead
        // [GIVEN] A pad with DISH only, recalled into a sale
        Initialize();
        CreateItem(DishItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, DishItem."No.", 1, DishLine);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] DISH is moved to a bill that does not exist yet
        MoveLineToNewBill(POSSession, DishLine);

        // [THEN] The first pad is closed and the sale is on the new pad, holding DISH
        WaiterPad.Get(WaiterPad."No.");
        _Assert.IsTrue(WaiterPad.Closed, 'The pad that lost its only line should be closed.');
        SalePOS.Get(SalePOS."Register No.", SalePOS."Sales Ticket No.");
        _Assert.IsFalse(SalePOS."NPRE Pre-Set Waiter Pad No." in ['', WaiterPad."No."], 'The sale should have followed the line to the new pad.');
        FindSaleLineForItem(SalePOS, DishItem."No.", SaleLinePOS);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalledAndALineAdded_LineMovedToANewPad_TheAddedLineIsSavedToTheFirstPad()
    var
        BeerItem: Record Item;
        DishItem: Record Item;
        WineItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        BeerLine: Record "NPR NPRE Waiter Pad Line";
        DishLine: Record "NPR NPRE Waiter Pad Line";
        WineLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A line rung up on the register is saved to the bill before lines are moved off it
        // [GIVEN] A pad with DISH and BEER recalled into a sale, and WINE added on the register
        Initialize();
        CreateItem(DishItem);
        CreateItem(BeerItem);
        CreateItem(WineItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, DishItem."No.", 1, DishLine);
        AddPadLine(WaiterPad, BeerItem."No.", 1, BeerLine);
        RecallPad(WaiterPad, POSSession, SalePOS);
        _LibraryPOSMock.CreateItemLine(POSSession, WineItem."No.", 1);

        // [WHEN] BEER is moved to a bill that does not exist yet
        MoveLineToNewBill(POSSession, BeerLine);

        // [THEN] The first pad holds WINE, and so does the sale
        FindPadLineForItem(WaiterPad."No.", WineItem."No.", WineLine);
        FindSaleLineForItem(SalePOS, WineItem."No.", SaleLinePOS);
    end;

    #endregion

    #region Opening the split-bill screen

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalled_SplitBillScreenOpened_POSShowsTheSplitBillView()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        CurrentView: Codeunit "NPR POS View";
    begin
        // [SCENARIO] Pressing the split bill button on a sale that is on a bill brings up the split-bill screen
        // [GIVEN] A pad recalled into a sale
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] The split-bill screen is opened
        RunSplitBillAction(POSSession, '');

        // [THEN] The POS shows the split-bill view
        POSSession.GetCurrentView(CurrentView);
        _Assert.IsTrue(CurrentView.GetType() = Enum::"NPR View Type"::SplitBill, 'The POS should show the split-bill view.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleNotOnAPad_SplitBillScreenOpened_Rejected()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A sale that is not on a bill has nothing to split, so the split-bill screen stays closed
        // [GIVEN] A sale with one line that was never saved to a pad
        Initialize();
        CreateItem(Item);
        StartSaleWithLines(POSSession, SalePOS, Item."No.", 1, '', 0);

        // [WHEN] The split-bill screen is opened
        asserterror RunSplitBillAction(POSSession, '');

        // [THEN] It is refused
        _Assert.ExpectedError('Save this sale to a waiter pad');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalledWithAnItemOutOfStock_SplitBillScreenOpened_Refused()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        CurrentView: Codeunit "NPR POS View";
    begin
        // [SCENARIO] With the stock check on, a bill holding an item that is out of stock cannot be brought to the split-bill screen
        // [GIVEN] A pad with an item that is out of stock and may not go negative, recalled into a sale
        Initialize();
        CreateItem(Item);
        Item."Prevent Negative Inventory" := Item."Prevent Negative Inventory"::Yes;
        Item.Modify();
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);
        _LibraryPOSMasterData.SetTestItemInventory(_POSUnit, true);

        // [WHEN] The split-bill screen is opened
        asserterror RunSplitBillAction(POSSession, '');

        // [THEN] It is refused: the POS does not show the split-bill view
        POSSession.GetCurrentView(CurrentView);
        _Assert.IsFalse(CurrentView.GetType() = Enum::"NPR View Type"::SplitBill, 'The POS should not show the split-bill view.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadRecalledAndALineAdded_BillCardsRequested_TheAddedLineIsSavedToThePad()
    var
        DishItem: Record Item;
        WineItem: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        DishLine: Record "NPR NPRE Waiter Pad Line";
        WineLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] The screen's request for the bill cards saves what was rung up to the bill and keeps it on the sale
        // [GIVEN] A pad with DISH recalled into a sale, and WINE added on the register
        Initialize();
        CreateItem(DishItem);
        CreateItem(WineItem);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, DishItem."No.", 1, DishLine);
        RecallPad(WaiterPad, POSSession, SalePOS);
        _LibraryPOSMock.CreateItemLine(POSSession, WineItem."No.", 1);

        // [WHEN] The screen asks for the bill cards
        RunSplitBillAction(POSSession, 'Cards');

        // [THEN] The pad holds WINE, and so does the sale
        FindPadLineForItem(WaiterPad."No.", WineItem."No.", WineLine);
        FindSaleLineForItem(SalePOS, WineItem."No.", SaleLinePOS);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ConfirmHandler')]
    procedure SplitBillScreenOpen_LoggedOut_WaiterIsAskedAndTheBillIsReleased()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        ChangeViewB: Codeunit "NPR POS Action: Change View-B";
        POSSession: Codeunit "NPR POS Session";
        ViewType: Option Login,Sale,Payment,Balance,Locked;
    begin
        // [SCENARIO] Logging out from the split-bill screen asks first and cancels the sale, as from the payment view
        // [GIVEN] A pad recalled into a sale, with the split-bill screen open
        Initialize();
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", 1, WaiterPadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);
        RunSplitBillAction(POSSession, '');
        _ConfirmReply := true;

        // [WHEN] The waiter logs out and accepts the question
        ChangeViewB.ChangeView(ViewType::Login, '');

        // [THEN] The waiter was asked, and the sale no longer holds the bill's lines
        _Assert.AreEqual(1, _ConfirmCallCount, 'Logging out with a bill loaded should ask first.');
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        WaiterPadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        _Assert.IsTrue(WaiterPadLine.IsEmpty(), 'The sale should no longer hold the bill''s lines.');
    end;

    #endregion

    #region Attached comments

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithCommentsOnDishAndAddOn_SavedToNewPad_PadHoldsThemInPOSOrderAttachedToTheirLines()
    var
        AddOnMSaleLinePOS: Record "NPR POS Sale Line";
        DishSaleLinePOS: Record "NPR POS Sale Line";
        ExtraHotSaleLinePOS: Record "NPR POS Sale Line";
        NoOnionsSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] Saving a sale to a new pad turns each attached comment into a "*" pad comment attached to its parent's pad line, in POS order
        // [GIVEN] A sale: DISH, ADDON-M attached to DISH, "extra hot" attached to ADDON-M, "No onions" attached to DISH; and a new pad
        Initialize();
        StartEmptySale(POSSession, SalePOS);
        AddRoleSaleLine(POSSession, 'DISH', DishSaleLinePOS);
        AddRoleSaleLine(POSSession, 'ADDON-M', AddOnMSaleLinePOS);
        _LibraryPOSMock.AttachSaleLineAsItemAddOn(AddOnMSaleLinePOS, DishSaleLinePOS, _ItemAddOn."No.");
        _LibraryPOSMock.CreateAttachedCommentLine(AddOnMSaleLinePOS, 'extra hot', 0, ExtraHotSaleLinePOS);
        _LibraryPOSMock.CreateAttachedCommentLine(DishSaleLinePOS, 'No onions', 0, NoOnionsSaleLinePOS);
        CreatePad(WaiterPad);

        // [WHEN] The sale is saved onto the pad
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The pad lines follow the POS order, each comment attached to its parent's pad line with No. "*" and its indentation
        _Assert.AreEqual(
            'DISH; ADDON-M > DISH; extra hot > ADDON-M (No. "*", indentation 2); No onions > DISH (No. "*", indentation 1)', PadLineSequence(WaiterPad."No."),
            'S6.a: the new pad should hold DISH, ADDON-M, "extra hot" attached to ADDON-M and "No onions" attached to DISH, in that order.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithOrdinaryComment_SavedToPad_CommentNotAttachedMarkedWithStar()
    var
        DishSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        BusinessLogic: Codeunit "NPR POS Action - Insert Comm B";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] An ordinary comment is saved to the pad not attached, with the No. "*" the Insert Comment action gives it
        // [GIVEN] A sale with DISH and the ordinary comment "Table 6 VIP", and a new pad
        Initialize();
        StartEmptySale(POSSession, SalePOS);
        AddRoleSaleLine(POSSession, 'DISH', DishSaleLinePOS);
        POSSession.GetSaleLine(POSSaleLine);
        BusinessLogic.InputPosCommentLine('Table 6 VIP', POSSaleLine);
        CreatePad(WaiterPad);

        // [WHEN] The sale is saved onto the pad
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The pad holds DISH and the comment, not attached and with No. "*"
        _Assert.AreEqual(
            'DISH; Table 6 VIP (No. "*", indentation 0)', PadLineSequence(WaiterPad."No."),
            'S14.d: "Table 6 VIP" should be saved as an ordinary pad comment, not attached, with No. "*".');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CommentsAddedOnARecalledPad_SavedAndRecalled_PadAndPOSKeepThePOSOrder()
    var
        Mismatches: Text;
    begin
        // [SCENARIO] Comments added to a recalled pad land directly after their parent's group on the pad, in POS order, whichever is added first
        Initialize();

        // [GIVEN] Per row, a recalled pad with DISH 10000, ADDON-K 15000 attached to DISH and BEER 20000
        // [WHEN] The waiter adds the row's comments in the row's order and saves; the pad is recalled again
        // [THEN] The pad and the recalled sale both read DISH, ADDON-K, "well done", "No onions", BEER
        AddCommentsToRecalledPadInOrder('S6.c', 'ADDON-K', 'well done', 'DISH', 'No onions', Mismatches);
        AddCommentsToRecalledPadInOrder('S6.d', 'DISH', 'No onions', 'ADDON-K', 'well done', Mismatches);
        _Assert.AreEqual('', Mismatches, 'Rows S6.c and S6.d: the pad and a recall keep the POS order of the comments added to a recalled pad.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CommentAddedWithoutAFreeLineNoAfterItsGroup_SavedAndRecalled_AppendedAtTheEndStillAttached()
    var
        AddOnKPadLine: Record "NPR NPRE Waiter Pad Line";
        BeerPadLine: Record "NPR NPRE Waiter Pad Line";
        DishPadLine: Record "NPR NPRE Waiter Pad Line";
        DishSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] With no free pad line number after the dish's group, the comment goes to the end of the pad and stays attached to the dish
        // [GIVEN] A pad with DISH 10000, ADDON-K 10001 attached to DISH and BEER 10002, recalled into a sale
        Initialize();
        CreatePad(WaiterPad);
        AddRolePadLine(WaiterPad, 'DISH', 10000, 0, DishPadLine);
        AddRolePadLine(WaiterPad, 'ADDON-K', 10001, DishPadLine."Line No.", AddOnKPadLine);
        AddRolePadLine(WaiterPad, 'BEER', 10002, 0, BeerPadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] The waiter adds "No onions" on DISH and saves
        FindSaleLineByDescription(SalePOS, 'DISH', DishSaleLinePOS);
        InsertIndentedComment(POSSession, DishSaleLinePOS, 'No onions');
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] "No onions" is the last pad line, after BEER, attached to DISH
        _Assert.AreEqual(
            'DISH; ADDON-K > DISH; BEER; No onions > DISH (No. "*", indentation 1)', PadLineSequence(WaiterPad."No."),
            'S6.e: without a free line number after the group of DISH, "No onions" should be appended after BEER and stay attached to DISH.');

        // [WHEN] The pad is recalled again
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] The sale reads DISH, ADDON-K, BEER and "No onions" indented under DISH
        _Assert.AreEqual(
            'DISH; ADDON-K > DISH; BEER; No onions > DISH (No. "*", indentation 1)', SaleLineSequence(SalePOS),
            'S6.e: a recall should show DISH, ADDON-K, BEER and then "No onions" attached to DISH.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadWithAttachedComments_RecalledAndSavedAgain_AttachedAgainAndPadUnchanged()
    var
        AddOnMPadLine: Record "NPR NPRE Waiter Pad Line";
        DishPadLine: Record "NPR NPRE Waiter Pad Line";
        ExtraHotPadLine: Record "NPR NPRE Waiter Pad Line";
        NoOnionsPadLine: Record "NPR NPRE Waiter Pad Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        PadBefore: Text;
    begin
        // [SCENARIO] A recalled attached comment is attached to its parent again, keeps its "*" and indentation, and saving again changes nothing
        // [GIVEN] A pad with DISH and "No onions" attached to it
        Initialize();
        CreatePad(WaiterPad);
        AddRolePadLine(WaiterPad, 'DISH', 0, 0, DishPadLine);
        _LibraryRestaurant.AddWaiterPadAttachedComment(WaiterPad."No.", 'No onions', DishPadLine, NoOnionsPadLine);
        PadBefore := PadSnapshot(WaiterPad."No.");

        // [WHEN] The pad is recalled
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] "No onions" is attached to DISH, indented, with No. "*"
        _Assert.AreEqual(
            'DISH; No onions > DISH (No. "*", indentation 1)', SaleLineSequence(SalePOS),
            'S7.a: after the recall "No onions" should be attached to DISH with No. "*".');

        // [WHEN] The sale is saved back without changes
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The pad lines are as before
        _Assert.AreEqual(PadBefore, PadSnapshot(WaiterPad."No."), 'S7.a: saving the recalled sale again should leave the pad lines unchanged.');

        // [GIVEN] A pad with DISH, ADDON-M attached to DISH and "extra hot" attached to ADDON-M
        CreatePad(WaiterPad);
        AddRolePadLine(WaiterPad, 'DISH', 0, 0, DishPadLine);
        AddRolePadLine(WaiterPad, 'ADDON-M', 0, DishPadLine."Line No.", AddOnMPadLine);
        _LibraryRestaurant.AddWaiterPadAttachedComment(WaiterPad."No.", 'extra hot', AddOnMPadLine, ExtraHotPadLine);
        PadBefore := PadSnapshot(WaiterPad."No.");

        // [WHEN] The pad is recalled
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] "extra hot" is attached to ADDON-M, indented, with No. "*"
        _Assert.AreEqual(
            'DISH; ADDON-M > DISH; extra hot > ADDON-M (No. "*", indentation 2)', SaleLineSequence(SalePOS),
            'S7.b: after the recall "extra hot" should be attached to ADDON-M with No. "*".');

        // [WHEN] The sale is saved back without changes
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The pad lines are as before
        _Assert.AreEqual(PadBefore, PadSnapshot(WaiterPad."No."), 'S7.b: saving the recalled sale again should leave the pad lines unchanged.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CommentWhoseDishWasDeletedOnThePad_RecalledAndSaved_LoadsAndIsSavedNotAttached()
    var
        DishPadLine: Record "NPR NPRE Waiter Pad Line";
        NoOnionsPadLine: Record "NPR NPRE Waiter Pad Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A comment still attached to a dish deleted on the waiter pad page loads without error as an unattached "*" comment, and a save detaches it on the pad
        // [GIVEN] A pad with DISH and "No onions" attached to it, where DISH is then deleted on the pad
        Initialize();
        CreatePad(WaiterPad);
        AddRolePadLine(WaiterPad, 'DISH', 0, 0, DishPadLine);
        _LibraryRestaurant.AddWaiterPadAttachedComment(WaiterPad."No.", 'No onions', DishPadLine, NoOnionsPadLine);
        DishPadLine.Delete(true);

        // [WHEN] The pad is recalled
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] "No onions" is on the sale, not attached, not indented, with No. "*"
        _Assert.AreEqual(
            'No onions (No. "*", indentation 0)', SaleLineSequence(SalePOS),
            'S7.c: a comment whose DISH is gone should load not attached, with indentation 0 and No. "*".');

        // [WHEN] The sale is saved back
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The pad line of "No onions" is no longer attached
        _Assert.AreEqual(
            'No onions (No. "*", indentation 0)', PadLineSequence(WaiterPad."No."),
            'S7.c: after the save the pad line of "No onions" should no longer be attached.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithAnAddOnOfAnAddOnAfterTheNextAddOn_SavedToNewPad_EachAddOnAfterItsParentsGroup()
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] Saving a sale places each new add-on after the last pad line of its parent's group, so an add-on that the POS put inside another add-on's group is saved after that group
        // [GIVEN] A sale: BURGER, FRIES attached to BURGER, BACON attached to BURGER, KETCHUP attached to FRIES, in that POS order; and a new pad
        Initialize();
        StartBurgerSaleWithKetchupOnFriesAfterBacon(POSSession, SalePOS);
        CreatePad(WaiterPad);

        // [WHEN] The sale is saved onto the pad
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] KETCHUP follows FRIES, and BACON comes after the whole group of FRIES
        _Assert.AreEqual(
            'BURGER; FRIES > BURGER; KETCHUP > FRIES; BACON > BURGER', PadLineSequence(WaiterPad."No."),
            'S6.f: the new pad should hold BURGER, FRIES, KETCHUP attached to FRIES, then BACON attached to BURGER.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PadSavedFromASaleWithAnAddOnOfAnAddOn_Recalled_SaleHasThePadOrder()
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A pad saved from a sale with an add-on inside another add-on's group recalls with each add-on after its parent's group
        // [GIVEN] A sale: BURGER, FRIES attached to BURGER, BACON attached to BURGER, KETCHUP attached to FRIES, in that POS order, saved onto a new pad
        Initialize();
        StartBurgerSaleWithKetchupOnFriesAfterBacon(POSSession, SalePOS);
        CreatePad(WaiterPad);
        SaveSaleToPad(SalePOS, WaiterPad);

        // [WHEN] The pad is recalled into a sale
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] The sale reads BURGER, FRIES, KETCHUP attached to FRIES, then BACON attached to BURGER
        _Assert.AreEqual(
            'BURGER; FRIES > BURGER; KETCHUP > FRIES; BACON > BURGER', SaleLineSequence(SalePOS),
            'S6.f recall: the recalled sale should read BURGER, FRIES, KETCHUP attached to FRIES, then BACON attached to BURGER.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithCommentsOnAnAddOnAndItsDish_SavedToNewPad_EachCommentAfterItsParentsGroup()
    var
        AddOnMSaleLinePOS: Record "NPR POS Sale Line";
        DishSaleLinePOS: Record "NPR POS Sale Line";
        ExtraHotSaleLinePOS: Record "NPR POS Sale Line";
        NoOnionsSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] Saving a sale places a comment of an add-on after the add-on, and a comment of the dish after the whole group of the dish
        // [GIVEN] A sale: DISH, ADDON-M attached to DISH, "extra hot" attached to ADDON-M, "No onions" attached to DISH, in that POS order; and a new pad
        Initialize();
        StartEmptySale(POSSession, SalePOS);
        AddRoleSaleLine(POSSession, 'DISH', DishSaleLinePOS);
        AddRoleSaleLine(POSSession, 'ADDON-M', AddOnMSaleLinePOS);
        _LibraryPOSMock.AttachSaleLineAsItemAddOn(AddOnMSaleLinePOS, DishSaleLinePOS, _ItemAddOn."No.");
        _LibraryPOSMock.CreateAttachedCommentLine(AddOnMSaleLinePOS, 'extra hot', 0, ExtraHotSaleLinePOS);
        _LibraryPOSMock.CreateAttachedCommentLine(DishSaleLinePOS, 'No onions', 0, NoOnionsSaleLinePOS);
        CreatePad(WaiterPad);

        // [WHEN] The sale is saved onto the pad
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] "extra hot" follows ADDON-M and "No onions" follows the group of DISH, each a "*" comment attached to its parent
        _Assert.AreEqual(
            'DISH; ADDON-M > DISH; extra hot > ADDON-M (No. "*", indentation 2); No onions > DISH (No. "*", indentation 1)', PadLineSequence(WaiterPad."No."),
            'S6.g: the new pad should hold DISH, ADDON-M, "extra hot" attached to ADDON-M, then "No onions" attached to DISH.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CommentAddedOnADishWhoseAddOnCommentIsAtTheEndOfThePad_Saved_AppendedAfterTheWholeGroup()
    var
        AddOnKPadLine: Record "NPR NPRE Waiter Pad Line";
        BeerPadLine: Record "NPR NPRE Waiter Pad Line";
        DishPadLine: Record "NPR NPRE Waiter Pad Line";
        WellDonePadLine: Record "NPR NPRE Waiter Pad Line";
        DishSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A comment added on a dish goes after the highest pad line of the dish's whole group, also when a comment of its add-on comes after the next dish, as on an older pad
        // [GIVEN] A pad with DISH 10000, ADDON-K 12000 attached to DISH, BEER 20000 and "well done" 30000 attached to ADDON-K, recalled into a sale
        Initialize();
        CreatePad(WaiterPad);
        AddRolePadLine(WaiterPad, 'DISH', 10000, 0, DishPadLine);
        AddRolePadLine(WaiterPad, 'ADDON-K', 12000, DishPadLine."Line No.", AddOnKPadLine);
        AddRolePadLine(WaiterPad, 'BEER', 20000, 0, BeerPadLine);
        _LibraryRestaurant.AddWaiterPadAttachedComment(WaiterPad."No.", 'well done', AddOnKPadLine, WellDonePadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] The waiter adds "No onions" on DISH and saves
        FindSaleLineByDescription(SalePOS, 'DISH', DishSaleLinePOS);
        InsertIndentedComment(POSSession, DishSaleLinePOS, 'No onions');
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] "No onions" is the last pad line, after "well done", attached to DISH
        _Assert.AreEqual(
            'DISH; ADDON-K > DISH; BEER; well done > ADDON-K (No. "*", indentation 2); No onions > DISH (No. "*", indentation 1)', PadLineSequence(WaiterPad."No."),
            'S6.h: "No onions" should be appended after "well done", the highest pad line of the DISH group, and stay attached to DISH.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CommentAddedOnADishWhoseEarlierAddOnHasTheLastLine_Saved_AppendedAfterTheWholeGroup()
    var
        AddOnKPadLine: Record "NPR NPRE Waiter Pad Line";
        AddOnMPadLine: Record "NPR NPRE Waiter Pad Line";
        BeerPadLine: Record "NPR NPRE Waiter Pad Line";
        DishPadLine: Record "NPR NPRE Waiter Pad Line";
        WellDonePadLine: Record "NPR NPRE Waiter Pad Line";
        DishSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
    begin
        // [SCENARIO] A comment added on a dish goes after the highest pad line of the dish's whole group, also when that line belongs to an earlier add-on and not to the dish's last add-on
        // [GIVEN] A pad with DISH 10000, ADDON-K 12000 and ADDON-M 14000 attached to DISH, BEER 20000 and "well done" 30000 attached to ADDON-K, recalled into a sale
        Initialize();
        CreatePad(WaiterPad);
        AddRolePadLine(WaiterPad, 'DISH', 10000, 0, DishPadLine);
        AddRolePadLine(WaiterPad, 'ADDON-K', 12000, DishPadLine."Line No.", AddOnKPadLine);
        AddRolePadLine(WaiterPad, 'ADDON-M', 14000, DishPadLine."Line No.", AddOnMPadLine);
        AddRolePadLine(WaiterPad, 'BEER', 20000, 0, BeerPadLine);
        _LibraryRestaurant.AddWaiterPadAttachedComment(WaiterPad."No.", 'well done', AddOnKPadLine, WellDonePadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [WHEN] The waiter adds "No onions" on DISH and saves
        FindSaleLineByDescription(SalePOS, 'DISH', DishSaleLinePOS);
        InsertIndentedComment(POSSession, DishSaleLinePOS, 'No onions');
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] "No onions" is the last pad line, after "well done" of the earlier add-on ADDON-K, attached to DISH
        _Assert.AreEqual(
            'DISH; ADDON-K > DISH; ADDON-M > DISH; BEER; well done > ADDON-K (No. "*", indentation 2); No onions > DISH (No. "*", indentation 1)', PadLineSequence(WaiterPad."No."),
            'S6.i: "No onions" should be appended after "well done", the highest pad line of the DISH group, which belongs to the earlier add-on ADDON-K.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IndentedCommentOnDishPaidLater_RecalledAndSavedBack_HiddenAndStillAttached()
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        NoOnionsTok: Label 'No onions', Locked = true;
    begin
        // [SCENARIO] A comment written on a dish in the POS is hidden with the dish once the dish is paid, and stays attached to it on the pad
        // [GIVEN] A sale with DISH-A, DISH-B and "No onions" on DISH-A, saved to a new pad, after which DISH-A is paid
        Initialize();
        SaveSaleWithIndentedCommentToNewPad(POSSession, 'DISH-B', false, 'DISH-A', NoOnionsTok, 'DISH-A', WaiterPad);

        // [WHEN] The pad is recalled into a sale
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] The sale holds DISH-B only
        _Assert.AreEqual('DISH-B', SaleLineSequence(SalePOS), 'The recalled sale should hold DISH-B only, neither the paid DISH-A nor its "No onions".');

        // [WHEN] The sale is saved back onto the pad
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The pad still holds DISH-A and "No onions" attached to DISH-A with No. "*" and indentation 1
        _Assert.AreEqual(
            'DISH-A; No onions > DISH-A (No. "*", indentation 1); DISH-B', PadLineSequence(WaiterPad."No."),
            'Saving back should keep the hidden "No onions" on the pad, attached to DISH-A with No. "*" and indentation 1.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SelectionCannotRemoveAnUnpaidAddOnFromABilledDish()
    var
        Pad: Record "NPR NPRE Waiter Pad";
        SalePOS: Record "NPR POS Sale";
        AddOnLine: Record "NPR POS Sale Line";
        POSSession: Codeunit "NPR POS Session";
        Quantities: Dictionary of [Guid, Decimal];
        BeforeSelection: Text;
    begin
        // [SCENARIO] Selection cannot detach an unpaid add-on from a billed dish.
        // [GIVEN] A recalled pad holds a paid dish with a note and an unpaid add-on.
        Initialize();
        SaveSaleWithIndentedCommentToNewPad(POSSession, 'ADDON', true, 'DISH-A', 'No onions', 'DISH-A', Pad);
        RecallPad(Pad, POSSession, SalePOS);
        FindSaleLineByDescription(SalePOS, 'ADDON', AddOnLine);
        Quantities.Add(AddOnLine.SystemId, AddOnLine.Quantity);
        BeforeSelection := PadSnapshot(Pad."No.");
        Commit();

        // [WHEN] The caller selects only the add-on.
        asserterror _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] The request fails and the complete pad remains unchanged.
        _Assert.ExpectedError('already contains billed items');
        _Assert.AreEqual(BeforeSelection, PadSnapshot(Pad."No."), 'The dish, its unpaid add-on and the comment must stay attached.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IndentedCommentOnPaidDishWithUnpaidAddOn_Recalled_CommentOnSaleAttachedToDish()
    var
        DishSaleLinePOS: Record "NPR POS Sale Line";
        NoOnionsSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        NoOnionsTok: Label 'No onions', Locked = true;
    begin
        // [SCENARIO] A comment on a paid dish is shown with the dish while an add-on of the dish is still to pay
        // [GIVEN] A sale with DISH-A, ADDON attached to DISH-A as an item add-on and "No onions" on DISH-A, saved to a new pad, after which DISH-A is paid
        Initialize();
        SaveSaleWithIndentedCommentToNewPad(POSSession, 'ADDON', true, 'DISH-A', NoOnionsTok, 'DISH-A', WaiterPad);

        // [WHEN] The pad is recalled into a sale
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] The sale holds DISH-A, ADDON attached to DISH-A, and "No onions" attached to DISH-A
        _Assert.AreEqual(
            'DISH-A; ADDON > DISH-A; No onions > DISH-A (No. "*", indentation 1)', SaleLineSequence(SalePOS),
            'The recalled sale should hold DISH-A, ADDON attached to DISH-A and "No onions" attached to DISH-A.');
        FindSaleLineByDescription(SalePOS, 'DISH-A', DishSaleLinePOS);
        FindSaleLineByDescription(SalePOS, NoOnionsTok, NoOnionsSaleLinePOS);
        _Assert.AreEqual(
            DishSaleLinePOS."Line No.", AppliesToSaleLineNo(NoOnionsSaleLinePOS),
            '"No onions" should apply to the DISH-A sale line.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IndentedCommentOnPaidAddOnOfUnpaidDish_RecalledAndSavedBack_HiddenWithAddOnAndKept()
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        ExtraCrispyTok: Label 'Extra crispy', Locked = true;
    begin
        // [SCENARIO] A comment written on an add-on is hidden with the add-on once the add-on is paid, and stays attached to it on the pad
        // [GIVEN] A sale with DISH-A, ADDON attached to DISH-A as an item add-on and "Extra crispy" on ADDON, saved to a new pad, after which ADDON is paid
        Initialize();
        SaveSaleWithIndentedCommentToNewPad(POSSession, 'ADDON', true, 'ADDON', ExtraCrispyTok, 'ADDON', WaiterPad);

        // [WHEN] The pad is recalled into a sale
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] The sale holds DISH-A only
        _Assert.AreEqual('DISH-A', SaleLineSequence(SalePOS), 'The recalled sale should hold DISH-A only, neither the paid ADDON nor its "Extra crispy".');

        // [WHEN] The sale is saved back onto the pad
        SaveSaleToPad(SalePOS, WaiterPad);

        // [THEN] The pad still holds "Extra crispy" attached to ADDON with No. "*" and indentation 2
        _Assert.AreEqual(
            'DISH-A; ADDON > DISH-A; Extra crispy > ADDON (No. "*", indentation 2)', PadLineSequence(WaiterPad."No."),
            'Saving back should keep the hidden "Extra crispy" on the pad, attached to ADDON with No. "*" and indentation 2.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure IndentedCommentOnOpenDishNextToPaidDish_Recalled_CommentStaysAttached()
    var
        DishBSaleLinePOS: Record "NPR POS Sale Line";
        NoOnionsSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        NoOnionsTok: Label 'No onions', Locked = true;
    begin
        // [SCENARIO] Hiding a paid dish leaves the comment of another, unpaid dish on the sale and attached to that dish
        // [GIVEN] A sale with DISH-A, DISH-B and "No onions" on DISH-B, saved to a new pad, after which DISH-A is paid
        Initialize();
        SaveSaleWithIndentedCommentToNewPad(POSSession, 'DISH-B', false, 'DISH-B', NoOnionsTok, 'DISH-A', WaiterPad);

        // [WHEN] The pad is recalled into a sale
        RecallPad(WaiterPad, POSSession, SalePOS);

        // [THEN] The sale holds DISH-B and "No onions" attached to DISH-B
        _Assert.AreEqual(
            'DISH-B; No onions > DISH-B (No. "*", indentation 1)', SaleLineSequence(SalePOS),
            'The recalled sale should hold DISH-B and "No onions" attached to DISH-B.');
        FindSaleLineByDescription(SalePOS, 'DISH-B', DishBSaleLinePOS);
        FindSaleLineByDescription(SalePOS, NoOnionsTok, NoOnionsSaleLinePOS);
        _Assert.AreEqual(
            DishBSaleLinePOS."Line No.", AppliesToSaleLineNo(NoOnionsSaleLinePOS),
            '"No onions" should apply to the DISH-B sale line.');
    end;

    #endregion

    #region Setup helpers

    local procedure SaveCurrentSelection(var Pad: Record "NPR NPRE Waiter Pad"; Sale: Record "NPR POS Sale")
    var
        Line: Record "NPR POS Sale Line";
        PadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        PadPOSMgt.FilterSupportedSaleLines(Sale, Line);
        if Line.FindSet() then
            repeat
                Quantities.Add(Line.SystemId, Line.Quantity);
            until Line.Next() = 0;
        _RestaurantAPI.SaveSelectedSaleLines(Pad, Sale, Quantities);
    end;

    local procedure Initialize()
    var
        KitchenStation: Record "NPR NPRE Kitchen Station";
        KitchenStationSelection: Record "NPR NPRE Kitchen Station Slct.";
        POSRestProfile: Record "NPR POS NPRE Rest. Profile";
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
    begin
        _LibraryPOSMock.InitializeData(_POSInitialized, _POSUnit, _POSStore);
        if not _RestaurantInitialized then begin
            _LibraryRestaurant.CreateRestaurantSetup(RestaurantSetup);
            _LibraryRestaurant.CreateMealFlowStatuses();
            _LibraryRestaurant.CreateSeatingFlowStatuses();
            _LibraryRestaurant.CreateWaiterPadFlowStatuses();
            _LibraryRestaurant.CreateServiceFlowProfile(_ServFlowProfile);
            _LibraryRestaurant.CreateRestaurant(_Restaurant, _ServFlowProfile.Code);
            _LibraryRestaurant.CreatePOSRestaurantProfile(POSRestProfile, _Restaurant.Code);
            _LibraryRestaurant.CreateSeatingLocation(_SeatingLocation, _Restaurant.Code);
            _LibraryRestaurant.CreateSeating(_Seating, _SeatingLocation.Code);
            _LibraryRestaurant.CreateKitchenStation(KitchenStation, _Restaurant.Code);
            _LibraryRestaurant.CreateItemAddon(_ItemAddOn);

            KitchenStationSelection.Init();
            KitchenStationSelection."Restaurant Code" := _Restaurant.Code;
            KitchenStationSelection."Seating Location" := _SeatingLocation.Code;
            KitchenStationSelection."Serving Step" := MainCourseStepTok;
            KitchenStationSelection."Production Restaurant Code" := _Restaurant.Code;
            KitchenStationSelection."Kitchen Station" := KitchenStation.Code;
            KitchenStationSelection."Production Step" := 1;
            KitchenStationSelection.Insert(true);
            CreatePreReceiptTemplates();

            _POSUnit."POS Restaurant Profile" := POSRestProfile.Code;
            _POSUnit.Modify();
            _RestaurantInitialized := true;
        end;

        // Manual close keeps these scenarios about the round-trip: no pad closes itself mid-test.
        _ServFlowProfile.Find();
        _LibraryRestaurant.ConfigureServiceFlowProfile(
            _ServFlowProfile, "NPR NPRE Serv.Flow Close W/Pad"::Manual, "NPR NPRE Serv.Flow Clear Seat."::"Waiter Pad Close",
            "NPR NPRE W/Pad Status Pmt. On"::Manual, false);

        _ConfirmCallCount := 0;
        _ConfirmReply := false;
        Commit();
    end;

    [MessageHandler]
    procedure KeepMessage(Message: Text[1024])
    begin
        _LastMessage := Message;
    end;

    [ConfirmHandler]
    procedure ConfirmHandler(Question: Text; var Reply: Boolean)
    begin
        _ConfirmCallCount += 1;
        Reply := _ConfirmReply;
    end;

    local procedure CreateItem(var Item: Record Item)
    begin
        _LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
    end;

    local procedure CreateRoutedItem(var Item: Record Item)
    var
        ItemRoutingProfile: Record "NPR NPRE Item Routing Profile";
    begin
        CreateItem(Item);
        _LibraryRestaurant.CreateItemRoutingProfile(ItemRoutingProfile);
        _LibraryRestaurant.AssignFlowStatusToRoutingProfile(ItemRoutingProfile, MainCourseStepTok);
        _LibraryRestaurant.LinkItemToRoutingProfile(Item, ItemRoutingProfile.Code);
    end;

    local procedure CreatePad(var WaiterPad: Record "NPR NPRE Waiter Pad")
    begin
        _LibraryRestaurant.CreateWaiterPadForSeating(_Seating.Code, WaiterPad);
    end;

    local procedure AddPadLine(WaiterPad: Record "NPR NPRE Waiter Pad"; ItemNo: Code[20]; Quantity: Decimal; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", ItemNo, Quantity, 0, WaiterPadLine);
    end;

    local procedure StartEmptySale(var POSSession: Codeunit "NPR POS Session"; var SalePOS: Record "NPR POS Sale")
    var
        POSSale: Codeunit "NPR POS Sale";
    begin
        _LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);
    end;

    local procedure StartSaleWithLines(var POSSession: Codeunit "NPR POS Session"; var SalePOS: Record "NPR POS Sale"; FirstItemNo: Code[20]; FirstQuantity: Decimal; SecondItemNo: Code[20]; SecondQuantity: Decimal)
    begin
        StartEmptySale(POSSession, SalePOS);
        _LibraryPOSMock.CreateItemLine(POSSession, FirstItemNo, FirstQuantity);
        if SecondItemNo <> '' then
            _LibraryPOSMock.CreateItemLine(POSSession, SecondItemNo, SecondQuantity);
    end;

    local procedure AddUnsupportedSaleLine(SalePOS: Record "NPR POS Sale")
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        LastSaleLinePOS: Record "NPR POS Sale Line";
    begin
        // A G/L Payment line - a payment, not a G/L account line; the enum has no G/L account type. It is neither Item
        // nor Comment, which is what makes FilterSupportedSaleLines leave it behind.
        LastSaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        LastSaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        if LastSaleLinePOS.FindLast() then;

        SaleLinePOS.Init();
        SaleLinePOS."Register No." := SalePOS."Register No.";
        SaleLinePOS."Sales Ticket No." := SalePOS."Sales Ticket No.";
        SaleLinePOS.Date := SalePOS.Date;
        SaleLinePOS."Line No." := LastSaleLinePOS."Line No." + 10000;
        SaleLinePOS."Line Type" := SaleLinePOS."Line Type"::"GL Payment";
        SaleLinePOS.Description := 'Unsupported line';
        SaleLinePOS.Insert(true);
    end;

    local procedure FindSaleLineForItem(SalePOS: Record "NPR POS Sale"; ItemNo: Code[20]; var SaleLinePOS: Record "NPR POS Sale Line")
    begin
        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("No.", ItemNo);
        _Assert.IsTrue(SaleLinePOS.FindFirst(), 'The sale should hold a line for the item.');
    end;

    local procedure AttachSaleLineAsAddOn(SalePOS: Record "NPR POS Sale"; DishItemNo: Code[20]; AddOnItemNo: Code[20]; AddOnNo: Code[20]; AddOnUnitPrice: Decimal)
    var
        AddOnSaleLinePOS: Record "NPR POS Sale Line";
        DishSaleLinePOS: Record "NPR POS Sale Line";
        SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn";
    begin
        FindSaleLineForItem(SalePOS, DishItemNo, DishSaleLinePOS);
        FindSaleLineForItem(SalePOS, AddOnItemNo, AddOnSaleLinePOS);

        // The add-on link record is what marks the line as an add-on, and it is read on the *save* leg:
        // CopyItemAddOnLinkInfoToWPLine follows it to populate the pad line's "Attached to Line No.". Recall then
        // reads that field - not this record - to decide the line must not be repriced. Two steps rather than one,
        // but the consequence is the same: a plain second sale line would not exercise the behaviour under test.
        SaleLinePOSAddOn.Init();
        SaleLinePOSAddOn."Register No." := AddOnSaleLinePOS."Register No.";
        SaleLinePOSAddOn."Sales Ticket No." := AddOnSaleLinePOS."Sales Ticket No.";
        SaleLinePOSAddOn."Sale Date" := AddOnSaleLinePOS.Date;
        SaleLinePOSAddOn."Sale Line No." := AddOnSaleLinePOS."Line No.";
        SaleLinePOSAddOn."Line No." := 10000;
        SaleLinePOSAddOn."Applies-to Line No." := DishSaleLinePOS."Line No.";
        SaleLinePOSAddOn."AddOn No." := AddOnNo;
        SaleLinePOSAddOn."AddOn Line No." := 10;
        SaleLinePOSAddOn.Insert(true);

        AddOnSaleLinePOS.Validate("Unit Price", AddOnUnitPrice);
        AddOnSaleLinePOS.Modify(true);
    end;

    local procedure CreatePOSInfo(var POSInfo: Record "NPR POS Info")
    var
        LibraryUtility: Codeunit "Library - Utility";
    begin
        POSInfo.Init();
        POSInfo.Code := CopyStr(
            LibraryUtility.GenerateRandomCode(POSInfo.FieldNo(Code), Database::"NPR POS Info"), 1, MaxStrLen(POSInfo.Code));
        POSInfo.Description := 'Test POS Info';
        POSInfo.Insert(true);
    end;

    local procedure AddPOSInfoToSaleLine(SaleLinePOS: Record "NPR POS Sale Line"; POSInfoCode: Code[20]; POSInfoValue: Text)
    var
        POSInfoTransaction: Record "NPR POS Info Transaction";
    begin
        POSInfoTransaction.Init();
        POSInfoTransaction."Register No." := SaleLinePOS."Register No.";
        POSInfoTransaction."Sales Ticket No." := SaleLinePOS."Sales Ticket No.";
        POSInfoTransaction."Sales Line No." := SaleLinePOS."Line No.";
        POSInfoTransaction."Sale Date" := SaleLinePOS.Date;
        POSInfoTransaction."Line Type" := SaleLinePOS."Line Type";
        POSInfoTransaction."Entry No." := 0;
        POSInfoTransaction.Validate("POS Info Code", POSInfoCode);
        POSInfoTransaction."POS Info" := CopyStr(POSInfoValue, 1, MaxStrLen(POSInfoTransaction."POS Info"));
        POSInfoTransaction.Insert(true);
    end;

    local procedure DeleteSaleLineForItem(SalePOS: Record "NPR POS Sale"; ItemNo: Code[20])
    var
        SaleLinePOS: Record "NPR POS Sale Line";
    begin
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("No.", ItemNo);
        _Assert.IsTrue(SaleLinePOS.FindFirst(), 'The recalled sale should hold a line for the item about to be removed.');
        SaleLinePOS.Delete(true);
    end;

    local procedure SendPadToKitchen(WaiterPad: Record "NPR NPRE Waiter Pad"): Boolean
    var
        PrintTemplate: Record "NPR NPRE Print Templ.";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
    begin
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        exit(RestaurantPrint.PrintWaiterPadLinesToKitchen(WaiterPad, WaiterPadLine, PrintTemplate."Print Type"::"Kitchen Order", '', false, false));
    end;

    local procedure GetOnlyKitchenRequestNo(WaiterPadNo: Code[20]): BigInteger
    var
        KitchenReqSourceLink: Record "NPR NPRE Kitchen Req.Src. Link";
    begin
        KitchenReqSourceLink.SetRange("Source Document Type", KitchenReqSourceLink."Source Document Type"::"Waiter Pad");
        KitchenReqSourceLink.SetRange("Source Document No.", WaiterPadNo);
        _Assert.AreEqual(1, KitchenReqSourceLink.Count(), 'The pad should have produced exactly one kitchen request.');
        KitchenReqSourceLink.FindFirst();
        exit(KitchenReqSourceLink."Request No.");
    end;

    local procedure ConfigurePadClosing(CloseWaiterPadOn: Enum "NPR NPRE Serv.Flow Close W/Pad"; OnlyIfFullyPaid: Boolean)
    begin
        _LibraryRestaurant.ConfigureServiceFlowProfile(
            _ServFlowProfile, CloseWaiterPadOn, "NPR NPRE Serv.Flow Clear Seat."::"Waiter Pad Close",
            "NPR NPRE W/Pad Status Pmt. On"::Manual, OnlyIfFullyPaid);
    end;

    local procedure CreatePreReceiptTemplates()
    var
        CodeunitTemplate: Record "NPR NPRE Print Template";
        RetailPrintTemplate: Record "NPR NPRE Print Templ.";
        RPTemplateHeader: Record "NPR RP Template Header";
    begin
        CodeunitTemplate."Print Type" := CodeunitTemplate."Print Type"::"Pre Receipt";
        CodeunitTemplate."Restaurant Code" := _Restaurant.Code;
        CodeunitTemplate."Seating Location" := _SeatingLocation.Code;
        CodeunitTemplate."Codeunit ID" := Codeunit::"NPR NPRE Static Pre Receipt";
        CodeunitTemplate.Insert(true);

        RPTemplateHeader.Code := 'PRERECEIPT';
        RPTemplateHeader.Insert();
        RetailPrintTemplate."Print Type" := RetailPrintTemplate."Print Type"::"Pre Receipt";
        RetailPrintTemplate."Restaurant Code" := _Restaurant.Code;
        RetailPrintTemplate."Seating Location" := _SeatingLocation.Code;
        RetailPrintTemplate."Template Code" := RPTemplateHeader.Code;
        RetailPrintTemplate.Insert(true);
    end;

    local procedure PrintPreReceiptAfterDeletingOnlyDish(PaidQuantity: Decimal; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
    begin
        CreateItem(Item);
        CreatePad(WaiterPad);
        AddPadLine(WaiterPad, Item."No.", PaidQuantity + 1, WaiterPadLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, PaidQuantity);
        RecallPad(WaiterPad, POSSession, SalePOS);
        DeleteSaleLineForItem(SalePOS, Item."No.");
        _LibraryRestaurant.RunWaiterPadAction(POSSession, WPadAction::"Print Pre-Receipt", false);
        WaiterPad.Find();
        _Assert.IsTrue(WaiterPad."Pre-receipt Printed", 'The pre-receipt should have gone through the print route.');
    end;

    local procedure FindPadLineForItem(WaiterPadNo: Code[20]; ItemNo: Code[20]; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        WaiterPadLine.Reset();
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        WaiterPadLine.SetRange("No.", ItemNo);
        _Assert.IsTrue(WaiterPadLine.FindFirst(), 'The waiter pad should hold a line for the item.');
    end;

    local procedure AddRoleSaleLine(POSSession: Codeunit "NPR POS Session"; Description: Text[100]; var SaleLinePOS: Record "NPR POS Sale Line")
    var
        Item: Record Item;
        POSSaleLine: Codeunit "NPR POS Sale Line";
    begin
        CreateItem(Item);
        Item.Description := Description;
        Item.Modify();
        _LibraryPOSMock.CreateItemLine(POSSession, Item."No.", 1);
        POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
    end;

    local procedure AddRolePadLine(WaiterPad: Record "NPR NPRE Waiter Pad"; Description: Text[100]; LineNo: Integer; AttachedToLineNo: Integer; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    var
        Item: Record Item;
    begin
        CreateItem(Item);
        Item.Description := Description;
        Item.Modify();
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", Item."No.", 1, AttachedToLineNo, LineNo, WaiterPadLine);
        if AttachedToLineNo = 0 then
            exit;
        WaiterPadLine.Find();
        WaiterPadLine."AddOn No." := _ItemAddOn."No.";
        WaiterPadLine."AddOn Line No." := 10000;
        WaiterPadLine.Modify();
    end;

    local procedure AddAddOnPadLine(WaiterPad: Record "NPR NPRE Waiter Pad"; ItemNo: Code[20]; Quantity: Decimal; AttachedToLineNo: Integer; AddOnNo: Code[20]; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", ItemNo, Quantity, AttachedToLineNo, WaiterPadLine);
        WaiterPadLine."AddOn No." := AddOnNo;
        WaiterPadLine."AddOn Line No." := 10000;
        WaiterPadLine.Modify();
    end;

    local procedure RecallPad(WaiterPad: Record "NPR NPRE Waiter Pad"; var POSSession: Codeunit "NPR POS Session"; var SalePOS: Record "NPR POS Sale")
    var
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        StartEmptySale(POSSession, SalePOS);
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        SalePOS.Find();
    end;

    local procedure SaveSaleToPad(var SalePOS: Record "NPR POS Sale"; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        SalePOS.Find();
        WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, true);
    end;

    local procedure SwitchBill(POSSession: Codeunit "NPR POS Session"; WaiterPadNo: Code[20])
    var
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        SplitBillB: Codeunit "NPR POSAction Split Bill-B";
    begin
        POSSession.GetSale(POSSale);
        POSSession.GetSaleLine(POSSaleLine);
        SplitBillB.SwitchBill(POSSale, POSSaleLine, WaiterPadNo);
    end;

    local procedure RunSplitBillAction(POSSession: Codeunit "NPR POS Session"; Step: Text)
    var
        Context: Codeunit "NPR POS JSON Helper";
        FrontEnd: Codeunit "NPR POS Front End Management";
        POSActionSplitBill2: Codeunit "NPR POSAction: Split Bill 2";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSetup: Codeunit "NPR POS Setup";
    begin
        POSSession.GetFrontEnd(FrontEnd, true);
        FrontEnd.SetWorkflowID(1);
        POSSession.GetSale(POSSale);
        POSSession.GetSaleLine(POSSaleLine);
        POSSession.GetPaymentLine(POSPaymentLine);
        POSSession.GetSetup(POSSetup);
        POSActionSplitBill2.RunWorkflow(Step, Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup);
    end;

    local procedure MoveLineToNewBill(POSSession: Codeunit "NPR POS Session"; WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    var
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        SplitBillB: Codeunit "NPR POSAction Split Bill-B";
        Bill: JsonObject;
        BillLine: JsonObject;
        BillLines: JsonArray;
        Bills: JsonArray;
    begin
        BillLine.Add('key', WaiterPadLine.GetPosition(false));
        BillLine.Add('qty', WaiterPadLine.Quantity);
        BillLines.Add(BillLine);
        Bill.Add('id', 'NEW');
        Bill.Add('items', BillLines);
        Bills.Add(Bill);
        POSSession.GetSale(POSSale);
        POSSession.GetSaleLine(POSSaleLine);
        SplitBillB.MoveLines(POSSale, POSSaleLine, Bills.AsToken());
    end;

    local procedure FindSaleLineByDescription(SalePOS: Record "NPR POS Sale"; Description: Text; var SaleLinePOS: Record "NPR POS Sale Line")
    begin
        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange(Description, Description);
        _Assert.IsTrue(SaleLinePOS.FindFirst(), 'The sale should hold the line the comment is added to.');
    end;

    local procedure InsertIndentedComment(POSSession: Codeunit "NPR POS Session"; SelectedSaleLinePOS: Record "NPR POS Sale Line"; CommentText: Text[100])
    var
        BusinessLogic: Codeunit "NPR POS Action - Insert Comm B";
        POSSaleLine: Codeunit "NPR POS Sale Line";
    begin
        POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.SetPosition(SelectedSaleLinePOS.GetPosition());
        BusinessLogic.InputPosCommentLine(CommentText, true, POSSaleLine);
    end;

    local procedure SaveSaleWithIndentedCommentToNewPad(var POSSession: Codeunit "NPR POS Session"; SecondRole: Text[100]; AttachSecondAsAddOn: Boolean; CommentTargetRole: Text; CommentText: Text[100]; BilledRole: Text; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        DishSaleLinePOS: Record "NPR POS Sale Line";
        SaleLinePOS: Record "NPR POS Sale Line";
        SecondSaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        StartEmptySale(POSSession, SalePOS);
        AddRoleSaleLine(POSSession, 'DISH-A', DishSaleLinePOS);
        AddRoleSaleLine(POSSession, SecondRole, SecondSaleLinePOS);
        if AttachSecondAsAddOn then
            _LibraryPOSMock.AttachSaleLineAsItemAddOn(SecondSaleLinePOS, DishSaleLinePOS, _ItemAddOn."No.");
        FindSaleLineByDescription(SalePOS, CommentTargetRole, SaleLinePOS);
        InsertIndentedComment(POSSession, SaleLinePOS, CommentText);
        FindSaleLineByDescription(SalePOS, BilledRole, SaleLinePOS);
        CreatePad(WaiterPad);
        SaveSaleToPad(SalePOS, WaiterPad);

        FindPadLineForItem(WaiterPad."No.", SaleLinePOS."No.", WaiterPadLine);
        _LibraryRestaurant.SetWaiterPadLineBilledQuantity(WaiterPadLine, 1);
    end;

    local procedure AddCommentsToRecalledPadInOrder(RowId: Text; FirstTarget: Text; FirstComment: Text[100]; SecondTarget: Text; SecondComment: Text[100]; var Mismatches: Text)
    var
        AddOnKPadLine: Record "NPR NPRE Waiter Pad Line";
        BeerPadLine: Record "NPR NPRE Waiter Pad Line";
        DishPadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        ExpectedOrderTxt: Label 'DISH; ADDON-K > DISH; well done > ADDON-K (No. "*", indentation 2); No onions > DISH (No. "*", indentation 1); BEER', Locked = true;
    begin
        CreatePad(WaiterPad);
        AddRolePadLine(WaiterPad, 'DISH', 10000, 0, DishPadLine);
        AddRolePadLine(WaiterPad, 'ADDON-K', 15000, DishPadLine."Line No.", AddOnKPadLine);
        AddRolePadLine(WaiterPad, 'BEER', 20000, 0, BeerPadLine);
        RecallPad(WaiterPad, POSSession, SalePOS);

        FindSaleLineByDescription(SalePOS, FirstTarget, SaleLinePOS);
        InsertIndentedComment(POSSession, SaleLinePOS, FirstComment);
        FindSaleLineByDescription(SalePOS, SecondTarget, SaleLinePOS);
        InsertIndentedComment(POSSession, SaleLinePOS, SecondComment);
        SaveSaleToPad(SalePOS, WaiterPad);
        CheckRow(RowId + ' pad', ExpectedOrderTxt, PadLineSequence(WaiterPad."No."), Mismatches);

        RecallPad(WaiterPad, POSSession, SalePOS);
        CheckRow(RowId + ' recall', ExpectedOrderTxt, SaleLineSequence(SalePOS), Mismatches);
    end;

    local procedure PadLineSequence(WaiterPadNo: Code[20]) Sequence: Text
    var
        ParentPadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        Entry: Text;
    begin
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        if not WaiterPadLine.FindSet() then
            exit;
        repeat
            Entry := WaiterPadLine.Description;
            if WaiterPadLine."Attached to Line No." <> 0 then
                if ParentPadLine.Get(WaiterPadNo, WaiterPadLine."Attached to Line No.") then
                    Entry := StrSubstNo(AttachedEntryTxt, Entry, ParentPadLine.Description)
                else
                    Entry := StrSubstNo(AttachedEntryTxt, Entry, MissingParentTxt);
            if WaiterPadLine."Line Type" = WaiterPadLine."Line Type"::Comment then
                Entry := StrSubstNo(CommentEntryTxt, Entry, WaiterPadLine."No.", WaiterPadLine.Indentation);
            AddToSequence(Sequence, Entry);
        until WaiterPadLine.Next() = 0;
    end;

    local procedure SaleLineSequence(SalePOS: Record "NPR POS Sale") Sequence: Text
    var
        ParentSaleLinePOS: Record "NPR POS Sale Line";
        SaleLinePOS: Record "NPR POS Sale Line";
        SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn";
        Entry: Text;
    begin
        SaleLinePOS.SetCurrentKey("Register No.", "Sales Ticket No.", "Line No.");
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        if not SaleLinePOS.FindSet() then
            exit;
        repeat
            Entry := SaleLinePOS.Description;
            SaleLinePOSAddOn.SetRange("Register No.", SaleLinePOS."Register No.");
            SaleLinePOSAddOn.SetRange("Sales Ticket No.", SaleLinePOS."Sales Ticket No.");
            SaleLinePOSAddOn.SetRange("Sale Date", SaleLinePOS.Date);
            SaleLinePOSAddOn.SetRange("Sale Line No.", SaleLinePOS."Line No.");
            SaleLinePOSAddOn.SetFilter("Applies-to Line No.", '<>%1', 0);
            if SaleLinePOSAddOn.FindFirst() then
                if ParentSaleLinePOS.Get(SaleLinePOS."Register No.", SaleLinePOS."Sales Ticket No.", SaleLinePOS.Date, SaleLinePOS."Sale Type", SaleLinePOSAddOn."Applies-to Line No.") then
                    Entry := StrSubstNo(AttachedEntryTxt, Entry, ParentSaleLinePOS.Description)
                else
                    Entry := StrSubstNo(AttachedEntryTxt, Entry, MissingParentTxt);
            if SaleLinePOS."Line Type" = SaleLinePOS."Line Type"::Comment then
                Entry := StrSubstNo(CommentEntryTxt, Entry, SaleLinePOS."No.", SaleLinePOS.Indentation);
            AddToSequence(Sequence, Entry);
        until SaleLinePOS.Next() = 0;
    end;

    local procedure PadSnapshot(WaiterPadNo: Code[20]) Snapshot: Text
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        if WaiterPadLine.FindSet() then
            repeat
                Snapshot += StrSubstNo(
                    SnapshotEntryTxt, WaiterPadLine."Line No.", WaiterPadLine."Line Type", WaiterPadLine."No.", WaiterPadLine.Description,
                    WaiterPadLine."Attached to Line No.", WaiterPadLine.Indentation, WaiterPadLine.Quantity);
            until WaiterPadLine.Next() = 0;
    end;

    local procedure AddToSequence(var Sequence: Text; Entry: Text)
    begin
        if Sequence <> '' then
            Sequence += '; ';
        Sequence += Entry;
    end;

    local procedure CheckRow(RowId: Text; Expected: Text; Actual: Text; var Mismatches: Text)
    begin
        if Expected <> Actual then
            Mismatches += StrSubstNo(RowMismatchTxt, RowId, Expected, Actual);
    end;

    local procedure StartBurgerSaleWithKetchupOnFriesAfterBacon(var POSSession: Codeunit "NPR POS Session"; var SalePOS: Record "NPR POS Sale")
    var
        BaconSaleLinePOS: Record "NPR POS Sale Line";
        BurgerSaleLinePOS: Record "NPR POS Sale Line";
        FriesSaleLinePOS: Record "NPR POS Sale Line";
        KetchupSaleLinePOS: Record "NPR POS Sale Line";
    begin
        StartEmptySale(POSSession, SalePOS);
        AddRoleSaleLine(POSSession, 'BURGER', BurgerSaleLinePOS);
        AddRoleSaleLine(POSSession, 'FRIES', FriesSaleLinePOS);
        _LibraryPOSMock.AttachSaleLineAsItemAddOn(FriesSaleLinePOS, BurgerSaleLinePOS, _ItemAddOn."No.");
        AddRoleSaleLine(POSSession, 'BACON', BaconSaleLinePOS);
        _LibraryPOSMock.AttachSaleLineAsItemAddOn(BaconSaleLinePOS, BurgerSaleLinePOS, _ItemAddOn."No.");
        AddRoleSaleLine(POSSession, 'KETCHUP', KetchupSaleLinePOS);
        _LibraryPOSMock.AttachSaleLineAsItemAddOn(KetchupSaleLinePOS, FriesSaleLinePOS, _ItemAddOn."No.");
    end;

    local procedure AddCommentNumberedBefore(DishLine: Record "NPR NPRE Waiter Pad Line"; CommentText: Text; var CommentLine: Record "NPR NPRE Waiter Pad Line")
    begin
        CommentLine.Init();
        CommentLine."Waiter Pad No." := DishLine."Waiter Pad No.";
        CommentLine."Line No." := DishLine."Line No." - 1;
        CommentLine."Line Type" := CommentLine."Line Type"::Comment;
        CommentLine.Description := CopyStr(CommentText, 1, MaxStrLen(CommentLine.Description));
        CommentLine."Attached to Line No." := DishLine."Line No.";
        CommentLine.Indentation := 1;
        CommentLine.Insert(true);
    end;

    local procedure AppliesToSaleLineNo(SaleLinePOS: Record "NPR POS Sale Line"): Integer
    var
        SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn";
    begin
        SaleLinePOSAddOn.SetRange("Register No.", SaleLinePOS."Register No.");
        SaleLinePOSAddOn.SetRange("Sales Ticket No.", SaleLinePOS."Sales Ticket No.");
        SaleLinePOSAddOn.SetRange("Sale Line No.", SaleLinePOS."Line No.");
        _Assert.IsTrue(SaleLinePOSAddOn.FindFirst(), 'The recalled add-on line should carry an add-on link.');
        exit(SaleLinePOSAddOn."Applies-to Line No.");
    end;

    local procedure AddPadHeaderPOSInfo(WaiterPad: Record "NPR NPRE Waiter Pad"; POSInfoCode: Code[20]; POSInfoValue: Text)
    var
        POSInfoWaiterPadLink: Record "NPR POS Info NPRE Waiter Pad";
    begin
        POSInfoWaiterPadLink.Init();
        POSInfoWaiterPadLink."Waiter Pad No." := WaiterPad."No.";
        POSInfoWaiterPadLink."Waiter Pad Line No." := 0;
        POSInfoWaiterPadLink."POS Info Code" := POSInfoCode;
        POSInfoWaiterPadLink."POS Info" := CopyStr(POSInfoValue, 1, MaxStrLen(POSInfoWaiterPadLink."POS Info"));
        POSInfoWaiterPadLink.Insert();
    end;

    local procedure FilterSaleHeaderPOSInfo(SalePOS: Record "NPR POS Sale"; POSInfoCode: Code[20]; var POSInfoTransaction: Record "NPR POS Info Transaction")
    begin
        POSInfoTransaction.Reset();
        POSInfoTransaction.SetRange("Register No.", SalePOS."Register No.");
        POSInfoTransaction.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        POSInfoTransaction.SetRange("Sales Line No.", 0);
        POSInfoTransaction.SetRange("POS Info Code", POSInfoCode);
    end;

    local procedure SetPadLinePrice(var WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; Price: Decimal)
    begin
        WaiterPadLine."Unit Price" := Price;
        WaiterPadLine."Amount Excl. VAT" := Price;
        WaiterPadLine."Amount Incl. VAT" := Price;
        WaiterPadLine.Modify();
    end;

    #endregion
}
