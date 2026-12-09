codeunit 85691 "NPR POS Action End Sale Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _Initialized: Boolean;
        _POSUnit: Record "NPR POS Unit";
        _POSStore: Record "NPR POS Store";
        _POSSession: Codeunit "NPR POS Session";

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleWithUnpaidBalanceKeepsActiveSaleWhenSelectViewIsTrue()
    var
        Item: Record Item;
        ItemReference: Record "Item Reference";
        OrigSalePOS: Record "NPR POS Sale";
        CurrentSalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
        POSViewProfile: Record "NPR POS View Profile";
        POSSale: Codeunit "NPR POS Sale";
        POSActionEndSaleB: Codeunit "NPR POS Action End Sale B";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        Success: Boolean;
    begin
        // [GIVEN] An active POS sale with After End-of-Sale View = INITIAL_SALE_VIEW and an unpaid item line
        LibraryPOSMock.InitializeData(_Initialized, _POSUnit, _POSStore);
        SetAfterEndOfSaleView(_POSUnit, POSViewProfile."After End-of-Sale View"::INITIAL_SALE_VIEW);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        LibraryPOSMock.CreateItemLine(_POSSession, Item, ItemReference, 0, 1, 10.00, '', '', '');

        POSSale.GetCurrentSale(OrigSalePOS);

        // [WHEN] EndSale is invoked with StartNewSale = false, EndSaleWithBalancing = false, SelectViewForEndOfSale = true
        Success := POSActionEndSaleB.EndSale(POSSale, _POSSession, false, '', false, true);

        // [THEN] EndSale returns false, does not abandon the unpaid sale for a new empty sale, and creates no POS Entry
        _Assert.IsFalse(Success, 'EndSale must return false when the sale has an unpaid balance.');

        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(CurrentSalePOS);
        _Assert.AreEqual(OrigSalePOS.SystemId, CurrentSalePOS.SystemId, 'Failed EndSale must keep the original active sale.');
        _Assert.AreEqual(OrigSalePOS."Sales Ticket No.", CurrentSalePOS."Sales Ticket No.", 'Failed EndSale must not start a new ticket.');

        SaleLinePOS.SetRange("Register No.", CurrentSalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", CurrentSalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        _Assert.AreEqual(1, SaleLinePOS.Count(), 'The unpaid item line must remain on the active sale.');

        POSEntry.SetRange("Document No.", OrigSalePOS."Sales Ticket No.");
        _Assert.IsTrue(POSEntry.IsEmpty(), 'No POS Entry should exist for an unpaid sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleWithUnpaidBalanceDoesNotSwitchToLoginView()
    var
        Item: Record Item;
        ItemReference: Record "Item Reference";
        OrigSalePOS: Record "NPR POS Sale";
        CurrentSalePOS: Record "NPR POS Sale";
        POSViewProfile: Record "NPR POS View Profile";
        POSSale: Codeunit "NPR POS Sale";
        CurrentView: Codeunit "NPR POS View";
        POSActionEndSaleB: Codeunit "NPR POS Action End Sale B";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        Success: Boolean;
    begin
        // [GIVEN] An active POS sale in Sale view with After End-of-Sale View = LOGIN_VIEW and an unpaid item line
        LibraryPOSMock.InitializeData(_Initialized, _POSUnit, _POSStore);
        SetAfterEndOfSaleView(_POSUnit, POSViewProfile."After End-of-Sale View"::LOGIN_VIEW);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        _POSSession.ChangeViewSale();
        _POSSession.GetCurrentView(CurrentView);
        _Assert.AreEqual(CurrentView.Type()::Sale, CurrentView.Type(), 'Precondition: session must be in Sale view.');
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        LibraryPOSMock.CreateItemLine(_POSSession, Item, ItemReference, 0, 1, 10.00, '', '', '');

        POSSale.GetCurrentSale(OrigSalePOS);

        // [WHEN] EndSale is invoked with StartNewSale = false, EndSaleWithBalancing = false, SelectViewForEndOfSale = true
        Success := POSActionEndSaleB.EndSale(POSSale, _POSSession, false, '', false, true);

        // [THEN] EndSale returns false, stays in Sale view (does not switch to Login view), and keeps the active sale
        _Assert.IsFalse(Success, 'EndSale must return false when the sale has an unpaid balance.');

        _POSSession.GetCurrentView(CurrentView);
        _Assert.AreEqual(CurrentView.Type()::Sale, CurrentView.Type(), 'Failed EndSale must keep the session in Sale view instead of switching to Login view.');

        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(CurrentSalePOS);
        _Assert.AreEqual(OrigSalePOS.SystemId, CurrentSalePOS.SystemId, 'Failed EndSale must keep the original active sale.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure EndSaleWithZeroBalanceSelectsEndOfSaleViewWhenStartNewIsFalse()
    var
        Item: Record Item;
        ItemReference: Record "Item Reference";
        OrigSalePOS: Record "NPR POS Sale";
        CurrentSalePOS: Record "NPR POS Sale";
        POSEntry: Record "NPR POS Entry";
        POSViewProfile: Record "NPR POS View Profile";
        POSSale: Codeunit "NPR POS Sale";
        POSActionEndSaleB: Codeunit "NPR POS Action End Sale B";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        Success: Boolean;
    begin
        // [GIVEN] An active zero-balance POS sale with After End-of-Sale View = INITIAL_SALE_VIEW
        LibraryPOSMock.InitializeData(_Initialized, _POSUnit, _POSStore);
        LibraryPOSMasterData.DontPrintReceiptOnSaleEnd(_POSUnit);
        SetAfterEndOfSaleView(_POSUnit, POSViewProfile."After End-of-Sale View"::INITIAL_SALE_VIEW);
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        LibraryPOSMock.CreateItemLine(_POSSession, Item, ItemReference, 0, 1, 10.00, '', '', '');
        LibraryPOSMock.CreateItemLine(_POSSession, Item, ItemReference, 0, -1, 10.00, '', '', '');

        POSSale.GetCurrentSale(OrigSalePOS);

        // [WHEN] EndSale is invoked with StartNewSale = false, EndSaleWithBalancing = false, SelectViewForEndOfSale = true
        Success := POSActionEndSaleB.EndSale(POSSale, _POSSession, false, '', false, true);

        // [THEN] EndSale succeeds, creates the POS Entry, and SelectViewForEndOfSale starts a new sale
        _Assert.IsTrue(Success, 'EndSale must return true for a zero-balance sale.');

        POSEntry.SetRange("Document No.", OrigSalePOS."Sales Ticket No.");
        _Assert.IsFalse(POSEntry.IsEmpty(), 'Completed zero-balance sale must create a POS Entry.');

        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(CurrentSalePOS);
        _Assert.IsFalse(IsNullGuid(CurrentSalePOS.SystemId), 'SelectViewForEndOfSale should start a new sale after completion.');
        _Assert.AreNotEqual(OrigSalePOS.SystemId, CurrentSalePOS.SystemId, 'New active sale must differ from the finished sale.');
    end;

    local procedure SetAfterEndOfSaleView(var POSUnit: Record "NPR POS Unit"; AfterEndOfSaleView: Option INITIAL_SALE_VIEW,LOGIN_VIEW)
    var
        POSViewProfile: Record "NPR POS View Profile";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        POSUnit.Get(POSUnit."No.");
        if POSUnit."POS View Profile" = '' then begin
            LibraryPOSMasterData.CreatePOSViewProfile(POSViewProfile);
            LibraryPOSMasterData.AssignPOSViewProfileToPOSUnit(POSUnit, POSViewProfile.Code);
        end else
            POSViewProfile.Get(POSUnit."POS View Profile");
        POSViewProfile.Validate("After End-of-Sale View", AfterEndOfSaleView);
        POSViewProfile.Modify(true);
    end;
}
