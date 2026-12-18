codeunit 85326 "NPR NPRE W/Pad AddOn Tests"
{
    // [FEATURE] Restaurant waiter pad <-> POS roundtrip of item add-on lines

    Subtype = Test;

    var
        _RestaurantAPI: Codeunit "NPR NPRE Restaurant API";
        _POSStore: Record "NPR POS Store";
        _POSUnit: Record "NPR POS Unit";
        _Seating: Record "NPR NPRE Seating";
        _Initialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SkippedMainItemKeepsItsAddOnOffThePad()
    var
        MainItem: Record Item;
        AddOn: Record Item;
        Line: Record "NPR POS Sale Line";
        OtherItem: Record Item;
        OtherAddOn: Record Item;
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        Quantities: Dictionary of [Guid, Decimal];
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] An add-on requires its parent dish.
        // [GIVEN] The selection includes two add-ons but only one parent.
        Initialize(POSSession);
        CreateWaiterPad(Pad);
        AddMainItemWithAddOn(POSSession, MainItem, AddOn);
        AddMainItemWithAddOn(POSSession, OtherItem, OtherAddOn);
        GetPOSSaleLine(POSSession, OtherItem."No.", Line);
        Quantities.Add(Line.SystemId, Line.Quantity);
        GetPOSSaleLine(POSSession, OtherAddOn."No.", Line);
        Quantities.Add(Line.SystemId, Line.Quantity);
        GetPOSSaleLine(POSSession, AddOn."No.", Line);
        Quantities.Add(Line.SystemId, Line.Quantity);

        // [WHEN] The selection is saved.
        SaveSelection(POSSession, Pad, Quantities);

        // [THEN] Only the selected dish and its add-on reach the pad.
        PadLine.SetRange("Waiter Pad No.", Pad."No.");
        Assert.AreEqual(2, PadLine.Count(), 'Only the other main item and its add-on should be on the pad.');
        GetWaiterPadLine(Pad, OtherItem."No.", PadLine);
        GetWaiterPadLine(Pad, OtherAddOn."No.", PadLine);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RemovingOnlyAnAddOnInvalidatesThePreReceipt()
    var
        Line: Record "NPR POS Sale Line";
        MainItem: Record Item;
        AddOn: Record Item;
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        AddOnPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        Quantities: Dictionary of [Guid, Decimal];
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] Removing an add-on makes the printed pre-receipt stale.
        // [GIVEN] The pad contains a dish with an add-on and a printed pre-receipt.
        Initialize(POSSession);
        CreateWaiterPad(Pad);
        AddMainItemWithAddOn(POSSession, MainItem, AddOn);
        SaveSaleToWaiterPad(POSSession, Pad, false);
        GetWaiterPadLine(Pad, MainItem."No.", PadLine);
        GetWaiterPadLine(Pad, AddOn."No.", AddOnPadLine);

        Pad."Pre-receipt Printed" := true;
        Pad.Modify();
        GetPOSSaleLine(POSSession, MainItem."No.", Line);
        Quantities.Add(Line.SystemId, Line.Quantity);

        // [WHEN] The caller saves the dish alone.
        SaveSelection(POSSession, Pad, Quantities);

        // [THEN] The dish stays on the pad and the pre-receipt flag is cleared.
        Pad.Get(Pad."No.");
        Assert.IsFalse(Pad."Pre-receipt Printed", 'Removing an add-on must invalidate the pre-receipt.');
        Assert.IsFalse(AddOnPadLine.Get(AddOnPadLine."Waiter Pad No.", AddOnPadLine."Line No."), 'Explicit removal must delete the skipped unsent add-on.');
        Assert.IsTrue(PadLine.Get(PadLine."Waiter Pad No.", PadLine."Line No."), 'The transferred dish must remain on the pad.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SyncProjectsQuantityWithoutChangingSaleLine()
    var
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLine: Record "NPR POS Sale Line";
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        POSSession: Codeunit "NPR POS Session";
        Sale: Codeunit "NPR POS Sale";
        Quantities: Dictionary of [Guid, Decimal];
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        MasterData: Codeunit "NPR Library - POS Master Data";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] A partial selection scales amounts on the pad.
        // [GIVEN] Two of four units are selected.
        Initialize(POSSession);
        CreateWaiterPad(Pad);
        MasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        LibraryPOSMock.CreateItemLine(POSSession, Item."No.", 4);
        POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        SalePOS."NPRE Pre-Set Waiter Pad No." := Pad."No.";
        SalePOS.Modify();
        GetPOSSaleLine(POSSession, Item."No.", SaleLine);
        Quantities.Add(SaleLine.SystemId, 2);

        // [WHEN] The same quantities are saved twice.
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);

        // [THEN] One pad line has proportional amounts and the POS line keeps all four units.
        GetWaiterPadLine(Pad, Item."No.", PadLine);
        Assert.AreEqual(1, PadLine.Count(), 'Syncing twice must keep one pad line.');
        Assert.AreEqual(SaleLine.SystemId, PadLine."Sale Line Retail ID", 'The projected line must keep its POS identity.');
        Assert.AreEqual(2, PadLine.Quantity, 'The pad must use the projected quantity.');
        Assert.AreEqual(Round(SaleLine."Amount Including VAT" / 2), PadLine."Amount Incl. VAT", 'Only the selected units contribute to the total.');
        Assert.AreEqual(Round(SaleLine.Amount / 2), PadLine."Amount Excl. VAT", 'Net amount must follow the selection.');
        Assert.AreEqual(Round(SaleLine."Discount Amount" / 2), PadLine."Discount Amount", 'Discount must follow the selection.');
        SaleLine.GetBySystemId(SaleLine.SystemId);
        Assert.AreEqual(4, SaleLine.Quantity, 'Modifying the projection must preserve the POS quantity.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ClearingSaleCopiesOriginalLinesAndQuantities()
    var
        MainItem: Record Item;
        AddOn: Record Item;
        Pad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        SaleLine: Record "NPR POS Sale Line";
        POSSession: Codeunit "NPR POS Session";
        Assert: Codeunit Assert;
    begin
        // [SCENARIO] A standard save with cleanup transfers the whole basket.
        // [GIVEN] The sale contains a dish and its add-on.
        Initialize(POSSession);
        CreateWaiterPad(Pad);
        AddMainItemWithAddOn(POSSession, MainItem, AddOn);
        GetPOSSaleLine(POSSession, AddOn."No.", SaleLine);

        // [WHEN] The cashier saves the sale and clears the basket.
        Assert.IsTrue(SaveSaleToWaiterPad(POSSession, Pad, true), 'Clearing the sale must transfer the full basket.');

        // [THEN] The original quantities are on the pad and the transferred POS line is gone.
        Assert.IsFalse(SaleLine.GetBySystemId(SaleLine.SystemId), 'The transferred POS line must be cleared.');
        GetWaiterPadLine(Pad, MainItem."No.", PadLine);
        Assert.AreEqual(1, PadLine.Quantity, 'The original dish must be transferred.');
        GetWaiterPadLine(Pad, AddOn."No.", PadLine);
        Assert.AreEqual(1, PadLine.Quantity, 'The full add-on quantity must be transferred.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StandardClearSaleOnFinishTransfersMainItemAndAddOn()
    var
        POSSession: Codeunit "NPR POS Session";
        Pad: Record "NPR NPRE Waiter Pad";
        MainItem: Record Item;
        AddOn: Record Item;
    begin
        // [SCENARIO] Clear on Finish transfers a complete order.
        // [GIVEN] The sale has a main item with an add-on.
        CreateSaleForClearOnFinish(POSSession, Pad, MainItem, AddOn);

        // [WHEN] The cashier prints a pre-receipt with Clear on Finish.
        // [THEN] Both items move to the pad and leave the sale.
        CheckClearOnFinish(POSSession, Pad, MainItem, AddOn);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StandardTransferCopiesFullBasketAfterExplicitSelection()
    var
        POSSession: Codeunit "NPR POS Session";
        Pad: Record "NPR NPRE Waiter Pad";
        MainItem: Record Item;
        AddOn: Record Item;
        Line: Record "NPR POS Sale Line";
        Quantities: Dictionary of [Guid, Decimal];
    begin
        // [SCENARIO] An earlier selection does not limit a standard transfer.
        // [GIVEN] Only part of the basket has been saved through the selection API.
        CreateSaleForClearOnFinish(POSSession, Pad, MainItem, AddOn);
        GetPOSSaleLine(POSSession, MainItem."No.", Line);
        Quantities.Add(Line.SystemId, 1);
        SaveSelection(POSSession, Pad, Quantities);

        // [WHEN] The cashier prints a pre-receipt with Clear on Finish.
        // [THEN] Both items move to the pad and leave the sale.
        CheckClearOnFinish(POSSession, Pad, MainItem, AddOn);
    end;

    local procedure CreateSaleForClearOnFinish(var POSSession: Codeunit "NPR POS Session"; var Pad: Record "NPR NPRE Waiter Pad"; var MainItem: Record Item; var AddOn: Record Item)
    var
        Sale: Codeunit "NPR POS Sale";
        SalePOS: Record "NPR POS Sale";
    begin
        Initialize(POSSession);
        CreateWaiterPad(Pad);
        AddMainItemWithAddOn(POSSession, MainItem, AddOn);
        POSSession.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        SalePOS."NPRE Pre-Set Waiter Pad No." := Pad."No.";
        Sale.Refresh(SalePOS);
        Sale.Modify(true, false);
    end;

    local procedure CheckClearOnFinish(POSSession: Codeunit "NPR POS Session"; Pad: Record "NPR NPRE Waiter Pad"; MainItem: Record Item; AddOn: Record Item)
    var
        Restaurant: Codeunit "NPR Library - Restaurant";
        Assert: Codeunit Assert;
        MainSaleLine: Record "NPR POS Sale Line";
        AddOnSaleLine: Record "NPR POS Sale Line";
        MainPadLine: Record "NPR NPRE Waiter Pad Line";
        AddOnPadLine: Record "NPR NPRE Waiter Pad Line";
        Action: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
    begin
        GetPOSSaleLine(POSSession, MainItem."No.", MainSaleLine);
        GetPOSSaleLine(POSSession, AddOn."No.", AddOnSaleLine);
        Restaurant.RunWaiterPadAction(POSSession, Action::"Print Pre-Receipt", true);

        Assert.IsFalse(MainSaleLine.GetBySystemId(MainSaleLine.SystemId), 'Clear on finish must remove the POS dish.');
        Assert.IsFalse(AddOnSaleLine.GetBySystemId(AddOnSaleLine.SystemId), 'Clear on finish must remove the POS add-on.');
        GetWaiterPadLine(Pad, MainItem."No.", MainPadLine);
        GetWaiterPadLine(Pad, AddOn."No.", AddOnPadLine);
        Assert.AreEqual(1, MainPadLine.Quantity, 'The pad must contain the full dish quantity.');
        Assert.AreEqual(1, AddOnPadLine.Quantity, 'The pad must contain the full add-on quantity.');
        Assert.AreEqual(MainPadLine."Line No.", AddOnPadLine."Attached to Line No.", 'The add-on must stay attached to its dish.');
    end;

    local procedure SaveSelection(Session: Codeunit "NPR POS Session"; var Pad: Record "NPR NPRE Waiter Pad"; Quantities: Dictionary of [Guid, Decimal])
    var
        Sale: Codeunit "NPR POS Sale";
        SalePOS: Record "NPR POS Sale";
    begin
        Session.GetSale(Sale);
        Sale.GetCurrentSale(SalePOS);
        SalePOS."NPRE Pre-Set Waiter Pad No." := Pad."No.";
        SalePOS.Modify();
        _RestaurantAPI.SaveSelectedSaleLines(Pad, SalePOS, Quantities);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaveToWaiterPad_AddOnAddedToFirstMainItem_KeepsItUnderThatMainItem()
    var
        AddOn1WPLine: Record "NPR NPRE Waiter Pad Line";
        AddOnItem1: Record Item;
        AddOnItem2: Record Item;
        LateAddOnItem: Record Item;
        LateAddOnWPLine: Record "NPR NPRE Waiter Pad Line";
        Main1WPLine: Record "NPR NPRE Waiter Pad Line";
        Main2WPLine: Record "NPR NPRE Waiter Pad Line";
        MainItem1: Record Item;
        MainItem2: Record Item;
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Assert: Codeunit Assert;
        POSSession: Codeunit "NPR POS Session";
        LateAddOnNo: Code[20];
        Main1LineNo: Integer;
    begin
        // [SCENARIO] An add-on added on POS to the first of two main items must be stored in the waiter pad between
        // that main item's existing add-ons and the second main item, not appended after the second main item.

        // [GIVEN] A restaurant POS sale with two main items, each carrying one add-on line
        Initialize(POSSession);
        CreateWaiterPad(WaiterPad);
        Main1LineNo := AddMainItemWithAddOn(POSSession, MainItem1, AddOnItem1);
        AddMainItemWithAddOn(POSSession, MainItem2, AddOnItem2);

        // [GIVEN] The sale has already been saved to the waiter pad once
        SaveSaleToWaiterPad(POSSession, WaiterPad, false);

        // [WHEN] Another add-on is added to the first main item and the sale is saved again
        LateAddOnNo := CreateAddOnWithOneItem(LateAddOnItem);
        RunItemAddOns(Main1LineNo, LateAddOnNo);
        VerifyPOSAddOnPrecedesLine(POSSession, LateAddOnItem."No.", MainItem2."No.");
        SaveSaleToWaiterPad(POSSession, WaiterPad, false);

        // [THEN] The new waiter pad line is positioned after its sibling add-on and before the second main item
        GetWaiterPadLine(WaiterPad, MainItem1."No.", Main1WPLine);
        GetWaiterPadLine(WaiterPad, AddOnItem1."No.", AddOn1WPLine);
        GetWaiterPadLine(WaiterPad, MainItem2."No.", Main2WPLine);
        GetWaiterPadLine(WaiterPad, LateAddOnItem."No.", LateAddOnWPLine);

        Assert.IsTrue(
            LateAddOnWPLine."Line No." > AddOn1WPLine."Line No.",
            'The new add-on must be positioned after the existing add-on of the same main item.');
        Assert.IsTrue(
            LateAddOnWPLine."Line No." < Main2WPLine."Line No.",
            'The new add-on must be positioned before the second main item, so that it is grouped under the first one.');

        // [THEN] It remains linked and indented under the first main item
        Assert.AreEqual(
            Main1WPLine."Line No.", LateAddOnWPLine."Attached to Line No.",
            'The new add-on must stay attached to the first main item.');
        Assert.AreEqual(
            Main1WPLine.Indentation + 1, LateAddOnWPLine.Indentation,
            'The new add-on must be indented one level below its main item.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RecallWaiterPad_TwoMainItemsWithAddOns_RebuildsPOSHierarchy()
    var
        AddOnItem1: Record Item;
        AddOnItem2: Record Item;
        LateAddOnItem: Record Item;
        MainItem1: Record Item;
        MainItem2: Record Item;
        WaiterPad: Record "NPR NPRE Waiter Pad";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        LateAddOnNo: Code[20];
        ExpectedItemNo: array[5] of Code[20];
        ExpectedIndentation: array[5] of Integer;
        Main1LineNo: Integer;
    begin
        // [SCENARIO] Recalling a waiter pad rebuilds the POS sale with every add-on directly below its own main
        // item and indented one level, also for add-ons that were added after the first save.

        // [GIVEN] A waiter pad holding two main items with add-ons, one of them added after the first save
        Initialize(POSSession);
        CreateWaiterPad(WaiterPad);
        Main1LineNo := AddMainItemWithAddOn(POSSession, MainItem1, AddOnItem1);
        AddMainItemWithAddOn(POSSession, MainItem2, AddOnItem2);
        SaveSaleToWaiterPad(POSSession, WaiterPad, false);
        LateAddOnNo := CreateAddOnWithOneItem(LateAddOnItem);
        RunItemAddOns(Main1LineNo, LateAddOnNo);

        // [GIVEN] The sale has been saved to the waiter pad and cleared from the POS
        SaveSaleToWaiterPad(POSSession, WaiterPad, true);

        // [WHEN] The waiter pad is recalled to the POS
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The POS sale lines are in hierarchy order, with the add-ons indented below their main items
        ExpectedItemNo[1] := MainItem1."No.";
        ExpectedIndentation[1] := 0;
        ExpectedItemNo[2] := AddOnItem1."No.";
        ExpectedIndentation[2] := 1;
        ExpectedItemNo[3] := LateAddOnItem."No.";
        ExpectedIndentation[3] := 1;
        ExpectedItemNo[4] := MainItem2."No.";
        ExpectedIndentation[4] := 0;
        ExpectedItemNo[5] := AddOnItem2."No.";
        ExpectedIndentation[5] := 1;
        VerifyPOSSaleLineSequence(POSSession, ExpectedItemNo, ExpectedIndentation);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaveToWaiterPad_TwoAddOnsAddedToFirstMainItem_KeepsBothUnderThatMainItem()
    var
        AddOn1WPLine: Record "NPR NPRE Waiter Pad Line";
        AddOnItem1: Record Item;
        AddOnItem2: Record Item;
        LateAddOnItemA: Record Item;
        LateAddOnItemB: Record Item;
        LateAddOnWPLineA: Record "NPR NPRE Waiter Pad Line";
        LateAddOnWPLineB: Record "NPR NPRE Waiter Pad Line";
        Main2WPLine: Record "NPR NPRE Waiter Pad Line";
        MainItem1: Record Item;
        MainItem2: Record Item;
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Assert: Codeunit Assert;
        POSSession: Codeunit "NPR POS Session";
        Main1LineNo: Integer;
    begin
        // [SCENARIO] Several add-ons added to the same main item in one go must all end up between that main
        // item and the next one, in the order in which the POS holds them.

        // [GIVEN] A waiter pad already holding two main items with one add-on each
        Initialize(POSSession);
        CreateWaiterPad(WaiterPad);
        Main1LineNo := AddMainItemWithAddOn(POSSession, MainItem1, AddOnItem1);
        AddMainItemWithAddOn(POSSession, MainItem2, AddOnItem2);
        SaveSaleToWaiterPad(POSSession, WaiterPad, false);

        // [WHEN] Two more add-ons are added to the first main item and the sale is saved again
        RunItemAddOns(Main1LineNo, CreateAddOnWithOneItem(LateAddOnItemA));
        RunItemAddOns(Main1LineNo, CreateAddOnWithOneItem(LateAddOnItemB));
        SaveSaleToWaiterPad(POSSession, WaiterPad, false);

        // [THEN] Both are positioned after the original add-on and before the second main item, in POS order
        GetWaiterPadLine(WaiterPad, AddOnItem1."No.", AddOn1WPLine);
        GetWaiterPadLine(WaiterPad, MainItem2."No.", Main2WPLine);
        GetWaiterPadLine(WaiterPad, LateAddOnItemA."No.", LateAddOnWPLineA);
        GetWaiterPadLine(WaiterPad, LateAddOnItemB."No.", LateAddOnWPLineB);

        Assert.IsTrue(
            LateAddOnWPLineA."Line No." > AddOn1WPLine."Line No.",
            'The first new add-on must be positioned after the original add-on of the same main item.');
        Assert.IsTrue(
            LateAddOnWPLineB."Line No." > LateAddOnWPLineA."Line No.",
            'The second new add-on must be positioned after the first new add-on.');
        Assert.IsTrue(
            LateAddOnWPLineB."Line No." < Main2WPLine."Line No.",
            'Both new add-ons must be positioned before the second main item.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RecallWaiterPad_SelectOptionOnSharedItem_KeepsTheChosenOption()
    var
        MainItem: Record Item;
        OptionItem: Record Item;
        OptionSaleLinePOS: Record "NPR POS Sale Line";
        OptionWPLine: Record "NPR NPRE Waiter Pad Line";
        SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        ItemReference: Record "Item Reference";
        Assert: Codeunit Assert;
        FrontEnd: Codeunit "NPR POS Front End Management";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSActionInsertItem: Codeunit "NPR POS Action: Insert Item B";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        ItemAddOnMgt: Codeunit "NPR NpIa Item AddOn Mgt.";
        AddOnNo: Code[20];
        MainLineNo: Integer;
    begin
        // [SCENARIO] Saving a sale to the waiter pad and recalling it keeps the chosen Select option,
        // also when two options share one item and variant.

        // [GIVEN] A main item with a Select add-on whose options 10000 and 20000 share one item, and option 20000 chosen
        Initialize(POSSession);
        CreateWaiterPad(WaiterPad);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(MainItem, _POSUnit, _POSStore);
        POSActionInsertItem.AddItemLine(MainItem, ItemReference, 0, 1, 0, '', '', '', POSSession, FrontEnd, '');
        MainLineNo := POSActionInsertItem.GetLineNo();
        AddOnNo := CreateSelectAddOnOnSharedItem(OptionItem);
        RunItemAddOnsWithOption(MainLineNo, AddOnNo, OptionItem, 20000);

        // [WHEN] The sale is saved to the waiter pad
        SaveSaleToWaiterPad(POSSession, WaiterPad, true);

        // [THEN] The waiter pad line stores the chosen option
        GetWaiterPadLine(WaiterPad, OptionItem."No.", OptionWPLine);
        Assert.AreEqual(20000, OptionWPLine."Selected Option Line No.", 'The waiter pad line must store the chosen option.');

        // [WHEN] The waiter pad is recalled to the POS
        WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);

        // [THEN] The recalled add-on line still carries the chosen option
        GetPOSSaleLine(POSSession, OptionItem."No.", OptionSaleLinePOS);
        ItemAddOnMgt.FilterSaleLinePOS2ItemAddOnPOSLine(OptionSaleLinePOS, SaleLinePOSAddOn);
        Assert.IsTrue(SaleLinePOSAddOn.FindFirst(), 'The recalled option line must be linked to its add-on.');
        Assert.AreEqual(20000, SaleLinePOSAddOn."Selected Option Line No.", 'The recalled add-on line must keep the chosen option.');
    end;

    local procedure CreateSelectAddOnOnSharedItem(var OptionItem: Record Item): Code[20]
    var
        ItemAddOn: Record "NPR NpIa Item AddOn";
        ItemAddOnLine: Record "NPR NpIa Item AddOn Line";
        ItemAddOnLineOpt: Record "NPR NpIa ItemAddOn Line Opt.";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        OptionLineNo: Integer;
    begin
        LibraryRestaurant.CreateItemAddon(ItemAddOn);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(OptionItem, _POSUnit, _POSStore);

        ItemAddOnLine.Init();
        ItemAddOnLine."AddOn No." := ItemAddOn."No.";
        ItemAddOnLine."Line No." := 10000;
        ItemAddOnLine.Type := ItemAddOnLine.Type::Select;
        ItemAddOnLine.Insert(true);

        for OptionLineNo := 1 to 2 do begin
            ItemAddOnLineOpt.Init();
            ItemAddOnLineOpt."AddOn No." := ItemAddOn."No.";
            ItemAddOnLineOpt."AddOn Line No." := ItemAddOnLine."Line No.";
            ItemAddOnLineOpt."Line No." := OptionLineNo * 10000;
            ItemAddOnLineOpt."Item No." := OptionItem."No.";
            ItemAddOnLineOpt.Quantity := 1;
            ItemAddOnLineOpt.Insert(true);
        end;

        exit(ItemAddOn."No.");
    end;

    local procedure RunItemAddOnsWithOption(BaseLineNo: Integer; AddOnNo: Code[20]; OptionItem: Record Item; OptionLineNo: Integer)
    var
        POSActionRunItemAddOnB: Codeunit "NPR POS Action: RunItemAddOn B";
        OptionValue: JsonObject;
        UserSelection: JsonObject;
        OptionValueText: Text;
    begin
        // Same shape as the cashier dialog's radio value
        OptionValue.Add('item', OptionItem."No.");
        OptionValue.Add('variant', '');
        OptionValue.Add('optionLineNo', OptionLineNo);
        OptionValue.WriteTo(OptionValueText);
        UserSelection.Add('10000', OptionValueText);
        POSActionRunItemAddOnB.RunItemAddOns(BaseLineNo, AddOnNo, false, true, true, UserSelection.AsToken());
    end;

    local procedure Initialize(var POSSession: Codeunit "NPR POS Session")
    var
        POSRestProfile: Record "NPR POS NPRE Rest. Profile";
        Restaurant: Record "NPR NPRE Restaurant";
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        SeatingLocation: Record "NPR NPRE Seating Location";
        ServFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        POSSale: Codeunit "NPR POS Sale";
    begin
        LibraryPOSMock.InitializeData(_Initialized, _POSUnit, _POSStore);

        LibraryRestaurant.CreateRestaurantSetup(RestaurantSetup);
        LibraryRestaurant.CreateMealFlowStatuses();
        LibraryRestaurant.CreateServiceFlowProfile(ServFlowProfile);
        LibraryRestaurant.CreateRestaurant(Restaurant, ServFlowProfile.Code);
        LibraryRestaurant.CreatePOSRestaurantProfile(POSRestProfile, Restaurant.Code);
        LibraryRestaurant.CreateSeatingLocation(SeatingLocation, Restaurant.Code);
        // Kitchen orders are irrelevant here and would drag the print/KDS machinery into the test
        SeatingLocation."Auto Send Kitchen Order" := SeatingLocation."Auto Send Kitchen Order"::No;
        SeatingLocation.Modify();
        LibraryRestaurant.CreateSeating(_Seating, SeatingLocation.Code);

        _POSUnit."POS Restaurant Profile" := POSRestProfile.Code;
        _POSUnit.Modify();

        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, _POSUnit, POSSale);
    end;

    local procedure CreateWaiterPad(var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        LibraryRestaurant: Codeunit "NPR Library - Restaurant";
    begin
        LibraryRestaurant.CreateWaiterPadForSeating(_Seating.Code, WaiterPad);
    end;

    local procedure AddMainItemWithAddOn(POSSession: Codeunit "NPR POS Session"; var MainItem: Record Item; var AddOnItem: Record Item) MainLineNo: Integer
    var
        ItemReference: Record "Item Reference";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSActionInsertItem: Codeunit "NPR POS Action: Insert Item B";
        FrontEnd: Codeunit "NPR POS Front End Management";
        AddOnNo: Code[20];
    begin
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(MainItem, _POSUnit, _POSStore);
        POSActionInsertItem.AddItemLine(MainItem, ItemReference, 0, 1, 0, '', '', '', POSSession, FrontEnd, '');
        MainLineNo := POSActionInsertItem.GetLineNo();

        AddOnNo := CreateAddOnWithOneItem(AddOnItem);
        RunItemAddOns(MainLineNo, AddOnNo);
    end;

    local procedure CreateAddOnWithOneItem(var AddOnItem: Record Item) AddOnNo: Code[20]
    var
        ItemAddOn: Record "NPR NpIa Item AddOn";
        ItemAddOnLine: Record "NPR NpIa Item AddOn Line";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryRestaurant: Codeunit "NPR Library - Restaurant";
    begin
        LibraryRestaurant.CreateItemAddon(ItemAddOn);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(AddOnItem, _POSUnit, _POSStore);

        // Mandatory + fixed quantity, so that the add-on line is inserted without any front-end interaction
        ItemAddOnLine.Init();
        ItemAddOnLine."AddOn No." := ItemAddOn."No.";
        ItemAddOnLine."Line No." := 10000;
        ItemAddOnLine.Type := ItemAddOnLine.Type::Quantity;
        ItemAddOnLine."Item No." := AddOnItem."No.";
        ItemAddOnLine.Description := AddOnItem.Description;
        ItemAddOnLine.Quantity := 1;
        ItemAddOnLine."Fixed Quantity" := true;
        ItemAddOnLine.Mandatory := true;
        ItemAddOnLine.Insert(true);

        exit(ItemAddOn."No.");
    end;

    local procedure RunItemAddOns(BaseLineNo: Integer; AddOnNo: Code[20])
    var
        POSActionRunItemAddOnB: Codeunit "NPR POS Action: RunItemAddOn B";
        UserSelectionJToken: JsonToken;
    begin
        POSActionRunItemAddOnB.RunItemAddOns(BaseLineNo, AddOnNo, false, true, false, UserSelectionJToken);
    end;

    local procedure SaveSaleToWaiterPad(POSSession: Codeunit "NPR POS Session"; var WaiterPad: Record "NPR NPRE Waiter Pad"; CleanupSale: Boolean) CleanupSuccessful: Boolean
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        CleanupSuccessful := WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, CleanupSale);
        Commit();
    end;

    local procedure GetWaiterPadLine(WaiterPad: Record "NPR NPRE Waiter Pad"; ItemNo: Code[20]; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    var
        Assert: Codeunit Assert;
    begin
        WaiterPadLine.Reset();
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        WaiterPadLine.SetRange("No.", ItemNo);
        Assert.IsTrue(WaiterPadLine.FindFirst(), StrSubstNo('No waiter pad line found for item %1.', ItemNo));
    end;

    local procedure VerifyPOSAddOnPrecedesLine(POSSession: Codeunit "NPR POS Session"; AddOnItemNo: Code[20]; NextMainItemNo: Code[20])
    var
        AddOnSaleLinePOS: Record "NPR POS Sale Line";
        MainSaleLinePOS: Record "NPR POS Sale Line";
        Assert: Codeunit Assert;
    begin
        // Guards the test's own premise: the POS puts a new add-on right below its main item, before the next one
        GetPOSSaleLine(POSSession, AddOnItemNo, AddOnSaleLinePOS);
        GetPOSSaleLine(POSSession, NextMainItemNo, MainSaleLinePOS);
        Assert.IsTrue(
            AddOnSaleLinePOS."Line No." < MainSaleLinePOS."Line No.",
            'Test prerequisite: on the POS the new add-on must be positioned before the second main item.');
    end;

    local procedure GetPOSSaleLine(POSSession: Codeunit "NPR POS Session"; ItemNo: Code[20]; var SaleLinePOS: Record "NPR POS Sale Line")
    var
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit Assert;
        POSSale: Codeunit "NPR POS Sale";
    begin
        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("No.", ItemNo);
        Assert.IsTrue(SaleLinePOS.FindFirst(), StrSubstNo('No POS sale line found for item %1.', ItemNo));
    end;

    local procedure VerifyPOSSaleLineSequence(POSSession: Codeunit "NPR POS Session"; ExpectedItemNo: array[5] of Code[20]; ExpectedIndentation: array[5] of Integer)
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        SalePOS: Record "NPR POS Sale";
        Assert: Codeunit Assert;
        POSSale: Codeunit "NPR POS Sale";
        Position: Integer;
    begin
        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        SaleLinePOS.Reset();
        SaleLinePOS.SetCurrentKey("Register No.", "Sales Ticket No.", "Line No.");
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        Assert.AreEqual(ArrayLen(ExpectedItemNo), SaleLinePOS.Count(), 'Unexpected number of POS sale lines after recall.');

        SaleLinePOS.FindSet();
        repeat
            Position += 1;
            Assert.AreEqual(
                ExpectedItemNo[Position], SaleLinePOS."No.",
                StrSubstNo('Unexpected item on POS sale line no. %1 after recall.', Position));
            Assert.AreEqual(
                ExpectedIndentation[Position], SaleLinePOS.Indentation,
                StrSubstNo('Unexpected indentation on POS sale line no. %1 after recall.', Position));
        until SaleLinePOS.Next() = 0;
    end;
}
