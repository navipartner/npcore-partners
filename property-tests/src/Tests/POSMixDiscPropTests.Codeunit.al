codeunit 87101 "NPR Prop Mix Discount"
{
    // Property Suite 2: Mix Discount Percentage Bounds Invariant
    //
    // Invariant:
    //   In an active POS sale, every Item sale line's "Discount %" must ALWAYS satisfy
    //   0 <= "Discount %" <= 100, regardless of Mix Discount setup (all 5 Mixed Discount
    //   Types, single or overlapping offers, Lot true/false, Excl/Incl VAT, multi-item
    //   baskets) and regardless of which POS actions are clicked in combination.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    [HandlerFunctions('ConfirmYesHandler')]
    procedure MixDiscount_AllTypesAndRandomActions_DiscountPctAlwaysInRange()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        Item: Record Item;
        Customer: Record Customer;
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
        ItemNos: List of [Code[20]];
        CustomerNos: List of [Code[20]];
        AltUOMByItem: Dictionary of [Code[20], Code[10]];
        TrialNo: Integer;
        ItemIdx: Integer;
        OfferIdx: Integer;
        OfferCount: Integer;
        ActionIdx: Integer;
        MixDiscountHits: Integer;
        AltUOM: Code[10];
    begin
        // [PROPERTY] Fuzz 25 randomized Mix Discount configurations x 12 random POS actions each (300 transitions).
        // Asserts 0 <= "Discount %" <= 100 on every active sale line after EVERY action.
        _Rand.InitFromRunnerSeed();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);
        _Harness.EnableOnlyDiscountTable(Database::"NPR Mixed Discount");

        for TrialNo := 1 to 25 do begin
            _Harness.CleanAllDiscountSetups();
            Clear(ItemNos);
            Clear(CustomerNos);
            Clear(AltUOMByItem);

            _Rand.ResetTrace(TrialNo, 'MixDiscount_AllTypesAndRandomActions');
            _Harness.SetViewShowPricesInclVAT(POSUnit, _Rand.NextBool());

            for ItemIdx := 1 to _Rand.PickInt(2, 4) do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile,
                    _Rand.NextUnitPrice(true), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, _Rand.ChancePct(15));
                ItemNos.Add(Item."No.");
                if _Rand.ChancePct(30) then begin
                    AltUOM := _Harness.AddAlternateUOM(Item, _Rand.PickInt(2, 5));
                    AltUOMByItem.Add(Item."No.", AltUOM);
                end;
                _Rand.LogStep(StrSubstNo('Item %1 (price=%2, inclVAT=%3, blockCustom=%4)', Item."No.", Item."Unit Price", Item."Price Includes VAT", Item."NPR Custom Discount Blocked"));
            end;

            for ItemIdx := 1 to 2 do begin
                _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, '');
                CustomerNos.Add(Customer."No.");
            end;

            if TrialNo = 1 then
                OfferCount := 2
            else
                OfferCount := _Rand.PickInt(1, 3);
            for OfferIdx := 1 to OfferCount do
                CreateRandomMixDiscount(ItemNos, AltUOMByItem, TrialNo = 1);

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            for ActionIdx := 1 to 12 do begin
                _Harness.ExecuteRandomPOSAction(_POSSession, _Rand, ItemNos, AltUOMByItem, CustomerNos);
                _Harness.AssertAllSaleLineDiscountsInRange(_POSSession, _Rand);
                MixDiscountHits += _Harness.CountActiveSaleLinesWithDiscountType(_POSSession, SaleLinePOS."Discount Type"::Mix);
            end;

            Commit();
        end;

        _Assert.IsTrue(MixDiscountHits > 0, 'Expected at least one sale line to receive a Mix discount across the trials.');
    end;

    [Test]
    [HandlerFunctions('ConfirmYesHandler')]
    procedure MixDiscount_OverlappingMultiItemLots_DiscountPctAlwaysInRange()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        Item: Record Item;
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
        ItemNos: List of [Code[20]];
        EmptyCustomers: List of [Code[20]];
        EmptyUOMs: Dictionary of [Code[20], Code[10]];
        TrialNo: Integer;
        ItemIdx: Integer;
        ActionIdx: Integer;
        MixDiscountHits: Integer;
    begin
        // [PROPERTY] Focused stress test on overlapping Lot and Multiple Discount Level mix offers
        // across multi-item baskets with differing VAT rates and price-incl-VAT settings.
        _Rand.InitFromRunnerSeed();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);
        _Harness.EnableOnlyDiscountTable(Database::"NPR Mixed Discount");

        for TrialNo := 1 to 15 do begin
            _Harness.CleanAllDiscountSetups();
            Clear(ItemNos);
            _Rand.ResetTrace(TrialNo, 'MixDiscount_OverlappingMultiItemLots');

            for ItemIdx := 1 to 3 do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile,
                    _Rand.NextUnitPrice(false), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, false);
                ItemNos.Add(Item."No.");
            end;

            // Create both a Lot offer and a Multiple Discount Levels offer over the exact same items.
            CreateLotMixDiscount(ItemNos);
            CreateMultiLevelMixDiscount(ItemNos);

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            for ActionIdx := 1 to 10 do begin
                _Harness.ExecuteRandomPOSAction(_POSSession, _Rand, ItemNos, EmptyUOMs, EmptyCustomers);
                _Harness.AssertAllSaleLineDiscountsInRange(_POSSession, _Rand);
                MixDiscountHits += _Harness.CountActiveSaleLinesWithDiscountType(_POSSession, SaleLinePOS."Discount Type"::Mix);
            end;

            Commit();
        end;

        _Assert.IsTrue(MixDiscountHits > 0, 'Expected at least one sale line to receive a Mix discount in overlapping Lot/Multi-Level trials.');
    end;

    local procedure CreateRandomMixDiscount(ItemNos: List of [Code[20]]; AltUOMByItem: Dictionary of [Code[20], Code[10]]; IncludeAllItems: Boolean)
    var
        MixedDiscount: Record "NPR Mixed Discount";
        MixedDiscountLine: Record "NPR Mixed Discount Line";
        MixedDiscountLevel: Record "NPR Mixed Discount Level";
        Item: Record Item;
        DiscTypeIdx: Integer;
        LineIdx: Integer;
        LineCount: Integer;
        ItemNo: Code[20];
        MinQty: Decimal;
        RefPrice: Decimal;
    begin
        // Follow NPR Mixed Discount Card (6014450) lifecycle: +New (auto No. Series, Pending)
        // -> validated page-visible fields -> validated lines/levels -> Active.
        MixedDiscount.Init();
        MixedDiscount.Insert(true);
        MixedDiscount.Validate("Starting date", Today() - 7);
        MixedDiscount.Validate("Ending date", Today() + 7);
        MixedDiscount.Validate("Block Custom Discount", _Rand.ChancePct(25));

        MinQty := _Rand.PickInt(1, 4);
        Item.Get(ItemNos.Get(1));
        RefPrice := Item."Unit Price" * MinQty;
        if RefPrice < 1 then
            RefPrice := 10;

        DiscTypeIdx := _Rand.PickInt(0, 4);
        case DiscTypeIdx of
            0:
                begin
                    MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Total Amount per Min. Qty.");
                    MixedDiscount.Validate(Lot, _Rand.ChancePct(35));
                    MixedDiscount.Validate("Total Amount", _Rand.NextFuzzyAmount(RefPrice));
                    MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
                end;
            1:
                begin
                    MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Total Discount %");
                    MixedDiscount.Validate(Lot, _Rand.ChancePct(35));
                    MixedDiscount.Validate("Total Discount %", _Rand.NextDiscountPct());
                end;
            2:
                begin
                    MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Total Discount Amt. per Min. Qty.");
                    MixedDiscount.Validate(Lot, _Rand.ChancePct(35));
                    MixedDiscount.Validate("Total Discount Amount", _Rand.NextFuzzyAmount(RefPrice));
                    MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
                end;
            3:
                begin
                    MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Priority Discount per Min. Qty");
                    MixedDiscount.Validate(Lot, false);
                    MixedDiscount.Validate("Item Discount Qty.", _Rand.PickInt(1, 2));
                    MixedDiscount.Validate("Item Discount %", _Rand.NextDiscountPct());
                end;
            else begin
                MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Multiple Discount Levels");
                MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
            end;
        end;

        // Min. Quantity and Max. Quantity are only visible/editable on the Mix Discount Card when Lot = false.
        if not MixedDiscount.Lot then begin
            MixedDiscount.Validate("Min. Quantity", MinQty);
            if _Rand.ChancePct(35) then
                MixedDiscount.Validate("Max. Quantity", MinQty + _Rand.PickInt(1, 6));
        end;
        MixedDiscount.Modify(true);

        if MixedDiscount."Discount Type" = MixedDiscount."Discount Type"::"Multiple Discount Levels" then begin
            MixedDiscountLevel.Init();
            MixedDiscountLevel.Validate("Mixed Discount Code", MixedDiscount.Code);
            MixedDiscountLevel.Validate(Quantity, 2);
            MixedDiscountLevel.Validate("Multiple Of", _Rand.ChancePct(40));
            if _Rand.NextBool() then
                MixedDiscountLevel.Validate("Discount Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * 2))
            else
                MixedDiscountLevel.Validate("Discount %", _Rand.NextDiscountPct());
            MixedDiscountLevel.Insert(true);

            MixedDiscountLevel.Init();
            MixedDiscountLevel.Validate("Mixed Discount Code", MixedDiscount.Code);
            MixedDiscountLevel.Validate(Quantity, 4);
            MixedDiscountLevel.Validate("Multiple Of", _Rand.ChancePct(40));
            if _Rand.NextBool() then
                MixedDiscountLevel.Validate("Discount Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * 4))
            else
                MixedDiscountLevel.Validate("Discount %", _Rand.NextDiscountPct());
            MixedDiscountLevel.Insert(true);
        end;

        if IncludeAllItems then
            LineCount := ItemNos.Count()
        else
            LineCount := _Rand.PickInt(1, ItemNos.Count());
        for LineIdx := 1 to LineCount do begin
            ItemNo := ItemNos.Get(LineIdx);
            MixedDiscountLine.Init();
            MixedDiscountLine.Validate(Code, MixedDiscount.Code);
            MixedDiscountLine.Validate("Disc. Grouping Type", "NPR Disc. Grouping Type"::Item);
            MixedDiscountLine.Validate("No.", ItemNo);
            if MixedDiscount.Lot then
                MixedDiscountLine.Validate(Quantity, _Rand.PickInt(1, 3));
            if AltUOMByItem.ContainsKey(ItemNo) and _Rand.ChancePct(25) then
                MixedDiscountLine.Validate("Unit of Measure Code", AltUOMByItem.Get(ItemNo));
            if MixedDiscountLine.Insert(true) then;
        end;

        MixedDiscount.Validate(Status, MixedDiscount.Status::Active);
        MixedDiscount.Modify(true);

        _Rand.LogStep(
            StrSubstNo(
                'MixDiscount %1 (type=%2, minQty=%3, lot=%4, exclVAT=%5, pct=%6, totAmt=%7, discAmt=%8, itemDiscPct=%9)',
                MixedDiscount.Code, MixedDiscount."Discount Type", MixedDiscount."Min. Quantity",
                MixedDiscount.Lot, MixedDiscount."Total Amount Excl. VAT", MixedDiscount."Total Discount %",
                MixedDiscount."Total Amount", MixedDiscount."Total Discount Amount", MixedDiscount."Item Discount %"));
    end;

    local procedure CreateLotMixDiscount(ItemNos: List of [Code[20]])
    var
        MixedDiscount: Record "NPR Mixed Discount";
        MixedDiscountLine: Record "NPR Mixed Discount Line";
        Item: Record Item;
        Idx: Integer;
    begin
        Item.Get(ItemNos.Get(1));
        MixedDiscount.Init();
        MixedDiscount.Insert(true);
        MixedDiscount.Validate("Starting date", Today() - 7);
        MixedDiscount.Validate("Ending date", Today() + 7);
        MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Total Amount per Min. Qty.");
        MixedDiscount.Validate("Total Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * 2));
        MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
        MixedDiscount.Validate(Lot, true);
        MixedDiscount.Modify(true);

        for Idx := 1 to ItemNos.Count() do begin
            MixedDiscountLine.Init();
            MixedDiscountLine.Validate(Code, MixedDiscount.Code);
            MixedDiscountLine.Validate("Disc. Grouping Type", "NPR Disc. Grouping Type"::Item);
            MixedDiscountLine.Validate("No.", ItemNos.Get(Idx));
            MixedDiscountLine.Validate(Quantity, _Rand.PickInt(1, 2));
            MixedDiscountLine.Insert(true);
        end;

        MixedDiscount.Validate(Status, MixedDiscount.Status::Active);
        MixedDiscount.Modify(true);

        _Rand.LogStep(StrSubstNo('LotMix %1 (totalAmt=%2, exclVAT=%3)', MixedDiscount.Code, MixedDiscount."Total Amount", MixedDiscount."Total Amount Excl. VAT"));
    end;

    local procedure CreateMultiLevelMixDiscount(ItemNos: List of [Code[20]])
    var
        MixedDiscount: Record "NPR Mixed Discount";
        MixedDiscountLine: Record "NPR Mixed Discount Line";
        MixedDiscountLevel: Record "NPR Mixed Discount Level";
        Item: Record Item;
        Idx: Integer;
    begin
        Item.Get(ItemNos.Get(1));
        MixedDiscount.Init();
        MixedDiscount.Insert(true);
        MixedDiscount.Validate("Starting date", Today() - 7);
        MixedDiscount.Validate("Ending date", Today() + 7);
        MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Multiple Discount Levels");
        MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
        MixedDiscount.Validate("Min. Quantity", 1);
        MixedDiscount.Modify(true);

        MixedDiscountLevel.Init();
        MixedDiscountLevel.Validate("Mixed Discount Code", MixedDiscount.Code);
        MixedDiscountLevel.Validate(Quantity, 2);
        MixedDiscountLevel.Validate("Discount Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * 2));
        MixedDiscountLevel.Insert(true);

        MixedDiscountLevel.Init();
        MixedDiscountLevel.Validate("Mixed Discount Code", MixedDiscount.Code);
        MixedDiscountLevel.Validate(Quantity, 5);
        MixedDiscountLevel.Validate("Discount Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * 5));
        MixedDiscountLevel.Insert(true);

        for Idx := 1 to ItemNos.Count() do begin
            MixedDiscountLine.Init();
            MixedDiscountLine.Validate(Code, MixedDiscount.Code);
            MixedDiscountLine.Validate("Disc. Grouping Type", "NPR Disc. Grouping Type"::Item);
            MixedDiscountLine.Validate("No.", ItemNos.Get(Idx));
            MixedDiscountLine.Insert(true);
        end;

        MixedDiscount.Validate(Status, MixedDiscount.Status::Active);
        MixedDiscount.Modify(true);

        _Rand.LogStep(StrSubstNo('MultiLevelMix %1 (exclVAT=%2)', MixedDiscount.Code, MixedDiscount."Total Amount Excl. VAT"));
    end;

    [ConfirmHandler]
    procedure ConfirmYesHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        // Accept overlapping-mix activation confirmation dialog from NPR Mixed Discount Status OnValidate.
        Reply := true;
    end;
}
