codeunit 87102 "NPR Prop Quantity Discount"
{
    // Property Suite 3: Quantity Discount Percentage Bounds Invariant (Separate Suite)
    //
    // Invariant:
    //   In an active POS sale, every Item sale line's "Discount %" must ALWAYS satisfy
    //   0 <= "Discount %" <= 100 across arbitrary Quantity Discount tiers, price-incl-VAT
    //   combinations, and POS action sequences.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    [HandlerFunctions('IgnoreInfoMessageHandler')]
    procedure QuantityDiscount_RandomTiersAndActions_DiscountPctAlwaysInRange()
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
        ActionIdx: Integer;
        QtyDiscountHits: Integer;
        AltUOM: Code[10];
    begin
        // [PROPERTY] Fuzz 25 randomized multi-tier Quantity Discount setups x 12 random POS actions each (300 transitions).
        // Asserts 0 <= "Discount %" <= 100 on every active sale line after EVERY action.
        _Rand.InitFromRunnerSeed();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);
        _Harness.EnableOnlyDiscountTable(Database::"NPR Quantity Discount Header");

        for TrialNo := 1 to 25 do begin
            _Harness.CleanAllDiscountSetups();
            Clear(ItemNos);
            Clear(CustomerNos);
            Clear(AltUOMByItem);

            _Rand.ResetTrace(TrialNo, 'QuantityDiscount_RandomTiersAndActions');
            _Harness.SetViewShowPricesInclVAT(POSUnit, _Rand.NextBool());

            for ItemIdx := 1 to _Rand.PickInt(2, 3) do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile,
                    _Rand.NextUnitPrice(true), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, _Rand.ChancePct(15));
                ItemNos.Add(Item."No.");
                if _Rand.ChancePct(25) then begin
                    AltUOM := _Harness.AddAlternateUOM(Item, _Rand.PickInt(2, 4));
                    AltUOMByItem.Add(Item."No.", AltUOM);
                end;

                CreateRandomQuantityDiscount(Item, (TrialNo = 1) and (ItemIdx = 1));
                if _Rand.ChancePct(30) then
                    CreateRandomQuantityDiscount(Item, false);
            end;

            for ItemIdx := 1 to 2 do begin
                _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, '');
                CustomerNos.Add(Customer."No.");
            end;

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            for ActionIdx := 1 to 12 do begin
                _Harness.ExecuteRandomPOSAction(_POSSession, _Rand, ItemNos, AltUOMByItem, CustomerNos);
                _Harness.AssertAllSaleLineDiscountsInRange(_POSSession, _Rand);
                QtyDiscountHits += _Harness.CountActiveSaleLinesWithDiscountType(_POSSession, SaleLinePOS."Discount Type"::Quantity);
            end;

            Commit();
        end;

        _Assert.IsTrue(QtyDiscountHits > 0, 'Expected at least one sale line to receive a Quantity discount across the trials.');
    end;

    local procedure CreateRandomQuantityDiscount(Item: Record Item; ForceAboveRetailPriceOnce: Boolean)
    var
        QtyDiscHeader: Record "NPR Quantity Discount Header";
        QtyDiscLine: Record "NPR Quantity Discount Line";
        TierCount: Integer;
        TierIdx: Integer;
        TierQty: Decimal;
        TierPrice: Decimal;
    begin
        // Follow NPR Quantity Discount Card (6014466) lifecycle: +New (auto No. Series, Await) -> validated lines -> Active.
        QtyDiscHeader.Init();
        QtyDiscHeader.Validate("Item No.", Item."No.");
        QtyDiscHeader.Insert(true);
        QtyDiscHeader.Validate("Starting Date", Today() - 7);
        QtyDiscHeader.Validate("Closing Date", Today() + 7);
        QtyDiscHeader.Validate("Block Custom Discount", _Rand.ChancePct(25));
        QtyDiscHeader.Modify(true);

        TierCount := _Rand.PickInt(1, 4);
        TierQty := 2;
        for TierIdx := 1 to TierCount do begin
            // Include prices from 0 (100% off) up to > item price (triggers a non-blocking warning Message
            // in QuantityDiscountLine.ValidateValues() that users can dismiss; must never produce negative discount %).
            if ForceAboveRetailPriceOnce and (TierIdx = 1) then
                TierPrice := Item."Unit Price" + 1
            else
                TierPrice := _Rand.NextFuzzyAmount(Item."Unit Price");
            if TierPrice > 9999999 then
                TierPrice := 9999999;

            QtyDiscLine.Init();
            QtyDiscLine.Validate("Item No.", QtyDiscHeader."Item No.");
            QtyDiscLine.Validate("Main no.", QtyDiscHeader."Main No.");
            QtyDiscLine.Validate(Quantity, TierQty);
            QtyDiscLine.Validate("Unit Price", TierPrice);
            QtyDiscLine.Insert(true);

            _Rand.LogStep(
                StrSubstNo(
                    'QtyDisc %1 (item=%2, itemPrice=%3, inclVAT=%4, tierQty=%5, tierPrice=%6)',
                    QtyDiscHeader."Main No.", Item."No.", Item."Unit Price", Item."Price Includes VAT", TierQty, TierPrice));

            TierQty += _Rand.PickInt(1, 4);
        end;

        QtyDiscHeader.Validate(Status, QtyDiscHeader.Status::Active);
        QtyDiscHeader.Modify(true);
    end;

    [MessageHandler]
    procedure IgnoreInfoMessageHandler(MessageText: Text[1024])
    begin
        // Acknowledge non-blocking price-tier warning messages from NPR Quantity Discount Line OnValidate.
    end;
}
