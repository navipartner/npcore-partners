codeunit 85110 "NPR POSAct:DeletePOSLine Tests"
{
    Subtype = Test;

    var
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        Assert: Codeunit Assert;
        POSSession: Codeunit "NPR POS Session";
        Initialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DeleteLine()
    var
        Item: Record Item;
        POSSaleLine: Codeunit "NPR POS Sale Line";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        POSSale: Codeunit "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        ActionDeleteLine: Codeunit "NPR POSAct:Delete POS Line-B";
    begin
        // [SCENARIO]
        //Delete Line
        // [Given] POS & Payment setup
        LibraryPOSMock.InitializeData(Initialized, POSUnit, POSStore);

        // [Given] Active POS session & sale
        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, POSUnit, POSSale);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, POSUnit, POSStore);
        LibraryPOSMock.CreateItemLine(POSSession, Item."No.", 1);

        POSSession.GetSaleLine(POSSaleLine);

        //[When]
        ActionDeleteLine.DeleteSaleLine(POSSaleLine);

        //[Then]
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        Assert.IsTrue(SaleLinePOS.IsEmpty, 'Line is not deleted.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DeletePaymentOnSplitBillView()
    var
        Item: Record Item;
        POSPaymentMethod: Record "NPR POS Payment Method";
        SalePOS: Record "NPR POS Sale";
        PaymentLinePOS: Record "NPR POS Sale Line";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        ActionDeleteLine: Codeunit "NPR POSAction: Delete POS Line";
        FrontEnd: Codeunit "NPR POS Front End Management";
        Context: Codeunit "NPR POS JSON Helper";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSetup: Codeunit "NPR POS Setup";
    begin
        // [SCENARIO] On the split-bill view the delete line action removes the selected payment
        // [GIVEN] A sale with one item and a part payment, shown on the split-bill view
        LibraryPOSMock.InitializeData(Initialized, POSUnit, POSStore);
        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, POSUnit, POSSale);
        LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, POSUnit, POSStore);
        LibraryPOSMasterData.CreatePOSPaymentMethod(POSPaymentMethod, POSPaymentMethod."Processing Type"::CASH, '', false);
        LibraryPOSMock.CreateItemLine(POSSession, Item."No.", 1);
        Assert.IsFalse(LibraryPOSMock.PayAndTryEndSaleAndStartNew(POSSession, POSPaymentMethod.Code, 1, ''), 'A part payment must not end the sale.');
        POSSession.ChangeViewSplitBill();
        POSSale.GetCurrentSale(SalePOS);
        PaymentLinePOS.SetRange("Register No.", SalePOS."Register No.");
        PaymentLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        PaymentLinePOS.SetRange("Line Type", PaymentLinePOS."Line Type"::"POS Payment");
        PaymentLinePOS.FindFirst();

        // [WHEN] The delete line action runs with that payment selected
        POSSession.GetFrontEnd(FrontEnd, true);
        POSSession.GetSaleLine(POSSaleLine);
        POSSession.GetPaymentLine(POSPaymentLine);
        POSSession.GetSetup(POSSetup);
        POSPaymentLine.SetPosition(PaymentLinePOS.GetPosition());
        ActionDeleteLine.RunWorkflow('deleteLineAfterPreWorkflows', Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup);

        // [THEN] The payment is gone
        Assert.IsTrue(PaymentLinePOS.IsEmpty(), 'The payment is not deleted.');
    end;
}