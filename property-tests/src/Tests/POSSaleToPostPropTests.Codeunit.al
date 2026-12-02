codeunit 87100 "NPR Prop POS Sale To Post"
{
    // Property Suite 1: POS Sale-to-Posting Invariant
    //
    // Invariant:
    //   Whenever an active POS sale finishes into an NPR POS Entry containing an Item
    //   on an NPR POS Entry Sales Line, that POS Entry MUST be postable to both
    //   Item Ledger Entries and balanced G/L Entries in standard Business Central ERP.
    //   Conversely, an incomplete or misconfigured item must never slip onto an active
    //   sale, finish into an uneditable POS Entry, and then get stuck unable to post.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    procedure SoldItemsAlwaysPostToItemAndGLEntries()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        SalesReceivablesSetup: Record "Sales & Receivables Setup";
        CashPaymentMethod: Record "NPR POS Payment Method";
        EFTPaymentMethod: Record "NPR POS Payment Method";
        Item: Record Item;
        Customer: Record Customer;
        POSEntry: Record "NPR POS Entry";
        POSSale: Codeunit "NPR POS Sale";
        EFTTestMockIntegration: Codeunit "NPR EFT Test Mock Integrat.";
        ItemNos: List of [Code[20]];
        AltUOMByItem: Dictionary of [Code[20], Code[10]];
        TrialNo: Integer;
        ItemIdx: Integer;
        LineIdx: Integer;
        LineCount: Integer;
        SplitPaymentCount: Integer;
        UnitPrice: Decimal;
        Qty: Decimal;
        VatPct: Decimal;
        RoundingPrec: Decimal;
        SaleTotal: Decimal;
        FirstPayAmt: Decimal;
        PaidEftAmt: Decimal;
        RemainingPayAmt: Decimal;
        DiscPct: Decimal;
        AltUOM: Code[10];
        ItemType: Enum "Item Type";
        PriceInclVat: Boolean;
        SaleEnded: Boolean;
        Ok: Boolean;
        SelectedItemNo: Code[20];
        SaleLinePOS: Record "NPR POS Sale Line";
    begin
        // [PROPERTY] Across 30 randomized multi-line POS sales (varying VAT rates, Prices Incl/Excl VAT,
        // Inventory/Non-Inventory items, alternate UOMs, manual discounts, partial/split/overpayments,
        // and returns), every completed NPR POS Entry posts cleanly to Item Ledger Entries and balanced G/L Entries.
        _Rand.InitFromRunnerSeed();
        _Harness.CleanAllDiscountSetups();
        _Harness.EnableAllDiscountTables();
        BindSubscription(EFTTestMockIntegration);
        EFTTestMockIntegration.SetCreateRequestHandler(0);
        EFTTestMockIntegration.SetDeviceResponseHandler(0);
        EFTTestMockIntegration.SetPaymentConfirmationHandler(0);

        for TrialNo := 1 to 30 do begin
            VatPct := _Rand.NextVatPct();
            RoundingPrec := _Rand.NextRoundingPrecision();
            _Rand.ResetTrace(TrialNo, StrSubstNo('SaleToPost (VAT=%1%%, Rounding=%2)', VatPct, RoundingPrec));

            _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, VatPct, RoundingPrec);
            _Harness.SetViewShowPricesInclVAT(POSUnit, _Rand.NextBool());
            if SalesReceivablesSetup.Get() then begin
                case _Rand.PickInt(1, 3) of
                    1:
                        SalesReceivablesSetup.Validate("Discount Posting", SalesReceivablesSetup."Discount Posting"::"No Discounts");
                    2:
                        SalesReceivablesSetup.Validate("Discount Posting", SalesReceivablesSetup."Discount Posting"::"Line Discounts");
                    else
                        SalesReceivablesSetup.Validate("Discount Posting", SalesReceivablesSetup."Discount Posting"::"All Discounts");
                end;
                SalesReceivablesSetup.Modify(true);
            end;
            _Harness.CreatePaymentMethod(EFTPaymentMethod, POSStore, POSPostingProfile, EFTPaymentMethod."Processing Type"::EFT, RoundingPrec);
            _Harness.CreateMockEFTSetup(POSUnit."No.", EFTPaymentMethod.Code);

            Clear(ItemNos);
            Clear(AltUOMByItem);
            for ItemIdx := 1 to _Rand.PickInt(2, 4) do begin
                UnitPrice := _Rand.NextUnitPrice(false);
                PriceInclVat := _Rand.NextBool();
                case _Rand.PickInt(1, 10) of
                    1 .. 7:
                        ItemType := ItemType::Inventory;
                    8, 9:
                        ItemType := ItemType::"Non-Inventory";
                    else
                        ItemType := ItemType::Service;
                end;

                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile, UnitPrice, PriceInclVat, _Rand.NextVatPct(), ItemType, true, false);
                ItemNos.Add(Item."No.");

                if _Rand.ChancePct(35) then begin
                    AltUOM := _Harness.AddAlternateUOM(Item, _Rand.PickInt(2, 6));
                    AltUOMByItem.Add(Item."No.", AltUOM);
                end;
                _Rand.LogStep(StrSubstNo('Setup Item %1 (price=%2, inclVAT=%3, type=%4)', Item."No.", UnitPrice, PriceInclVat, ItemType));
            end;

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            if _Rand.ChancePct(35) then begin
                _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, '');
                Ok := _Harness.TryAttachOrRemoveCustomer(_POSSession, Customer."No.");
                _Rand.LogStep(StrSubstNo('AttachCustomer(%1, inclVAT=%2) -> ok=%3', Customer."No.", Customer."Prices Including VAT", Ok));
            end;

            LineCount := _Rand.PickInt(1, 5);
            for LineIdx := 1 to LineCount do begin
                SelectedItemNo := ItemNos.Get(_Rand.PickInt(1, ItemNos.Count()));
                Qty := _Rand.NextSignedQuantity(true, 15);
                AltUOM := '';
                if AltUOMByItem.ContainsKey(SelectedItemNo) and _Rand.ChancePct(30) then
                    AltUOM := AltUOMByItem.Get(SelectedItemNo);

                Ok := _Harness.TryAddItemLine(_POSSession, SelectedItemNo, Qty, AltUOM, 0);
                _Rand.LogStep(StrSubstNo('AddItem(%1, qty=%2, uom=%3) -> ok=%4', SelectedItemNo, Qty, AltUOM, Ok));
                _Assert.IsTrue(Ok, StrSubstNo('Valid sellable item failed to add: %1\%2', GetLastErrorText(), _Rand.FormatTrace()));

                if _Rand.ChancePct(40) and _Harness.PickRandomItemSaleLine(_POSSession, _Rand, SaleLinePOS) then begin
                    DiscPct := _Rand.NextDiscountPct();
                    Ok := _Harness.TryApplyManualDiscount(_POSSession, SaleLinePOS."Line No.", 6, DiscPct, 0, 1); // LineDiscountPercentABS
                    _Rand.LogStep(StrSubstNo('ApplyLineDiscPct(line=%1, pct=%2) -> ok=%3', SaleLinePOS."Line No.", DiscPct, Ok));
                end;
            end;

            SaleTotal := _Harness.GetCurrentSaleTotal(_POSSession);
            _Rand.LogStep(StrSubstNo('SaleTotal before payment = %1', SaleTotal));

            SaleEnded := false;
            FirstPayAmt := 0;
            PaidEftAmt := 0;
            Clear(POSEntry);
            if SaleTotal = 0 then begin
                Ok := _Harness.TryEndZeroBalanceSale(_POSSession, POSEntry, SaleEnded);
                _Rand.LogStep(StrSubstNo('EndZeroBalanceSale -> ok=%1, ended=%2', Ok, SaleEnded));
            end else begin
                // Split payments on 40% of positive sales; occasional cash overpayment for change-due handling.
                if (SaleTotal > 1) and _Rand.ChancePct(40) then begin
                    FirstPayAmt := Round(SaleTotal * _Rand.NextDecimal(0.2, 0.7, 2), RoundingPrec);
                    if (FirstPayAmt > 0) and (FirstPayAmt < SaleTotal) then begin
                        Ok := _Harness.TryPayAndEndSale(_POSSession, EFTPaymentMethod.Code, FirstPayAmt, POSEntry, SaleEnded);
                        _Rand.LogStep(StrSubstNo('PartialPay(EFT, %1) -> ok=%2, ended=%3, err=%4', FirstPayAmt, Ok, SaleEnded, GetLastErrorText()));
                        _Assert.IsTrue(Ok, StrSubstNo('Mock EFT partial payment failed: %1\%2', GetLastErrorText(), _Rand.FormatTrace()));
                        PaidEftAmt := FirstPayAmt;
                        SplitPaymentCount += 1;
                    end;
                end;

                if not SaleEnded then begin
                    RemainingPayAmt := Round(SaleTotal - PaidEftAmt, RoundingPrec);
                    if (RemainingPayAmt > 0) and _Rand.ChancePct(25) then
                        RemainingPayAmt += _Rand.PickInt(1, 20);
                    Ok := _Harness.TryPayAndEndSale(_POSSession, CashPaymentMethod.Code, RemainingPayAmt, POSEntry, SaleEnded);
                    _Rand.LogStep(StrSubstNo('FinalPay(CASH, %1) -> ok=%2, ended=%3, err=%4', RemainingPayAmt, Ok, SaleEnded, GetLastErrorText()));
                end;
            end;

            _Assert.IsTrue(
                SaleEnded,
                StrSubstNo('Sale with covering payment did not end (SaleTotal=%1, PaidEft=%2, err=%3).\%4', SaleTotal, PaidEftAmt, GetLastErrorText(), _Rand.FormatTrace()));
            _Harness.AssertPOSEntryPostsToItemAndGL(POSEntry, _Rand);

            Commit();
        end;

        _Assert.IsTrue(SplitPaymentCount > 0, 'Expected at least one split EFT+Cash payment trial to run.');
    end;

    [Test]
    procedure IncompleteItemSetupNeverCreatesUnpostablePOSEntry()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        SalesReceivablesSetup: Record "Sales & Receivables Setup";
        CashPaymentMethod: Record "NPR POS Payment Method";
        Item: Record Item;
        Customer: Record Customer;
        GeneralPostingSetup: Record "General Posting Setup";
        InventoryPostingSetup: Record "Inventory Posting Setup";
        InventorySetup: Record "Inventory Setup";
        VATPostingSetup: Record "VAT Posting Setup";
        VATProdPostingGroup: Record "VAT Product Posting Group";
        GenBusPostingGroup: Record "Gen. Business Posting Group";
        GenProdPostingGroup: Record "Gen. Product Posting Group";
        InventoryPostingGroup: Record "Inventory Posting Group";
        SaleLinePOS: Record "NPR POS Sale Line";
        LibraryERM: Codeunit "Library - ERM";
        LibraryInventory: Codeunit "Library - Inventory";
        POSEntry: Record "NPR POS Entry";
        POSSale: Codeunit "NPR POS Sale";
        TrialNo: Integer;
        DefectKind: Integer;
        SaleTotal: Decimal;
        SaleEnded: Boolean;
        AddedOk: Boolean;
        PaidOk: Boolean;
        CustomerAttachOk: Boolean;
        DefectLabel: Text;
        SavedVATProdPG: Code[20];
    begin
        // [PROPERTY] Fuzz incomplete/broken item & customer master-data & ERP posting configurations that real users create:
        //   1  = Blocked item
        //   2  = Sales Blocked item
        //   3  = Missing Gen. Prod. Posting Group
        //   4  = Inventory item missing Inventory Posting Group
        //   5  = Missing VAT Prod. Posting Group (new item card saved without VAT Prod. Posting Group)
        //   6  = Missing Base Unit of Measure
        //   7  = Missing VAT Posting Setup for Item's VAT Prod. Posting Group
        //   8  = Missing General Posting Setup row for Item's Gen. Prod. Posting Group
        //   9  = Inventory item missing Inventory Posting Setup for Store Location
        //   10 = General Posting Setup with blank Sales Account
        //   11 = VAT Posting Setup with VAT % > 0 and blank Sales VAT Account
        //   12 = Attaching Customer (Default Posting Setup = Customer) whose Gen. Bus. Posting Group lacks General Posting Setup
        //   13 = Line Discounts posting enabled with blank Sales Line Disc. Account on General Posting Setup
        //   14 = Inventory item with Automatic Cost Posting disabled and blank COGS Account on General Posting Setup
        // Invariant: Either POS rejects adding/mutating/completing the sale BEFORE creating an uneditable NPR POS Entry,
        // OR if an NPR POS Entry is allowed to be created, that entry MUST post cleanly to ERP!
        _Rand.InitFromRunnerSeed();
        _Harness.CleanAllDiscountSetups();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);

        for TrialNo := 1 to 42 do begin
            DefectKind := ((TrialNo - 1) mod 14) + 1;
            POSPostingProfile.Get(POSPostingProfile.Code);
            POSPostingProfile.Validate("Default POS Posting Setup", POSPostingProfile."Default POS Posting Setup"::Store);
            POSPostingProfile.Modify(true);
            if SalesReceivablesSetup.Get() then begin
                SalesReceivablesSetup.Validate("Discount Posting", SalesReceivablesSetup."Discount Posting"::"No Discounts");
                SalesReceivablesSetup.Modify(true);
            end;

            _Harness.CreateSellableItem(
                Item, POSStore, POSPostingProfile, _Rand.NextUnitPrice(false), _Rand.NextBool(), 25, Item.Type::Inventory, true, false);

            case DefectKind of
                1:
                    begin
                        Item.Validate(Blocked, true);
                        DefectLabel := 'Blocked=true';
                    end;
                2:
                    begin
                        Item.Validate("Sales Blocked", true);
                        DefectLabel := 'Sales Blocked=true';
                    end;
                3:
                    begin
                        // A new Item Card (Price Includes VAT = false by default) can be saved with blank
                        // Gen. Prod. Posting Group while keeping its VAT Prod. Posting Group.
                        SavedVATProdPG := Item."VAT Prod. Posting Group";
                        Item.Validate("Price Includes VAT", false);
                        Item.Validate("Gen. Prod. Posting Group", '');
                        Item.Validate("VAT Prod. Posting Group", SavedVATProdPG);
                        DefectLabel := 'Gen. Prod. Posting Group=""';
                    end;
                4:
                    begin
                        Item.Validate(Type, Item.Type::Inventory);
                        Item.Validate("Inventory Posting Group", '');
                        DefectLabel := 'Inventory Posting Group=""';
                    end;
                5:
                    begin
                        // A user creating an Item Card (Price Includes VAT = false by default) can leave
                        // VAT Prod. Posting Group blank and save the card.
                        Item.Validate("Price Includes VAT", false);
                        Item.Validate("VAT Prod. Posting Group", '');
                        DefectLabel := 'VAT Prod. Posting Group=""';
                    end;
                6:
                    begin
                        // A brand-new Item Card created by a user starts with blank Base Unit of Measure
                        // and can be closed/saved without filling it in.
                        Item.Validate("Base Unit of Measure", '');
                        DefectLabel := 'Base Unit of Measure=""';
                    end;
                7:
                    begin
                        // Item Card allows selecting a VAT Prod. Posting Group that has no VAT Posting Setup
                        // for the store's VAT Bus. Posting Group when Price Includes VAT is false.
                        Item.Validate("Price Includes VAT", false);
                        LibraryERM.CreateVATProductPostingGroup(VATProdPostingGroup);
                        Item.Validate("VAT Prod. Posting Group", VATProdPostingGroup.Code);
                        DefectLabel := 'Missing VAT Posting Setup';
                    end;
                8:
                    begin
                        LibraryERM.CreateGenProdPostingGroup(GenProdPostingGroup);
                        GenProdPostingGroup.Validate("Def. VAT Prod. Posting Group", Item."VAT Prod. Posting Group");
                        GenProdPostingGroup.Modify(true);
                        Item.Validate("Gen. Prod. Posting Group", GenProdPostingGroup.Code);
                        DefectLabel := 'Missing General Posting Setup';
                    end;
                9:
                    begin
                        Item.Validate(Type, Item.Type::Inventory);
                        LibraryInventory.CreateInventoryPostingGroup(InventoryPostingGroup);
                        Item.Validate("Inventory Posting Group", InventoryPostingGroup.Code);
                        if InventoryPostingSetup.Get(POSStore."Location Code", InventoryPostingGroup.Code) then
                            InventoryPostingSetup.Delete(true);
                        DefectLabel := 'Missing Inventory Posting Setup';
                    end;
                10:
                    begin
                        LibraryERM.CreateGenProdPostingGroup(GenProdPostingGroup);
                        GenProdPostingGroup.Validate("Def. VAT Prod. Posting Group", Item."VAT Prod. Posting Group");
                        GenProdPostingGroup.Modify(true);
                        LibraryERM.CreateGeneralPostingSetup(GeneralPostingSetup, POSPostingProfile."Gen. Bus. Posting Group", GenProdPostingGroup.Code);
                        GeneralPostingSetup.Validate("Sales Account", '');
                        GeneralPostingSetup.Modify(true);
                        Item.Validate("Gen. Prod. Posting Group", GenProdPostingGroup.Code);
                        DefectLabel := 'General Posting Setup blank Sales Account';
                    end;
                11:
                    begin
                        LibraryERM.CreateVATProductPostingGroup(VATProdPostingGroup);
                        LibraryERM.CreateVATPostingSetup(VATPostingSetup, POSPostingProfile."VAT Bus. Posting Group", VATProdPostingGroup.Code);
                        VATPostingSetup.Validate("VAT Calculation Type", VATPostingSetup."VAT Calculation Type"::"Normal VAT");
                        VATPostingSetup.Validate("VAT %", 25);
                        VATPostingSetup.Validate("Sales VAT Account", '');
                        VATPostingSetup.Modify(true);
                        Item.Validate("VAT Prod. Posting Group", VATProdPostingGroup.Code);
                        DefectLabel := 'VAT Posting Setup (25%) blank Sales VAT Account';
                    end;
                12:
                    begin
                        POSPostingProfile.Get(POSPostingProfile.Code);
                        POSPostingProfile.Validate("Default POS Posting Setup", POSPostingProfile."Default POS Posting Setup"::Customer);
                        POSPostingProfile.Modify(true);
                        LibraryERM.CreateGenBusPostingGroup(GenBusPostingGroup);
                        _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, '');
                        Customer.Validate("Gen. Bus. Posting Group", GenBusPostingGroup.Code);
                        Customer.Modify(true);
                        DefectLabel := 'Post-add Customer Gen. Bus. Posting Group missing General Posting Setup';
                    end;
                13:
                    begin
                        if SalesReceivablesSetup.Get() then begin
                            SalesReceivablesSetup.Validate("Discount Posting", SalesReceivablesSetup."Discount Posting"::"Line Discounts");
                            SalesReceivablesSetup.Modify(true);
                        end;
                        Item.Validate("Unit Price", _Rand.NextDecimal(5, 250, 2));
                        LibraryERM.CreateGenProdPostingGroup(GenProdPostingGroup);
                        GenProdPostingGroup.Validate("Def. VAT Prod. Posting Group", Item."VAT Prod. Posting Group");
                        GenProdPostingGroup.Modify(true);
                        LibraryERM.CreateGeneralPostingSetup(GeneralPostingSetup, POSPostingProfile."Gen. Bus. Posting Group", GenProdPostingGroup.Code);
                        GeneralPostingSetup.Validate("Sales Account", LibraryERM.CreateGLAccountNo());
                        GeneralPostingSetup.Validate("COGS Account", LibraryERM.CreateGLAccountNo());
                        GeneralPostingSetup.Validate("Sales Line Disc. Account", '');
                        GeneralPostingSetup.Modify(true);
                        Item.Validate("Gen. Prod. Posting Group", GenProdPostingGroup.Code);
                        DefectLabel := 'Line Discounts posting enabled with blank Sales Line Disc. Account';
                    end;
                14:
                    begin
                        if InventorySetup.Get() then begin
                            InventorySetup.Validate("Automatic Cost Posting", false);
                            InventorySetup.Modify(true);
                        end;
                        Item.Validate(Type, Item.Type::Inventory);
                        LibraryERM.CreateGenProdPostingGroup(GenProdPostingGroup);
                        GenProdPostingGroup.Validate("Def. VAT Prod. Posting Group", Item."VAT Prod. Posting Group");
                        GenProdPostingGroup.Modify(true);
                        LibraryERM.CreateGeneralPostingSetup(GeneralPostingSetup, POSPostingProfile."Gen. Bus. Posting Group", GenProdPostingGroup.Code);
                        GeneralPostingSetup.Validate("Sales Account", LibraryERM.CreateGLAccountNo());
                        GeneralPostingSetup.Validate("COGS Account", '');
                        GeneralPostingSetup.Modify(true);
                        Item.Validate("Gen. Prod. Posting Group", GenProdPostingGroup.Code);
                        DefectLabel := 'Inventory item (Automatic Cost Posting=false) with blank COGS Account';
                    end;
            end;
            Item.Modify(true);

            _Rand.ResetTrace(TrialNo, StrSubstNo('IncompleteItem(%1, defect=%2)', Item."No.", DefectLabel));
            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            AddedOk := _Harness.TryAddItemLine(_POSSession, Item."No.", _Rand.NextPositiveQuantity(false), '', 0);
            _Rand.LogStep(StrSubstNo('TryAddItemLine(%1) -> ok=%2, err=%3', Item."No.", AddedOk, GetLastErrorText()));
            if DefectKind = 14 then
                _Assert.IsFalse(AddedOk, StrSubstNo('Expected Inventory item with blank COGS Account (Automatic Cost Posting=false) to be rejected on add.\%1', _Rand.FormatTrace()));

            if AddedOk then begin
                if DefectKind = 12 then begin
                    CustomerAttachOk := _Harness.TryAttachOrRemoveCustomer(_POSSession, Customer."No.");
                    _Rand.LogStep(StrSubstNo('TryAttachCustomer(%1) -> ok=%2, err=%3', Customer."No.", CustomerAttachOk, GetLastErrorText()));
                end;
                if (DefectKind = 13) and _Harness.PickRandomItemSaleLine(_POSSession, _Rand, SaleLinePOS) then begin
                    _Harness.TryApplyManualDiscount(_POSSession, SaleLinePOS."Line No.", 6, 10, 0, 1);
                    _Rand.LogStep(StrSubstNo('ApplyLineDiscPct(line=%1, pct=10) -> err=%2', SaleLinePOS."Line No.", GetLastErrorText()));
                end;

                SaleTotal := _Harness.GetCurrentSaleTotal(_POSSession);
                SaleEnded := false;
                Clear(POSEntry);
                if SaleTotal = 0 then
                    PaidOk := _Harness.TryEndZeroBalanceSale(_POSSession, POSEntry, SaleEnded)
                else
                    PaidOk := _Harness.TryPayAndEndSale(_POSSession, CashPaymentMethod.Code, SaleTotal, POSEntry, SaleEnded);
                _Rand.LogStep(StrSubstNo('TryCompleteSale(total=%1) -> ok=%2, ended=%3', SaleTotal, PaidOk, SaleEnded));

                // Core invariant: if POS allowed a completed POS Entry to be created for this item, it MUST post!
                if SaleEnded then
                    _Harness.AssertPOSEntryPostsToItemAndGL(POSEntry, _Rand);
            end;

            Commit();
        end;
    end;
}
