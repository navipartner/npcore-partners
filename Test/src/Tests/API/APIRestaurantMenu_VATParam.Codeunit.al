#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 85198 "NPR APIRestMenu VATParam"
{
    // [FEATURE] Restaurant Menu API — optional vatBusinessPostingGroup query param overrides VAT for price calc

    Subtype = Test;

    var
        _Initialized: Boolean;
        _PostingProfileVATBusGroupCode: Code[20];
        _POSUnit: Record "NPR POS Unit";
        _POSStore: Record "NPR POS Store";
        _Item: Record Item;
        _Restaurant: Record "NPR NPRE Restaurant";
        _Menu: Record "NPR NPRE Menu";
        _MenuCategory: Record "NPR NPRE Menu Category";
        _AltVATBusGroupCode: Code[20];

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OverridesVATViaQueryParam()
    var
        Assert: Codeunit Assert;
        DefaultPrice: Decimal;
        OverriddenPrice: Decimal;
    begin
        // [SCENARIO] When ?vatBusinessPostingGroup=<alt> is provided, the API uses the alternate VAT setup.
        Initialize();
        SetItemPriceAndAddToMenu(125.00);

        DefaultPrice := GetUnitPrice('');
        OverriddenPrice := GetUnitPrice(_AltVATBusGroupCode);

        Assert.AreNotEqual(DefaultPrice, OverriddenPrice, 'Price should differ when VAT group is overridden');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure BlankQueryParamUsesDefault()
    var
        Assert: Codeunit Assert;
        POSPostingProfile: Record "NPR POS Posting Profile";
        PriceNoParam: Decimal;
        PriceBlankParam: Decimal;
    begin
        Initialize();
        SetItemPriceAndAddToMenu(125.00);
        SetPostingProfileVATBusGroup(POSPostingProfile, _AltVATBusGroupCode);

        PriceNoParam := GetUnitPrice('');
        PriceBlankParam := GetUnitPriceWithRawQueryParam('');

        Assert.AreNotEqual(GetUnitPrice(_PostingProfileVATBusGroupCode), PriceNoParam, 'Test setup: the store VAT group should give a different price than the item price VAT group');
        Assert.AreEqual(PriceNoParam, PriceBlankParam, 'Blank query param should match no-param behavior');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvalidVATBusinessPostingGroupReturns400()
    var
        LibraryNPRetailAPI: Codeunit "NPR Library - NPRetail API";
        Assert: Codeunit Assert;
        Response: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        JToken: JsonToken;
        Path: Text;
        StatusCode: Integer;
    begin
        // [SCENARIO] An unknown vatBusinessPostingGroup returns 400 Bad Request.
        Initialize();
        SetItemPriceAndAddToMenu(125.00);

        QueryParams.Add('vatBusinessPostingGroup', 'NOTREAL');
        Path := '/restaurant/' + FormatGuid(_Restaurant.SystemId) + '/menu/' + FormatGuid(_Menu.SystemId);
        Response := LibraryNPRetailAPI.CallApi('GET', Path, Body, QueryParams, Headers);

        Assert.IsFalse(LibraryNPRetailAPI.IsSuccessStatusCode(Response), 'Unknown VAT group should fail');

        Response.Get('statusCode', JToken);
        StatusCode := JToken.AsValue().AsInteger();
        Assert.AreEqual(400, StatusCode, 'Unknown VAT Business Posting Group should return 400');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure MissingVATPostingSetupReportsOffendingItem()
    var
        LibraryNPRetailAPI: Codeunit "NPR Library - NPRetail API";
        LibraryERM: Codeunit "Library - ERM";
        Assert: Codeunit Assert;
        VATBusGroupNoSetup: Record "VAT Business Posting Group";
        Response: JsonObject;
        ResponseBody: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        JToken: JsonToken;
        Path: Text;
        StatusCode: Integer;
        ErrorText: Text;
    begin
        // [SCENARIO] An existing VAT Bus. Posting Group that has NO VAT Posting Setup for the menu item's VAT Prod. Posting Group
        //             returns 400 with an error text that names the offending item — exercising the per-item error path that
        //             replaced the prior pre-validation loop.
        Initialize();
        SetItemPriceAndAddToMenu(125.00);

        LibraryERM.CreateVATBusinessPostingGroup(VATBusGroupNoSetup);
        Commit();

        QueryParams.Add('vatBusinessPostingGroup', VATBusGroupNoSetup.Code);
        Path := '/restaurant/' + FormatGuid(_Restaurant.SystemId) + '/menu/' + FormatGuid(_Menu.SystemId);
        Response := LibraryNPRetailAPI.CallApi('GET', Path, Body, QueryParams, Headers);

        Assert.IsFalse(LibraryNPRetailAPI.IsSuccessStatusCode(Response), 'Missing VAT Posting Setup should fail');

        Response.Get('statusCode', JToken);
        StatusCode := JToken.AsValue().AsInteger();
        Assert.AreEqual(400, StatusCode, 'Missing VAT Posting Setup should return 400');

        ResponseBody := LibraryNPRetailAPI.GetResponseBody(Response);
        if ResponseBody.Get('message', JToken) then
            ErrorText := JToken.AsValue().AsText();
        Assert.IsTrue(StrPos(ErrorText, _Item."No.") > 0, StrSubstNo('Error text should name the offending item (%1), got: %2', _Item."No.", ErrorText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NoQueryParamUsesStorePostingProfileVatGroup()
    var
        Assert: Codeunit Assert;
        POSPostingProfile: Record "NPR POS Posting Profile";
        PriceNoParam: Decimal;
        PriceItemGroup: Decimal;
        PriceStoreGroup: Decimal;
    begin
        Initialize();
        SetItemPriceAndAddToMenu(125.00);
        SetPostingProfileVATBusGroup(POSPostingProfile, _AltVATBusGroupCode);

        PriceNoParam := GetUnitPrice('');
        PriceItemGroup := GetUnitPrice(_PostingProfileVATBusGroupCode);
        PriceStoreGroup := GetUnitPrice(_AltVATBusGroupCode);

        Assert.AreEqual(_PostingProfileVATBusGroupCode, _Item."VAT Bus. Posting Gr. (Price)", 'Test setup: the item price VAT group should be the original posting profile group');
        Assert.AreNotEqual(PriceItemGroup, PriceStoreGroup, 'Test setup: the two VAT groups should give different prices');
        Assert.AreEqual(PriceStoreGroup, PriceNoParam, 'Without the query param the price should follow the store posting profile VAT group');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NoQueryParamFallsBackToItemPriceVatGroupWhenProfileHasNoVatGroup()
    var
        Assert: Codeunit Assert;
        POSPostingProfile: Record "NPR POS Posting Profile";
        PriceNoParam: Decimal;
        PriceItemGroup: Decimal;
    begin
        Initialize();
        SetItemPriceAndAddToMenu(125.00);
        SetPostingProfileVATBusGroup(POSPostingProfile, '');

        PriceNoParam := GetUnitPrice('');
        PriceItemGroup := GetUnitPrice(_Item."VAT Bus. Posting Gr. (Price)");

        Assert.AreEqual(PriceItemGroup, PriceNoParam, 'With no VAT group on the posting profile the price should follow the item price VAT group');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure QueryParamOverridesStorePostingProfileVatGroup()
    var
        Assert: Codeunit Assert;
        POSPostingProfile: Record "NPR POS Posting Profile";
        PriceNoParam: Decimal;
        PriceItemGroup: Decimal;
    begin
        Initialize();
        SetItemPriceAndAddToMenu(125.00);
        SetPostingProfileVATBusGroup(POSPostingProfile, _AltVATBusGroupCode);

        PriceNoParam := GetUnitPrice('');
        PriceItemGroup := GetUnitPrice(_PostingProfileVATBusGroupCode);

        Assert.AreNotEqual(PriceNoParam, PriceItemGroup, 'An explicit VAT group should override the store posting profile VAT group');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NoQueryParamMatchesPosSaleUnitPrice()
    var
        Assert: Codeunit Assert;
        POSPostingProfile: Record "NPR POS Posting Profile";
        MenuUnitPrice: Decimal;
        SaleUnitPrice: Decimal;
    begin
        Initialize();
        SetItemPriceAndAddToMenu(125.00);
        SetPostingProfileVATBusGroup(POSPostingProfile, _AltVATBusGroupCode);

        MenuUnitPrice := GetUnitPrice('');
        SaleUnitPrice := GetPosSaleUnitPrice();

        Assert.AreNotEqual(GetUnitPrice(_PostingProfileVATBusGroupCode), SaleUnitPrice, 'Test setup: the POS sale should price with the store VAT group, not the item price VAT group');
        Assert.AreEqual(SaleUnitPrice, MenuUnitPrice, 'The menu without the query param should return the same unit price as a POS sale on the same POS unit');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NoQueryParamMissingVATPostingSetupForStoreGroupReturns400()
    var
        Assert: Codeunit Assert;
        LibraryERM: Codeunit "Library - ERM";
        LibraryNPRetailAPI: Codeunit "NPR Library - NPRetail API";
        POSPostingProfile: Record "NPR POS Posting Profile";
        VATBusGroupNoSetup: Record "VAT Business Posting Group";
        Response: JsonObject;
        ResponseBody: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        JToken: JsonToken;
        Path: Text;
        ErrorText: Text;
    begin
        Initialize();
        SetItemPriceAndAddToMenu(125.00);
        LibraryERM.CreateVATBusinessPostingGroup(VATBusGroupNoSetup);
        SetPostingProfileVATBusGroup(POSPostingProfile, VATBusGroupNoSetup.Code);

        Path := '/restaurant/' + FormatGuid(_Restaurant.SystemId) + '/menu/' + FormatGuid(_Menu.SystemId);
        Response := LibraryNPRetailAPI.CallApi('GET', Path, Body, QueryParams, Headers);

        Assert.IsFalse(LibraryNPRetailAPI.IsSuccessStatusCode(Response), 'A store VAT group without VAT Posting Setup should fail without the query param');
        Response.Get('statusCode', JToken);
        Assert.AreEqual(400, JToken.AsValue().AsInteger(), 'A store VAT group without VAT Posting Setup should return 400');
        ResponseBody := LibraryNPRetailAPI.GetResponseBody(Response);
        if ResponseBody.Get('message', JToken) then
            ErrorText := JToken.AsValue().AsText();
        Assert.IsTrue(StrPos(ErrorText, _Item."No.") > 0, StrSubstNo('Error text should name the offending item (%1), got: %2', _Item."No.", ErrorText));
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PostingProfileVatGroupChangeRefreshesMenuLastUpdated()
    var
        Assert: Codeunit Assert;
        POSPostingProfile: Record "NPR POS Posting Profile";
        LastUpdatedBefore: DateTime;
    begin
        Initialize();
        SetItemPriceAndAddToMenu(125.00);
        _Menu.Find();
        LastUpdatedBefore := _Menu."Last Updated";

        Sleep(100);
        SetPostingProfileVATBusGroup(POSPostingProfile, _AltVATBusGroupCode);

        _Menu.Find();
        Assert.IsTrue(_Menu."Last Updated" > LastUpdatedBefore, 'Last Updated should be refreshed after the posting profile VAT group changes');
    end;

    local procedure SetPostingProfileVATBusGroup(var POSPostingProfile: Record "NPR POS Posting Profile"; VATBusGroupCode: Code[20])
    begin
        _Item.Find();
        _POSStore.Find();
        POSPostingProfile.Get(_POSStore."POS Posting Profile");
        POSPostingProfile."VAT Bus. Posting Group" := VATBusGroupCode;
        POSPostingProfile.Modify();
        Commit();
    end;

    local procedure GetPosSaleUnitPrice(): Decimal
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSession: Codeunit "NPR POS Session";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
    begin
        LibraryPOSMock.InitializePOSSessionAndStartSale(POSSession, _POSUnit, POSSale);
        LibraryPOSMock.CreateItemLine(POSSession, _Item."No.", 1);
        POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        exit(SaleLinePOS."Unit Price");
    end;

    local procedure Initialize()
    var
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        LibraryNPRetailAPI: Codeunit "NPR Library - NPRetail API";
        LibraryERM: Codeunit "Library - ERM";
        ItemRoutingProfile: Record "NPR NPRE Item Routing Profile";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSRestProfile: Record "NPR POS NPRE Rest. Profile";
        ServFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        UserSetup: Record "User Setup";
        AltVATBusGroup: Record "VAT Business Posting Group";
        AltVATPostingSetup: Record "VAT Posting Setup";
        GLSetup: Record "General Ledger Setup";
    begin
        if _Initialized then begin
            ResetPostingProfileVATBusGroup();
            exit;
        end;

        LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR API Restaurant');

        GLSetup.Get();
        GLSetup."Unit-Amount Rounding Precision" := 0.01;
        GLSetup.Modify();

        LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        LibraryPOSMasterData.CreatePOSStore(_POSStore, POSPostingProfile.Code);
        LibraryPOSMasterData.CreatePOSUnit(_POSUnit, _POSStore.Code, POSPostingProfile.Code);
        _POSUnit."POS Type" := _POSUnit."POS Type"::UNATTENDED;
        _POSUnit.Modify();

        if not UserSetup.Get(UserId) then begin
            UserSetup.Init();
            UserSetup."User ID" := CopyStr(UserId, 1, MaxStrLen(UserSetup."User ID"));
            UserSetup.Insert();
        end;
        UserSetup."NPR POS Unit No." := _POSUnit."No.";
        UserSetup.Modify();

        LibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item, _POSUnit, _POSStore);

        LibraryERM.CreateVATBusinessPostingGroup(AltVATBusGroup);
        _AltVATBusGroupCode := AltVATBusGroup.Code;
        LibraryERM.CreateVATPostingSetup(AltVATPostingSetup, _AltVATBusGroupCode, _Item."VAT Prod. Posting Group");
        AltVATPostingSetup."VAT %" := 0;
        AltVATPostingSetup."VAT Calculation Type" := AltVATPostingSetup."VAT Calculation Type"::"Normal VAT";
        AltVATPostingSetup."VAT Identifier" := 'ZERO';
        AltVATPostingSetup."Sales VAT Account" := LibraryERM.CreateGLAccountNo();
        AltVATPostingSetup."Purchase VAT Account" := LibraryERM.CreateGLAccountNo();
        AltVATPostingSetup.Modify();

        LibraryRestaurant.CreateRestaurantSetup(RestaurantSetup);
        LibraryRestaurant.CreateServiceFlowProfile(ServFlowProfile);
        LibraryRestaurant.CreateRestaurant(_Restaurant, ServFlowProfile.Code);
        LibraryRestaurant.CreatePOSRestaurantProfile(POSRestProfile, _Restaurant.Code);

        LibraryRestaurant.CreateItemRoutingProfile(ItemRoutingProfile);
        LibraryRestaurant.LinkItemToRoutingProfile(_Item, ItemRoutingProfile.Code);

        LibraryRestaurant.CreateMenu(_Menu, _Restaurant.Code);
        LibraryRestaurant.CreateMenuCategory(_MenuCategory, _Restaurant.Code, _Menu.Code, 'TEST');

        POSPostingProfile.Get(POSPostingProfile.Code);
        _PostingProfileVATBusGroupCode := POSPostingProfile."VAT Bus. Posting Group";

        _Initialized := true;
        Commit();
    end;

    local procedure ResetPostingProfileVATBusGroup()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
    begin
        _POSStore.Find();
        POSPostingProfile.Get(_POSStore."POS Posting Profile");
        if POSPostingProfile."VAT Bus. Posting Group" = _PostingProfileVATBusGroupCode then
            exit;
        POSPostingProfile."VAT Bus. Posting Group" := _PostingProfileVATBusGroupCode;
        POSPostingProfile.Modify();
        Commit();
    end;

    local procedure SetItemPriceAndAddToMenu(UnitPrice: Decimal)
    var
        LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        MenuItem: Record "NPR NPRE Menu Item";
    begin
        _Item.Find();
        _Item."Unit Price" := UnitPrice;
        _Item.Modify();

        MenuItem.SetRange("Restaurant Code", _Restaurant.Code);
        MenuItem.SetRange("Menu Code", _Menu.Code);
        MenuItem.DeleteAll();

        LibraryRestaurant.CreateMenuItem(MenuItem, _Restaurant.Code, _Menu.Code, _MenuCategory."Category Code", _Item."No.");
        Commit();
    end;

    local procedure GetUnitPrice(VATBusGroup: Code[20]) UnitPrice: Decimal
    begin
        if VATBusGroup = '' then
            UnitPrice := GetUnitPriceWithRawQueryParam('NONE')
        else
            UnitPrice := GetUnitPriceWithRawQueryParam(VATBusGroup);
    end;

    local procedure GetUnitPriceWithRawQueryParam(QueryParamValue: Text) UnitPrice: Decimal
    var
        LibraryNPRetailAPI: Codeunit "NPR Library - NPRetail API";
        Assert: Codeunit Assert;
        Response: JsonObject;
        Body: JsonObject;
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
        ResponseBody: JsonObject;
        JToken: JsonToken;
        Categories: JsonArray;
        Items: JsonArray;
        CategoryObj: JsonObject;
        ItemObj: JsonObject;
        Path: Text;
    begin
        if QueryParamValue <> 'NONE' then
            QueryParams.Add('vatBusinessPostingGroup', QueryParamValue);

        Path := '/restaurant/' + FormatGuid(_Restaurant.SystemId) + '/menu/' + FormatGuid(_Menu.SystemId);
        Response := LibraryNPRetailAPI.CallApi('GET', Path, Body, QueryParams, Headers);
        Assert.IsTrue(LibraryNPRetailAPI.IsSuccessStatusCode(Response), 'Get menu should succeed');

        ResponseBody := LibraryNPRetailAPI.GetResponseBody(Response);
        ResponseBody.Get('menuContent', JToken);
        JToken.AsObject().Get('categories', JToken);
        Categories := JToken.AsArray();
        Categories.Get(0, JToken);
        CategoryObj := JToken.AsObject();
        CategoryObj.Get('items', JToken);
        Items := JToken.AsArray();
        Items.Get(0, JToken);
        ItemObj := JToken.AsObject();
        ItemObj.Get('unitPrice', JToken);
        UnitPrice := JToken.AsValue().AsDecimal();
    end;

    local procedure FormatGuid(Id: Guid): Text
    begin
        exit(Format(Id, 0, 4).ToLower());
    end;
}
#endif
