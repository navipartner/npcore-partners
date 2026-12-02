codeunit 87107 "NPR Prop All Discounts"
{
    // Property Suite 8: All Discount Engines Competing Simultaneously + End-to-End ERP Posting
    //
    // Invariant:
    //   When Mix Discounts, Quantity Discounts, Period Discounts, Standard BC Sales Discounts,
    //   and manual POS actions are ALL active at the same time on the same items and basket:
    //     1. Every Item sale line's "Discount %" stays within [0, 100] with valid sign/amounts
    //        after every POS action.
    //     2. Completing the sale produces an NPR POS Entry that posts cleanly to both Item
    //        Ledger Entries and balanced G/L Entries.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _Assert: Codeunit Assert;
        _LibraryERM: Codeunit "Library - ERM";
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    [HandlerFunctions('IgnoreInfoMessageHandler,ConfirmYesHandler')]
    procedure AllDiscountEnginesCompeting_DiscountBoundsAndERPPostingAlwaysHold()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        CustDiscGroup: Record "Customer Discount Group";
        Item: Record Item;
        Customer: Record Customer;
        POSEntry: Record "NPR POS Entry";
        POSSale: Codeunit "NPR POS Sale";
        ItemNos: List of [Code[20]];
        CustomerNos: List of [Code[20]];
        AltUOMByItem: Dictionary of [Code[20], Code[10]];
        TrialNo: Integer;
        ItemIdx: Integer;
        ActionIdx: Integer;
        PostedSaleCount: Integer;
        SaleTotal: Decimal;
        SaleEnded: Boolean;
        AltUOM: Code[10];
    begin
        // [PROPERTY] Fuzz 20 multi-engine discount trials (Mix + Qty + Period + Standard BC Price List
        // all enabled simultaneously) x 14 random POS actions each, verifying discount bounds after
        // every step and full Item + G/L ERP posting after sale completion.
        _Rand.InitFromRunnerSeed();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);
        _Harness.EnableAllDiscountTables();

        for TrialNo := 1 to 20 do begin
            _Harness.CleanAllDiscountSetups();
            Clear(ItemNos);
            Clear(CustomerNos);
            Clear(AltUOMByItem);

            _Rand.ResetTrace(TrialNo, 'AllDiscountEnginesCompeting');
            _Harness.SetViewShowPricesInclVAT(POSUnit, _Rand.NextBool());
            _LibraryERM.CreateCustomerDiscountGroup(CustDiscGroup);

            for ItemIdx := 1 to _Rand.PickInt(2, 3) do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile,
                    _Rand.NextUnitPrice(true), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, _Rand.ChancePct(15));
                ItemNos.Add(Item."No.");
                if _Rand.ChancePct(30) then begin
                    AltUOM := _Harness.AddAlternateUOM(Item, _Rand.PickInt(2, 4));
                    AltUOMByItem.Add(Item."No.", AltUOM);
                end;

                SeedQuantityDiscount(Item);
                SeedPeriodDiscount(Item);
                SeedStdPriceListDiscount(Item, CustDiscGroup.Code);
            end;

            SeedMixDiscount(ItemNos);

            _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, CustDiscGroup.Code);
            CustomerNos.Add(Customer."No.");
            _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, '');
            CustomerNos.Add(Customer."No.");

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            for ActionIdx := 1 to 14 do begin
                _Harness.ExecuteRandomPOSAction(_POSSession, _Rand, ItemNos, AltUOMByItem, CustomerNos);
                _Harness.AssertAllSaleLineDiscountsInRange(_POSSession, _Rand);
            end;

            // Complete and post the resulting basket if non-empty.
            SaleTotal := _Harness.GetCurrentSaleTotal(_POSSession);
            SaleEnded := false;
            Clear(POSEntry);
            if SaleTotal = 0 then
                _Harness.TryEndZeroBalanceSale(_POSSession, POSEntry, SaleEnded)
            else
                _Harness.TryPayAndEndSale(_POSSession, CashPaymentMethod.Code, SaleTotal, POSEntry, SaleEnded);

            if SaleEnded then begin
                _Harness.AssertPOSEntryPostsToItemAndGL(POSEntry, _Rand);
                PostedSaleCount += 1;
            end;

            Commit();
        end;

        _Assert.IsTrue(
            PostedSaleCount > 0,
            'Expected at least one multi-engine discount trial to complete and post cleanly to ERP.');
    end;

    local procedure SeedMixDiscount(ItemNos: List of [Code[20]])
    var
        MixedDiscount: Record "NPR Mixed Discount";
        MixedDiscountLine: Record "NPR Mixed Discount Line";
        MixedDiscountLevel: Record "NPR Mixed Discount Level";
        Item: Record Item;
        Idx: Integer;
    begin
        // Follow NPR Mixed Discount Card (6014450) lifecycle: +New (auto No. Series, Pending) -> validated lines/levels -> Active.
        Item.Get(ItemNos.Get(1));
        MixedDiscount.Init();
        MixedDiscount.Insert(true);
        MixedDiscount.Validate("Starting date", Today() - 7);
        MixedDiscount.Validate("Ending date", Today() + 7);
        MixedDiscount.Validate("Min. Quantity", _Rand.PickInt(2, 3));
        case _Rand.PickInt(0, 3) of
            0:
                begin
                    MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Total Amount per Min. Qty.");
                    MixedDiscount.Validate("Total Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * MixedDiscount."Min. Quantity"));
                    MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
                end;
            1:
                begin
                    MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Total Discount %");
                    MixedDiscount.Validate("Total Discount %", _Rand.NextDiscountPct());
                end;
            2:
                begin
                    MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Total Discount Amt. per Min. Qty.");
                    MixedDiscount.Validate("Total Discount Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * MixedDiscount."Min. Quantity"));
                    MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
                end;
            else begin
                MixedDiscount.Validate("Discount Type", MixedDiscount."Discount Type"::"Multiple Discount Levels");
                MixedDiscount.Validate("Min. Quantity", 1);
                MixedDiscount.Validate("Total Amount Excl. VAT", _Rand.NextBool());
            end;
        end;
        MixedDiscount.Modify(true);

        if MixedDiscount."Discount Type" = MixedDiscount."Discount Type"::"Multiple Discount Levels" then begin
            MixedDiscountLevel.Init();
            MixedDiscountLevel.Validate("Mixed Discount Code", MixedDiscount.Code);
            MixedDiscountLevel.Validate(Quantity, 2);
            MixedDiscountLevel.Validate("Discount Amount", _Rand.NextFuzzyAmount(Item."Unit Price" * 2));
            MixedDiscountLevel.Insert(true);
        end;

        for Idx := 1 to ItemNos.Count() do begin
            MixedDiscountLine.Init();
            MixedDiscountLine.Validate(Code, MixedDiscount.Code);
            MixedDiscountLine.Validate("Disc. Grouping Type", "NPR Disc. Grouping Type"::Item);
            MixedDiscountLine.Validate("No.", ItemNos.Get(Idx));
            if MixedDiscountLine.Insert(true) then;
        end;

        MixedDiscount.Validate(Status, MixedDiscount.Status::Active);
        MixedDiscount.Modify(true);
    end;

    local procedure SeedQuantityDiscount(Item: Record Item)
    var
        QtyDiscHeader: Record "NPR Quantity Discount Header";
        QtyDiscLine: Record "NPR Quantity Discount Line";
        TierPrice: Decimal;
    begin
        // Follow NPR Quantity Discount Card (6014466) lifecycle: +New (auto No. Series, Await) -> validated line -> Active.
        QtyDiscHeader.Init();
        QtyDiscHeader.Validate("Item No.", Item."No.");
        QtyDiscHeader.Insert(true);
        QtyDiscHeader.Validate("Starting Date", Today() - 7);
        QtyDiscHeader.Validate("Closing Date", Today() + 7);
        QtyDiscHeader.Modify(true);

        TierPrice := _Rand.NextFuzzyAmount(Item."Unit Price");
        if TierPrice > 9999999 then
            TierPrice := 9999999;

        QtyDiscLine.Init();
        QtyDiscLine.Validate("Item No.", QtyDiscHeader."Item No.");
        QtyDiscLine.Validate("Main no.", QtyDiscHeader."Main No.");
        QtyDiscLine.Validate(Quantity, _Rand.PickInt(2, 4));
        QtyDiscLine.Validate("Unit Price", TierPrice);
        QtyDiscLine.Insert(true);

        QtyDiscHeader.Validate(Status, QtyDiscHeader.Status::Active);
        QtyDiscHeader.Modify(true);
    end;

    local procedure SeedPeriodDiscount(Item: Record Item)
    var
        PeriodDiscount: Record "NPR Period Discount";
        PeriodDiscountLine: Record "NPR Period Discount Line";
        CampaignPrice: Decimal;
    begin
        // Follow NPR Campaign Discount Card (6014453) lifecycle: +New (auto No. Series, Await) -> validated line -> Active.
        PeriodDiscount.Init();
        PeriodDiscount.Insert(true);
        PeriodDiscount.Validate("Starting Date", Today() - 7);
        PeriodDiscount.Validate("Ending Date", Today() + 7);
        PeriodDiscount.Validate("Period Type", PeriodDiscount."Period Type"::"Every Day");
        PeriodDiscount.Modify(true);

        CampaignPrice := _Rand.NextFuzzyAmount(Item."Unit Price");
        if CampaignPrice > 9999999 then
            CampaignPrice := 9999999;

        PeriodDiscountLine.Init();
        PeriodDiscountLine.Code := PeriodDiscount.Code;
        PeriodDiscountLine.Validate("Item No.", Item."No.");
        PeriodDiscountLine.Validate("Campaign Unit Price", CampaignPrice);
        PeriodDiscountLine.Insert(true);

        PeriodDiscount.Validate(Status, PeriodDiscount.Status::Active);
        PeriodDiscount.Modify(true);
    end;

    local procedure SeedStdPriceListDiscount(Item: Record Item; CustDiscGroupCode: Code[20])
    var
        SourceType: Enum "Price Source Type";
        SourceNo: Code[20];
        PriceListCode: Code[20];
    begin
        if _Rand.NextBool() then begin
            SourceType := SourceType::"All Customers";
            SourceNo := '';
        end else begin
            SourceType := SourceType::"Customer Disc. Group";
            SourceNo := CustDiscGroupCode;
        end;
        _Harness.CreateValidatedPriceListDiscount(
            SourceType, SourceNo, Enum::"Price Asset Type"::Item, Item."No.", '',
            _Rand.PickInt(0, 3), _Rand.NextDiscountPct(), PriceListCode);
    end;

    [MessageHandler]
    procedure IgnoreInfoMessageHandler(MessageText: Text[1024])
    begin
        // Acknowledge non-blocking price/overlap informational messages during validated discount setup.
    end;

    [ConfirmHandler]
    procedure ConfirmYesHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        Reply := true;
    end;
}
