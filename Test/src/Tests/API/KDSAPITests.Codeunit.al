#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 85680 "NPR KDS API Tests"
{
    Subtype = Test;

    var
        _POSStore: Record "NPR POS Store";
        _POSUnit: Record "NPR POS Unit";
        _Restaurant: Record "NPR NPRE Restaurant";
        _SeatingLocation: Record "NPR NPRE Seating Location";
        _ServFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        _Assert: Codeunit Assert;
        _LibraryNPRetailAPI: Codeunit "NPR Library - NPRetail API";
        _LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        _LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        _LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        _POSInitialized: Boolean;
        _RestaurantInitialized: Boolean;
        _MainCourseStepTok: Label 'MAIN', Locked = true;

    #region Setup

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DelayThresholdsConfigured_SetupRequested_ThresholdsReturned()
    var
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        Body: JsonObject;
        Response: JsonObject;
    begin
        // [SCENARIO] A KDS screen reads the delay thresholds from Restaurant Setup through the API
        // [GIVEN] Restaurant Setup with both thresholds set
        Initialize();
        RestaurantSetup.Get();
        RestaurantSetup."Delayed Ord. Threshold 1 (min)" := 12;
        RestaurantSetup."Delayed Ord. Threshold 2 (min)" := 25;
        RestaurantSetup.Modify();

        // [WHEN] The setup is requested
        Response := Get('/kds/setup');

        // [THEN] Both thresholds and the server id are returned
        AssertStatus(Response, 200, 'Reading the KDS setup should succeed.');
        Body := _LibraryNPRetailAPI.GetResponseBody(Response);
        _Assert.AreEqual(12, GetInteger(Body, 'warningAfterMinutes'), 'The first threshold should be returned as warningAfterMinutes.');
        _Assert.AreEqual(25, GetInteger(Body, 'errorAfterMinutes'), 'The second threshold should be returned as errorAfterMinutes.');
        _Assert.AreNotEqual('', GetText(Body, 'serverId'), 'The response should carry the server id.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure PermissionSetMissing_SetupRequested_Forbidden()
    var
        AccessControl: Record "Access Control";
        Response: JsonObject;
    begin
        // [SCENARIO] The kds module is gated on its own permission set
        // [GIVEN] A user without NPR API KDS
        AccessControl.SetRange("User Security ID", UserSecurityId());
        AccessControl.SetRange("Role ID", 'NPR API KDS');
        AccessControl.DeleteAll();

        // [WHEN] The setup is requested
        Response := Get('/kds/setup');

        // [THEN] The request is refused
        AssertStatus(Response, 403, 'A user without the KDS permission set should be refused.');
    end;

    #endregion

    #region Reading orders

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TwoStationsWithWork_RefreshedForOneStation_OnlyThatStationsOrderReturned()
    var
        FirstWaiterPad: Record "NPR NPRE Waiter Pad";
        SecondWaiterPad: Record "NPR NPRE Waiter Pad";
        Orders: JsonArray;
        Response: JsonObject;
    begin
        // [SCENARIO] A station screen only sees the orders routed to its station
        // [GIVEN] Two orders, each sent to a station of its own
        Initialize();
        CreatePadAndSendToNewStation(FirstWaiterPad);
        CreatePadAndSendToNewStation(SecondWaiterPad);

        // [WHEN] The board is refreshed for the first station
        Response := Post('/kds/orders/refresh', RefreshBody(StationForPad(FirstWaiterPad."No."), false, ''));

        // [THEN] Only the first order is returned
        AssertStatus(Response, 200, 'Refreshing the board should succeed.');
        Orders := ResponseOrders(Response);
        _Assert.IsTrue(ContainsOrder(Orders, OrderForPad(FirstWaiterPad."No.")), 'The order at the requested station should be on the board.');
        _Assert.IsFalse(ContainsOrder(Orders, OrderForPad(SecondWaiterPad."No.")), 'The order at the other station should not be on the board.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishedOrder_FinishedOrdersRequested_OrderReturnedThereAndNotOnTheBoard()
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
        QueryParams: Dictionary of [Text, Text];
        Response: JsonObject;
        OrderId: BigInteger;
    begin
        // [SCENARIO] A finished order moves from the board to the finished list
        // [GIVEN] An order that has been finished
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");
        _LibraryRestaurant.FinishKitchenOrder(OrderId);

        // [WHEN] The finished orders of the last hour are requested
        QueryParams.Add('restaurantId', _Restaurant.Code);
        QueryParams.Add('startingFrom', Format(CurrentDateTime() - (60 * 60 * 1000), 0, 9));
        Response := Get('/kds/orders/finished', QueryParams);

        // [THEN] The order is among them
        AssertStatus(Response, 200, 'Reading finished orders should succeed.');
        _Assert.IsTrue(ContainsOrder(ResponseOrders(Response), OrderId), 'The finished order should be in the finished list.');

        // [WHEN] The board is refreshed without finished orders
        Response := Post('/kds/orders/refresh', RefreshBody('', false, ''));

        // [THEN] The order is no longer on the board
        AssertStatus(Response, 200, 'Refreshing the board should succeed.');
        _Assert.IsFalse(ContainsOrder(ResponseOrders(Response), OrderId), 'A finished order should not be on the open board.');

        // [WHEN] The board is refreshed with finished orders included
        Response := Post('/kds/orders/refresh', RefreshBody('', true, ''));

        // [THEN] The order is back on the board
        AssertStatus(Response, 200, 'Refreshing the board with finished orders should succeed.');
        _Assert.IsTrue(ContainsOrder(ResponseOrders(Response), OrderId), 'A finished order should be on the board when asked for.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvalidIncludeFinished_BoardRefreshed_BadRequest()
    var
        Body: JsonObject;
    begin
        // [SCENARIO] includeFinished must be a JSON boolean
        Initialize();
        Body.Add('restaurantId', _Restaurant.Code);
        Body.Add('includeFinished', 'maybe');
        AssertStatus(Post('/kds/orders/refresh', Body), 400, 'An unreadable includeFinished should answer 400.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnknownRestaurant_BoardRefreshed_NotFound()
    var
        Body: JsonObject;
    begin
        // [SCENARIO] A refresh for a restaurant that does not exist is refused rather than answered with an empty board
        Initialize();
        Body.Add('restaurantId', 'NO-SUCH-RESTAURANT');
        Body.Add('stationId', '');
        Body.Add('includeFinished', false);
        AssertStatus(Post('/kds/orders/refresh', Body), 404, 'An unknown restaurant should answer 404.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NoRestaurant_BoardRefreshed_BadRequest()
    var
        Body: JsonObject;
    begin
        // [SCENARIO] The restaurant is mandatory on a refresh
        Initialize();
        Body.Add('stationId', '');
        AssertStatus(Post('/kds/orders/refresh', Body), 400, 'A refresh without a restaurant should answer 400.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvalidStartingFrom_BoardRefreshed_BadRequest()
    begin
        // [SCENARIO] A start time that is not a datetime is refused
        Initialize();
        AssertStatus(Post('/kds/orders/refresh', RefreshBody('', true, 'yesterday')), 400, 'An unreadable startingFrom should answer 400.');
    end;

    #endregion

    #region Acting on orders

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ProductionActions_RunThroughTheApi_StationProductionStatusFollows()
    var
        KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OrderId: BigInteger;
        StationCode: Code[20];
    begin
        // [SCENARIO] Starting, finishing and resetting production from the screen moves the station
        // [GIVEN] An order at one station, not yet started
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");
        StationCode := StationForPad(WaiterPad."No.");

        // [WHEN] Production is started
        AssertStatus(Post(OrderPath(OrderId, 'production/started'), ActionBody(StationCode)), 200, 'Starting production should succeed.');

        // [THEN] The station is producing
        FindStationForOrder(OrderId, KitchenRequestStation);
        _Assert.AreEqual(KitchenRequestStation."Production Status"::Started, KitchenRequestStation."Production Status", 'Starting production should move the station to Started.');

        // [WHEN] Production is finished
        AssertStatus(Post(OrderPath(OrderId, 'production/finished'), ActionBody(StationCode)), 200, 'Finishing production should succeed.');

        // [THEN] The station is finished
        FindStationForOrder(OrderId, KitchenRequestStation);
        _Assert.AreEqual(KitchenRequestStation."Production Status"::Finished, KitchenRequestStation."Production Status", 'Finishing production should move the station to Finished.');

        // [WHEN] Production is set back to not started
        AssertStatus(Post(OrderPath(OrderId, 'production/not-started'), ActionBody(StationCode)), 200, 'Resetting production should succeed.');

        // [THEN] The station is back where it began
        FindStationForOrder(OrderId, KitchenRequestStation);
        _Assert.AreEqual(KitchenRequestStation."Production Status"::"Not Started", KitchenRequestStation."Production Status", 'Resetting production should return the station to Not Started.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ServeAndRevoke_RunThroughTheApi_RequestLineStatusFollows()
    var
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OrderId: BigInteger;
    begin
        // [SCENARIO] Serving a dish and taking that back are both reachable from the screen
        // [GIVEN] An order that has been sent to one station
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");

        // [WHEN] The order is marked served
        AssertStatus(Post(OrderPath(OrderId, 'served'), ActionBody('')), 200, 'Serving should succeed.');

        // [THEN] The request line is served
        FindRequestForOrder(OrderId, KitchenRequest);
        _Assert.AreEqual(KitchenRequest."Line Status"::Served, KitchenRequest."Line Status", 'Serving should move the request line to Served.');

        // [WHEN] Serving is revoked
        AssertStatus(Post(OrderPath(OrderId, 'serving/revoke'), ActionBody('')), 200, 'Revoking serving should succeed.');

        // [THEN] The request line is back at the pass
        FindRequestForOrder(OrderId, KitchenRequest);
        _Assert.AreEqual(KitchenRequest."Line Status"::"Ready for Serving", KitchenRequest."Line Status", 'Revoking serving should put the request line back to Ready for Serving.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnknownOrder_ActionRequested_NotFound()
    begin
        // [SCENARIO] An action on an order that does not exist is refused
        Initialize();
        AssertStatus(Post(OrderPath(2147483000, 'production/started'), ActionBody('')), 404, 'An unknown order should answer 404.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OrderOfAnotherRestaurant_ServedRequested_NotFoundAndUntouched()
    var
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        OtherRestaurant: Record "NPR NPRE Restaurant";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Body: JsonObject;
        OrderId: BigInteger;
    begin
        // [SCENARIO] A screen of one restaurant cannot act on an order of another
        // [GIVEN] An order of this restaurant and a second restaurant
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");
        _LibraryRestaurant.CreateRestaurant(OtherRestaurant, _ServFlowProfile.Code);

        // [WHEN] The other restaurant marks the order served
        Body.Add('restaurantId', OtherRestaurant.Code);
        AssertStatus(Post(OrderPath(OrderId, 'served'), Body), 404, 'An order of another restaurant should answer 404.');

        // [THEN] The request line is untouched
        FindRequestForOrder(OrderId, KitchenRequest);
        _Assert.AreNotEqual(KitchenRequest."Line Status"::Served, KitchenRequest."Line Status", 'A refused request should not serve the line.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StationWithoutOrder_ProductionStarted_NotFoundAndUntouched()
    var
        KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station";
        OtherStation: Record "NPR NPRE Kitchen Station";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OrderId: BigInteger;
    begin
        // [SCENARIO] A production action at a station the order is not routed to is refused rather than silently ignored
        // [GIVEN] An order at one station
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");
        _LibraryRestaurant.CreateKitchenStation(OtherStation, _Restaurant.Code);

        // [WHEN] Production is started at a station that does not have the order
        AssertStatus(Post(OrderPath(OrderId, 'production/started'), ActionBody(OtherStation.Code)), 404, 'A station without the order should answer 404.');

        // [THEN] The real station is untouched
        FindStationForOrder(OrderId, KitchenRequestStation);
        _Assert.AreEqual(KitchenRequestStation."Production Status"::"Not Started", KitchenRequestStation."Production Status", 'A refused request should not start production.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnknownStation_ProductionStarted_NotFound()
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OrderId: BigInteger;
    begin
        // [SCENARIO] A production action at a station that does not exist is refused
        // [GIVEN] An order at one station
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");

        // [WHEN] Production is started at a station code that does not exist
        // [THEN] The request answers 404
        AssertStatus(Post(OrderPath(OrderId, 'production/started'), ActionBody('NO-SUCH-STATION')), 404, 'A station that does not exist should answer 404.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TwoStations_ProductionActionsAtOne_OtherStationUntouched()
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OrderId: BigInteger;
        StationA: Code[20];
        StationB: Code[20];
    begin
        // [SCENARIO] A production action on one station leaves the order's other station alone
        // [GIVEN] An order routed to two stations
        Initialize();
        CreatePadAndSendToTwoStations(WaiterPad, StationA, StationB);
        OrderId := OrderForPad(WaiterPad."No.");

        // [WHEN] Production is started, finished and reset at station A
        AssertStatus(Post(OrderPath(OrderId, 'production/started'), ActionBody(StationA)), 200, 'Starting production should succeed.');
        AssertStationStatus(OrderId, StationA, "NPR NPRE K.Req.L. Prod.Status"::Started, 'Station A should be started.');
        AssertStationStatus(OrderId, StationB, "NPR NPRE K.Req.L. Prod.Status"::"Not Started", 'Station B should stay untouched after starting A.');

        AssertStatus(Post(OrderPath(OrderId, 'production/finished'), ActionBody(StationA)), 200, 'Finishing production should succeed.');
        AssertStationStatus(OrderId, StationA, "NPR NPRE K.Req.L. Prod.Status"::Finished, 'Station A should be finished.');
        AssertStationStatus(OrderId, StationB, "NPR NPRE K.Req.L. Prod.Status"::"Not Started", 'Station B should stay untouched after finishing A.');

        AssertStatus(Post(OrderPath(OrderId, 'production/not-started'), ActionBody(StationA)), 200, 'Resetting production should succeed.');
        AssertStationStatus(OrderId, StationA, "NPR NPRE K.Req.L. Prod.Status"::"Not Started", 'Station A should be reset.');

        // [THEN] Station B never moved
        AssertStationStatus(OrderId, StationB, "NPR NPRE K.Req.L. Prod.Status"::"Not Started", 'Station B should stay untouched after resetting A.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StationIdTooLong_ProductionStarted_NotFound()
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        // [SCENARIO] A station id that cannot be a station code, such as a system id, answers 404 rather than failing
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        AssertStatus(
            Post(OrderPath(OrderForPad(WaiterPad."No."), 'production/started'), ActionBody(FormatGuid(CreateGuid()))),
            404, 'A station id longer than a station code should answer 404.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StationIdOfWrongType_ProductionStarted_BadRequest()
    var
        KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Body: JsonObject;
        Stations: JsonArray;
        OrderId: BigInteger;
    begin
        // [SCENARIO] A station id that is not a JSON value is refused rather than read as no station
        // [GIVEN] An order at one station
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");

        // [WHEN] Production is started with the station given as an array
        Body.Add('restaurantId', _Restaurant.Code);
        Stations.Add(StationForPad(WaiterPad."No."));
        Body.Add('stationId', Stations);
        AssertStatus(Post(OrderPath(OrderId, 'production/started'), Body), 400, 'A station id of the wrong JSON type should answer 400.');

        // [THEN] Nothing started
        FindStationForOrder(OrderId, KitchenRequestStation);
        _Assert.AreEqual(KitchenRequestStation."Production Status"::"Not Started", KitchenRequestStation."Production Status", 'A refused request should not start production.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvalidOrderId_ActionRequested_BadRequest()
    begin
        // [SCENARIO] An order id that is not a number is refused
        Initialize();
        AssertStatus(Post('/kds/orders/not-a-number/served', ActionBody('')), 400, 'An unreadable order id should answer 400.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NotificationSetupExists_NotifyRequested_EntryScheduled()
    var
        NotificationEntry: Record "NPR NPRE Notification Entry";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Body: JsonObject;
        OrderId: BigInteger;
    begin
        // [SCENARIO] The screen can tell a guest their food is ready
        // [GIVEN] An order, and an order-ready notification setup for the restaurant
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");
        CreateOrderReadyNotificationSetup();

        // [WHEN] Notifications are requested for the order
        Body.Add('restaurantId', _Restaurant.Code);
        AssertStatus(Post(OrderPath(OrderId, 'notify'), Body), 200, 'Creating order-ready notifications should succeed.');

        // [THEN] A notification is scheduled for the order
        NotificationEntry.SetRange("Kitchen Order ID", OrderId);
        NotificationEntry.SetRange("Notification Trigger", "NPR NPRE Notification Trigger"::KDS_ORDER_READY_FOR_SERVING);
        _Assert.IsFalse(NotificationEntry.IsEmpty(), 'Creating order-ready notifications should schedule an entry for the order.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OrderOfAnotherRestaurant_NotifyRequested_NotFound()
    var
        NotificationEntry: Record "NPR NPRE Notification Entry";
        OtherRestaurant: Record "NPR NPRE Restaurant";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Body: JsonObject;
        OrderId: BigInteger;
    begin
        // [SCENARIO] A screen cannot notify about an order that belongs to another restaurant
        // [GIVEN] An order of this restaurant and a notification setup
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");
        CreateOrderReadyNotificationSetup();
        _LibraryRestaurant.CreateRestaurant(OtherRestaurant, _ServFlowProfile.Code);

        // [WHEN] Notifications are requested naming another restaurant
        Body.Add('restaurantId', OtherRestaurant.Code);
        AssertStatus(Post(OrderPath(OrderId, 'notify'), Body), 404, 'An order of another restaurant should answer 404.');

        // [THEN] Nothing is scheduled
        NotificationEntry.SetRange("Kitchen Order ID", OrderId);
        _Assert.IsTrue(NotificationEntry.IsEmpty(), 'A refused request should not schedule a notification.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NoRestaurant_NotifyRequested_BadRequest()
    var
        NotificationEntry: Record "NPR NPRE Notification Entry";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Body: JsonObject;
        OrderId: BigInteger;
    begin
        // [SCENARIO] Notifications cannot be requested without naming the restaurant
        Initialize();
        CreatePadAndSendToNewStation(WaiterPad);
        OrderId := OrderForPad(WaiterPad."No.");
        CreateOrderReadyNotificationSetup();

        AssertStatus(Post(OrderPath(OrderId, 'notify'), Body), 400, 'A notify request without a restaurant should answer 400.');

        NotificationEntry.SetRange("Kitchen Order ID", OrderId);
        _Assert.IsTrue(NotificationEntry.IsEmpty(), 'A refused request should not schedule a notification.');
    end;

    #endregion

    #region Kitchen stations

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StationsExist_KitchenStationsRequested_StationsListed()
    var
        KitchenStation: Record "NPR NPRE Kitchen Station";
        OtherStation: Record "NPR NPRE Kitchen Station";
        OtherRestaurant: Record "NPR NPRE Restaurant";
        Stations: JsonArray;
        Station: JsonObject;
        Response: JsonObject;
    begin
        // [SCENARIO] The portal lists the kitchen stations of a restaurant to build the station picker
        // [GIVEN] A kitchen station of the restaurant
        Initialize();
        _LibraryRestaurant.CreateKitchenStation(KitchenStation, _Restaurant.Code);
        _LibraryRestaurant.CreateRestaurant(OtherRestaurant, _ServFlowProfile.Code);
        _LibraryRestaurant.CreateKitchenStation(OtherStation, OtherRestaurant.Code);

        // [WHEN] The stations are requested by restaurant system id
        Response := Get(StrSubstNo('/restaurant/%1/kitchenstation', FormatGuid(_Restaurant.SystemId)));

        // [THEN] The station is listed with its code, description and restaurant
        AssertStatus(Response, 200, 'Listing kitchen stations should succeed.');
        Stations := _LibraryNPRetailAPI.GetResponseBodyAsArray(Response);
        _Assert.IsTrue(FindStation(Stations, KitchenStation.Code, Station), 'The created station should be listed.');
        _Assert.AreEqual(KitchenStation.Description, GetText(Station, 'description'), 'The station description should be listed.');
        _Assert.AreEqual(_Restaurant.Code, GetText(Station, 'restaurantCode'), 'The station should name its restaurant code.');
        _Assert.AreEqual(FormatGuid(_Restaurant.SystemId), GetText(Station, 'restaurantId'), 'The station should name its restaurant id.');
        _Assert.AreEqual(FormatGuid(KitchenStation.SystemId), GetText(Station, 'id'), 'The station should carry its system id.');
        _Assert.IsFalse(FindStation(Stations, OtherStation.Code, Station), 'A station of another restaurant should not be listed.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure InvalidRestaurantId_KitchenStationsRequested_BadRequest()
    begin
        // [SCENARIO] The restaurant id must be a system id
        Initialize();
        AssertStatus(Get('/restaurant/not-a-guid/kitchenstation'), 400, 'An unreadable restaurant id should answer 400.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnknownRestaurant_KitchenStationsRequested_NotFound()
    begin
        // [SCENARIO] Stations of a restaurant that does not exist cannot be listed
        Initialize();
        AssertStatus(Get(StrSubstNo('/restaurant/%1/kitchenstation', FormatGuid(CreateGuid()))), 404, 'An unknown restaurant should answer 404.');
    end;

    #endregion

    #region Calling the API

    local procedure Get(Path: Text): JsonObject
    var
        QueryParams: Dictionary of [Text, Text];
    begin
        exit(Get(Path, QueryParams));
    end;

    local procedure Get(Path: Text; QueryParams: Dictionary of [Text, Text]): JsonObject
    var
        Body: JsonObject;
        Headers: Dictionary of [Text, Text];
    begin
        exit(_LibraryNPRetailAPI.CallApi('GET', Path, Body, QueryParams, Headers));
    end;

    local procedure Post(Path: Text; Body: JsonObject): JsonObject
    var
        QueryParams: Dictionary of [Text, Text];
        Headers: Dictionary of [Text, Text];
    begin
        exit(_LibraryNPRetailAPI.CallApi('POST', Path, Body, QueryParams, Headers));
    end;

    local procedure OrderPath(OrderId: BigInteger; Action: Text): Text
    begin
        exit(StrSubstNo('/kds/orders/%1/%2', OrderId, Action));
    end;

    local procedure RefreshBody(StationId: Text; IncludeFinished: Boolean; StartingFrom: Text) Body: JsonObject
    begin
        Body.Add('restaurantId', _Restaurant.Code);
        Body.Add('stationId', StationId);
        Body.Add('includeFinished', IncludeFinished);
        if StartingFrom <> '' then
            Body.Add('startingFrom', StartingFrom);
        Body.Add('lastServerId', '');
    end;

    local procedure ActionBody(StationId: Text) Body: JsonObject
    begin
        Body.Add('restaurantId', _Restaurant.Code);
        Body.Add('stationId', StationId);
    end;

    local procedure AssertStatus(Response: JsonObject; ExpectedStatusCode: Integer; Msg: Text)
    var
        StatusToken: JsonToken;
        ResponseText: Text;
    begin
        Response.Get('statusCode', StatusToken);
        if StatusToken.AsValue().AsInteger() <> ExpectedStatusCode then begin
            Response.WriteTo(ResponseText);
            _Assert.Fail(StrSubstNo('%1 Expected status %2 but got %3. Response: %4', Msg, ExpectedStatusCode, StatusToken.AsValue().AsInteger(), ResponseText));
        end;
    end;

    local procedure FormatGuid(Value: Guid): Text
    begin
        exit(Format(Value, 0, 4).ToLower());
    end;

    #endregion

    #region Reading the response

    local procedure ResponseOrders(Response: JsonObject) Orders: JsonArray
    var
        OrdersToken: JsonToken;
    begin
        if not _LibraryNPRetailAPI.GetResponseBody(Response).Get('orders', OrdersToken) then
            _Assert.Fail('The response carried no orders array.');
        exit(OrdersToken.AsArray());
    end;

    local procedure ContainsOrder(Orders: JsonArray; OrderId: BigInteger): Boolean
    var
        OrderToken: JsonToken;
        PropertyToken: JsonToken;
    begin
        foreach OrderToken in Orders do
            if OrderToken.AsObject().Get('orderId', PropertyToken) then
                if PropertyToken.AsValue().AsBigInteger() = OrderId then
                    exit(true);
        exit(false);
    end;

    local procedure FindStation(Stations: JsonArray; StationCode: Code[20]; var Found: JsonObject): Boolean
    var
        StationToken: JsonToken;
        PropertyToken: JsonToken;
    begin
        foreach StationToken in Stations do
            if StationToken.AsObject().Get('code', PropertyToken) then
                if PropertyToken.AsValue().AsText() = StationCode then begin
                    Found := StationToken.AsObject();
                    exit(true);
                end;
        exit(false);
    end;

    local procedure GetText(Source: JsonObject; PropertyName: Text): Text
    var
        PropertyToken: JsonToken;
    begin
        if not Source.Get(PropertyName, PropertyToken) then
            _Assert.Fail(StrSubstNo('The payload carried no %1.', PropertyName));
        if PropertyToken.AsValue().IsNull() then
            exit('');
        exit(PropertyToken.AsValue().AsText());
    end;

    local procedure GetInteger(Source: JsonObject; PropertyName: Text): Integer
    var
        PropertyToken: JsonToken;
    begin
        if not Source.Get(PropertyName, PropertyToken) then
            _Assert.Fail(StrSubstNo('The payload carried no %1.', PropertyName));
        exit(PropertyToken.AsValue().AsInteger());
    end;

    #endregion

    #region Fixtures

    local procedure CreatePadAndSendToNewStation(var WaiterPad: Record "NPR NPRE Waiter Pad")
    begin
        ClearStationSelections();
        _LibraryRestaurant.AddKitchenStationAtStep(_Restaurant.Code, _SeatingLocation.Code, _MainCourseStepTok, 0);
        CreatePadAndSend(WaiterPad);
    end;

    local procedure CreatePadAndSendToTwoStations(var WaiterPad: Record "NPR NPRE Waiter Pad"; var StationA: Code[20]; var StationB: Code[20])
    var
        KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station";
    begin
        ClearStationSelections();
        _LibraryRestaurant.AddKitchenStationAtStep(_Restaurant.Code, _SeatingLocation.Code, _MainCourseStepTok, 0);
        _LibraryRestaurant.AddKitchenStationAtStep(_Restaurant.Code, _SeatingLocation.Code, _MainCourseStepTok, 0);
        CreatePadAndSend(WaiterPad);
        KitchenRequestStation.SetRange("Order ID", OrderForPad(WaiterPad."No."));
        _Assert.AreEqual(2, KitchenRequestStation.Count(), 'The fixture should route the order to two stations.');
        KitchenRequestStation.FindSet();
        StationA := KitchenRequestStation."Kitchen Station";
        KitchenRequestStation.Next();
        StationB := KitchenRequestStation."Kitchen Station";
    end;

    local procedure AssertStationStatus(OrderId: BigInteger; StationCode: Code[20]; ExpectedStatus: Enum "NPR NPRE K.Req.L. Prod.Status"; Msg: Text)
    var
        KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station";
    begin
        KitchenRequestStation.SetRange("Order ID", OrderId);
        KitchenRequestStation.SetRange("Kitchen Station", StationCode);
        KitchenRequestStation.FindFirst();
        _Assert.AreEqual(ExpectedStatus, KitchenRequestStation."Production Status", Msg);
    end;

    local procedure CreatePadAndSend(var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        Item: Record Item;
        ItemRoutingProfile: Record "NPR NPRE Item Routing Profile";
        Seating: Record "NPR NPRE Seating";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        _LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, WaiterPad);
        _LibraryPOSMasterData.CreateItemForPOSSaleUsage(Item, _POSUnit, _POSStore);
        _LibraryRestaurant.CreateItemRoutingProfile(ItemRoutingProfile);
        _LibraryRestaurant.AssignFlowStatusToRoutingProfile(ItemRoutingProfile, _MainCourseStepTok);
        _LibraryRestaurant.LinkItemToRoutingProfile(Item, ItemRoutingProfile.Code);
        _LibraryRestaurant.AddWaiterPadLine(WaiterPad."No.", Item."No.", 1, 0, WaiterPadLine);
        _LibraryRestaurant.SendWaiterPadToKitchen(WaiterPad);
    end;

    local procedure CreateOrderReadyNotificationSetup()
    var
        NotificationSetup: Record "NPR NPRE Notification Setup";
    begin
        NotificationSetup.Init();
        NotificationSetup."Notification Trigger" := "NPR NPRE Notification Trigger"::KDS_ORDER_READY_FOR_SERVING;
        NotificationSetup."Restaurant Code" := _Restaurant.Code;
        NotificationSetup."E-Mail Notification" := true;
        NotificationSetup.Recipient := "NPR NPRE Notif. Recipient"::CUSTOMER;
        NotificationSetup.Insert(true);
    end;

    local procedure ClearStationSelections()
    var
        KitchenStationSelection: Record "NPR NPRE Kitchen Station Slct.";
    begin
        KitchenStationSelection.DeleteAll();
    end;

    local procedure OrderForPad(WaiterPadNo: Code[20]): BigInteger
    var
        KitchenRequest: Record "NPR NPRE Kitchen Request";
    begin
        _LibraryRestaurant.FindKitchenRequestsForPad(WaiterPadNo, KitchenRequest);
        KitchenRequest.FindFirst();
        exit(KitchenRequest."Order ID");
    end;

    local procedure StationForPad(WaiterPadNo: Code[20]): Code[20]
    var
        KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station";
    begin
        FindStationForOrder(OrderForPad(WaiterPadNo), KitchenRequestStation);
        exit(KitchenRequestStation."Kitchen Station");
    end;

    local procedure FindStationForOrder(OrderId: BigInteger; var KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station")
    begin
        KitchenRequestStation.Reset();
        KitchenRequestStation.SetRange("Order ID", OrderId);
        KitchenRequestStation.FindFirst();
    end;

    local procedure FindRequestForOrder(OrderId: BigInteger; var KitchenRequest: Record "NPR NPRE Kitchen Request")
    begin
        KitchenRequest.Reset();
        KitchenRequest.SetRange("Order ID", OrderId);
        KitchenRequest.FindFirst();
    end;

    local procedure Initialize()
    var
        POSRestProfile: Record "NPR POS NPRE Rest. Profile";
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
    begin
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR API KDS');
        _LibraryNPRetailAPI.CreateAPIPermission(UserSecurityId(), CompanyName(), 'NPR API Restaurant');

        _LibraryPOSMock.InitializeData(_POSInitialized, _POSUnit, _POSStore);
        if not _RestaurantInitialized then begin
            _LibraryRestaurant.CreateRestaurantSetup(RestaurantSetup);
            _LibraryRestaurant.CreateMealFlowStatuses();
            _LibraryRestaurant.CreateSeatingFlowStatuses();
            _LibraryRestaurant.CreateWaiterPadFlowStatuses();
            _LibraryRestaurant.CreateServiceFlowProfile(_ServFlowProfile);
            _LibraryRestaurant.CreateRestaurant(_Restaurant, _ServFlowProfile.Code);
            _LibraryRestaurant.CreatePOSRestaurantProfile(POSRestProfile, _Restaurant.Code);
            _POSUnit."POS Restaurant Profile" := POSRestProfile.Code;
            _POSUnit.Modify();
            _RestaurantInitialized := true;
        end;

        _ServFlowProfile.Find();
        _LibraryRestaurant.ConfigureServiceFlowProfile(
            _ServFlowProfile, "NPR NPRE Serv.Flow Close W/Pad"::Manual, "NPR NPRE Serv.Flow Clear Seat."::"Waiter Pad Close",
            "NPR NPRE W/Pad Status Pmt. On"::Manual, false);

        _Restaurant.Find();
        _Restaurant."Mark Requests as Served" := _Restaurant."Mark Requests as Served"::Manual;
        _Restaurant."Order ID Assign. Method" := _Restaurant."Order ID Assign. Method"::"New Each Time";
        _Restaurant.Modify();

        ClearStationSelections();
        _LibraryRestaurant.CreateSeatingLocation(_SeatingLocation, _Restaurant.Code);
        Commit();
    end;

    #endregion
}
#endif
