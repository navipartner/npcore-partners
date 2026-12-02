codeunit 87103 "NPR Prop Period Discount"
{
    // Property Suite 4: Period Discount Percentage Bounds Invariant (Separate Suite)
    //
    // Invariant:
    //   In an active POS sale, every Item sale line's "Discount %" must ALWAYS satisfy
    //   0 <= "Discount %" <= 100 across arbitrary Period Discount setups (overlapping
    //   campaigns, Every Day / Weekly schedules, price-incl-VAT mismatches, customer
    //   discount group filters, zero/low/high campaign prices) and POS action sequences.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _LibraryERM: Codeunit "Library - ERM";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    [HandlerFunctions('IgnoreInfoMessageHandler')]
    procedure PeriodDiscount_RandomCampaignsAndActions_DiscountPctAlwaysInRange()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        CustDiscGroup: Record "Customer Discount Group";
        AltVATBusPostingGroup: Record "VAT Business Posting Group";
        AltVATPostingSetup: Record "VAT Posting Setup";
        Item: Record Item;
        Customer: Record Customer;
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
        ItemNos: List of [Code[20]];
        CustomerNos: List of [Code[20]];
        AltUOMByItem: Dictionary of [Code[20], Code[10]];
        TrialNo: Integer;
        ItemIdx: Integer;
        CampaignIdx: Integer;
        CampaignCount: Integer;
        ActionIdx: Integer;
        PeriodDiscountHits: Integer;
        AltUOM: Code[10];
    begin
        // [PROPERTY] Fuzz 25 randomized Period Discount setups x 12 random POS actions each (300 transitions).
        // Asserts 0 <= "Discount %" <= 100 on every active sale line after EVERY action.
        _Rand.InitFromRunnerSeed();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);
        _Harness.EnableOnlyDiscountTable(Database::"NPR Period Discount");

        for TrialNo := 1 to 25 do begin
            _Harness.CleanAllDiscountSetups();
            Clear(ItemNos);
            Clear(CustomerNos);
            Clear(AltUOMByItem);

            _Rand.ResetTrace(TrialNo, 'PeriodDiscount_RandomCampaignsAndActions');
            _Harness.SetViewShowPricesInclVAT(POSUnit, _Rand.NextBool());

            _LibraryERM.CreateCustomerDiscountGroup(CustDiscGroup);
            _LibraryERM.CreateVATBusinessPostingGroup(AltVATBusPostingGroup);

            for ItemIdx := 1 to _Rand.PickInt(2, 3) do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile,
                    _Rand.NextUnitPrice(true), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, _Rand.ChancePct(15));
                // Occasionally give an item a different VAT Bus. Posting Gr. (Price) with a distinct VAT%
                // to exercise cross-VAT conversion in PeriodDiscountManagement.
                if Item."Price Includes VAT" and _Rand.ChancePct(35) then begin
                    _Harness.EnsureVATPostingSetup(AltVATBusPostingGroup.Code, Item."VAT Prod. Posting Group", _Rand.NextVatPct(), AltVATPostingSetup);
                    Item.Validate("VAT Bus. Posting Gr. (Price)", AltVATBusPostingGroup.Code);
                    Item.Modify(true);
                end;
                ItemNos.Add(Item."No.");
                if _Rand.ChancePct(25) then begin
                    AltUOM := _Harness.AddAlternateUOM(Item, _Rand.PickInt(2, 5));
                    AltUOMByItem.Add(Item."No.", AltUOM);
                end;
            end;

            _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, CustDiscGroup.Code);
            CustomerNos.Add(Customer."No.");
            _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, '');
            CustomerNos.Add(Customer."No.");

            if TrialNo = 1 then
                CampaignCount := 2
            else
                CampaignCount := _Rand.PickInt(1, 3);
            for CampaignIdx := 1 to CampaignCount do
                CreateRandomPeriodDiscount(ItemNos, CustDiscGroup.Code, (TrialNo = 1) and (CampaignIdx = 2));

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            for ActionIdx := 1 to 12 do begin
                _Harness.ExecuteRandomPOSAction(_POSSession, _Rand, ItemNos, AltUOMByItem, CustomerNos);
                _Harness.AssertAllSaleLineDiscountsInRange(_POSSession, _Rand);
                PeriodDiscountHits += _Harness.CountActiveSaleLinesWithDiscountType(_POSSession, SaleLinePOS."Discount Type"::Campaign);
            end;

            Commit();
        end;

        _Assert.IsTrue(PeriodDiscountHits > 0, 'Expected at least one sale line to receive a Period (Campaign) discount across the trials.');
    end;

    local procedure CreateRandomPeriodDiscount(ItemNos: List of [Code[20]]; CustDiscGroupCode: Code[20]; ForceDistinctPrice: Boolean)
    var
        PeriodDiscount: Record "NPR Period Discount";
        PeriodDiscountLine: Record "NPR Period Discount Line";
        Item: Record Item;
        Idx: Integer;
        CampaignPrice: Decimal;
    begin
        // Follow NPR Campaign Discount Card (6014453) lifecycle: +New (auto No. Series, Await), page-editable fields via Validate/Insert(true).
        // Note: Location Code is not exposed on NPR Campaign Discount; store filtering uses Disc. Store Group Code or blank.
        PeriodDiscount.Init();
        PeriodDiscount.Insert(true);
        PeriodDiscount.Validate("Starting Date", Today() - 7);
        PeriodDiscount.Validate("Ending Date", Today() + 7);
        PeriodDiscount.Validate("Block Custom Disc.", _Rand.ChancePct(25));
        if _Rand.ChancePct(30) then
            PeriodDiscount.Validate("Customer Disc. Group Filter", CustDiscGroupCode);

        if _Rand.ChancePct(70) then
            PeriodDiscount.Validate("Period Type", PeriodDiscount."Period Type"::"Every Day")
        else begin
            PeriodDiscount.Validate("Period Type", PeriodDiscount."Period Type"::Weekly);
            PeriodDiscount.Validate(Monday, true);
            PeriodDiscount.Validate(Tuesday, true);
            PeriodDiscount.Validate(Wednesday, true);
            PeriodDiscount.Validate(Thursday, true);
            PeriodDiscount.Validate(Friday, true);
            PeriodDiscount.Validate(Saturday, true);
            PeriodDiscount.Validate(Sunday, true);
        end;
        PeriodDiscount.Modify(true);

        for Idx := 1 to ItemNos.Count() do begin
            Item.Get(ItemNos.Get(Idx));
            if ForceDistinctPrice then
                CampaignPrice := Round(Item."Unit Price" * 0.5 + 0.17, 0.01)
            else
                CampaignPrice := _Rand.NextFuzzyAmount(Item."Unit Price");
            if CampaignPrice > 9999999 then
                CampaignPrice := 9999999;

            PeriodDiscountLine.Init();
            PeriodDiscountLine.Code := PeriodDiscount.Code;
            PeriodDiscountLine.Validate("Item No.", Item."No.");
            PeriodDiscountLine.Validate("Campaign Unit Price", CampaignPrice);
            if PeriodDiscountLine.Insert(true) then
                _Rand.LogStep(
                    StrSubstNo(
                        'PeriodDisc %1 (item=%2, itemPrice=%3, inclVAT=%4, campPrice=%5, custGrp=%6)',
                        PeriodDiscount.Code, Item."No.", Item."Unit Price", Item."Price Includes VAT",
                        CampaignPrice, PeriodDiscount."Customer Disc. Group Filter"));
        end;

        PeriodDiscount.Validate(Status, PeriodDiscount.Status::Active);
        PeriodDiscount.Modify(true);
    end;

    [MessageHandler]
    procedure IgnoreInfoMessageHandler(MessageText: Text[1024])
    begin
        // Acknowledge overlapping-campaign informational message from NPR Period Discount Status OnValidate.
    end;
}
