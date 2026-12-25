codeunit 85267 "NPR RS Retail POS Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        Assert: Codeunit "Assert";

    [Test]
    procedure POSSale_RelievesRetailAndReversesMarkup()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
        VATBefore: Decimal;
        VATAfter: Decimal;
        MarginBefore: Decimal;
        MarginAfter: Decimal;
        InvBefore: Decimal;
        InvAfter: Decimal;
    begin
        // [SCENARIO] A POS retail sale relieves 134 at retail and reverses RUC + ukalkulisani PDV (razduzenje), same as a sales invoice
        // [GIVEN] RS-active retail POS with an item cost 600 / retail 1200 incl 20% VAT and 10 pcs in stock
        Lib.InitializeSetup();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.CreateRetailItemForPOS(Item, 600, 1200, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 10, 600);

        VATBefore := Lib.GetGLAccountBalance(Lib.GlobalVATAcc());
        MarginBefore := Lib.GetGLAccountBalance(Lib.GlobalMarginAcc());
        InvBefore := Lib.GetGLAccountBalance(Lib.RetailInvAcc(RetailLoc));

        // [WHEN] Selling all 10 pcs on the POS at retail 1200 incl VAT and posting the POS entry
        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", 10, 12000, 0);

        VATAfter := Lib.GetGLAccountBalance(Lib.GlobalVATAcc());
        MarginAfter := Lib.GetGLAccountBalance(Lib.GlobalMarginAcc());
        InvAfter := Lib.GetGLAccountBalance(Lib.RetailInvAcc(RetailLoc));

        // [THEN] 134 relieved at full retail; RUC + ukalkulisani PDV reversed (debit)
        Assert.AreNearlyEqual(-12000, InvAfter - InvBefore, 0.01, '134 must be relieved at full retail on a POS sale');
        Assert.AreNearlyEqual(2000, VATAfter - VATBefore, 0.01, 'ukalkulisani PDV reversed on POS sale');
        Assert.AreNearlyEqual(4000, MarginAfter - MarginBefore, 0.01, 'RUC reversed on POS sale');
    end;

    [Test]
    procedure POSSale_UsesPerLocationCalcAccounts()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
        LocVATAcc: Code[20];
        LocMarginAcc: Code[20];
        VATBefore: Decimal;
        MarginBefore: Decimal;
        GlobalVATBefore: Decimal;
    begin
        // [SCENARIO] A POS sale from a location with its own Calc accounts posts the razduzenje there, not on the global accounts
        // [GIVEN] Retail POS whose location has per-location Calc accounts, item cost 600 / retail 1200, 10 pcs in stock
        Lib.InitializeSetup();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.SetLocationCalcAccounts(RetailLoc, LocVATAcc, LocMarginAcc);
        Lib.CreateRetailItemForPOS(Item, 600, 1200, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 10, 600);

        VATBefore := Lib.GetGLAccountBalance(LocVATAcc);
        MarginBefore := Lib.GetGLAccountBalance(LocMarginAcc);
        GlobalVATBefore := Lib.GetGLAccountBalance(Lib.GlobalVATAcc());

        // [WHEN] Selling all 10 pcs on the POS
        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", 10, 12000, 0);

        // [THEN] The razduzenje reverses PDV + RUC on the per-location accounts, leaving the global ones untouched
        Assert.AreNearlyEqual(2000, Lib.GetGLAccountBalance(LocVATAcc) - VATBefore, 0.01, 'PDV reversed on per-location account');
        Assert.AreNearlyEqual(4000, Lib.GetGLAccountBalance(LocMarginAcc) - MarginBefore, 0.01, 'RUC reversed on per-location account');
        Assert.AreNearlyEqual(0, Lib.GetGLAccountBalance(Lib.GlobalVATAcc()) - GlobalVATBefore, 0.01, 'Global PDV must be untouched by a per-location POS sale');
    end;

    [Test]
    procedure POSSale_MultipleFIFOCostLayers()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
        VATBefore: Decimal;
        MarginBefore: Decimal;
        InvBefore: Decimal;
    begin
        // [SCENARIO] A POS sale drawing across two FIFO cost layers (different cost, same retail) relieves 134 at retail
        // [GIVEN] 5 pcs @ cost 600 then 5 pcs @ cost 800, both retail 1200 incl 20% VAT
        Lib.InitializeSetup();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.CreateRetailItemForPOS(Item, 600, 1200, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 5, 600);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 5, 800);

        VATBefore := Lib.GetGLAccountBalance(Lib.GlobalVATAcc());
        MarginBefore := Lib.GetGLAccountBalance(Lib.GlobalMarginAcc());
        InvBefore := Lib.GetGLAccountBalance(Lib.RetailInvAcc(RetailLoc));

        // [WHEN] Selling 6 pcs on the POS (FIFO 5 @600 + 1 @800, COGS 3800) at retail 1200
        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", 6, 7200, 0);

        // [THEN] 134 relieved at retail 7200 regardless of cost layers; PDV 1200; RUC = (7200-3800)-1200 = 2200
        Assert.AreNearlyEqual(-7200, Lib.GetGLAccountBalance(Lib.RetailInvAcc(RetailLoc)) - InvBefore, 0.01, '134 relieved at full retail across cost layers');
        Assert.AreNearlyEqual(1200, Lib.GetGLAccountBalance(Lib.GlobalVATAcc()) - VATBefore, 0.01, 'ukalkulisani PDV reversed');
        Assert.AreNearlyEqual(2200, Lib.GetGLAccountBalance(Lib.GlobalMarginAcc()) - MarginBefore, 0.01, 'RUC reversed (per-layer cost)');
    end;

    [Test]
    [HandlerFunctions('POSMessageHandler')]
    procedure POSSale_LineDiscountPostsNivelationAndRazduzenje()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
        VATBefore: Decimal;
        MarginBefore: Decimal;
        InvBefore: Decimal;
        NivBefore: Integer;
    begin
        // [SCENARIO] A POS line discount routes the price reduction through a nivelation, then relieves the cost basis via razduzenje (Serbian model)
        // [GIVEN] Retail POS, item cost 600 / retail 1200 incl 20% VAT, 10 pcs in stock
        Lib.InitializeSetup();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.CreateRetailItemForPOS(Item, 600, 1200, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 10, 600);

        VATBefore := Lib.GetGLAccountBalance(Lib.GlobalVATAcc());
        MarginBefore := Lib.GetGLAccountBalance(Lib.GlobalMarginAcc());
        InvBefore := Lib.GetGLAccountBalance(Lib.RetailInvAcc(RetailLoc));
        NivBefore := Lib.PostedNivelationCount();

        // [WHEN] Selling 10 pcs with a 10% line discount (sells at 1080 incl VAT) and posting
        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", 10, 10800, 10);

        // [THEN] A nivelation document was posted for the discount
        Assert.AreEqual(NivBefore + 1, Lib.PostedNivelationCount(), 'A nivelation must be posted for the POS line discount');
        // [THEN] The full cost basis still leaves 134; PDV + RUC net the same as an undiscounted sale (split across nivelation + razduzenje)
        Assert.AreNearlyEqual(-12000, Lib.GetGLAccountBalance(Lib.RetailInvAcc(RetailLoc)) - InvBefore, 0.01, '134 relieved at full retail value across nivelation + razduzenje');
        Assert.AreNearlyEqual(2000, Lib.GetGLAccountBalance(Lib.GlobalVATAcc()) - VATBefore, 0.01, 'ukalkulisani PDV net reversed');
        Assert.AreNearlyEqual(4000, Lib.GetGLAccountBalance(Lib.GlobalMarginAcc()) - MarginBefore, 0.01, 'RUC net reversed');
    end;

    [Test]
    procedure POSSale_DomesticCustomer_PricesExclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] A customer set up with prices excluding VAT does not change the retail value that leaves stock
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOutOnPOS(Lib, Lib.DomesticVATBusPostGrp(), 1200, 0, 0, 0);
    end;

    [Test]
    procedure POSSale_ZeroVATCustomer()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] A POS sale to a 0% VAT customer reverses the full calculated VAT
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOutOnPOS(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), 1000, 0, 0, 0);
    end;

    [Test]
    [HandlerFunctions('POSMessageHandler')]
    procedure POSSale_ZeroVATCustomer_LineDiscount()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] A POS sale to a 0% VAT customer with 10% line discount: only the discount goes through a nivelation
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOutOnPOS(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), 900, 10, -120, -20);
    end;

    [Test]
    procedure POSSale_FractionalQuantity_CalcVATCleared()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
    begin
        // [SCENARIO] 0.3 at 110.89 is 33.267. Purchase and POS sale take the calculated VAT from the same unrounded value
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.CreateRetailItemForPOS(Item, 60, 110.89, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 0.3, 60);

        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", 0.3, 33.27, 0);

        Lib.AssertRetailBalances(RetailLoc, 0, 0, 0);
    end;

    [Test]
    procedure POSReturn_RetailPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] A return on POS puts the goods back at the full retail value
        Lib.InitializeSetup();
        VerifyPOSReturnRestoresRetailAccounts(Lib, 1200, 0);
    end;

    [Test]
    [HandlerFunctions('POSMessageHandler')]
    procedure POSReturn_LineDiscount()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] A return on POS of goods sold with 10% line discount puts them back at the full retail value
        Lib.InitializeSetup();
        VerifyPOSReturnRestoresRetailAccounts(Lib, 1080, 10);
    end;

    [Test]
    [HandlerFunctions('POSMessageHandler')]
    procedure POSReturn_OfReceipt_LineDiscount()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        POSEntry: Record "NPR POS Entry";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
    begin
        // [SCENARIO] A return of a receipt with 10% line discount puts the goods back at the full retail value
        // [GIVEN] 1 pc at cost 600 / retail 1200 incl 20% VAT, sold on POS for 1080
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.CreateRetailItemForPOS(Item, 600, 1200, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 1, 600);
        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", 1, 1080, 10);
        Lib.AssertRetailBalances(RetailLoc, 0, 0, 0);

        // [WHEN] The receipt is returned
        POSEntry.SetRange("Entry Type", POSEntry."Entry Type"::"Direct Sale");
        POSEntry.FindLast();
        Lib.ReturnRetailPOSReceiptAndPost(POSUnit, PaymentMethod, POSEntry."Document No.", -1080);

        // [THEN] The piece is back in stock at the full retail value and the nivelations cancel each other
        Lib.AssertRetailBalances(RetailLoc, 1200, -200, -400);
        Lib.AssertPostedNivelationSumIsZero();
    end;

    local procedure VerifyPOSReturnRestoresRetailAccounts(var Lib: Codeunit "NPR Library - RS Retail Loc."; Total: Decimal; DiscountPct: Decimal)
    var
        Item: Record Item;
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
    begin
        // [GIVEN] 1 pc in retail stock at cost 600 / retail 1200 incl 20% VAT, which is then sold on POS
        Lib.ClearNivelationDocuments();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.CreateRetailItemForPOS(Item, 600, 1200, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 1, 600);
        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", 1, Total, DiscountPct);
        Lib.AssertRetailBalances(RetailLoc, 0, 0, 0);

        // [WHEN] The piece is returned on POS on the same terms, without reference to the sale
        Lib.SellRetailPOSItemAndPost(POSUnit, PaymentMethod, Item."No.", -1, -Total, DiscountPct);

        // [THEN] The piece is back in stock at the full retail value and the nivelations cancel each other
        Lib.AssertRetailBalances(RetailLoc, 1200, -200, -400);
        Lib.AssertPostedNivelationSumIsZero();
    end;

    local procedure VerifyRetailAccountsClearedWhenSoldOutOnPOS(var Lib: Codeunit "NPR Library - RS Retail Loc."; CustomerVATBusPostGrp: Code[20]; TotalToPay: Decimal; DiscountPct: Decimal; ExpNivelationDifference: Decimal; ExpNivelationVAT: Decimal)
    var
        Customer: Record Customer;
        Item: Record Item;
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        PaymentMethod: Code[10];
        RetailLoc: Code[10];
    begin
        // [GIVEN] 1 pc in retail stock at cost 600 / retail 1200 incl 20% VAT and a customer with prices excluding VAT
        Lib.ClearNivelationDocuments();
        Lib.SetupRetailPOS(POSUnit, POSStore, PaymentMethod, RetailLoc);
        Lib.UseCustomerPostingSetupOnPOS(POSStore);
        Lib.AllowVATBusPostGrpOnPOS(CustomerVATBusPostGrp);
        Lib.CreateRetailItemForPOS(Item, 600, 1200, POSUnit, POSStore, RetailLoc);
        Lib.PostRetailPurchaseInvoice(Item."No.", RetailLoc, 1, 600);
        Lib.CreateCustomerInVATGroup(Customer, CustomerVATBusPostGrp);

        // [WHEN] The only piece is sold to that customer on POS
        Lib.SellRetailPOSItemToCustomerAndPost(POSUnit, PaymentMethod, Customer."No.", Item."No.", 1, TotalToPay, DiscountPct);

        // [THEN] No stock is left, so inventory, calculated VAT and calculated margin are back at zero
        Lib.AssertRetailBalances(RetailLoc, 0, 0, 0);
        Lib.AssertPostedNivelationValue(ExpNivelationDifference, ExpNivelationVAT);
    end;

    [MessageHandler]
    procedure POSMessageHandler(Msg: Text[1024])
    begin
    end;
}
