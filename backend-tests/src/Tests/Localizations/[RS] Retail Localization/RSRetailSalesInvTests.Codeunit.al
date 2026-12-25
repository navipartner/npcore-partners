codeunit 85268 "NPR RS Retail Sales Inv Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    [Test]
    procedure SalesInvoice_RelievesRetailAndReversesMarkup()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
        PostedNo: Code[20];
    begin
        // [SCENARIO] Selling retail goods relieves 134 at retail and reverses RUC + ukalkulisani PDV (razduzenje)
        // [GIVEN] Retail stock (cost 600 / retail 1200 incl 20% VAT), 10 pcs
        Lib.InitializeSetup();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 10, 600);

        // [WHEN] Selling all 10 pcs at retail 1200 incl VAT
        PostedNo := Lib.PostRetailSalesInvoice(Item."No.", Retail.Code, 10, 1200);

        // [THEN] Razduzenje: 134 relieved at retail; RUC + ukalkulisani PDV reversed (debit)
        Lib.AssertGLNetChange(PostedNo, Lib.RetailInvAcc(Retail.Code), -12000, 'Retail inventory relieved at full retail');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalMarginAcc(), 4000, 'RUC reversed (debit)');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalVATAcc(), 2000, 'ukalkulisani PDV reversed (debit)');
    end;

    [Test]
    procedure SalesInvoice_PartialQuantity()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
        PostedNo: Code[20];
    begin
        // [SCENARIO] Selling a partial quantity relieves 134 at retail and reverses the markup proportionally
        // [GIVEN] 10 pcs in stock at cost 600 / retail 1200 incl 20% VAT
        Lib.InitializeSetup();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 10, 600);

        // [WHEN] Selling only 6 of the 10 pcs at retail 1200 incl VAT
        PostedNo := Lib.PostRetailSalesInvoice(Item."No.", Retail.Code, 6, 1200);

        // [THEN] 134 relieved 1200*6 = 7200; markup (1200-600)*6 = 3600 -> PDV 1200, RUC 2400
        Lib.AssertGLNetChange(PostedNo, Lib.RetailInvAcc(Retail.Code), -7200, 'Retail relieved at retail for 6 of 10 pcs');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalVATAcc(), 1200, 'ukalkulisani PDV reversed on 6 pcs');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalMarginAcc(), 2400, 'RUC reversed on 6 pcs');
    end;

    [Test]
    procedure SalesInvoice_MultipleFIFOCostLayers()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
        PostedNo: Code[20];
    begin
        // [SCENARIO] Selling across two FIFO cost layers (different cost, same retail) must relieve 134 at retail regardless of cost
        // [GIVEN] 5 pcs @ cost 600 then 5 pcs @ cost 800, both retail 1200 incl 20% VAT
        Lib.InitializeSetup();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 5, 600);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 5, 800);

        // [WHEN] Selling 6 pcs (FIFO draws 5 @600 + 1 @800, COGS 3800) at retail 1200
        PostedNo := Lib.PostRetailSalesInvoice(Item."No.", Retail.Code, 6, 1200);

        // [THEN] 134 relieved at retail 1200*6 = 7200; PDV = 7200*20/120 = 1200; RUC = (7200-3800) - 1200 = 2200
        Lib.AssertGLNetChange(PostedNo, Lib.RetailInvAcc(Retail.Code), -7200, '134 relieved at full retail across cost layers');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalVATAcc(), 1200, 'ukalkulisani PDV reversed');
        Lib.AssertGLNetChange(PostedNo, Lib.GlobalMarginAcc(), 2200, 'RUC reversed (per-layer cost)');
    end;

    [Test]
    procedure LocationPrice_DomesticCustomer_Rate21()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer: 90 incl. 21% VAT is 74.38 net with and without retail location
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.DomesticVATBusPostGrp(), false, 74.38);
    end;

    [Test]
    procedure LocationPrice_DomesticCustomer_Rate11()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer: 35 incl. 11% VAT is 31.53 net with and without retail location
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        VerifyPriceWithAndWithoutLocation(Lib, 35, true, Lib.DomesticVATBusPostGrp(), false, 31.53);
    end;

    [Test]
    procedure LocationPrice_ZeroVATCustomer_Rate21()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer: 90 incl. 21% VAT is 74.38 net with and without retail location
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 74.38);
    end;

    [Test]
    procedure LocationPrice_ZeroVATCustomer_Rate11()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer: 35 incl. 11% VAT is 31.53 net with and without retail location
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        VerifyPriceWithAndWithoutLocation(Lib, 35, true, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 31.53);
    end;

    [Test]
    procedure LocationPrice_ReverseChargeCustomer()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Reverse charge customer: 90 incl. 21% VAT is 74.38 net with and without retail location
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Reverse Charge VAT", 21), false, 74.38);
    end;

    [Test]
    procedure LocationPrice_DomesticCustomer_PricesInclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer, Prices Including VAT: the retail price is used unchanged
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.DomesticVATBusPostGrp(), true, 90);
    end;

    [Test]
    procedure LocationPrice_ZeroVATCustomer_PricesInclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer, Prices Including VAT: the VAT contained in the retail price is not charged
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), true, 74.38);
    end;

    [Test]
    procedure LocationPrice_NetPriceList_PricesInclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Price list excluding VAT, Prices Including VAT: 100 net at 21% VAT is 121, not 117.36
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        Lib.SetPriceListsIncludeVAT(false);
        VerifyPriceWithAndWithoutLocation(Lib, 100, false, Lib.DomesticVATBusPostGrp(), true, 121);
    end;

    [Test]
    procedure LocationPrice_ReverseChargePriceList_ZeroVATCustomer()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Reverse charge price list, 0% VAT customer: the price contains no VAT to remove
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        Lib.SetPriceListVATBusPostGrp(Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Reverse Charge VAT", 21));
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 90);
    end;

    [Test]
    procedure LocationPrice_ReverseChargePriceList_DomesticCustomer()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Reverse charge price list, domestic customer: the price contains no VAT to remove
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        Lib.SetPriceListVATBusPostGrp(Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Reverse Charge VAT", 21));
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.DomesticVATBusPostGrp(), false, 90);
    end;

    [Test]
    procedure LocationPrice_ReverseChargePriceList_PricesInclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Reverse charge price list, domestic customer, Prices Including VAT: the customer VAT is added to 90
        Lib.SetVATRates(21, 11);
        Lib.InitializeSetup();
        Lib.SetPriceListVATBusPostGrp(Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Reverse Charge VAT", 21));
        VerifyPriceWithAndWithoutLocation(Lib, 90, false, Lib.DomesticVATBusPostGrp(), true, 108.9);
    end;

    [Test]
    procedure SoldOut_ReverseChargePriceList_ZeroVATCustomer()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Reverse charge price list, 0% VAT customer charged the full retail price: no nivelation
        Lib.InitializeSetup();
        Lib.SetPriceListVATBusPostGrp(Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Reverse Charge VAT", 20));
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 1200, 0, 0, 0, 0);
    end;

    [Test]
    procedure SoldOut_DomesticCustomer()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer at the retail price (1000 net): no nivelation
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.DomesticVATBusPostGrp(), false, 1000, 0, 0, 0, 0);
    end;

    [Test]
    procedure SoldOut_ZeroVATCustomer_NetRetailPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer at the retail price less VAT: the retail price did not change, so no nivelation
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 1000, 0, 0, 0, 0);
    end;

    [Test]
    procedure SoldOut_ReverseChargeCustomer_NetRetailPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Reverse charge customer at the retail price less VAT: no nivelation
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Reverse Charge VAT", 20), false, 1000, 0, 0, 0, 0);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_ZeroVATCustomer_LineDiscount()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer with 10% line discount: only the discount goes through a nivelation
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 1000, 10, 0, -120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_ZeroVATCustomer_GrossRetailPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 0% VAT customer charged 1200 net, i.e. above the retail price: the increase goes through a nivelation
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 1200, 0, 0, 240, 40);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_LowerUnitPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer, unit price lowered by hand: stock is relieved once
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.DomesticVATBusPostGrp(), false, 900, 0, 0, -120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_HigherUnitPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer, unit price raised by hand
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.DomesticVATBusPostGrp(), false, 1100, 0, 0, 120, 20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_LineDiscount_PricesExclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer, 10% line discount on a document excluding VAT
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.DomesticVATBusPostGrp(), false, 1000, 10, 0, -120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_LineDiscount_PricesInclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer, 10% line discount on a document including VAT
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.DomesticVATBusPostGrp(), true, 1200, 10, 0, -120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_InvoiceDiscount_PricesExclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer, invoice discount on a document excluding VAT
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.DomesticVATBusPostGrp(), false, 1000, 0, 100, -120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_SoldAtCost()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] Domestic customer, sold at 600 incl. VAT, which equals the cost: calculated VAT is still reversed
        Lib.InitializeSetup();
        VerifyRetailAccountsClearedWhenSoldOut(Lib, Lib.DomesticVATBusPostGrp(), true, 600, 0, 0, -600, -100);
    end;

    [Test]
    procedure SoldOut_ZeroVATCustomer_NetPriceRoundedUp()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 0.99 incl. 20% VAT is 0.825 net, invoiced as 0.83. The rounding cent is not a price change
        Lib.SetVATRates(20, 11);
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 0.5, 0.99, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1, 0.5);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 0.825, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(0, 0);
    end;

    [Test]
    procedure SoldOut_DomesticCustomer_RoundedNetPrice_Quantity100()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 35 incl. 11% VAT entered as 31.53 net: 100 pcs give 3499.83 instead of 3500. That is rounding, not a price change
        Lib.SetVATRates(20, 11);
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 20, 35, true, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 100, 20);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 100, Lib.DomesticVATBusPostGrp(), false, 31.53, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(0, 0);
    end;

    [Test]
    procedure SoldOut_DomesticCustomer_RoundedNetPrice_Quantity3()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 0.99 incl. 20% VAT entered as 0.83 net: 3 pcs give 2.99 instead of 2.97. That is rounding, not a price change
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 0.5, 0.99, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 3, 0.5);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 3, Lib.DomesticVATBusPostGrp(), false, 0.83, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(0, 0);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_SmallInvoiceDiscount_Quantity100()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] A real discount of 0.33 on 833.33 net is posted as a nivelation, however small it is per piece
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 5, 10, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 100, 5);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 100, Lib.DomesticVATBusPostGrp(), false, 8.3333, 0, 0.33);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(-0.4, -0.07);
    end;

    [Test]
    procedure SoldOut_DomesticCustomer_FractionalQuantity_PricesInclVAT()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 0.3 at 110.89 is 33.267. Purchase and sale take the calculated VAT from the same unrounded value
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 60, 110.89, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 0.3, 60);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 0.3, Lib.DomesticVATBusPostGrp(), true, 110.89, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(0, 0);
    end;

    [Test]
    procedure SoldOut_ZeroVATCustomer_ForeignCurrency()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 1190 incl. 20% VAT is 9.91667 in a currency worth 100 LCY: rounding to that currency is not a price change
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1190, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 3, 600);
        Lib.UseForeignCurrencyCustomers(0.01);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 3, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 9.91667, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(0, 0);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_ZeroVATCustomer_ForeignCurrency_LowerPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 1000 pcs at 10 LCY, price lowered from 0.08333 to 0.08 in a currency worth 100 LCY: a real price cut of 4%
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 5, 10, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1000, 5);
        Lib.UseForeignCurrencyCustomers(0.01);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1000, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 0.08, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(-400, -66.67);
    end;

    [Test]
    procedure SoldOut_ZeroVATCustomer_WeakForeignCurrency()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] A currency worth less than 1 LCY: 0.25 at 133.06 is 33.265, calculated VAT is cleared to the cent
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 60, 133.06, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 0.25, 60);
        Lib.UseForeignCurrencyCustomers(3.3);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 0.25, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 365.915, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(0, 0);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_ZeroVATCustomer_ForeignCurrency_LineDiscount()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 1200 incl. 20% VAT is 10 in a currency worth 100 LCY, 10% line discount is 120 LCY incl. VAT
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1, 600);
        Lib.UseForeignCurrencyCustomers(0.01);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 10, 10, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(-120, -20);
    end;

    [Test]
    [HandlerFunctions('NivelationPostedMessageHandler')]
    procedure SoldOut_DomesticCustomer_InvoiceDiscount_Quantity3()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] 3 pcs at 100 with 10 invoice discount: the nivelation is exactly 10 although 290 / 3 cannot be expressed in cents
        Lib.SetVATRates(20, 11);
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 50, 100, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 3, 50);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 3, Lib.DomesticVATBusPostGrp(), true, 100, 0, 10);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(-10, -1.67);
    end;

    [Test]
    procedure SoldOut_DomesticCustomer_CostEqualsRetailPrice()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
        Item: Record Item;
        Retail: Record Location;
    begin
        // [SCENARIO] Goods bought at the retail price got no calculated VAT or margin on purchase, so the sale has none to reverse
        Lib.SetVATRates(20, 11);
        Lib.InitializeSetup();
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 1200, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1, 1200);

        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1, Lib.DomesticVATBusPostGrp(), false, 1000, 0, 0);

        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        Lib.AssertPostedNivelationValue(0, 0);
    end;

    [Test]
    procedure LocationPrice_ZeroVATCustomer_ForeignCurrency()
    var
        Lib: Codeunit "NPR Library - RS Retail Loc.";
    begin
        // [SCENARIO] 1190 incl. 20% VAT is 991.67 net, which is 9.92 in a currency worth 100 LCY
        Lib.InitializeSetup();
        Lib.UseForeignCurrencyCustomers(0.01);
        VerifyPriceWithAndWithoutLocation(Lib, 1190, false, Lib.CreateCustomerVATBusPostGrp("Tax Calculation Type"::"Normal VAT", 0), false, 9.92);
    end;

    local procedure VerifyPriceWithAndWithoutLocation(var Lib: Codeunit "NPR Library - RS Retail Loc."; RetailPrice: Decimal; ReducedVAT: Boolean; CustomerVATBusPostGrp: Code[20]; PricesInclVAT: Boolean; ExpectedUnitPrice: Decimal)
    var
        Item: Record Item;
        Retail: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        StandardUnitPrice: Decimal;
    begin
        // [GIVEN] An invoice line without location, priced by the standard price calculation
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 20, RetailPrice, ReducedVAT, Retail.Code);
        Lib.CreateSalesDocWithoutLocation("Sales Document Type"::Invoice, SalesHeader, SalesLine, Item."No.", 1, CustomerVATBusPostGrp, PricesInclVAT);
        StandardUnitPrice := SalesLine."Unit Price";
        _Assert.AreNearlyEqual(ExpectedUnitPrice, StandardUnitPrice, 0.005, 'Unit price without location');

        // [WHEN] The retail location is entered on the invoice line
        Lib.EnterLocationOnSalesInvoicePage(SalesHeader, SalesLine, Retail.Code);

        // [THEN] The unit price stays the same
        _Assert.AreEqual(StandardUnitPrice, SalesLine."Unit Price", 'Unit price with retail location');
    end;

    local procedure VerifyRetailAccountsClearedWhenSoldOut(var Lib: Codeunit "NPR Library - RS Retail Loc."; CustomerVATBusPostGrp: Code[20]; PricesInclVAT: Boolean; UnitPrice: Decimal; LineDiscountPct: Decimal; InvoiceDiscountAmount: Decimal; ExpNivelationDifference: Decimal; ExpNivelationVAT: Decimal)
    var
        Item: Record Item;
        Retail: Record Location;
    begin
        // [GIVEN] 1 pc in retail stock at cost 600 / retail 1200 incl 20% VAT
        Lib.ClearNivelationDocuments();
        Lib.CreateRetailLocation(Retail);
        Lib.CreateRetailItem(Item, 600, 1200, false, Retail.Code);
        Lib.PostRetailPurchaseInvoice(Item."No.", Retail.Code, 1, 600);

        // [WHEN] The only piece is sold
        Lib.PostRetailSalesDoc("Sales Document Type"::Invoice, Item."No.", Retail.Code, 1, CustomerVATBusPostGrp, PricesInclVAT, UnitPrice, LineDiscountPct, InvoiceDiscountAmount);

        // [THEN] No stock is left, so inventory, calculated VAT and calculated margin are back at zero
        Lib.AssertRetailBalances(Retail.Code, 0, 0, 0);
        // [THEN] Only the difference to the retail price went through a nivelation
        Lib.AssertPostedNivelationValue(ExpNivelationDifference, ExpNivelationVAT);
    end;

    [MessageHandler]
    procedure NivelationPostedMessageHandler(Message: Text[1024])
    begin
    end;

    var
        _Assert: Codeunit "Assert";
}
