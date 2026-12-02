codeunit 87104 "NPR Prop Std Sales Discount"
{
    // Property Suite 5: Standard BC Sales Discount Percentage Bounds Invariant (Separate Suite)
    //
    // Invariant:
    //   In an active POS sale, every Item sale line's "Discount %" must ALWAYS satisfy
    //   0 <= "Discount %" <= 100 across arbitrary standard Business Central Price List
    //   sales discount lines (All Customers / Customer / Customer Disc. Group, Item /
    //   Item Disc. Group, minimum quantities, UOMs, overlapping rules) and POS actions.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _LibraryERM: Codeunit "Library - ERM";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    [HandlerFunctions('ConfirmYesHandler')]
    procedure StdSalesDiscount_RandomPriceListAndActions_DiscountPctAlwaysInRange()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        CustDiscGroup: Record "Customer Discount Group";
        ItemDiscGroup: Record "Item Discount Group";
        Item: Record Item;
        Customer: Record Customer;
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
        ItemNos: List of [Code[20]];
        CustomerNos: List of [Code[20]];
        AltUOMByItem: Dictionary of [Code[20], Code[10]];
        TrialNo: Integer;
        ItemIdx: Integer;
        RuleIdx: Integer;
        ActionIdx: Integer;
        StdDiscountHits: Integer;
        AltUOM: Code[10];
    begin
        // [PROPERTY] Fuzz 25 randomized Standard BC Sales Discount (Price List Line) setups x 12 random POS actions each (300 transitions).
        // Asserts 0 <= "Discount %" <= 100 on every active sale line after EVERY action.
        _Rand.InitFromRunnerSeed();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);
        _Harness.EnableOnlyDiscountTable(Database::"Price List Line");

        for TrialNo := 1 to 25 do begin
            _Harness.CleanAllDiscountSetups();
            Clear(ItemNos);
            Clear(CustomerNos);
            Clear(AltUOMByItem);

            _Rand.ResetTrace(TrialNo, 'StdSalesDiscount_RandomPriceListAndActions');
            _Harness.SetViewShowPricesInclVAT(POSUnit, _Rand.NextBool());

            _LibraryERM.CreateCustomerDiscountGroup(CustDiscGroup);
            _LibraryERM.CreateItemDiscountGroup(ItemDiscGroup);

            for ItemIdx := 1 to _Rand.PickInt(2, 3) do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile,
                    _Rand.NextUnitPrice(true), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, _Rand.ChancePct(15));
                if _Rand.ChancePct(50) then begin
                    Item.Validate("Item Disc. Group", ItemDiscGroup.Code);
                    Item.Modify(true);
                end;
                ItemNos.Add(Item."No.");
                if _Rand.ChancePct(30) then begin
                    AltUOM := _Harness.AddAlternateUOM(Item, _Rand.PickInt(2, 5));
                    AltUOMByItem.Add(Item."No.", AltUOM);
                end;
            end;

            _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, CustDiscGroup.Code);
            CustomerNos.Add(Customer."No.");
            _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), _Rand.ChancePct(75), '');
            CustomerNos.Add(Customer."No.");

            for RuleIdx := 1 to _Rand.PickInt(2, 5) do
                CreateRandomPriceListDiscount(ItemNos, CustomerNos, CustDiscGroup.Code, ItemDiscGroup.Code, AltUOMByItem);

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            for ActionIdx := 1 to 12 do begin
                _Harness.ExecuteRandomPOSAction(_POSSession, _Rand, ItemNos, AltUOMByItem, CustomerNos);
                _Harness.AssertAllSaleLineDiscountsInRange(_POSSession, _Rand);
                StdDiscountHits += _Harness.CountActiveSaleLinesWithDiscountType(_POSSession, SaleLinePOS."Discount Type"::Customer);
            end;

            Commit();
        end;

        _Assert.IsTrue(StdDiscountHits > 0, 'Expected at least one sale line to receive a Standard BC Customer/Price List discount across the trials.');
    end;

    local procedure CreateRandomPriceListDiscount(ItemNos: List of [Code[20]]; CustomerNos: List of [Code[20]]; CustDiscGroupCode: Code[20]; ItemDiscGroupCode: Code[20]; AltUOMByItem: Dictionary of [Code[20], Code[10]])
    var
        SourceType: Enum "Price Source Type";
        AssetType: Enum "Price Asset Type";
        SourceNo: Code[20];
        AssetNo: Code[20];
        UOMCode: Code[10];
        PriceListCode: Code[20];
        DiscPct: Decimal;
        MinQty: Decimal;
    begin
        case _Rand.PickInt(1, 3) of
            1:
                begin
                    SourceType := SourceType::"All Customers";
                    SourceNo := '';
                end;
            2:
                begin
                    SourceType := SourceType::Customer;
                    SourceNo := CustomerNos.Get(_Rand.PickInt(1, CustomerNos.Count()));
                end;
            else begin
                SourceType := SourceType::"Customer Disc. Group";
                SourceNo := CustDiscGroupCode;
            end;
        end;

        if _Rand.ChancePct(65) then begin
            AssetType := AssetType::Item;
            AssetNo := ItemNos.Get(_Rand.PickInt(1, ItemNos.Count()));
            if AltUOMByItem.ContainsKey(AssetNo) and _Rand.ChancePct(30) then
                UOMCode := AltUOMByItem.Get(AssetNo);
        end else begin
            AssetType := AssetType::"Item Discount Group";
            AssetNo := ItemDiscGroupCode;
        end;

        DiscPct := _Rand.NextDiscountPct();
        MinQty := _Rand.PickInt(0, 4);
        _Harness.CreateValidatedPriceListDiscount(SourceType, SourceNo, AssetType, AssetNo, UOMCode, MinQty, DiscPct, PriceListCode);
        _Rand.LogStep(
            StrSubstNo(
                'PriceListDisc %1(src=%2:%3, asset=%4:%5, minQty=%6, discPct=%7, uom=%8)',
                PriceListCode, SourceType, SourceNo, AssetType, AssetNo, MinQty, DiscPct, UOMCode));
    end;

    [ConfirmHandler]
    procedure ConfirmYesHandler(Question: Text[1024]; var Reply: Boolean)
    begin
        Reply := true;
    end;
}
