// [FEATURE] Click & Collect store stock refresh
codeunit 85674 "NPR NpCs Store Stock Tests"
{
    Subtype = Test;
    TestPermissions = Disabled;

    var
        _Assert: Codeunit Assert;
        _LibEcom: Codeunit "NPR Library Ecommerce";
        _IsInitialized: Boolean;

    [Test]
    procedure EcomOrderLineRefreshesStoreStockInline()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        Location: Record Location;
        NpCsStoreStockItem: Record "NPR NpCs Store Stock Item";
        SalesLine: Record "Sales Line";
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
        LibraryWarehouse: Codeunit "Library - Warehouse";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Body: JsonObject;
        Line: JsonObject;
        Lines: JsonArray;
        CustomerNo: Code[20];
        ExternalNo: Code[20];
        ItemNo: Code[20];
        StoreCode: Code[20];
    begin
        // [SCENARIO] An ecommerce order line at a local Collect Store's location creates the sales order and refreshes the store stock row inline.
        Initialize();

        // [GIVEN] S1.a: store stock enabled, Sales Line modifications logged Detailed, the STORE_STOCK Data Log subscriber for Sales Line running inline, a new location with one local Collect Store, a new item without variants and no inventory, and an ecommerce order for 1 of that item at that location
        EnableStoreStockWithInlineSalesLineSubscriber();
        LibraryWarehouse.CreateLocationWithInventoryPostingSetup(Location);
        StoreCode := CreateLocalCollectStore(Location.Code);
        ItemNo := _LibEcom.CreateItem();
        CustomerNo := _LibEcom.CreateCustomer();
        ExternalNo := _LibEcom.NextExternalNo('STOCK');
        Body := _LibEcom.BuildEcomDocumentBody(ExternalNo, 'order', CustomerNo);
        Body.Add('locationCode', Location.Code);
        Line.Add('type', 'item');
        Line.Add('no', ItemNo);
        Line.Add('quantity', 1);
        Line.Add('unitPrice', 100);
        Line.Add('vatPercent', 0);
        Line.Add('lineAmount', 100);
        Lines.Add(Line);
        Body.Add('salesDocumentLines', Lines);
        SentryCapture.Start();
        _LibEcom.SubmitEcomDocumentBody(Body, ExternalNo, EcomSalesHeader);

        // [WHEN] the ecommerce document is processed into a sales document
        EcomSalesDocProcess.SetShowError(false);
        EcomSalesDocProcess.Run(EcomSalesHeader);
        SentryCapture.Stop();

        // [THEN] the ecommerce document shows the sales order as created, without an error
        EcomSalesHeader.Get(EcomSalesHeader."Entry No.");
        _Assert.AreEqual('', EcomSalesHeader."Last Error Message", 'S1.a: Last Error Message of the ecommerce document');
        _Assert.AreNotEqual('', EcomSalesHeader."Created Doc No.", StrSubstNo('S1.a: Created Doc No. of ecommerce document %1', ExternalNo));
        _Assert.AreEqual(EcomSalesHeader."Creation Status"::Created, EcomSalesHeader."Creation Status", StrSubstNo('S1.a: Creation Status of ecommerce document %1', ExternalNo));

        // [THEN] the sales order holds the item line at the location
        SalesLine.SetRange("Document Type", SalesLine."Document Type"::Order);
        SalesLine.SetRange("Document No.", EcomSalesHeader."Created Doc No.");
        SalesLine.SetRange(Type, SalesLine.Type::Item);
        SalesLine.SetRange("No.", ItemNo);
        _Assert.IsTrue(SalesLine.FindFirst(), StrSubstNo('S1.a: sales line of item %1 on sales order %2', ItemNo, EcomSalesHeader."Created Doc No."));
        _Assert.AreEqual(Location.Code, SalesLine."Location Code", StrSubstNo('S1.a: Location Code of the sales line of item %1', ItemNo));

        // [THEN] the store stock row of the store and item holds inventory 0 minus the 0 on sales orders read before the line was written
        _Assert.IsTrue(NpCsStoreStockItem.Get(StoreCode, ItemNo, ''), StrSubstNo('S1.a: store stock row of store %1, item %2, blank variant', StoreCode, ItemNo));
        _Assert.AreEqual(0, NpCsStoreStockItem."Stock Qty.", StrSubstNo('S1.a: Stock Qty. of store %1, item %2', StoreCode, ItemNo));
    end;

    local procedure Initialize()
    begin
        if _IsInitialized then
            exit;
        _LibEcom.ResetEcomSetupToDefaults();
        _IsInitialized := true;
    end;

    local procedure EnableStoreStockWithInlineSalesLineSubscriber()
    var
        DataLogSetupTable: Record "NPR Data Log Setup (Table)";
        DataLogSubscriber: Record "NPR Data Log Subscriber";
        NpCsStoreStockSetup: Record "NPR NpCs Store Stock Setup";
        NpCsStoreStockTestSubs: Codeunit "NPR NpCs Store Stock Test Subs";
    begin
        // Insert() and Modify() without triggers: enabling through Modify(true) publishes web services.
        if not NpCsStoreStockSetup.Get() then begin
            NpCsStoreStockSetup.Init();
            NpCsStoreStockSetup."Store Stock Enabled" := true;
            NpCsStoreStockSetup.Insert();
        end else begin
            NpCsStoreStockSetup."Store Stock Enabled" := true;
            NpCsStoreStockSetup.Modify();
        end;

        if not DataLogSetupTable.Get(Database::"Sales Line") then begin
            DataLogSetupTable.Init();
            DataLogSetupTable."Table ID" := Database::"Sales Line";
            DataLogSetupTable.Insert();
        end;
        DataLogSetupTable."Log Insertion" := DataLogSetupTable."Log Insertion"::Simple;
        DataLogSetupTable."Log Modification" := DataLogSetupTable."Log Modification"::Detailed;
        DataLogSetupTable.Modify();

        if not DataLogSubscriber.Get(NpCsStoreStockTestSubs.StoreStockSubscriberCode(), Database::"Sales Line", '') then begin
            DataLogSubscriber.Init();
            DataLogSubscriber.Code := NpCsStoreStockTestSubs.StoreStockSubscriberCode();
            DataLogSubscriber."Table ID" := Database::"Sales Line";
            DataLogSubscriber."Company Name" := '';
            DataLogSubscriber.Insert();
        end;
        DataLogSubscriber."Data Processing Codeunit ID" := Codeunit::"NPR NpCs Store Stock Data Mgt.";
        DataLogSubscriber."Direct Data Processing" := true;
        DataLogSubscriber.Modify();
    end;

    local procedure CreateLocalCollectStore(LocationCode: Code[10]): Code[20]
    var
        NpCsStore: Record "NPR NpCs Store";
        LibraryUtility: Codeunit "Library - Utility";
    begin
        NpCsStore.Init();
        NpCsStore.Code := LibraryUtility.GenerateRandomCode20(NpCsStore.FieldNo(Code), Database::"NPR NpCs Store");
        NpCsStore."Company Name" := CopyStr(CompanyName(), 1, MaxStrLen(NpCsStore."Company Name"));
        NpCsStore."Local Store" := true;
        NpCsStore."Location Code" := LocationCode;
        NpCsStore.Insert();
        exit(NpCsStore.Code);
    end;
}
