codeunit 85652 "NPR Spfy Location Import Tests"
{
    // [Feature] Shopify Order Import - fulfillment location per order line
    // Tests for the location split the Shopify order import builds from the Shopify fulfillment orders:
    // which Business Central location each imported order line gets, and when the line is split into one
    // line per location.
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _LibraryInventory: Codeunit "NPR Library - Inventory";
        _LibrarySpfyFulfillment: Codeunit "NPR Library - Spfy Fulfillment";
        _Assert: Codeunit "Assert";
        _SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        _LibraryWarehouse: Codeunit "Library - Warehouse";
        _StoreCodeLbl: Label 'SPFYLOC', Locked = true;
        _OrderLineIdLbl: Label '1001', Locked = true;

    [Test]
    procedure TwoAssignedLocations_SplitLinePerLocation()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] Shopify assigned 1 of the 3 ordered units to one location and 2 to another. The order line cannot be
        // imported as one sales line, because a sales line has a single location, so it is split per location.

        // [Given] A store that takes the line location from the fulfillment location, with two linked locations
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '101');
        CreateLinkedLocation(Location2, '102');

        // [Given] Shopify assigned 1 unit to location 101 and 2 units to location 102
        CacheAssignedLocation(_OrderLineIdLbl, '101', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '102', 0, 2);

        // [When] The import works out the location split of the order line
        // [Then] The line is split into 1 unit at the first location and 2 at the second
        _Assert.IsTrue(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'The order line must be split by fulfillment location.');
        _Assert.AreEqual(2, LocationCodes.Count(), 'One line per assigned location is expected.');
        _Assert.AreEqual(Location1.Code, LocationCodes.Get(1), 'The first line must get the location linked to Shopify location 101.');
        _Assert.AreEqual(1, Quantities.Get(1), 'The first line must get the quantity assigned to Shopify location 101.');
        _Assert.AreEqual(Location2.Code, LocationCodes.Get(2), 'The second line must get the location linked to Shopify location 102.');
        _Assert.AreEqual(2, Quantities.Get(2), 'The second line must get the quantity assigned to Shopify location 102.');
    end;

    [Test]
    procedure OneAssignedLocation_SingleLineWithThatLocation()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] The everyday case: the whole order line is fulfilled from one Shopify location, so it stays one
        // sales line, but it gets the location of that Shopify location instead of the location of the document.

        // [Given] A store with one linked location that Shopify assigned the whole line to
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '111');
        CacheAssignedLocation(_OrderLineIdLbl, '111', 0, 3);

        // [When] The import works out the location split of the order line
        // [Then] One line with the linked location and the full quantity
        _Assert.IsTrue(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'The line must get the location of the Shopify fulfillment location.');
        _Assert.AreEqual(1, LocationCodes.Count(), 'The line must not be split.');
        _Assert.AreEqual(Location1.Code, LocationCodes.Get(1), 'The line must get the location linked to the Shopify fulfillment location.');
        _Assert.AreEqual(3, Quantities.Get(1), 'The line must keep the full quantity.');
    end;

    [Test]
    procedure FulfilledAndRemainingAtSameLocation_CountedTogether()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] A location that has already shipped part of the line and still owes the rest must produce one line
        // with the whole quantity of that location, not two.

        // [Given] Shopify has fulfilled 1 unit and still has 2 to fulfill, all at location 121
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '121');
        CacheAssignedLocation(_OrderLineIdLbl, '121', 1, 2);

        // [When] The import works out the location split of the order line
        // [Then] One line at that location with the fulfilled and the remaining quantity together
        _Assert.IsTrue(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'The line must get the location of the Shopify fulfillment location.');
        _Assert.AreEqual(1, LocationCodes.Count(), 'The fulfilled and the remaining quantity of one location belong on one line.');
        _Assert.AreEqual(3, Quantities.Get(1), 'The line quantity must cover both the fulfilled and the remaining quantity.');
    end;

    [Test]
    procedure TwoShopifyLocationsOnOneBcLocation_OneLine()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] Two Shopify locations can be linked to the same Business Central location. Splitting the line then
        // would create two sales lines with the same location, so the quantities are added up on one line.

        // [Given] One BC location linked to Shopify locations 131 and 132, with 1 unit assigned to each
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '131');
        _LibrarySpfyFulfillment.LinkLocationToShopifyLocation(Location1.Code, _StoreCodeLbl, '132');
        CacheAssignedLocation(_OrderLineIdLbl, '131', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '132', 0, 1);

        // [When] The import works out the location split of the order line
        // [Then] One line with both quantities
        _Assert.IsTrue(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 2), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'The line must get the location of the Shopify fulfillment locations.');
        _Assert.AreEqual(1, LocationCodes.Count(), 'Shopify locations linked to the same location must not split the line.');
        _Assert.AreEqual(2, Quantities.Get(1), 'The quantities of both Shopify locations must be added up.');
    end;

    [Test]
    procedure ShopifyLocationOnTwoBcLocations_LineKeepsTheDocumentLocation()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        DocumentLocationCode: Code[10];
    begin
        // [Scenario] One Shopify location can be linked to several BC locations. When the location of the document is one of them, the
        // imported line must stay at the location of the document instead of moving to the linked location that sorts first.

        // [Given] Two BC locations linked to Shopify location 481, and a document at the one that sorts last
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '481');
        CreateLinkedLocation(Location2, '481');
        DocumentLocationCode := Location2.Code;
        if Location1.Code > Location2.Code then
            DocumentLocationCode := Location1.Code;
        CacheAssignedLocation(_OrderLineIdLbl, '481', 0, 2);
        CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."Location Code" := DocumentLocationCode;
        EcomSalesHeader.Modify();

        // [When] The order line is imported
        SpfyEcomSalesDocImport.ProcessEcommerceSalesLine(OrderLineJson(Item."No.", 2, 100, 0), EcomSalesHeader, LogEntry, _SpfyFulfillmentCache);

        // [Then] One line at the location of the document
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(1, EcomSalesLine.Count(), 'The line must not be split.');
        EcomSalesLine.FindFirst();
        _Assert.AreEqual(DocumentLocationCode, EcomSalesLine."Location Code", 'The line must keep the location of the document when that location is linked to the Shopify location.');
    end;

    [Test]
    procedure DocumentLocationNotLinked_LineGetsTheLinkedLocation()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        DocumentLocation: Record Location;
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] The location of the document wins only when it is linked to the Shopify location. A document location that exists
        // but is not linked must not pull the line away from the location Shopify assigned.

        // [Given] A BC location linked to Shopify location 482, and a document at another BC location that is not linked to it
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '482');
        _LibraryWarehouse.CreateLocation(DocumentLocation);
        CacheAssignedLocation(_OrderLineIdLbl, '482', 0, 2);
        CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."Location Code" := DocumentLocation.Code;
        EcomSalesHeader.Modify();

        // [When] The order line is imported
        SpfyEcomSalesDocImport.ProcessEcommerceSalesLine(OrderLineJson(Item."No.", 2, 100, 0), EcomSalesHeader, LogEntry, _SpfyFulfillmentCache);

        // [Then] The line gets the location linked to Shopify location 482
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.FindFirst();
        _Assert.AreEqual(Location1.Code, EcomSalesLine."Location Code", 'A document location that is not linked to the Shopify location must not win.');
    end;

    [Test]
    procedure Close_LineAddedInShopify_GetsTheOrderLocationWhenItIsLinked()
    var
        Customer: Record Customer;
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderLocationCode: Code[10];
    begin
        // [Scenario] A line added in Shopify after the import is added to the sales order when the order is updated. When its Shopify location
        // is linked to several BC locations and the location of the order is one of them, the new line must get the location of the order.

        // [Given] Two BC locations linked to Shopify location 491, and a sales order at the one that sorts last, without the Shopify line
        InitializeClose(LogEntry);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '491');
        CreateLinkedLocation(Location2, '491');
        OrderLocationCode := Location2.Code;
        if Location1.Code > Location2.Code then
            OrderLocationCode := Location1.Code;
        LibrarySales.CreateCustomer(Customer);
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, Customer."No.");
        SalesHeader.Validate("Location Code", OrderLocationCode);
        SalesHeader.Modify(true);

        // [When] The order comes back with a line of 2 units that Shopify assigned to location 491 and has not shipped yet
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, Item."No.", 100, 2, 2, '[]'), '', AssignedLocationText('491', 0, 2)),
            LogEntry);

        // [Then] The new line gets the location of the order
        FilterDocumentItemLines(SalesHeader, SalesLine);
        _Assert.IsTrue(SalesLine.FindFirst(), 'The line that is only in Shopify must be added to the sales order.');
        _Assert.AreEqual(OrderLocationCode, SalesLine."Location Code", 'The new line must get the location of the order when that location is linked to the Shopify location.');
    end;

    [Test]
    procedure Close_LineAddedInShopify_GetsTheLinkedLocationWhenTheOrderLocationIsNotLinked()
    var
        Customer: Record Customer;
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        LinkedLocation: Record Location;
        OrderLocation: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySales: Codeunit "Library - Sales";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A line added in Shopify after the import is added to the sales order when the order is updated. When its Shopify location
        // is linked to a BC location and the location of the order is not linked to it, the new line must get the linked location.
        // The order location is the fallback, so a line that ignored the fulfillment location would get the order location.

        // [Given] A BC location linked to Shopify location 493, and a sales order at another BC location, without the Shopify line
        InitializeClose(LogEntry);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(LinkedLocation, '493');
        _LibraryWarehouse.CreateLocation(OrderLocation);
        LibrarySales.CreateCustomer(Customer);
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, Customer."No.");
        SalesHeader.Validate("Location Code", OrderLocation.Code);
        SalesHeader.Modify(true);

        // [When] The order comes back with a line of 2 units that Shopify assigned to location 493 and has not shipped yet
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, Item."No.", 100, 2, 2, '[]'), '', AssignedLocationText('493', 0, 2)),
            LogEntry);

        // [Then] The new line gets the location linked to Shopify location 493
        FilterDocumentItemLines(SalesHeader, SalesLine);
        _Assert.IsTrue(SalesLine.FindFirst(), 'The line that is only in Shopify must be added to the sales order.');
        _Assert.AreEqual(LinkedLocation.Code, SalesLine."Location Code", 'The new line must get the location linked to the Shopify location, not the location of the order.');
    end;

    [Test]
    procedure Close_ShippedFromLocationOnTwoBcLocations_LineMovesToTheOrderLocation()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        AssignedLocation: Record Location;
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderLocationCode: Code[10];
    begin
        // [Scenario] A line was imported at the location of one Shopify location, and Shopify shipped it from another Shopify location that
        // is linked to several BC locations. When the location of the order is one of them, the line must move there and not to the
        // linked location that sorts first.

        // [Given] Two BC locations linked to Shopify location 495, a sales order at the one that sorts last, and its line at the location linked to 496
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '495');
        CreateLinkedLocation(Location2, '495');
        CreateLinkedLocation(AssignedLocation, '496');
        OrderLocationCode := Location2.Code;
        if Location1.Code > Location2.Code then
            OrderLocationCode := Location1.Code;
        CreateShopifySalesOrder(OrderLocationCode, 2, 100, 0, SalesHeader, SalesLine);
        SalesLine.Validate("Location Code", AssignedLocation.Code);
        SalesLine.Modify(true);

        // [When] The closed order comes back with both units shipped from Shopify location 495
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 2, 0, '[]'), FulfillmentText(1, '495', 2, 100), ''),
            LogEntry);

        // [Then] The line moves to the location of the order and ships both units from there
        SalesLine.Get(SalesLine.RecordId());
        _Assert.AreEqual(OrderLocationCode, SalesLine."Location Code", 'The line must move to the location of the order when that location is linked to the Shopify location that shipped it.');
        _Assert.AreEqual(2, SalesLine."Qty. to Ship", 'The line must ship the units Shopify shipped.');
    end;

    [Test]
    procedure PartlyAssigned_RestKeepsDocumentLocation()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] Shopify has assigned less than the ordered quantity to its locations (the rest is not stocked
        // anywhere yet). The quantity that has no location must still be imported, on a line with no location, so that
        // it keeps the location of the sales order.

        // [Given] 3 units ordered, only 1 assigned to a location
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '141');
        CacheAssignedLocation(_OrderLineIdLbl, '141', 0, 1);

        // [When] The import works out the location split of the order line
        // [Then] 1 unit at the location, 2 units without a location
        _Assert.IsTrue(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'The assigned part of the line must get its location.');
        _Assert.AreEqual(2, LocationCodes.Count(), 'The unassigned quantity must get a line of its own.');
        _Assert.AreEqual(Location1.Code, LocationCodes.Get(1), 'The assigned quantity must get the linked location.');
        _Assert.AreEqual(1, Quantities.Get(1), 'The assigned quantity must be on the location line.');
        _Assert.AreEqual('', LocationCodes.Get(2), 'The unassigned quantity must keep the location of the document.');
        _Assert.AreEqual(2, Quantities.Get(2), 'The unassigned quantity must not be lost.');
    end;

    [Test]
    procedure AssignedMoreThanOrdered_NoSplit()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] If the quantities Shopify reports per location add up to more than the quantity being imported, the
        // split cannot be trusted. The line is then imported as one line, exactly as before, instead of inflating the
        // quantity of the sales order.

        // [Given] 2 units ordered, but 2 units assigned to each of two locations
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '151');
        CreateLinkedLocation(Location2, '152');
        CacheAssignedLocation(_OrderLineIdLbl, '151', 0, 2);
        CacheAssignedLocation(_OrderLineIdLbl, '152', 0, 2);

        // [When] The import works out the location split of the order line
        // [Then] No split
        _Assert.IsFalse(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 2), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'A location assignment bigger than the imported quantity must not be used.');
    end;

    [Test]
    procedure LocationNotLinkedToShopify_NoSplit()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] The Shopify location the line is assigned to is not linked to any Business Central location, so
        // there is nothing to set: the line is imported as before, with the location of the document.

        // [Given] An assigned Shopify location with no link to a Business Central location
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CacheAssignedLocation(_OrderLineIdLbl, '161', 0, 3);

        // [When] The import works out the location split of the order line
        // [Then] No split and no location
        _Assert.IsFalse(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'An unlinked Shopify location must leave the line as it was imported before.');
    end;

    [Test]
    procedure StoreOptionDisabled_NoSplit()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] Stores that have not turned the option on keep importing one sales line per Shopify order line with
        // the location of the sales order, even when their locations are linked to Shopify locations.

        // [Given] A store with the option off, linked locations and an assignment Shopify could split on
        Initialize(LogEntry, false);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '171');
        CacheAssignedLocation(_OrderLineIdLbl, '171', 0, 3);

        // [When] The import works out the location split of the order line
        // [Then] No split
        _Assert.IsFalse(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'With the store option off nothing may change.');
    end;

    [Test]
    procedure NonInventoryItem_NoSplit()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] Only stock items are shipped from a location, so a service item is never split by location.

        // [Given] A service item that Shopify assigned to a linked location
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        Item.Type := Item.Type::Service;
        Item.Modify();
        CreateLinkedLocation(Location1, '181');
        CacheAssignedLocation(_OrderLineIdLbl, '181', 0, 3);

        // [When] The import works out the location split of the order line
        // [Then] No split
        _Assert.IsFalse(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'A non-stock item must keep the location of the document.');
    end;

    [Test]
    procedure VoucherLine_NoSplit()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] Gift card lines are handled by the voucher flow, which links one voucher per unit to the line. They
        // must never be split by location.

        // [Given] A gift card line with an assigned linked location
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '191');
        CacheAssignedLocation(_OrderLineIdLbl, '191', 0, 3);

        // [When] The import works out the location split of the gift card line
        // [Then] No split
        _Assert.IsFalse(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 3), LogEntry, "NPR Ecom Sales Line Type"::Voucher, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'A gift card line must not be split by location.');
    end;

    [Test]
    procedure PartlyFulfilledFulfillmentOrder_SplitsFulfilledAndRemaining()
    var
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
    begin
        // [Scenario] Shopify reports the quantity assigned to a location as the total of the fulfillment order line, and
        // reduces the remaining quantity as it is fulfilled. The import must read the fulfilled part from the difference,
        // because the fulfilled part is what the sales order has to ship when the Shopify order is closed.

        // [Given] An empty cache
        SpfyFulfillmentCache.ClearCache();

        // [When] A fulfillment order line of 5 units with 2 left to fulfill is read at location 100, and it has been fulfilled from there
        SpfyOrderApiHelper.CacheAssignedLocationQuantities(FulfillmentOrderLinesJson(_OrderLineIdLbl, 5, 2), '100', true, SpfyFulfillmentCache);

        // [Then] 3 units are recorded as fulfilled at the location and 2 as still to be fulfilled
        _Assert.IsTrue(SpfyFulfillmentCache.GetAssignedLocations(_OrderLineIdLbl, TempAssignedLocations), 'The location assignment of the order line must be cached.');
        TempAssignedLocations.FindFirst();
        _Assert.AreEqual('100', TempAssignedLocations."Location ID", 'The assignment must be cached for the Shopify location it was read from.');
        _Assert.AreEqual(3, TempAssignedLocations."Fulfilled Quantity", 'The fulfilled quantity is the total minus what is left to fulfill.');
        _Assert.AreEqual(2, TempAssignedLocations."Fulfillable Quantity", 'The quantity left to fulfill must be kept as it was reported.');
    end;

    [Test]
    procedure MovedFulfillmentOrder_IsNotCountedAtTheOldLocation()
    var
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
    begin
        // [Scenario] Moving a fulfillment order to another location closes the old one and creates a new one, and the
        // closed one keeps the quantity that was moved away. Counting it would book the same units twice, the total per
        // location would exceed the ordered quantity, and the whole line would fall back to a single sales line.

        // [Given] An empty cache
        SpfyFulfillmentCache.ClearCache();

        // [When] The closed fulfillment order that the units were moved away from is read, and it has no fulfillment
        SpfyOrderApiHelper.CacheFulfillmentOrderLocation(FulfillmentOrderJson('closed', false, 1, 0, '100'), _StoreCodeLbl, SpfyFulfillmentCache);

        // [Then] Nothing is recorded for that location
        _Assert.IsFalse(SpfyFulfillmentCache.GetAssignedLocations(_OrderLineIdLbl, TempAssignedLocations), 'A fulfillment order that was moved away must not be counted at the location it left.');
    end;

    [Test]
    procedure ClosedAndFulfilledFulfillmentOrder_CountsAsFulfilled()
    var
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
    begin
        // [Scenario] A fulfillment order that Shopify closed because it was shipped looks the same as a moved one, apart
        // from having a fulfillment. Its quantity is what the sales order has to ship from that location, so it must be
        // counted, otherwise closed Shopify orders would lose their locations.

        // [Given] An empty cache
        SpfyFulfillmentCache.ClearCache();

        // [When] A closed fulfillment order of 1 unit that does have a fulfillment is read
        SpfyOrderApiHelper.CacheFulfillmentOrderLocation(FulfillmentOrderJson('closed', true, 1, 0, '100'), _StoreCodeLbl, SpfyFulfillmentCache);

        // [Then] The unit is recorded as fulfilled at that location
        _Assert.IsTrue(SpfyFulfillmentCache.GetAssignedLocations(_OrderLineIdLbl, TempAssignedLocations), 'A shipped fulfillment order must be counted at its location.');
        TempAssignedLocations.FindFirst();
        _Assert.AreEqual('100', TempAssignedLocations."Location ID", 'The assignment must be cached for the location of the fulfillment order.');
        _Assert.AreEqual(1, TempAssignedLocations."Fulfilled Quantity", 'The shipped quantity must be recorded as fulfilled.');
        _Assert.AreEqual(0, TempAssignedLocations."Fulfillable Quantity", 'Nothing is left to fulfill at that location.');
    end;

    [Test]
    procedure OpenFulfillmentOrderWithoutFulfillment_CountsAsRemainingOnly()
    var
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
    begin
        // [Scenario] The everyday state right after an order comes in: the fulfillment order is open and nothing has
        // shipped yet, so the whole quantity is waiting to be fulfilled at that location.

        // [Given] An empty cache
        SpfyFulfillmentCache.ClearCache();

        // [When] An open fulfillment order of 2 units with 2 remaining and no fulfillment is read
        SpfyOrderApiHelper.CacheFulfillmentOrderLocation(FulfillmentOrderJson('open', false, 2, 2, '200'), _StoreCodeLbl, SpfyFulfillmentCache);

        // [Then] Both units count as still to be fulfilled at that location and none as fulfilled
        _Assert.IsTrue(SpfyFulfillmentCache.GetAssignedLocations(_OrderLineIdLbl, TempAssignedLocations), 'An open fulfillment order must be counted at its location.');
        TempAssignedLocations.FindFirst();
        _Assert.AreEqual(0, TempAssignedLocations."Fulfilled Quantity", 'Nothing has been fulfilled yet.');
        _Assert.AreEqual(2, TempAssignedLocations."Fulfillable Quantity", 'The whole quantity is still to be fulfilled there.');
    end;

    [Test]
    procedure CancelledFulfillmentOrder_IsIgnored()
    var
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
    begin
        // [Scenario] A cancelled fulfillment order will never be shipped and its quantity has been handed to another
        // fulfillment order, so it must not be counted anywhere.

        // [Given] An empty cache
        SpfyFulfillmentCache.ClearCache();

        // [When] A cancelled fulfillment order of 3 units is read
        SpfyOrderApiHelper.CacheFulfillmentOrderLocation(FulfillmentOrderJson('cancelled', false, 3, 3, '100'), _StoreCodeLbl, SpfyFulfillmentCache);

        // [Then] Nothing is recorded
        _Assert.IsFalse(SpfyFulfillmentCache.GetAssignedLocations(_OrderLineIdLbl, TempAssignedLocations), 'A cancelled fulfillment order must be ignored.');
    end;

    [Test]
    procedure StoredOrderJson_RestoresAssignedLocations()
    var
        TempAssignedLocations: Record "NPR Spfy Fulfillment Buffer" temporary;
        SpfyFulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
    begin
        // [Scenario] A retry replays the order JSON stored on the log entry instead of asking Shopify again. The location
        // assignment must come back from that JSON, otherwise the retry imports the order without its locations.

        // [Given] An empty cache
        _Assert.IsFalse(SpfyFulfillmentCache.GetAssignedLocations(_OrderLineIdLbl, TempAssignedLocations), 'The cache must start empty.');

        // [When] The cache is rebuilt from a stored order JSON with 1 unit fulfilled and 2 left at location 100
        SpfyOrderApiHelper.BuildFulfillmentCacheFromOrderJson(StoredOrderJson(_OrderLineIdLbl, '100', 1, 2), SpfyFulfillmentCache);

        // [Then] The location assignment is back in the cache
        _Assert.IsTrue(SpfyFulfillmentCache.GetAssignedLocations(_OrderLineIdLbl, TempAssignedLocations), 'The location assignment must be restored from the stored order JSON.');
        TempAssignedLocations.FindFirst();
        _Assert.AreEqual('100', TempAssignedLocations."Location ID", 'The assignment must be restored for the stored Shopify location.');
        _Assert.AreEqual(1, TempAssignedLocations."Fulfilled Quantity", 'The fulfilled quantity must be restored.');
        _Assert.AreEqual(2, TempAssignedLocations."Fulfillable Quantity", 'The quantity left to fulfill must be restored.');
    end;

    [Test]
    procedure SplitLine_SplitsTheLineDiscountOverTheLocations()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A line that is split by fulfillment location must keep the line discount of the whole Shopify order
        // line: every location line gets the share of its quantity, and the last one gets the rounding remainder, so the
        // split lines together are worth the same as the single line would have been.

        // [Given] 3 units at 100 with a line discount of 30, 2 of them assigned to a linked location
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '201');
        CacheAssignedLocation(_OrderLineIdLbl, '201', 0, 2);
        CreateEcomSalesHeader(EcomSalesHeader);

        // [When] The order line is imported
        SpfyEcomSalesDocImport.ProcessEcommerceSalesLine(OrderLineJson(Item."No.", 3, 100, 30), EcomSalesHeader, LogEntry, _SpfyFulfillmentCache);

        // [Then] Two lines, each with the discount of its own quantity
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(2, EcomSalesLine.Count(), 'The line must be split per location.');
        EcomSalesLine.FindFirst();
        _Assert.AreEqual(Location1.Code, EcomSalesLine."Location Code", 'The assigned quantity must get the linked location.');
        _Assert.AreEqual(2, EcomSalesLine.Quantity, 'The assigned quantity must be on the location line.');
        _Assert.AreEqual(20, EcomSalesLine."Line Discount Amount", 'The location line must get the discount of its own quantity.');
        EcomSalesLine.FindLast();
        _Assert.AreEqual('', EcomSalesLine."Location Code", 'The unassigned quantity must keep the location of the document.');
        _Assert.AreEqual(1, EcomSalesLine.Quantity, 'The unassigned quantity must be on a line of its own.');
        _Assert.AreEqual(10, EcomSalesLine."Line Discount Amount", 'The last line must get the rest of the discount.');
        EcomSalesLine.CalcSums("Line Discount Amount");
        _Assert.AreEqual(30, EcomSalesLine."Line Discount Amount", 'The split lines together must keep the discount of the Shopify order line.');
    end;

    [Test]
    procedure Close_LineReservedAtOldLocation_MovesToShippedLocationAndReleasesReservation()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibraryEcom: Codeunit "NPR Library - E-Commerce";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] The order came in with its line at one location and the line was reserved there. In Shopify the
        // fulfillment order was then moved to another location and shipped from it. When the closed order is processed,
        // the line must ship from the location the goods left, and the reservation at the old location must be released,
        // because Business Central does not let a reserved line change its location.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 310 and 320
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '310');
        CreateLinkedLocation(Location2, '320');

        // [Given] A sales order line of 1 unit at the location linked to 310, reserved against the stock there the way the Reserve page leaves it, with Planned set
        CreateShopifySalesOrder(Location1.Code, 1, 100, 0, SalesHeader, SalesLine);
        LibraryEcom.IncreaseItemInventoryOnLocation(SalesLine."No.", 1, Location1.Code);
        SalesLine.AutoReserve(false);
        SalesLine.Find();
        SalesLine.UpdatePlanned();
        SalesLine.Modify();
        SalesLine.CalcFields("Reserved Qty. (Base)");
        _Assert.AreEqual(1, SalesLine."Reserved Qty. (Base)", 'The line must be reserved before the order closes, otherwise the test proves nothing.');
        _Assert.IsTrue(SalesLine.Planned, 'The fully reserved line must be marked as planned, as after reserving from the Reserve page.');

        // [When] The closed order comes back with the unit shipped from Shopify location 320
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 1, 0, '[]'), FulfillmentText(1, '320', 1, 100), ''),
            LogEntry);

        // [Then] The line ships from the location linked to 320 and is no longer reserved
        SalesLine.Get(SalesLine.RecordId());
        _Assert.AreEqual(Location2.Code, SalesLine."Location Code", 'The line must ship from the location Shopify shipped it from.');
        _Assert.AreEqual(1, SalesLine."Qty. to Ship", 'The unit must be shipped from the new location.');
        SalesLine.CalcFields("Reserved Qty. (Base)");
        _Assert.AreEqual(0, SalesLine."Reserved Qty. (Base)", 'The reservation at the old location must be released.');
    end;

    [Test]
    procedure Close_OneShopifyLineShippedFromTwoLocations_SplitsLineAndKeepsDiscount()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        ShopifyLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] The order line came in as one sales line at one location. In Shopify part of it was moved to another
        // location, and the order shipped 1 unit from each. When the closed order is processed, the line must be split so
        // each unit ships from the location it left, and the two lines together must keep the discount Shopify charged.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 330 and 340
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '330');
        CreateLinkedLocation(Location2, '340');

        // [Given] A sales order line of 2 units at the location linked to 330, with a line discount of 5.55
        CreateShopifySalesOrder(Location1.Code, 2, 100, 5.55, SalesHeader, SalesLine);

        // [When] The closed order comes back with 1 unit shipped from Shopify location 330 and 1 from 340
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 2, 0, DiscountAllocationText(5.55)),
                FulfillmentText(1, '330', 1, 100) + ',' + FulfillmentText(2, '340', 1, 100), ''),
            LogEntry);

        // [Then] One line per location, 1 unit to ship on each, both carrying the Shopify order line
        FilterDocumentItemLines(SalesHeader, ShopifyLine);
        _Assert.AreEqual(2, ShopifyLine.Count(), 'The order line must be split over the two locations it shipped from.');
        ShopifyLine.SetRange("Location Code", Location1.Code);
        ShopifyLine.FindFirst();
        _Assert.AreEqual(1, ShopifyLine."Qty. to Ship", 'The unit shipped from 330 must ship from the location linked to it.');
        ShopifyLine.SetRange("Location Code", Location2.Code);
        ShopifyLine.FindFirst();
        _Assert.AreEqual(1, ShopifyLine."Qty. to Ship", 'The unit shipped from 340 must ship from the location linked to it.');
        _Assert.AreEqual(_OrderLineIdLbl, SpfyAssignedIDMgt.GetAssignedShopifyID(ShopifyLine.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 'The new line must carry the Shopify order line, or the next update and the fulfillment cannot find it.');

        // [Then] The two lines together keep the discount of the Shopify order line
        ShopifyLine.SetRange("Location Code");
        ShopifyLine.CalcSums("Line Discount Amount");
        _Assert.AreEqual(5.55, ShopifyLine."Line Discount Amount", 'The split lines together must keep the discount Shopify charged.');
    end;

    [Test]
    procedure Close_LinesSplitAtImport_KeepTheShopifyDiscount()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        ShopifyLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A Shopify order line of 2 units with a discount of 5.55 was split at import into 1 unit per location,
        // with the rounding remainder on the last line (2.78 and 2.77). When the closed order is processed, the lines must
        // keep 5.55 between them. Working out each line's share on its own gives 2.78 twice, and the invoice is 0.01 short.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 350 and 360
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '350');
        CreateLinkedLocation(Location2, '360');

        // [Given] The two lines the import created
        CreateShopifySalesOrder(Location1.Code, 1, 100, 2.78, SalesHeader, SalesLine1);
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 1, 100, 2.77, SalesLine2);

        // [When] The closed order comes back with 1 unit shipped from each location
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 2, 0, DiscountAllocationText(5.55)),
                FulfillmentText(1, '350', 1, 100) + ',' + FulfillmentText(2, '360', 1, 100),
                AssignedLocationText('350', 1, 0) + ',' + AssignedLocationText('360', 1, 0)),
            LogEntry);

        // [Then] Each line keeps its unit and its location, and the discount adds up to what Shopify charged
        SalesLine1.Get(SalesLine1.RecordId());
        SalesLine2.Get(SalesLine2.RecordId());
        _Assert.AreEqual(Location1.Code, SalesLine1."Location Code", 'The first line must stay where it shipped from.');
        _Assert.AreEqual(1, SalesLine1."Qty. to Ship", 'The first line must ship its unit.');
        _Assert.AreEqual(Location2.Code, SalesLine2."Location Code", 'The second line must stay where it shipped from.');
        _Assert.AreEqual(1, SalesLine2."Qty. to Ship", 'The second line must ship its unit.');
        FilterDocumentItemLines(SalesHeader, ShopifyLine);
        ShopifyLine.CalcSums("Line Discount Amount");
        _Assert.AreEqual(5.55, ShopifyLine."Line Discount Amount", 'The split lines together must keep the discount Shopify charged.');
    end;

    [Test]
    procedure Close_LinesSplitAtImport_LineAddedAtThirdLocationKeepsTheEcommerceLineOfItsUnit()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        Location3: Record Location;
        AddedSalesLine: Record "Sales Line";
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A Shopify order line of 3 units was split at import into 1 unit at one location and 2 units at another, so each sales
        // line points to its own ecommerce document line. Shopify then ships one of the 2 units from a third location. The line added for
        // that unit must point to the ecommerce line the unit came from, or the invoiced quantity lands on the wrong ecommerce line.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 351, 352 and 353
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '351');
        CreateLinkedLocation(Location2, '352');
        CreateLinkedLocation(Location3, '353');

        // [Given] The two lines the import created, 1 unit and 2 units, each with its own ecommerce line
        CreateShopifySalesOrder(Location1.Code, 1, 100, 0, SalesHeader, SalesLine1);
        SalesLine1."NPR Inc Ecom Sales Line Id" := CreateGuid();
        SalesLine1.Modify();
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 2, 100, 0, SalesLine2);
        SalesLine2."NPR Inc Ecom Sales Line Id" := CreateGuid();
        SalesLine2.Modify();

        // [When] The closed order comes back with 1 unit shipped from each of the three Shopify locations
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 3, 0, '[]'),
                FulfillmentText(1, '351', 1, 100) + ',' + FulfillmentText(2, '352', 1, 100) + ',' + FulfillmentText(3, '353', 1, 100), ''),
            LogEntry);

        // [Then] The line added at the third location points to the ecommerce line of the 2-unit line that gave up the unit
        FilterDocumentItemLines(SalesHeader, AddedSalesLine);
        AddedSalesLine.SetRange("Location Code", Location3.Code);
        _Assert.IsTrue(AddedSalesLine.FindFirst(), 'The unit shipped from 353 must get a line at the location linked to it.');
        _Assert.AreEqual(SalesLine2."NPR Inc Ecom Sales Line Id", AddedSalesLine."NPR Inc Ecom Sales Line Id", 'The added line must point to the ecommerce line of the line that gave up the unit.');
    end;

    [Test]
    procedure Close_LinesSplitAtImport_TwoAddedLinesKeepTheEcommerceLinesOfTheirUnits()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        Location3: Record Location;
        Location4: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        ShopifyLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A Shopify order line of 4 units was split at import into 2 units at each of two locations, so each sales line
        // points to its own ecommerce document line. Shopify then ships 1 unit from each of four locations, so both lines give up
        // a unit. Each added line must point to the ecommerce line its unit came from. If both added lines point to the same
        // ecommerce line, that line shows 3 units invoiced against a quantity of 2 and the other shows 1.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 354 to 357
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '354');
        CreateLinkedLocation(Location2, '355');
        CreateLinkedLocation(Location3, '356');
        CreateLinkedLocation(Location4, '357');

        // [Given] The two lines the import created, 2 units each, each with its own ecommerce line
        CreateShopifySalesOrder(Location1.Code, 2, 100, 0, SalesHeader, SalesLine1);
        SalesLine1."NPR Inc Ecom Sales Line Id" := CreateGuid();
        SalesLine1.Modify();
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 2, 100, 0, SalesLine2);
        SalesLine2."NPR Inc Ecom Sales Line Id" := CreateGuid();
        SalesLine2.Modify();

        // [When] The closed order comes back with 1 unit shipped from each of the four Shopify locations
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 4, 0, '[]'),
                FulfillmentText(1, '354', 1, 100) + ',' + FulfillmentText(2, '355', 1, 100) + ',' + FulfillmentText(3, '356', 1, 100) + ',' + FulfillmentText(4, '357', 1, 100), ''),
            LogEntry);

        // [Then] The order line sits on four lines, and each ecommerce line still has its 2 units on the sales lines that point to it
        FilterDocumentItemLines(SalesHeader, ShopifyLine);
        _Assert.AreEqual(4, ShopifyLine.Count(), 'Each of the four locations Shopify shipped from must have its own line.');
        ShopifyLine.SetRange("NPR Inc Ecom Sales Line Id", SalesLine1."NPR Inc Ecom Sales Line Id");
        ShopifyLine.CalcSums(Quantity);
        _Assert.AreEqual(2, ShopifyLine.Quantity, 'The first ecommerce line must keep its 2 units on the sales lines that point to it.');
        ShopifyLine.SetRange("NPR Inc Ecom Sales Line Id", SalesLine2."NPR Inc Ecom Sales Line Id");
        ShopifyLine.CalcSums(Quantity);
        _Assert.AreEqual(2, ShopifyLine.Quantity, 'The second ecommerce line must keep its 2 units on the sales lines that point to it.');
    end;

    [Test]
    procedure Close_LineAddedAtAnotherLocation_KeepsTheDimensionsOfTheOrderLine()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        AddedSalesLine: Record "Sales Line";
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A user set a dimension on an imported sales line. Shopify then ships one of its 2 units from another location,
        // so the close adds a line at that location. The added line must carry the dimensions of the line its unit came from.
        // A line built only from the default dimensions posts that unit without the dimension the user set.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 358 and 359
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '358');
        CreateLinkedLocation(Location2, '359');

        // [Given] A sales order line of 2 units at the location linked to 358, with a dimension the user set on the line
        CreateShopifySalesOrder(Location1.Code, 2, 100, 0, SalesHeader, SalesLine);
        SalesLine."Dimension Set ID" := CreateDimensionSetWithOneValue();
        SalesLine.Modify();

        // [When] The closed order comes back with 1 unit shipped from Shopify location 358 and 1 from 359
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 2, 0, '[]'),
                FulfillmentText(1, '358', 1, 100) + ',' + FulfillmentText(2, '359', 1, 100), ''),
            LogEntry);

        // [Then] The line added at the second location has the dimensions of the line the user changed
        FilterDocumentItemLines(SalesHeader, AddedSalesLine);
        AddedSalesLine.SetRange("Location Code", Location2.Code);
        _Assert.IsTrue(AddedSalesLine.FindFirst(), 'The unit shipped from 359 must get a line at the location linked to it.');
        _Assert.AreEqual(SalesLine."Dimension Set ID", AddedSalesLine."Dimension Set ID", 'The added line must keep the dimensions of the line its unit came from.');
    end;

    [Test]
    procedure Close_RemovedSplitLineWithoutShipment_FollowsShopifyQuantity()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] An order line that was split at import over two locations is refunded in Shopify before anything
        // ships. A refunded line already on the sales order takes its quantity from Shopify, so a split line must too,
        // otherwise the sales order keeps quantities nobody will ship.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 370 and 380
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '370');
        CreateLinkedLocation(Location2, '380');

        // [Given] The order line was imported as 1 unit at the first location and 2 at the second
        CreateShopifySalesOrder(Location1.Code, 1, 100, 0, SalesHeader, SalesLine1);
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 2, 100, 0, SalesLine2);

        // [When] The order closes with the whole line refunded and nothing shipped
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.RemovedLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 3, false), '', ''),
            LogEntry);

        // [Then] Neither line keeps a quantity
        SalesLine1.Get(SalesLine1.RecordId());
        SalesLine2.Get(SalesLine2.RecordId());
        _Assert.AreEqual(0, SalesLine1.Quantity, 'The refunded unit must leave the first line.');
        _Assert.AreEqual(0, SalesLine2.Quantity, 'The refunded units must leave the second line.');
    end;

    [Test]
    procedure Close_UnitShippedFromUnlinkedShopifyLocation_ShipsFromTheOrderLocation()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LinkedLocation: Record Location;
        OrderLocation: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        ShopifyLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A line of 2 units sits at a location linked to Shopify, on an order whose location is not linked. Shopify ships 1 unit
        // from the linked location and 1 from a Shopify location that is not linked to Business Central. Units from a location that is
        // not linked take the order location, as they do at import. The line must not ship both units from the linked location, or the
        // next inventory sync sends Shopify a level one unit too low for it.

        // [Given] A BC location linked to Shopify location 497, and a sales order at a BC location that is not linked, with its line of 2 units at the linked location
        InitializeClose(LogEntry);
        CreateLinkedLocation(LinkedLocation, '497');
        _LibraryWarehouse.CreateLocation(OrderLocation);
        CreateShopifySalesOrder(OrderLocation.Code, 2, 100, 0, SalesHeader, SalesLine);
        SalesLine.Validate("Location Code", LinkedLocation.Code);
        SalesLine.Modify(true);

        // [When] The closed order comes back with 1 unit shipped from Shopify location 497 and 1 from location 498, which is not linked
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 2, 0, '[]'),
                FulfillmentText(1, '497', 1, 100) + ',' + FulfillmentText(2, '498', 1, 100), ''),
            LogEntry);

        // [Then] 1 unit ships from the linked location and 1 from the order location
        FilterDocumentItemLines(SalesHeader, ShopifyLine);
        ShopifyLine.SetRange("Location Code", LinkedLocation.Code);
        ShopifyLine.CalcSums("Qty. to Ship");
        _Assert.AreEqual(1, ShopifyLine."Qty. to Ship", 'Only the unit Shopify shipped from 497 may ship from the location linked to it.');
        ShopifyLine.SetRange("Location Code", OrderLocation.Code);
        ShopifyLine.CalcSums("Qty. to Ship");
        _Assert.AreEqual(1, ShopifyLine."Qty. to Ship", 'The unit shipped from a Shopify location that is not linked must ship from the order location.');
    end;

    [Test]
    procedure Close_SplitLineThatShippedNothing_DoesNotShipTheUnitFromAnUnlinkedShopifyLocation()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        OrderLocation: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        ShopifyLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] An order line of 2 units was split at import into 1 unit at each of two linked locations, on an order whose location
        // is not linked. The merchant moves the second unit to a Shopify location that is not linked to Business Central and ships it from
        // there. The second line shipped nothing from its own location, so it must not ship that unit from there. It goes to the order
        // location, or the next inventory sync sends Shopify a level one unit too low for the second location.

        // [Given] BC locations linked to Shopify locations 461 and 462, and a sales order at a BC location that is not linked
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '461');
        CreateLinkedLocation(Location2, '462');
        _LibraryWarehouse.CreateLocation(OrderLocation);

        // [Given] The two lines the import created, 1 unit at each linked location
        CreateShopifySalesOrder(OrderLocation.Code, 1, 100, 0, SalesHeader, SalesLine1);
        SalesLine1.Validate("Location Code", Location1.Code);
        SalesLine1.Modify(true);
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 1, 100, 0, SalesLine2);

        // [When] The closed order comes back with 1 unit shipped from Shopify location 461 and 1 from location 463, which is not linked
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 2, 0, '[]'),
                FulfillmentText(1, '461', 1, 100) + ',' + FulfillmentText(2, '463', 1, 100), ''),
            LogEntry);

        // [Then] Nothing ships from the second linked location, and the unit from 463 ships from the order location
        FilterDocumentItemLines(SalesHeader, ShopifyLine);
        ShopifyLine.SetRange("Location Code", Location2.Code);
        ShopifyLine.CalcSums("Qty. to Ship");
        _Assert.AreEqual(0, ShopifyLine."Qty. to Ship", 'Shopify shipped nothing from 462, so nothing may ship from the location linked to it.');
        ShopifyLine.SetRange("Location Code", OrderLocation.Code);
        ShopifyLine.CalcSums("Qty. to Ship");
        _Assert.AreEqual(1, ShopifyLine."Qty. to Ship", 'The unit shipped from a Shopify location that is not linked must ship from the order location.');
    end;

    [Test]
    procedure SplitLineReducedInShopify_EachLineFollowsTheQuantityOfItsLocation()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] An order line of 3 units was split at import into 2 units at one location and 1 at another. Before anything ships, the
        // merchant removes 1 unit in Shopify, and Shopify takes it from the first location. Each line must follow the quantity Shopify now
        // holds at its own location. Shrinking the lines in line order leaves 2 units at the first location and none at the second.

        // [Given] A store that takes the line location from the fulfillment, with BC locations linked to Shopify locations 491 and 492
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '491');
        CreateLinkedLocation(Location2, '492');

        // [Given] The two lines the import created, 2 units at the first location and 1 at the second
        CreateShopifySalesOrder(Location1.Code, 2, 100, 0, SalesHeader, SalesLine1);
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 1, 100, 0, SalesLine2);

        // [When] The order comes back with 2 units left on the line, 1 still to ship from each Shopify location
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 2, 2, '[]'), '',
                AssignedLocationText('491', 0, 1) + ',' + AssignedLocationText('492', 0, 1)),
            LogEntry);

        // [Then] Each line keeps 1 unit
        SalesLine1.Get(SalesLine1.RecordId());
        SalesLine2.Get(SalesLine2.RecordId());
        _Assert.AreEqual(1, SalesLine1.Quantity, 'The first line must drop to the 1 unit Shopify holds at its location.');
        _Assert.AreEqual(1, SalesLine2.Quantity, 'The second line must keep the 1 unit Shopify holds at its location.');
    end;

    [Test]
    procedure Close_SplitLinesAfterOptionTurnedOff_ShipOnlyWhatIsLeft()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] An order line was split at import while the option was on, and BC already shipped the second line. The option is then
        // turned off before the order closes. The close must not put Shopify's whole quantity on the first line, or BC ships the unit of the
        // second line a second time.

        // [Given] The two lines the import created: 1 unit at the location linked to 391 and 1 unit at the one linked to 392, the second already shipped by BC
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '391');
        CreateLinkedLocation(Location2, '392');
        CreateShopifySalesOrder(Location1.Code, 1, 100, 0, SalesHeader, SalesLine1);
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 1, 100, 0, SalesLine2);
        SetShippedNotInvoiced(SalesLine2);

        // [Given] The store option is turned off
        SetLocationFromFulfillment(false);

        // [When] The closed order comes back with both units fulfilled at Shopify location 392, which only a rebuild by location would act on
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 2, 0, '[]'),
                FulfillmentText(1, '392', 1, 100) + ',' + FulfillmentText(2, '392', 1, 100), ''),
            LogEntry);

        // [Then] The first line ships only its own unit, from where it is, and the shipped line ships nothing more
        SalesLine1.Get(SalesLine1.RecordId());
        SalesLine2.Get(SalesLine2.RecordId());
        _Assert.AreEqual(1, SalesLine1.Quantity, 'The first line must keep its own unit.');
        _Assert.AreEqual(1, SalesLine1."Qty. to Ship", 'The first line must ship only its own unit.');
        _Assert.AreEqual(Location1.Code, SalesLine1."Location Code", 'With the option off no line may move.');
        _Assert.AreEqual(1, SalesLine2.Quantity, 'The shipped line must keep its unit.');
        _Assert.AreEqual(0, SalesLine2."Qty. to Ship", 'The unit BC already shipped must not be shipped again.');
    end;

    [Test]
    procedure Close_LineShippedByBusinessCentral_IsInvoiced()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] BC shipped the line itself and sent the fulfillment to Shopify. When the closed order is processed, the close must
        // invoice what BC shipped, otherwise the order stays shipped and not invoiced.

        // [Given] A sales order line of 1 unit that BC has shipped but not invoiced
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '393');
        CreateShopifySalesOrder(Location1.Code, 1, 100, 0, SalesHeader, SalesLine);
        SetShippedNotInvoiced(SalesLine);

        // [When] The closed order comes back with that unit fulfilled at the location linked to 393
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 1, 0, '[]'), FulfillmentText(1, '393', 1, 100), ''),
            LogEntry);

        // [Then] The shipped unit is invoiced and not shipped again
        SalesLine.Get(SalesLine.RecordId());
        _Assert.AreEqual(0, SalesLine."Qty. to Ship", 'The unit BC shipped must not be shipped again.');
        _Assert.AreEqual(1, SalesLine."Qty. to Invoice", 'The unit BC shipped must be invoiced when the order closes.');
    end;

    [Test]
    procedure Close_LineLinkedToPurchaseOrder_StaysWhereItIs()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A drop shipment line that is linked to a purchase order cannot change its location in BC. When Shopify shipped it from
        // another location, the close must leave the line where it is instead of failing on every retry.

        // [Given] A sales order line of 1 unit at the location linked to 396, linked to a purchase order line
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '396');
        CreateLinkedLocation(Location2, '397');
        CreateShopifySalesOrder(Location1.Code, 1, 100, 0, SalesHeader, SalesLine);
        SalesLine."Purchase Order No." := 'SPFYPO';
        SalesLine."Purch. Order Line No." := 10000;
        SalesLine.Modify();

        // [When] The closed order comes back with the unit shipped from Shopify location 397
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 1, 0, '[]'), FulfillmentText(1, '397', 1, 100), ''),
            LogEntry);

        // [Then] The line stays where it is and still ships its unit
        SalesLine.Get(SalesLine.RecordId());
        _Assert.AreEqual(Location1.Code, SalesLine."Location Code", 'A line linked to a purchase order must stay where it is.');
        _Assert.AreEqual(1, SalesLine."Qty. to Ship", 'The unit must still be shipped.');
    end;

    [Test]
    procedure MembershipItem_NoSplit()
    var
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        MembershipSalesSetup: Record "NPR MM Members. Sales Setup";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        LocationCodes: List of [Code[10]];
        Quantities: List of [Decimal];
    begin
        // [Scenario] A membership item is an inventory item unless someone changes its type. Its ecommerce line always carries the whole
        // Shopify quantity, so splitting it by location would sell the membership once per location.

        // [Given] An inventory item set up as a membership item, which Shopify assigned to two linked locations
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        MembershipSalesSetup.Init();
        MembershipSalesSetup.Type := MembershipSalesSetup.Type::ITEM;
        MembershipSalesSetup."No." := Item."No.";
        MembershipSalesSetup.Insert();
        CreateLinkedLocation(Location1, '394');
        CreateLinkedLocation(Location2, '395');
        CacheAssignedLocation(_OrderLineIdLbl, '394', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '395', 0, 1);

        // [When] The import works out the location split of the order line
        // [Then] No split
        _Assert.IsFalse(SpfyEcomSalesDocImport.BuildFulfillmentLocationSplit(OrderLineJson(Item."No.", 2), LogEntry, "NPR Ecom Sales Line Type"::Item, '', LocationCodes, Quantities, _SpfyFulfillmentCache), 'A membership line must not be split by location.');
    end;

    [Test]
    procedure SplitLine_RoundsTheDiscountToTheOrderCurrency()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        Location3: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] An order in a currency without decimals is split over three locations. Each share of the line discount must be rounded
        // to that currency, with the rest on the last line, or the sales lines BC creates from them lose a unit of discount.

        // [Given] 3 units at 1000 with a line discount of 100 in a currency without decimals, one unit assigned to each of three linked locations
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '384');
        CreateLinkedLocation(Location2, '385');
        CreateLinkedLocation(Location3, '386');
        CacheAssignedLocation(_OrderLineIdLbl, '384', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '385', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '386', 0, 1);
        CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."Currency Code" := CurrencyWithoutDecimals();
        EcomSalesHeader.Modify();

        // [When] The order line is imported
        SpfyEcomSalesDocImport.ProcessEcommerceSalesLine(OrderLineJson(Item."No.", 3, 1000, 100), EcomSalesHeader, LogEntry, _SpfyFulfillmentCache);

        // [Then] Three lines with whole shares of the discount that add up to the Shopify discount
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(3, EcomSalesLine.Count(), 'The line must be split per location.');
        EcomSalesLine.FindFirst();
        _Assert.AreEqual(33, EcomSalesLine."Line Discount Amount", 'Each share must be rounded to the order currency.');
        EcomSalesLine.FindLast();
        _Assert.AreEqual(34, EcomSalesLine."Line Discount Amount", 'The last line must get the rest of the discount.');
        EcomSalesLine.CalcSums("Line Discount Amount");
        _Assert.AreEqual(100, EcomSalesLine."Line Discount Amount", 'The split lines together must keep the discount of the Shopify order line.');
    end;

    [Test]
    procedure Close_LineThatCannotMove_ShipsWhatItsLocationShipped()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] One line of a split Shopify order line is linked to a purchase order, so BC can neither move it nor change its
        // quantity. Shopify shipped one unit from each location and refunded the third. The blocked line must ship only what its own
        // location shipped, and the other line must still follow Shopify.

        // [Given] Lines split at import: 2 units at the location linked to 211, linked to a purchase order line, and 1 unit at the location linked to 212
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '211');
        CreateLinkedLocation(Location2, '212');
        CreateShopifySalesOrder(Location1.Code, 2, 100, 0, SalesHeader, SalesLine1);
        SalesLine1."Purchase Order No." := 'SPFYPO';
        SalesLine1."Purch. Order Line No." := 10000;
        SalesLine1.Modify();
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 1, 100, 0, SalesLine2);

        // [When] The closed order comes back with 1 unit shipped from Shopify location 211 and 1 from 212
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 2, 0, '[]'),
                FulfillmentText(1, '211', 1, 100) + ',' + FulfillmentText(2, '212', 1, 100), ''),
            LogEntry);

        // [Then] The blocked line stays, keeps its quantity and ships 1, and the other line ships its unit
        SalesLine1.Get(SalesLine1.RecordId());
        SalesLine2.Get(SalesLine2.RecordId());
        _Assert.AreEqual(Location1.Code, SalesLine1."Location Code", 'The blocked line must stay where it is.');
        _Assert.AreEqual(2, SalesLine1.Quantity, 'The blocked line must keep its quantity.');
        _Assert.AreEqual(1, SalesLine1."Qty. to Ship", 'The blocked line must ship only what its own location shipped.');
        _Assert.AreEqual(1, SalesLine2."Qty. to Ship", 'The other line must ship the unit Shopify shipped from its location.');
    end;

    [Test]
    procedure Close_LineThatCannotMove_InvoicesTheDiscountOfTheUnitsItShipped()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] One line of a split Shopify order line is linked to a purchase order, so it keeps its 2 units although only 1
        // shipped. Shopify charged a discount of 20 on the 2 units it shipped. BC invoices half of the discount of a line that
        // ships half of its quantity, so the blocked line must carry 10 per unit on both of its units. If its unshipped unit
        // takes a share of the 20, the posted invoice gets less discount than Shopify charged.

        // [Given] Lines split at import: 2 units at the location linked to 215, linked to a purchase order line, and 1 unit at the location linked to 216
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '215');
        CreateLinkedLocation(Location2, '216');
        CreateShopifySalesOrder(Location1.Code, 2, 100, 0, SalesHeader, SalesLine1);
        SalesLine1."Purchase Order No." := 'SPFYPO';
        SalesLine1."Purch. Order Line No." := 10000;
        SalesLine1.Modify();
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 1, 100, 0, SalesLine2);

        // [When] The closed order comes back with a discount of 20 on 2 units, 1 shipped from Shopify location 215 and 1 from 216
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 2, 0, DiscountAllocationText(20)),
                FulfillmentText(1, '215', 1, 100) + ',' + FulfillmentText(2, '216', 1, 100), ''),
            LogEntry);

        // [Then] The units to invoice carry the whole discount of 20: 10 on the shipped unit of each line
        SalesLine1.Get(SalesLine1.RecordId());
        SalesLine2.Get(SalesLine2.RecordId());
        _Assert.AreEqual(2, SalesLine1.Quantity, 'The blocked line must keep its quantity.');
        _Assert.AreEqual(1, SalesLine1."Qty. to Invoice", 'The blocked line must invoice only the unit it shipped.');
        _Assert.AreEqual(20, SalesLine1."Line Discount Amount", 'The blocked line must carry the discount of its shipped unit on each of its 2 units.');
        _Assert.AreEqual(10, SalesLine2."Line Discount Amount", 'The other line must carry the discount of the unit it shipped.');
    end;

    [Test]
    procedure Close_LineThatCannotMove_KeepsItsQuantityWhenTheOtherLineIsRefunded()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine1: Record "Sales Line";
        SalesLine2: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] The second line of a split Shopify order line is linked to a purchase order. Shopify shipped that line's unit and
        // refunded the first line's unit. The close must not change the quantity of the blocked line, because BC refuses that on a line
        // linked to a purchase order, and the close would then fail on every retry.

        // [Given] Lines split at import: 1 unit at the location linked to 213 and 1 unit at the location linked to 214, the second linked to a purchase order line
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '213');
        CreateLinkedLocation(Location2, '214');
        CreateShopifySalesOrder(Location1.Code, 1, 100, 0, SalesHeader, SalesLine1);
        AddShopifySalesLine(SalesHeader, SalesLine1."No.", Location2.Code, 1, 100, 0, SalesLine2);
        SalesLine2."Purchase Order No." := 'SPFYPO';
        SalesLine2."Purch. Order Line No." := 10000;
        SalesLine2.Modify();

        // [When] The closed order comes back with the unit shipped from Shopify location 214 and the other unit refunded
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine1."No.", 100, 1, 0, '[]'), FulfillmentText(1, '214', 1, 100), ''),
            LogEntry);

        // [Then] The blocked line ships its unit and the refunded line goes to 0
        SalesLine1.Get(SalesLine1.RecordId());
        SalesLine2.Get(SalesLine2.RecordId());
        _Assert.AreEqual(1, SalesLine2.Quantity, 'The blocked line must keep its quantity.');
        _Assert.AreEqual(1, SalesLine2."Qty. to Ship", 'The blocked line must ship the unit Shopify shipped from its location.');
        _Assert.AreEqual(0, SalesLine1.Quantity, 'The refunded unit must leave the other line.');
    end;

    [Test]
    procedure Close_AssembleToOrderLine_TakesTheShopifyQuantity()
    var
        AssemblyHeader: Record "Assembly Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] An assemble-to-order line cannot move to another location, but BC can change its quantity and keeps the assembly order
        // in step. When a unit is removed in Shopify before anything ships, the line must take the Shopify quantity, or the unit nobody ships
        // keeps the sales order open.

        // [Given] A sales order line of 3 units, assembled to order, at the location linked to 471
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '471');
        CreateShopifySalesOrder(Location1.Code, 3, 100, 0, SalesHeader, SalesLine);
        SetAssembleToOrder(SalesLine);
        _Assert.IsTrue(SalesLine.AsmToOrderExists(AssemblyHeader), 'The line must be assembled to order.');

        // [When] The closed order comes back with 2 units shipped from Shopify location 471 and the third unit removed
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 2, 0, '[]'), FulfillmentText(1, '471', 2, 100), ''),
            LogEntry);

        // [Then] The line and its assembly order drop to the 2 shipped units, and the line ships them
        SalesLine.Get(SalesLine.RecordId());
        _Assert.AreEqual(2, SalesLine.Quantity, 'The removed unit must leave the assemble-to-order line.');
        _Assert.AreEqual(2, SalesLine."Qty. to Ship", 'The line must ship the units Shopify shipped.');
        _Assert.IsTrue(SalesLine.AsmToOrderExists(AssemblyHeader), 'The line must still be assembled to order.');
        _Assert.AreEqual(2, AssemblyHeader.Quantity, 'The assembly order must follow the quantity of the line.');
    end;

    [Test]
    procedure Close_AssembleToOrderLineShippedFromAnotherLocation_KeepsItsLocation()
    var
        AssemblyHeader: Record "Assembly Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        SalesHeader: Record "Sales Header";
        SalesLine: Record "Sales Line";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] An assemble-to-order line can change its quantity but not its location. When Shopify ships it from the location of
        // another Shopify location, the line must stay where its assembly order is and take the Shopify quantity.

        // [Given] A sales order line of 3 units, assembled to order, at the location linked to 472, and another BC location linked to 473
        InitializeClose(LogEntry);
        CreateLinkedLocation(Location1, '472');
        CreateLinkedLocation(Location2, '473');
        CreateShopifySalesOrder(Location1.Code, 3, 100, 0, SalesHeader, SalesLine);
        SetAssembleToOrder(SalesLine);
        _Assert.IsTrue(SalesLine.AsmToOrderExists(AssemblyHeader), 'The line must be assembled to order.');

        // [When] The closed order comes back with 2 units shipped from Shopify location 473 and the third unit removed
        SpfyEcomSalesDocImport.UpdateSalesLinesFromJson(SalesHeader,
            ClosedOrderJson(LibrarySpfyImport.ItemLineNodeText(_OrderLineIdLbl, SalesLine."No.", 100, 2, 0, '[]'), FulfillmentText(1, '473', 2, 100), ''),
            LogEntry);

        // [Then] The line keeps its location and takes the 2 shipped units
        SalesLine.Get(SalesLine.RecordId());
        _Assert.AreEqual(Location1.Code, SalesLine."Location Code", 'An assemble-to-order line must keep its location.');
        _Assert.AreEqual(2, SalesLine.Quantity, 'The line must take the Shopify quantity.');
    end;

    [Test]
    procedure SplitLine_SmallDiscountOverFourLocations_NoLineGetsANegativeDiscount()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        Item: Record Item;
        LogEntry: Record "NPR Spfy Event Log Entry";
        Location1: Record Location;
        Location2: Record Location;
        Location3: Record Location;
        Location4: Record Location;
        SpfyEcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
    begin
        // [Scenario] A discount of 0.02 is split over four location lines of one unit each. Rounding every share to the nearest cent gives
        // 0.01 three times and leaves -0.01 for the last line, which BC refuses when it creates the sales line.

        // [Given] 4 units at 100 with a line discount of 0.02, one unit assigned to each of four linked locations
        Initialize(LogEntry, true);
        _LibraryInventory.CreateItem(Item);
        CreateLinkedLocation(Location1, '221');
        CreateLinkedLocation(Location2, '222');
        CreateLinkedLocation(Location3, '223');
        CreateLinkedLocation(Location4, '224');
        CacheAssignedLocation(_OrderLineIdLbl, '221', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '222', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '223', 0, 1);
        CacheAssignedLocation(_OrderLineIdLbl, '224', 0, 1);
        CreateEcomSalesHeader(EcomSalesHeader);

        // [When] The order line is imported
        SpfyEcomSalesDocImport.ProcessEcommerceSalesLine(OrderLineJson(Item."No.", 4, 100, 0.02), EcomSalesHeader, LogEntry, _SpfyFulfillmentCache);

        // [Then] Four lines, none with a negative discount, that together keep the Shopify discount
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        _Assert.AreEqual(4, EcomSalesLine.Count(), 'The line must be split per location.');
        EcomSalesLine.SetFilter("Line Discount Amount", '<0');
        _Assert.IsTrue(EcomSalesLine.IsEmpty(), 'No split line may get a negative discount.');
        EcomSalesLine.SetRange("Line Discount Amount");
        EcomSalesLine.CalcSums("Line Discount Amount");
        _Assert.AreEqual(0.02, EcomSalesLine."Line Discount Amount", 'The split lines together must keep the discount of the Shopify order line.');
    end;

    [Test]
    procedure StoreRecordMissing_OptionCountsAsOff()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
    begin
        // [Scenario] The sales order of a Shopify ecommerce document is created after its Shopify store was deleted. Reading the store
        // option must not stop the document: a store that does not exist has the option off.

        // [Given] An ecommerce document whose event log entry points to a Shopify store that does not exist
        LogEntry.Init();
        LogEntry."Entry No." := 0;
        LogEntry."Store Code" := 'SPFYNOSTORE';
        LogEntry."Shopify ID" := '5099';
        LogEntry."Document Type" := LogEntry."Document Type"::Order;
        LogEntry.Insert();
        CreateEcomSalesHeader(EcomSalesHeader);
        EcomSalesHeader."External No." := '5099';
        EcomSalesHeader.Modify();

        // [When] The option is read for the document
        // [Then] It is off, without an error
        _Assert.IsFalse(SpfyEventLogDocProcessr.IsSetLocationFromFulfillment(EcomSalesHeader), 'A Shopify store that does not exist must count as the option being off.');
    end;

    [Test]
    procedure OrderSavedBeforeTheOptionWasTurnedOn_IsFetchedAgain()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        SpfyStore: Record "NPR Spfy Store";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        Response: JsonToken;
        ItemNo: Code[20];
        Sku: Code[20];
        StoreCode: Code[20];
    begin
        // [Scenario] A log entry saved its order while the option was off, so the saved order has no fulfillment locations.
        // The option is then turned on and the entry is retried. The retry must fetch the order again. If it reuses the saved
        // order, the lines stay at the location of the document.

        // [Given] A log entry with a saved order that has no fulfillment locations
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, '900000000061');
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, LibrarySpfyImport.BuildReplayableItemOrderJson('900000000061', Sku, 666));

        // [Given] The store now takes the line location from the fulfillment
        SetLocationFromFulfillment(StoreCode, true);

        // [When] The order details are requested
        // [Then] The saved order is not reused. The test store has no Shopify Url, so the fetch stops on the missing Shopify Url,
        // and that error shows the fetch was made. SavedOrderWithFulfillmentLocations_IsReused is the control: the same entry with locations does not fail.
        asserterror SpfyOrderApiHelper.GetOrderDetails(LogEntry, Response);
        _Assert.ExpectedError(SpfyStore.FieldCaption("Shopify Url"));
    end;

    [Test]
    procedure SavedOrderWithFulfillmentLocations_IsReused()
    var
        LogEntry: Record "NPR Spfy Event Log Entry";
        LibrarySpfyImport: Codeunit "NPR Library Spfy Import";
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        AssignedLocations: JsonArray;
        OrderToken: JsonToken;
        Response: JsonToken;
        SavedOrder: JsonToken;
        ItemNo: Code[20];
        Sku: Code[20];
        StoreCode: Code[20];
    begin
        // [Scenario] A log entry saved its order while the option was on, so the saved order carries the fulfillment locations,
        // here an empty list. A retry must reuse the saved order. If every retry fetched the order again, each failed entry
        // would call Shopify on every attempt.

        // [Given] A store that takes the line location from the fulfillment
        LibrarySpfyImport.SetupSimpleItemOrder(StoreCode, Sku, ItemNo);
        SetLocationFromFulfillment(StoreCode, true);

        // [Given] A log entry with a saved order that carries the fulfillment locations
        SavedOrder := LibrarySpfyImport.BuildReplayableItemOrderJson('900000000062', Sku, 666);
        SavedOrder.SelectToken('data.order', OrderToken);
        OrderToken.AsObject().Add('assignedLocations', AssignedLocations);
        LibrarySpfyImport.InitLogEntry(LogEntry, StoreCode, '900000000062');
        LibrarySpfyImport.WriteOrderDataBlob(LogEntry, SavedOrder);

        // [When] The order details are requested
        SpfyOrderApiHelper.GetOrderDetails(LogEntry, Response);

        // [Then] The saved order is reused. A fetch would have failed, because the test store has no URL or token
        _Assert.IsTrue(Response.SelectToken('data.order.assignedLocations', OrderToken), 'The saved order must be reused when it carries the fulfillment locations.');
    end;

    local procedure SetLocationFromFulfillment(Enabled: Boolean)
    begin
        SetLocationFromFulfillment(_StoreCodeLbl, Enabled);
    end;

    local procedure SetLocationFromFulfillment(StoreCode: Code[20]; Enabled: Boolean)
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        ShopifyStore.Get(StoreCode);
        ShopifyStore."Set Location from Fulfillment" := Enabled;
        ShopifyStore.Modify();
        SpfyIntegrationMgt.SetRereadSetup();
    end;

    local procedure SetShippedNotInvoiced(var SalesLine: Record "Sales Line")
    begin
        SalesLine."Quantity Shipped" := SalesLine.Quantity;
        SalesLine."Qty. Shipped (Base)" := SalesLine."Quantity (Base)";
        SalesLine."Qty. Shipped Not Invoiced" := SalesLine.Quantity;
        SalesLine."Qty. Shipped Not Invd. (Base)" := SalesLine."Quantity (Base)";
        SalesLine."Outstanding Quantity" := 0;
        SalesLine."Outstanding Qty. (Base)" := 0;
        SalesLine."Qty. to Ship" := 0;
        SalesLine."Qty. to Ship (Base)" := 0;
        SalesLine."Qty. to Invoice" := SalesLine.Quantity;
        SalesLine."Qty. to Invoice (Base)" := SalesLine."Quantity (Base)";
        SalesLine.Modify();
    end;

    local procedure SetAssembleToOrder(var SalesLine: Record "Sales Line")
    var
        BOMComponent: Record "BOM Component";
        ComponentItem: Record Item;
        Item: Record Item;
    begin
        _LibraryInventory.CreateItem(ComponentItem);
        BOMComponent.Init();
        BOMComponent."Parent Item No." := SalesLine."No.";
        BOMComponent."Line No." := 10000;
        BOMComponent."No." := ComponentItem."No.";
        BOMComponent.Insert();
        Item.Get(SalesLine."No.");
        Item."Replenishment System" := Item."Replenishment System"::Assembly;
        Item."Assembly Policy" := Item."Assembly Policy"::"Assemble-to-Order";
        Item.Modify();
        SalesLine.Validate("Qty. to Assemble to Order", SalesLine.Quantity);
        SalesLine.Modify(true);
    end;

    local procedure CurrencyWithoutDecimals(): Code[10]
    var
        Currency: Record Currency;
    begin
        if not Currency.Get('SPFYNODEC') then begin
            Currency.Init();
            Currency.Code := 'SPFYNODEC';
            Currency.Insert();
        end;
        Currency."Amount Rounding Precision" := 1;
        Currency."Unit-Amount Rounding Precision" := 1;
        Currency."Invoice Rounding Precision" := 1;
        Currency.Modify();
        exit(Currency.Code);
    end;

    local procedure Initialize(var LogEntry: Record "NPR Spfy Event Log Entry"; LocationFromFulfillment: Boolean)
    var
        ShopifyStore: Record "NPR Spfy Store";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
    begin
        _SpfyFulfillmentCache.ClearCache();

        if not ShopifyStore.Get(_StoreCodeLbl) then begin
            ShopifyStore.Init();
            ShopifyStore.Code := _StoreCodeLbl;
            ShopifyStore.Insert();
        end;
        ShopifyStore."Sales Order Integration" := true;
        ShopifyStore."Set Location from Fulfillment" := LocationFromFulfillment;
        ShopifyStore.Modify();
        SpfyIntegrationMgt.SetRereadSetup();

        Clear(LogEntry);
        LogEntry."Store Code" := _StoreCodeLbl;
    end;

    local procedure CreateLinkedLocation(var Location: Record Location; ShopifyLocationId: Text[30])
    begin
        _LibraryWarehouse.CreateLocation(Location);
        _LibrarySpfyFulfillment.LinkLocationToShopifyLocation(Location.Code, _StoreCodeLbl, ShopifyLocationId);
    end;

    local procedure CacheAssignedLocation(OrderLineId: Text[30]; ShopifyLocationId: Text[30]; FulfilledQty: Decimal; RemainingQty: Decimal)
    begin
        _SpfyFulfillmentCache.AddAssignedLocationQuantity(OrderLineId, ShopifyLocationId, FulfilledQty, RemainingQty);
    end;

    local procedure InitializeClose(var LogEntry: Record "NPR Spfy Event Log Entry")
    begin
        Initialize(LogEntry, true);
        LogEntry."Document Type" := LogEntry."Document Type"::Order;
    end;

    local procedure CreateShopifySalesOrder(LocationCode: Code[10]; Qty: Decimal; UnitPrice: Decimal; LineDiscountAmount: Decimal; var SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line")
    var
        Customer: Record Customer;
        Item: Record Item;
        LibraryInventory: Codeunit "Library - Inventory";
        LibrarySales: Codeunit "Library - Sales";
    begin
        LibrarySales.CreateCustomer(Customer);
        LibraryInventory.CreateItem(Item);
        LibrarySales.CreateSalesHeader(SalesHeader, SalesHeader."Document Type"::Order, Customer."No.");
        SalesHeader.Validate("Location Code", LocationCode);
        SalesHeader.Modify(true);
        AddShopifySalesLine(SalesHeader, Item."No.", LocationCode, Qty, UnitPrice, LineDiscountAmount, SalesLine);
    end;

    local procedure AddShopifySalesLine(SalesHeader: Record "Sales Header"; ItemNo: Code[20]; LocationCode: Code[10]; Qty: Decimal; UnitPrice: Decimal; LineDiscountAmount: Decimal; var SalesLine: Record "Sales Line")
    var
        LibrarySales: Codeunit "Library - Sales";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        LibrarySales.CreateSalesLine(SalesLine, SalesHeader, SalesLine.Type::Item, ItemNo, Qty);
        SalesLine.Validate("Location Code", LocationCode);
        SalesLine.Validate("Unit Price", UnitPrice);
        SalesLine.Validate("Line Discount Amount", LineDiscountAmount);
        SalesLine.Modify(true);
        SpfyAssignedIDMgt.AssignShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", _OrderLineIdLbl, false);
    end;

    local procedure CreateDimensionSetWithOneValue(): Integer
    var
        Dimension: Record Dimension;
        TempDimensionSetEntry: Record "Dimension Set Entry" temporary;
        DimensionValue: Record "Dimension Value";
        DimensionManagement: Codeunit DimensionManagement;
        LibraryDimension: Codeunit "Library - Dimension";
    begin
        LibraryDimension.CreateDimension(Dimension);
        LibraryDimension.CreateDimensionValue(DimensionValue, Dimension.Code);
        TempDimensionSetEntry."Dimension Code" := DimensionValue."Dimension Code";
        TempDimensionSetEntry."Dimension Value Code" := DimensionValue.Code;
        TempDimensionSetEntry."Dimension Value ID" := DimensionValue."Dimension Value ID";
        TempDimensionSetEntry.Insert();
        exit(DimensionManagement.GetDimensionSetID(TempDimensionSetEntry));
    end;

    local procedure FilterDocumentItemLines(SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line")
    begin
        SalesLine.Reset();
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
    end;

    local procedure ClosedOrderJson(LineNodeText: Text; FulfillmentsText: Text; AssignedLocationsText: Text) OrderResponse: JsonToken
    var
        Builder: TextBuilder;
        InvalidErr: Label 'Built order JSON is not valid.', Locked = true;
    begin
        Builder.Append('{"data":{"order":{"id":"gid://shopify/Order/5001","name":"#5001","sourceName":"web","number":5001,"taxesIncluded":true,');
        Builder.Append('"lineItems":[' + LineNodeText + '],');
        Builder.Append('"fulfillments":[' + FulfillmentsText + '],');
        if AssignedLocationsText <> '' then
            Builder.Append('"assignedLocations":[' + AssignedLocationsText + '],');
        Builder.Append('"shippingLines":[]}}}');
        if not OrderResponse.ReadFrom(Builder.ToText()) then
            Error(InvalidErr);
    end;

    local procedure FulfillmentText(FulfillmentNo: Integer; ShopifyLocationId: Text; Qty: Integer; UnitPrice: Decimal): Text
    var
        Amount: Text;
    begin
        Amount := Format(UnitPrice, 0, 9);
        exit(
            '{"id":"gid://shopify/Fulfillment/' + Format(FulfillmentNo) + '","status":"SUCCESS","displayStatus":"FULFILLED",' +
            '"createdAt":"2026-11-18T10:00:00Z","updatedAt":"2026-11-18T10:00:00Z",' +
            '"orderId":"gid://shopify/Order/5001","email":"buyer@test.com","locationId":"' + ShopifyLocationId + '",' +
            '"fulfillmentLineItems":[{"node":{"id":"gid://shopify/FulfillmentLineItem/' + Format(FulfillmentNo) + '","quantity":' + Format(Qty) + ',' +
            '"lineItem":{"id":"gid://shopify/LineItem/' + _OrderLineIdLbl + '","variant":{"price":"' + Amount + '"},"unfulfilledQuantity":0,"nonFulfillableQuantity":0,"isGiftCard":false,' +
            '"originalUnitPriceSet":{"presentmentMoney":{"amount":"' + Amount + '"}}}}}]}');
    end;

    local procedure AssignedLocationText(ShopifyLocationId: Text; FulfilledQty: Integer; RemainingQty: Integer): Text
    begin
        exit('{"orderLineId":"' + _OrderLineIdLbl + '","locationId":"' + ShopifyLocationId + '","fulfilledQuantity":' + Format(FulfilledQty) + ',"remainingQuantity":' + Format(RemainingQty) + '}');
    end;

    local procedure DiscountAllocationText(DiscountAmount: Decimal): Text
    begin
        exit('[{"allocatedAmountSet":{"presentmentMoney":{"amount":"' + Format(DiscountAmount, 0, 9) + '"}}}]');
    end;

    local procedure OrderLineJson(Sku: Code[20]; UnfulfilledQty: Integer) LineToken: JsonToken
    var
        LineObj: JsonObject;
        TaxLines: JsonArray;
        DiscountAllocations: JsonArray;
    begin
        LineObj.Add('id', 'gid://shopify/LineItem/' + _OrderLineIdLbl);
        LineObj.Add('sku', Sku);
        LineObj.Add('quantity', UnfulfilledQty);
        LineObj.Add('unfulfilledQuantity', UnfulfilledQty);
        LineObj.Add('currentQuantity', UnfulfilledQty);
        LineObj.Add('nonFulfillableQuantity', 0);
        LineObj.Add('isGiftCard', false);
        LineObj.Add('taxLines', TaxLines);
        LineObj.Add('discountAllocations', DiscountAllocations);
        LineToken := LineObj.AsToken();
    end;

    local procedure OrderLineJson(Sku: Code[20]; UnfulfilledQty: Integer; UnitPrice: Decimal; DiscountAmount: Decimal) LineToken: JsonToken
    var
        DiscountAllocations: JsonArray;
        TaxLines: JsonArray;
        AllocationObj: JsonObject;
        DiscountAmountObj: JsonObject;
        DiscountAmountSetObj: JsonObject;
        LineObj: JsonObject;
        UnitPriceObj: JsonObject;
        UnitPriceSetObj: JsonObject;
    begin
        LineObj.Add('id', 'gid://shopify/LineItem/' + _OrderLineIdLbl);
        LineObj.Add('sku', Sku);
        LineObj.Add('title', Sku);
        LineObj.Add('quantity', UnfulfilledQty);
        LineObj.Add('unfulfilledQuantity', UnfulfilledQty);
        LineObj.Add('currentQuantity', UnfulfilledQty);
        LineObj.Add('nonFulfillableQuantity', 0);
        LineObj.Add('isGiftCard', false);
        UnitPriceObj.Add('amount', UnitPrice);
        UnitPriceSetObj.Add('presentmentMoney', UnitPriceObj);
        LineObj.Add('originalUnitPriceSet', UnitPriceSetObj);
        if DiscountAmount <> 0 then begin
            DiscountAmountObj.Add('amount', DiscountAmount);
            DiscountAmountSetObj.Add('presentmentMoney', DiscountAmountObj);
            AllocationObj.Add('allocatedAmountSet', DiscountAmountSetObj);
            DiscountAllocations.Add(AllocationObj);
        end;
        LineObj.Add('taxLines', TaxLines);
        LineObj.Add('discountAllocations', DiscountAllocations);
        LineToken := LineObj.AsToken();
    end;

    local procedure StoredOrderJson(OrderLineId: Text; ShopifyLocationId: Text; FulfilledQty: Decimal; RemainingQty: Decimal) OrderJson: JsonToken
    var
        AssignedLocations: JsonArray;
        AssignedLocationObj: JsonObject;
        DataObj: JsonObject;
        OrderObj: JsonObject;
        RootObj: JsonObject;
    begin
        AssignedLocationObj.Add('orderLineId', OrderLineId);
        AssignedLocationObj.Add('locationId', ShopifyLocationId);
        AssignedLocationObj.Add('fulfilledQuantity', FulfilledQty);
        AssignedLocationObj.Add('remainingQuantity', RemainingQty);
        AssignedLocations.Add(AssignedLocationObj);
        OrderObj.Add('assignedLocations', AssignedLocations);
        DataObj.Add('order', OrderObj);
        RootObj.Add('data', DataObj);
        OrderJson := RootObj.AsToken();
    end;

    local procedure CreateEcomSalesHeader(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader.Init();
        EcomSalesHeader."Document Type" := EcomSalesHeader."Document Type"::Order;
        EcomSalesHeader.Insert(true);
    end;

    local procedure FulfillmentOrderJson(Status: Text; WithFulfillment: Boolean; TotalQty: Integer; RemainingQty: Integer; ShopifyLocationId: Text) FulfillmentOrderEdge: JsonToken
    var
        EdgeObj: JsonObject;
        NodeObj: JsonObject;
        AssignedLocationObj: JsonObject;
        LocationObj: JsonObject;
        FulfillmentsObj: JsonObject;
        FulfillmentEdgeObj: JsonObject;
        FulfillmentNodeObj: JsonObject;
        LineItemsObj: JsonObject;
        PageInfoObj: JsonObject;
        FulfillmentEdges: JsonArray;
        LineItemEdges: JsonToken;
    begin
        NodeObj.Add('id', 'gid://shopify/FulfillmentOrder/9001');
        NodeObj.Add('status', Status);

        LocationObj.Add('id', 'gid://shopify/Location/' + ShopifyLocationId);
        AssignedLocationObj.Add('location', LocationObj);
        NodeObj.Add('assignedLocation', AssignedLocationObj);

        if WithFulfillment then begin
            FulfillmentNodeObj.Add('id', 'gid://shopify/Fulfillment/5001');
            FulfillmentEdgeObj.Add('node', FulfillmentNodeObj);
            FulfillmentEdges.Add(FulfillmentEdgeObj);
        end;
        FulfillmentsObj.Add('edges', FulfillmentEdges);
        NodeObj.Add('fulfillments', FulfillmentsObj);

        PageInfoObj.Add('hasNextPage', false);
        PageInfoObj.Add('endCursor', '');
        LineItemsObj.Add('pageInfo', PageInfoObj);
        LineItemEdges := FulfillmentOrderLinesJson(_OrderLineIdLbl, TotalQty, RemainingQty);
        LineItemsObj.Add('edges', LineItemEdges.AsArray());
        NodeObj.Add('lineItems', LineItemsObj);

        EdgeObj.Add('node', NodeObj);
        FulfillmentOrderEdge := EdgeObj.AsToken();
    end;

    local procedure FulfillmentOrderLinesJson(OrderLineId: Text; TotalQty: Integer; RemainingQty: Integer) LineItemsToken: JsonToken
    var
        Edges: JsonArray;
        EdgeObj: JsonObject;
        LineItemObj: JsonObject;
        NodeObj: JsonObject;
    begin
        NodeObj.Add('id', 'gid://shopify/FulfillmentOrderLineItem/7001');
        NodeObj.Add('totalQuantity', TotalQty);
        NodeObj.Add('remainingQuantity', RemainingQty);
        LineItemObj.Add('id', 'gid://shopify/LineItem/' + OrderLineId);
        NodeObj.Add('lineItem', LineItemObj);
        EdgeObj.Add('node', NodeObj);
        Edges.Add(EdgeObj);
        LineItemsToken := Edges.AsToken();
    end;
}
