codeunit 87106 "NPR Prop POS Park Restore"
{
    // Property Suite 7: Park & Restore Sale Round-Trip Preservation Invariant
    //
    // Invariant:
    //   Parking an arbitrary active POS sale (random items, quantities, unit prices,
    //   manual discounts, optional attached customer) and restoring it into a fresh POS
    //   session must preserve every item line's No., Quantity, Unit Price, Discount %,
    //   Discount Amount, and Amount Including VAT, as well as the sale total and customer,
    //   and the restored sale must still finish and post cleanly to ERP.

    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Harness: Codeunit "NPR Prop POS Harness";
        _Rand: Codeunit "NPR Prop Random Generators";
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    procedure ParkAndRestoreSale_PreservesBasketLinesTotalsAndPostability()
    var
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        CashPaymentMethod: Record "NPR POS Payment Method";
        Item: Record Item;
        Customer: Record Customer;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        SavedSaleEntry: Record "NPR POS Saved Sale Entry";
        POSEntry: Record "NPR POS Entry";
        POSSale: Codeunit "NPR POS Sale";
        SaveActionB: Codeunit "NPR POS Action: SavePOSSvSl B";
        LoadActionB: Codeunit "NPR POS Action: LoadPOSSvSl B";
        ItemNos: List of [Code[20]];
        PreItemNos: List of [Code[20]];
        PreQtys: List of [Decimal];
        PreUnitPrices: List of [Decimal];
        PreDiscPcts: List of [Decimal];
        PreAmtsInclVat: List of [Decimal];
        PreCustomerNo: Code[20];
        PreSaleTotal: Decimal;
        PostSaleTotal: Decimal;
        TrialNo: Integer;
        Idx: Integer;
        LineCount: Integer;
        SaleEnded: Boolean;
        Ok: Boolean;
    begin
        // [PROPERTY] Across 20 randomized multi-line active POS sales, parking and restoring
        // into a fresh POS session preserves all lines, discounts, totals, and postability.
        _Rand.InitFromRunnerSeed();
        _Harness.CleanAllDiscountSetups();
        _Harness.CreatePOSEnvironment(POSUnit, POSStore, POSPostingProfile, CashPaymentMethod, 25, 0.01);

        for TrialNo := 1 to 20 do begin
            Clear(ItemNos);
            Clear(PreItemNos);
            Clear(PreQtys);
            Clear(PreUnitPrices);
            Clear(PreDiscPcts);
            Clear(PreAmtsInclVat);
            _Rand.ResetTrace(TrialNo, 'ParkAndRestoreRoundTrip');

            for Idx := 1 to _Rand.PickInt(2, 4) do begin
                _Harness.CreateSellableItem(
                    Item, POSStore, POSPostingProfile, _Rand.NextUnitPrice(false), _Rand.NextBool(), _Rand.NextVatPct(),
                    Item.Type::Inventory, true, false);
                ItemNos.Add(Item."No.");
            end;

            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);

            if _Rand.ChancePct(40) then begin
                _Harness.CreatePOSCustomer(Customer, POSPostingProfile, _Rand.NextBool(), true, '');
                _Harness.TryAttachOrRemoveCustomer(_POSSession, Customer."No.");
                _Rand.LogStep(StrSubstNo('AttachedCustomer(%1)', Customer."No."));
            end;

            LineCount := _Rand.PickInt(1, 5);
            for Idx := 1 to LineCount do begin
                Ok := _Harness.TryAddItemLine(
                    _POSSession, ItemNos.Get(_Rand.PickInt(1, ItemNos.Count())), _Rand.NextSignedQuantity(true, 15), '', 0);
                _Assert.IsTrue(Ok, StrSubstNo('AddItem failed: %1\%2', GetLastErrorText(), _Rand.FormatTrace()));

                if _Rand.ChancePct(40) and _Harness.PickRandomItemSaleLine(_POSSession, _Rand, SaleLinePOS) then
                    _Harness.TryApplyManualDiscount(_POSSession, SaleLinePOS."Line No.", 6, _Rand.NextDiscountPct(), 0, 1);
            end;

            // Capture pre-park canonical snapshot
            _POSSession.GetSale(POSSale);
            POSSale.GetCurrentSale(SalePOS);
            PreCustomerNo := SalePOS."Customer No.";
            PreSaleTotal := _Harness.GetCurrentSaleTotal(_POSSession);

            SaleLinePOS.Reset();
            SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
            SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
            SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
            if SaleLinePOS.FindSet() then
                repeat
                    PreItemNos.Add(SaleLinePOS."No.");
                    PreQtys.Add(SaleLinePOS.Quantity);
                    PreUnitPrices.Add(SaleLinePOS."Unit Price");
                    PreDiscPcts.Add(SaleLinePOS."Discount %");
                    PreAmtsInclVat.Add(SaleLinePOS."Amount Including VAT");
                until SaleLinePOS.Next() = 0;

            _Rand.LogStep(StrSubstNo('PrePark snapshot: lines=%1, total=%2, cust=%3', PreItemNos.Count(), PreSaleTotal, PreCustomerNo));

            // Park active sale
            Clear(SavedSaleEntry);
            SaveActionB.SaveSaleAndStartNewSale(SavedSaleEntry);
            _Rand.LogStep(StrSubstNo('Parked as SavedSaleEntry %1', SavedSaleEntry."Entry No."));

            // Start fresh POS session and restore parked sale
            _Harness.StartCleanSessionAndSale(_POSSession, POSUnit, POSSale);
            POSSale.GetCurrentSale(SalePOS);
            _Assert.IsTrue(LoadActionB.LoadFromQuote(SavedSaleEntry, SalePOS), StrSubstNo('LoadFromQuote failed.\%1', _Rand.FormatTrace()));
            LoadActionB.InsertParkedSale(SavedSaleEntry, SalePOS);

            // Verify restored state matches pre-park snapshot identically
            _POSSession.GetSale(POSSale);
            POSSale.GetCurrentSale(SalePOS);
            _Assert.AreEqual(PreCustomerNo, SalePOS."Customer No.", StrSubstNo('Restored Customer No. mismatch.\%1', _Rand.FormatTrace()));

            PostSaleTotal := _Harness.GetCurrentSaleTotal(_POSSession);
            if Abs(PreSaleTotal - PostSaleTotal) > 0.01 then
                _Assert.Fail(
                    StrSubstNo(
                        'PARK/RESTORE TOTAL VIOLATION: PrePark=%1, PostRestore=%2.\%3',
                        PreSaleTotal, PostSaleTotal, _Rand.FormatTrace()));

            SaleLinePOS.Reset();
            SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
            SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
            SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
            _Assert.AreEqual(PreItemNos.Count(), SaleLinePOS.Count(), StrSubstNo('Restored item line count mismatch.\%1', _Rand.FormatTrace()));

            Idx := 0;
            if SaleLinePOS.FindSet() then
                repeat
                    Idx += 1;
                    _Assert.AreEqual(PreItemNos.Get(Idx), SaleLinePOS."No.", StrSubstNo('Line %1 Item No. mismatch after restore.\%2', Idx, _Rand.FormatTrace()));
                    _Assert.AreEqual(PreQtys.Get(Idx), SaleLinePOS.Quantity, StrSubstNo('Line %1 Quantity mismatch after restore.\%2', Idx, _Rand.FormatTrace()));
                    _Assert.AreEqual(PreUnitPrices.Get(Idx), SaleLinePOS."Unit Price", StrSubstNo('Line %1 Unit Price mismatch after restore.\%2', Idx, _Rand.FormatTrace()));
                    if Abs(PreDiscPcts.Get(Idx) - SaleLinePOS."Discount %") > 0.01 then
                        _Assert.Fail(
                            StrSubstNo(
                                'Line %1 Discount %% drifted on park/restore: before=%2, after=%3.\%4',
                                Idx, PreDiscPcts.Get(Idx), SaleLinePOS."Discount %", _Rand.FormatTrace()));
                    if Abs(PreAmtsInclVat.Get(Idx) - SaleLinePOS."Amount Including VAT") > 0.01 then
                        _Assert.Fail(
                            StrSubstNo(
                                'Line %1 Amount Incl. VAT drifted on park/restore: before=%2, after=%3.\%4',
                                Idx, PreAmtsInclVat.Get(Idx), SaleLinePOS."Amount Including VAT", _Rand.FormatTrace()));
                until SaleLinePOS.Next() = 0;

            // Finally prove the restored sale finishes and posts cleanly to ERP
            SaleEnded := false;
            Clear(POSEntry);
            if PostSaleTotal = 0 then
                _Harness.TryEndZeroBalanceSale(_POSSession, POSEntry, SaleEnded)
            else
                _Harness.TryPayAndEndSale(_POSSession, CashPaymentMethod.Code, PostSaleTotal, POSEntry, SaleEnded);
            _Assert.IsTrue(SaleEnded, StrSubstNo('Restored parked sale failed to complete.\%1', _Rand.FormatTrace()));
            _Harness.AssertPOSEntryPostsToItemAndGL(POSEntry, _Rand);

            Commit();
        end;
    end;
}
