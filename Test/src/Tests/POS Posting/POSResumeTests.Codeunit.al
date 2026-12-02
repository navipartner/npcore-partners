codeunit 85026 "NPR POS Resume Tests"
{
    // [Feature] Test that POS resume sale works when logging in.
    Subtype = Test;

    var
        _Initialized: Boolean;
        _POSUnit: Record "NPR POS Unit";
        _POSPaymentMethod: Record "NPR POS Payment Method";
        _POSSession: Codeunit "NPR POS Session";
        _POSStore: Record "NPR POS Store";
        _POSSetup: Record "NPR POS Setup";

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ResumeDialogHandler')]
    procedure CrashAndResume()
    var
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        Item: Record Item;
        POSSale: Codeunit "NPR POS Sale";
        POSFrontEnd: Codeunit "NPR POS Front End Management";
        POSSetup: Codeunit "NPR POS Setup";
        PreviousSaleSystemId: Guid;
        PreviousSaleLineSystemId: Guid;
        PreviousSalesTicketNo: Text;
        POSActionLogin: Codeunit "NPR POS Action - Login-B";
    begin
        // [Given] POS & Payment setup
        InitializeData();

        // [Given] Active POS session & sale        
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);

        // [Given] Item line worth 10 LCY
        NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        Item."Unit Price" := 10;
        Item.Modify;
        NPRLibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.FindFirst();
        PreviousSaleLineSystemId := SaleLinePOS.SystemId;
        PreviousSaleSystemId := SalePOS.SystemId;
        PreviousSalesTicketNo := SalePOS."Sales Ticket No.";

        // [Given] A crashed session when a sale was active
        _POSSession.ClearAll();
        Clear(_POSSession);

        // [When] Using the login action to enter a new sale and confirming the prompt to resume previous sale
        InitializeData();
        NPRLibraryPOSMock.InitializePOSSession(_POSSession, _POSUnit);
        _POSSession.GetFrontEnd(POSFrontEnd, true);
        _POSSession.GetSetup(POSSetup);
        POSActionLogin.StartPOS(_POSSession);

        // [Then] Correct data is resumed
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SalePOS.TestField("Sales Ticket No.", PreviousSalesTicketNo);
        SalePOS.TestField(SystemId, PreviousSaleSystemId);
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.FindFirst();
        SaleLinePOS.TestField(SystemId, PreviousSaleLineSystemId);
        SaleLinePOS.TestField("No.", Item."No.");
        SaleLinePOS.TestField("Unit Price", Item."Unit Price");
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('ResumeDialogHandler,ResumeMessageHandler')]
    procedure CrashAndResumeFromPreviousDateWithPaymentLine()
    var
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        Assert: Codeunit Assert;
        SalePOS: Record "NPR POS Sale";
        UnfinishedSalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSavedSaleEntry: Record "NPR POS Saved Sale Entry";
        Item: Record Item;
        POSSale: Codeunit "NPR POS Sale";
        POSFrontEnd: Codeunit "NPR POS Front End Management";
        POSSetup: Codeunit "NPR POS Setup";
        POSRefreshPaymentLine: Codeunit "NPR POS Refresh Payment Line";
        POSActionLogin: Codeunit "NPR POS Action - Login-B";
        PaymentLineRows: Dictionary of [Text, Text];
        PaymentLineRow: JsonObject;
        DeletedToken: JsonToken;
        PaymentLineRowText: Text;
        PreviousPaymentLineSystemId: Guid;
        PreviousSalesTicketNo: Code[20];
    begin
        // [SCENARIO] A sale started on an earlier date resumes under a new ticket, and its payment line reaches the POS screen as an existing line
        // [Given] POS & Payment setup, with no unfinished sale left on the POS unit
        InitializeData();
        UnfinishedSalePOS.SetRange("Register No.", _POSUnit."No.");
        UnfinishedSalePOS.DeleteAll(true);

        // [Given] Active POS session & sale
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(SalePOS);

        // [Given] Item line worth 10 LCY and a cash payment of 5 LCY, so the sale stays open
        NPRLibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        Item."Unit Price" := 10;
        Item.Modify();
        NPRLibraryPOSMock.CreateItemLine(_POSSession, Item."No.", 1);
        Assert.IsFalse(NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, 5, ''), 'Sale should not end when paying less than the total');
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::"POS Payment");
        SaleLinePOS.FindFirst();
        PreviousPaymentLineSystemId := SaleLinePOS.SystemId;

        // [Given] The sale was started yesterday
        SalePOS.Get(SalePOS."Register No.", SalePOS."Sales Ticket No.");
        SalePOS.Date := CalcDate('<-1D>', Today());
        SalePOS.Modify();
        PreviousSalesTicketNo := SalePOS."Sales Ticket No.";

        // [Given] A crashed session when the sale was active

        // [When] Using the login action with the payment line refresh bound, as in a POS method call, and confirming the prompt to resume the previous sale
        InitializeData();
        NPRLibraryPOSMock.InitializePOSSession(_POSSession, _POSUnit);
        _POSSession.GetFrontEnd(POSFrontEnd, true);
        BindSubscription(POSRefreshPaymentLine);
        POSActionLogin.StartPOS(_POSSession);

        // [Then] The sale is resumed under a new ticket with its payment line and item line
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        Assert.AreNotEqual(PreviousSalesTicketNo, SalePOS."Sales Ticket No.", 'A sale from a previous date must be resumed under a new ticket');
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.FindFirst();
        SaleLinePOS.TestField(SystemId, PreviousPaymentLineSystemId);
        SaleLinePOS.TestField("Amount Including VAT", 5);
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        SaleLinePOS.FindFirst();
        SaleLinePOS.TestField("No.", Item."No.");

        // [Then] The POS screen receives the payment line as an existing line, not as a deleted one
        PaymentLineRows := POSRefreshPaymentLine.GetRows();
        Assert.IsTrue(PaymentLineRows.Get(Format(PreviousPaymentLineSystemId, 0, 4).ToLower(), PaymentLineRowText), 'The payment line must be in the refresh data for the POS screen');
        PaymentLineRow.ReadFrom(PaymentLineRowText);
        PaymentLineRow.Get('deleted', DeletedToken);
        Assert.IsFalse(DeletedToken.AsValue().AsBoolean(), 'The payment line must reach the POS screen as an existing line');

        // [Then] The POS saved sale created when the old sale was parked is used up
        POSSavedSaleEntry.SetRange("Register No.", _POSUnit."No.");
        POSSavedSaleEntry.SetRange("Sales Ticket No.", PreviousSalesTicketNo);
        Assert.RecordIsEmpty(POSSavedSaleEntry);
    end;

    procedure InitializeData()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        NPRLibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        //Clean any previous mock session
        _POSSession.ClearAll();
        Clear(_POSSession);

        if not _Initialized then begin
            NPRLibraryPOSMasterData.CreatePOSSetup(_POSSetup);
            NPRLibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
            NPRLibraryPOSMasterData.CreatePOSStore(_POSStore, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreatePOSUnit(_POSUnit, _POSStore.Code, POSPostingProfile.Code);
            NPRLibraryPOSMasterData.CreatePOSPaymentMethod(_POSPaymentMethod, _POSPaymentMethod."Processing Type"::CASH, '', false);
            _Initialized := true;
        end;

        Commit;
    end;

    [ModalPageHandler]
    procedure ResumeDialogHandler(var UnfinishedPOSSalePage: Page "NPR Unfinished POS Sale"; var ActionResponse: Action)
    var
    begin
        ActionResponse := Action::Yes;
    end;

    [MessageHandler]
    procedure ResumeMessageHandler(Message: Text[1024])
    begin
    end;
}