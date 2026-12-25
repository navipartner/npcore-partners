codeunit 85307 "NPR RS Retail CrMemo Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    [Test]
    procedure SalesCreditMemo_ReAddsRetailAndMarkup()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
        PostedNo: Code[20];
    begin
        // [SCENARIO] A retail sales credit memo (return) puts goods back into retail at retail value and re-adds RUC + ukalkulisani PDV
        // [GIVEN] A retail item (cost 600 / retail 1200 incl 20% VAT) with some stock so cost is established
        Lib.InitializeSetup();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 10, 600);

        // [WHEN] Posting a sales credit memo (return) of 10 pcs at retail 1200 incl VAT
        PostedNo := Lib.PostRetailSalesCreditMemo(Item."No.", Retail.Code, 10, 1200);

        // [THEN] 134 increases at full retail; RUC + ukalkulisani PDV re-added (credit) - the reverse of a sale
        Lib.AssertGLNetChange(PostedNo, Lib.RetailInvAcc(Retail.Code), 12000, 'Retail inventory increased at full retail');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalMarginAcc(), -4000, 'RUC re-added (credit)');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalVATAcc(), -2000, 'ukalkulisani PDV re-added (credit)');
    end;

    [Test]
    procedure Return_DomesticCustomer()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer returns goods sold at the retail price
        Lib.InitializeSetup();
        VerifyReturnRestoresRetailAccounts(Lib, Lib.DomesticVATBusPostGrp(), false, 1000, 0, 0, 0);
    end;

    [Test]
    procedure Return_ZeroVATCustomer_NetRetailPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer returns goods sold at the retail price less VAT
        Lib.InitializeSetup();
        VerifyReturnRestoresRetailAccounts(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 1000, 0, 0, 0);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure Return_ZeroVATCustomer_LineDiscount()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer returns goods sold with 10% line discount
        Lib.InitializeSetup();
        VerifyReturnRestoresRetailAccounts(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 1000, 10, -120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure Return_DomesticCustomer_LowerUnitPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer returns goods sold at a lowered unit price
        Lib.InitializeSetup();
        VerifyReturnRestoresRetailAccounts(Lib, Lib.DomesticVATBusPostGrp(), false, 900, 0, -120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure Return_DomesticCustomer_HigherUnitPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer returns goods sold at a raised unit price
        Lib.InitializeSetup();
        VerifyReturnRestoresRetailAccounts(Lib, Lib.DomesticVATBusPostGrp(), false, 1100, 0, 120, 20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure Return_DomesticCustomer_SoldAtCost()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer returns goods sold at 600 incl. VAT, which equals the cost
        Lib.InitializeSetup();
        VerifyReturnRestoresRetailAccounts(Lib, Lib.DomesticVATBusPostGrp(), true, 600, 0, -600, -100);
    end;

    [Test]
    procedure Return_NoRetailVAT_ReturnedAtCost()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] Retail price 600 without VAT equals the cost, so there is no margin or VAT to put back on return
        Lib.InitializeSetup();
        Lib.SetReducedVATRateToZero();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 600, true, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1, 600);
        Lib.AssertRetailBalances(Retail.Code, 600, 0, 0);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1, Lib.DomesticVATBusPostGrp(), false, 600, 0, 0);
        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.PostRetailSalesDoc("Sales Document Type"::"Credit Memo", Item."No.", Retail.Code, 1, Lib.DomesticVATBusPostGrp(), false, 600, 0, 0);
        Lib.AssertRetailBalances(Retail.Code, 600, 0, 0);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure Return_AppliedToSale_LineDiscount()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        ItemLedgerEntry: Record "Item Ledger Entry";
        LibrarySales: Codeunit "Library - Sales";
    begin
        // [SCENARIO] A credit memo applied to the item entry of a sale with 10% line discount restores the full calculated VAT and margin
        // [GIVEN] 1 pc at cost 600 / retail 1200 incl 20% VAT, sold with 10% line discount
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1, 600);
        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1, Lib.DomesticVATBusPostGrp(), false, 1000, 10, 0);
        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);

        // [WHEN] The credit memo is posted
        ItemLedgerEntry.SetRange("Item No.", Item."No.");
        ItemLedgerEntry.SetRange("Document Type", ItemLedgerEntry."Document Type"::"Sales Shipment");
        ItemLedgerEntry.FindFirst();
        Lib.CreateSalesDocWithoutLocation("Sales Document Type"::"Credit Memo", SalesHeader, SalesLine, Item."No.", 1, Lib.DomesticVATBusPostGrp(), false);
        SalesLine.Validate("Location Code", Retail.Code);
        SalesLine.Validate("Unit Price", 1000);
        SalesLine.Validate("Line Discount %", 10);
        SalesLine.Validate("Appl.-from Item Entry", ItemLedgerEntry."Entry No.");
        SalesLine.Modify(true);
        LibrarySales.PostSalesDocument(SalesHeader, true, true);

        // [THEN] Calculated VAT and margin are back at their values from the purchase and the nivelations cancel each other
        // The inventory balance is not checked: an applied credit memo posts no COGS correction, so it misses the cost of 600
        Lib.AssertGLAccountBalance(Lib.GlobalVATAcc(), -200, 'Calculated VAT');
        Lib.AssertGLAccountBalance(Lib.GlobalMarginAcc(), -400, 'Calculated margin');
        Lib.AssertPostedNivelationSumIsZero();
    end;

    local procedure VerifyReturnRestoresRetailAccounts(var Lib: Codeunit "NPR Library - RS Retail Loc."; CustomerVATBusPostGrp: Code[20]; PricesInclVAT: Boolean; UnitPrice: Decimal; LineDiscountPct: Decimal; ExpNivelationDifference: Decimal; ExpNivelationVAT: Decimal)
    var
        Item: Record Item;
        Retail: Record Location;
    begin
        // [GIVEN] 1 pc in retail stock at cost 600 / retail 1200 incl 20% VAT, which is then sold
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1, 600);
        Lib.AssertRetailBalances(Retail.Code, 1200, -200, -400);
        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1, CustomerVATBusPostGrp, PricesInclVAT, UnitPrice, LineDiscountPct, 0);
        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(ExpNivelationDifference, ExpNivelationVAT);

        // [WHEN] The piece is returned on the same terms
        Lib.PostRetailSalesDoc("Sales Document Type"::"Credit Memo", Item."No.", Retail.Code, 1, CustomerVATBusPostGrp, PricesInclVAT, UnitPrice, LineDiscountPct, 0);

        // [THEN] The piece is back in stock at the full retail value, exactly as after the purchase
        Lib.AssertRetailBalances(Retail.Code, 1200, -200, -400);
        // [THEN] The nivelation of the return cancels the one of the sale
        if ExpNivelationDifference <> 0 then
            _Assert.AreEqual(2, Lib.PostedNivelationCount(), 'Posted nivelations');
        Lib.AssertPostedNivelationSumIsZero();
    end;

    [MessageHandler]
    procedure NivelationPostedMessageHandler(Message: Text[1024])
    begin
    end;

    var
        _Assert: Codeunit "Assert";
}
