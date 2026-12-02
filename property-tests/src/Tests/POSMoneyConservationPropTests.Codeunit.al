codeunit 87105 "NPR Prop Money Conservation"
{
    // Property Suite 6: POS Money Conservation & Algebraic Return Inverse Invariants
    //
    // Invariant A (Conservation of Money):
    //   Across arbitrary multi-line baskets, discounts, partial payments, and overpayments,
    //   the active sale's balance always equals Sum(Sales Lines) - Sum(Payment Lines), and
    //   once completed into an NPR POS Entry, Sum(POS Entry Sales Line Amount Incl. VAT)
    //   always equals Sum(POS Entry Payment Line Amount) within rounding tolerance.
    //
    // Invariant B (Sale + Exact Return Inverse):
    //   Selling a randomized multi-item basket and posting an exact opposing return sale
    //   (negated quantities with identical prices/discounts) must net to 0 Item Ledger Entry
    //   quantity per item and 0 net sales amount across both POS Entries.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    procedure ActiveAndCompletedSale_AlwaysConservesMoney()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        EFTPaymentMethod: Record "NPR POS Payment Method";
        Item: Record Item;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        POSEntryPaymentLine: Record "NPR POS Entry Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        EFTTestMockIntegration: Codeunit "NPR EFT Test Mock Integrat.";
        ItemNos: List of [Code[20]];
        TrialNo: Integer;
        Idx: Integer;
        SplitPaymentCount: Integer;
        SaleAmount: Decimal;
        PaidAmount: Decimal;
        ReturnAmount: Decimal;
        Subtotal: Decimal;
        SumNonPayLines: Decimal;
        SumPayLines: Decimal;
        FirstPayAmt: Decimal;
        FinalPayAmt: Decimal;
        SaleEnded: Boolean;
        Ok: Boolean;
    begin
        // [PROPERTY] Across 25 randomized multi-line sales with discounts and split/overpayments,
        // active-sale balances and completed POS Entry sales vs payment totals strictly conserve money.
        _Rand.InitFromRunnerSeed();
        _Harness.CleanAllDiscountSetups();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);
        _Harness.CreatePaymentMethod(EFTPaymentMethod, POSStore, POSPostingProfile, EFTPaymentMethod."Processing Type"::EFT, 0.01);
        _Harness.CreateMockEFTSetup(POSUnit."No.", EFTPaymentMethod.Code);
        BindSubscription(EFTTestMockIntegration);
        EFTTestMockIntegration.SetCreateRequestHandler(0);
        EFTTestMockIntegration.SetDeviceResponseHandler(0);
        EFTTestMockIntegration.SetPaymentConfirmationHandler(0);

        for TrialNo := 1 to 25 do begin
            Clear(ItemNos);
            _Rand.ResetTrace(TrialNo, 'MoneyConservation');

            for Idx := 1 to _Rand.PickInt(2, 4) do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile, _Rand.NextUnitPrice(false), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, false);
                ItemNos.Add(Item."No.");
            end;

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            for Idx := 1 to _Rand.PickInt(2, 5) do begin
                Ok := _Harness.TryAddItemLine(
                    _POSSession, ItemNos.Get(_Rand.PickInt(1, ItemNos.Count())), _Rand.NextSignedQuantity(false, 20), '', 0);
                _Assert.IsTrue(Ok, StrSubstNo('AddItem failed: %1\%2', GetLastErrorText(), _Rand.FormatTrace()));

                if _Rand.ChancePct(35) and _Harness.PickRandomItemSaleLine(_POSSession, _Rand, SaleLinePOS) then
                    _Harness.TryApplyManualDiscount(_POSSession, SaleLinePOS."Line No.", 6, _Rand.NextDiscountPct(), 0, 1);

                // Verify active sale balance equation after every basket mutation.
                AssertActiveSaleEquation(SumNonPayLines, SumPayLines, SaleAmount, PaidAmount, ReturnAmount, Subtotal);
            end;

            SaleEnded := false;
            Clear(POSEntry);
            if Subtotal = 0 then
                _Harness.TryEndZeroBalanceSale(_POSSession, POSEntry, SaleEnded)
            else begin
                FirstPayAmt := 0;
                if (Subtotal > 2) and _Rand.ChancePct(50) then begin
                    FirstPayAmt := Round(Subtotal * _Rand.NextDecimal(0.15, 0.65, 2), 0.01);
                    if (FirstPayAmt > 0) and (FirstPayAmt < Subtotal) then begin
                        Ok := _Harness.TryPayAndEndSale(_POSSession, EFTPaymentMethod.Code, FirstPayAmt, POSEntry, SaleEnded);
                        _Rand.LogStep(StrSubstNo('PartialEFT(%1) -> ok=%2, ended=%3, err=%4', FirstPayAmt, Ok, SaleEnded, GetLastErrorText()));
                        _Assert.IsTrue(Ok, StrSubstNo('Mock EFT partial payment failed: %1\%2', GetLastErrorText(), _Rand.FormatTrace()));
                        SplitPaymentCount += 1;
                        if not SaleEnded then
                            AssertActiveSaleEquation(SumNonPayLines, SumPayLines, SaleAmount, PaidAmount, ReturnAmount, Subtotal);
                    end;
                end;

                if not SaleEnded then begin
                    FinalPayAmt := Subtotal;
                    if (FinalPayAmt > 0) and _Rand.ChancePct(30) then
                        FinalPayAmt += _Rand.PickInt(1, 25);
                    Ok := _Harness.TryPayAndEndSale(_POSSession, CashPaymentMethod.Code, FinalPayAmt, POSEntry, SaleEnded);
                    _Rand.LogStep(StrSubstNo('FinalCash(%1) -> ok=%2, ended=%3, err=%4', FinalPayAmt, Ok, SaleEnded, GetLastErrorText()));
                end;
            end;

            _Assert.IsTrue(
                SaleEnded,
                StrSubstNo('Sale with covering payment did not end (Subtotal=%1, err=%2).\%3', Subtotal, GetLastErrorText(), _Rand.FormatTrace()));

            POSEntrySalesLine.Reset();
            POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
            POSEntrySalesLine.CalcSums("Amount Incl. VAT (LCY)");

            POSEntryPaymentLine.Reset();
            POSEntryPaymentLine.SetRange("POS Entry No.", POSEntry."Entry No.");
            POSEntryPaymentLine.CalcSums("Amount (LCY)");

            // Both POS Entry sales line Amount Incl. VAT (LCY) and payment line Amount (LCY) share the same sign
            // (positive for sales, negative for refunds).
            if Abs(POSEntrySalesLine."Amount Incl. VAT (LCY)" - POSEntryPaymentLine."Amount (LCY)") > 0.01 then
                _Assert.Fail(
                    StrSubstNo(
                        'MONEY CONSERVATION VIOLATED on POS Entry %1: Sum(SalesLine Amt Incl VAT)=%2, Sum(PaymentLine Amt)=%3 (diff=%4 != 0).\%5',
                        POSEntry."Entry No.", POSEntrySalesLine."Amount Incl. VAT (LCY)", POSEntryPaymentLine."Amount (LCY)",
                        POSEntrySalesLine."Amount Incl. VAT (LCY)" - POSEntryPaymentLine."Amount (LCY)", _Rand.FormatTrace()));

            _Harness.AssertPOSEntryPostsToItemAndGL(POSEntry, _Rand);

            Commit();
        end;

        _Assert.IsTrue(SplitPaymentCount > 0, 'Expected at least one split EFT+Cash payment trial to run.');
    end;

    [Test]
    procedure SaleFollowedByExactReturn_NetsToZeroInventoryAndMoney()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        Item: Record Item;
        SalePOSEntry: Record "NPR POS Entry";
        ReturnPOSEntry: Record "NPR POS Entry";
        SaleLinePOS: Record "NPR POS Sale Line";
        ItemLedgerEntry: Record "Item Ledger Entry";
        POSSale: Codeunit "NPR POS Sale";
        BasketItems: List of [Code[20]];
        BasketQtys: List of [Decimal];
        BasketDiscPcts: List of [Decimal];
        TrialNo: Integer;
        Idx: Integer;
        LineCount: Integer;
        Qty: Decimal;
        DiscPct: Decimal;
        SaleTotal: Decimal;
        ReturnTotal: Decimal;
        SaleEnded: Boolean;
        ReturnEnded: Boolean;
        Ok: Boolean;
    begin
        // [PROPERTY] Across 20 randomized baskets, selling items with discounts and then returning
        // the exact same items/quantities/discounts nets to 0 Item Ledger Entry quantity per item
        // and 0 net monetary amount across the two posted POS Entries.
        _Rand.InitFromRunnerSeed();
        _Harness.CleanAllDiscountSetups();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);

        for TrialNo := 1 to 20 do begin
            Clear(BasketItems);
            Clear(BasketQtys);
            Clear(BasketDiscPcts);
            _Rand.ResetTrace(TrialNo, 'SalePlusExactReturnInverse');

            LineCount := _Rand.PickInt(1, 4);
            for Idx := 1 to LineCount do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile, _Rand.NextUnitPrice(false), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, false);
                Qty := _Rand.NextPositiveQuantity(false);
                if _Rand.ChancePct(50) then
                    DiscPct := _Rand.NextDiscountPct()
                else
                    DiscPct := 0;

                BasketItems.Add(Item."No.");
                BasketQtys.Add(Qty);
                BasketDiscPcts.Add(DiscPct);
                _Rand.LogStep(StrSubstNo('Basket[%1]: Item=%2, Price=%3, InclVAT=%4, Qty=%5, DiscPct=%6', Idx, Item."No.", Item."Unit Price", Item."Price Includes VAT", Qty, DiscPct));
            end;

            // Forward sale
            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);
            for Idx := 1 to LineCount do begin
                Ok := _Harness.TryAddItemLine(_POSSession, BasketItems.Get(Idx), BasketQtys.Get(Idx), '', 0);
                _Assert.IsTrue(Ok, StrSubstNo('Forward AddItem failed: %1\%2', GetLastErrorText(), _Rand.FormatTrace()));
                if BasketDiscPcts.Get(Idx) > 0 then begin
                    FindLastSaleLine(SaleLinePOS);
                    _Harness.TryApplyManualDiscount(_POSSession, SaleLinePOS."Line No.", 6, BasketDiscPcts.Get(Idx), 0, 1);
                end;
            end;
            SaleTotal := _Harness.GetCurrentSaleTotal(_POSSession);
            if SaleTotal = 0 then
                _Harness.TryEndZeroBalanceSale(_POSSession, SalePOSEntry, SaleEnded)
            else
                _Harness.TryPayAndEndSale(_POSSession, CashPaymentMethod.Code, SaleTotal, SalePOSEntry, SaleEnded);
            _Assert.IsTrue(SaleEnded, StrSubstNo('Forward sale did not end (total=%1).\%2', SaleTotal, _Rand.FormatTrace()));
            _Harness.AssertPOSEntryPostsToItemAndGL(SalePOSEntry, _Rand);

            // Opposing return sale
            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);
            for Idx := 1 to LineCount do begin
                Ok := _Harness.TryAddItemLine(_POSSession, BasketItems.Get(Idx), -BasketQtys.Get(Idx), '', 0);
                _Assert.IsTrue(Ok, StrSubstNo('Return AddItem failed: %1\%2', GetLastErrorText(), _Rand.FormatTrace()));
                if BasketDiscPcts.Get(Idx) > 0 then begin
                    FindLastSaleLine(SaleLinePOS);
                    _Harness.TryApplyManualDiscount(_POSSession, SaleLinePOS."Line No.", 6, BasketDiscPcts.Get(Idx), 0, 1);
                end;
            end;
            ReturnTotal := _Harness.GetCurrentSaleTotal(_POSSession);
            if ReturnTotal = 0 then
                _Harness.TryEndZeroBalanceSale(_POSSession, ReturnPOSEntry, ReturnEnded)
            else
                _Harness.TryPayAndEndSale(_POSSession, CashPaymentMethod.Code, ReturnTotal, ReturnPOSEntry, ReturnEnded);
            _Assert.IsTrue(ReturnEnded, StrSubstNo('Return sale did not end (total=%1).\%2', ReturnTotal, _Rand.FormatTrace()));
            _Harness.AssertPOSEntryPostsToItemAndGL(ReturnPOSEntry, _Rand);

            // Algebraic inverse checks: net total = 0 and net inventory per item = 0.
            if Abs(SaleTotal + ReturnTotal) > 0.01 then
                _Assert.Fail(
                    StrSubstNo(
                        'RETURN INVERSE MONEY VIOLATION: SaleTotal=%1, ReturnTotal=%2 (net=%3 != 0).\%4',
                        SaleTotal, ReturnTotal, SaleTotal + ReturnTotal, _Rand.FormatTrace()));

            for Idx := 1 to LineCount do begin
                ItemLedgerEntry.Reset();
                ItemLedgerEntry.SetRange("Item No.", BasketItems.Get(Idx));
                ItemLedgerEntry.CalcSums(Quantity);
                if ItemLedgerEntry.Quantity <> 0 then
                    _Assert.Fail(
                        StrSubstNo(
                            'RETURN INVERSE INVENTORY VIOLATION: Item %1 net ILE Quantity = %2 (expected 0).\%3',
                            BasketItems.Get(Idx), ItemLedgerEntry.Quantity, _Rand.FormatTrace()));
            end;

            Commit();
        end;
    end;

    local procedure AssertActiveSaleEquation(var SumNonPayLines: Decimal; var SumPayLines: Decimal; var SaleAmount: Decimal; var PaidAmount: Decimal; var ReturnAmount: Decimal; var Subtotal: Decimal)
    var
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        SumNonPayLines := 0;
        SumPayLines := 0;
        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        if SaleLinePOS.FindSet() then
            repeat
                if SaleLinePOS."Line Type" = SaleLinePOS."Line Type"::"POS Payment" then
                    SumPayLines += SaleLinePOS."Amount Including VAT"
                else
                    SumNonPayLines += SaleLinePOS."Amount Including VAT";
            until SaleLinePOS.Next() = 0;

        _Harness.GetCurrentSaleBalance(_POSSession, SaleAmount, PaidAmount, ReturnAmount, Subtotal);

        if Abs(SaleAmount - SumNonPayLines) > 0.01 then
            _Assert.Fail(
                StrSubstNo(
                    'ACTIVE SALE BALANCE VIOLATION: CalculateBalance SaleAmount=%1 != Sum(NonPayLines)=%2.\%3',
                    SaleAmount, SumNonPayLines, _Rand.FormatTrace()));

        if Abs(PaidAmount - SumPayLines) > 0.01 then
            _Assert.Fail(
                StrSubstNo(
                    'ACTIVE SALE PAYMENT VIOLATION: CalculateBalance PaidAmount=%1 != Sum(PayLines)=%2.\%3',
                    PaidAmount, SumPayLines, _Rand.FormatTrace()));

        if Abs(Subtotal - (SaleAmount - PaidAmount)) > 0.01 then
            _Assert.Fail(
                StrSubstNo(
                    'ACTIVE SALE SUBTOTAL VIOLATION: Subtotal=%1 != SaleAmount(%2) - PaidAmount(%3).\%4',
                    Subtotal, SaleAmount, PaidAmount, _Rand.FormatTrace()));
    end;

    local procedure FindLastSaleLine(var SaleLinePOS: Record "NPR POS Sale Line")
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        SaleLinePOS.FindLast();
    end;
}
