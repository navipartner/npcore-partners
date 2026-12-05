#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6184840 "NPR API KDS Orders"
{
    Access = Internal;

    var
        _KitchenAction: Option "Accept Change","Set Production Not Started","Start Production","End Production","Set OnHold","Resume","Set Served","Revoke Serving";

    procedure GetSetup(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Body: JsonObject;
    begin
        exit(Response.RespondOK(KDSFrontendAssistImpl.GetSetups(LastServerId(Request, Body))));
    end;

    procedure RefreshOrders(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        Restaurant: Record "NPR NPRE Restaurant";
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Body: JsonObject;
        StartingFrom: DateTime;
        StationId: Text;
        IncludeFinished: Boolean;
    begin
        Body := BodyObject(Request);
        if not ValidateFieldTypes(Body, 'restaurantId,stationId,includeFinished,startingFrom,lastServerId', Response) then
            exit(Response);
        if not ResolveRestaurant(GetText(Body, 'restaurantId'), Restaurant, Response) then
            exit(Response);
        StationId := GetText(Body, 'stationId');
        if not ResolveStation(Restaurant.Code, StationId, Response) then
            exit(Response);
        if not TryGetBoolean(Body, 'includeFinished', IncludeFinished) then
            exit(Response.RespondBadRequest('Invalid includeFinished format'));
        if not TryGetDateTime(Body, 'startingFrom', StartingFrom) then
            exit(Response.RespondBadRequest('Invalid startingFrom format'));

        exit(Response.RespondOK(
            KDSFrontendAssistImpl.RefreshKDSData(
                Restaurant.Code, StationId, IncludeFinished, StartingFrom, LastServerId(Request, Body))));
    end;

    procedure GetFinishedOrders(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        Restaurant: Record "NPR NPRE Restaurant";
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Body: JsonObject;
        StartingFrom: DateTime;
        StartingFromText: Text;
    begin
        if not ResolveRestaurant(QueryParam(Request, 'restaurantId'), Restaurant, Response) then
            exit(Response);
        StartingFromText := QueryParam(Request, 'startingFrom');
        if (StartingFromText <> '') and not Evaluate(StartingFrom, StartingFromText, 9) then
            exit(Response.RespondBadRequest('Invalid startingFrom format'));

        exit(Response.RespondOK(
            KDSFrontendAssistImpl.GetFinishedOrders(Restaurant.Code, StartingFrom, LastServerId(Request, Body))));
    end;

    procedure SetProductionStarted(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    begin
        exit(RunKitchenAction(Request, _KitchenAction::"Start Production", true));
    end;

    procedure SetProductionNotStarted(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    begin
        exit(RunKitchenAction(Request, _KitchenAction::"Set Production Not Started", true));
    end;

    procedure SetProductionFinished(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    begin
        exit(RunKitchenAction(Request, _KitchenAction::"End Production", true));
    end;

    procedure SetServed(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    begin
        exit(RunKitchenAction(Request, _KitchenAction::"Set Served", false));
    end;

    procedure RevokeServing(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    begin
        exit(RunKitchenAction(Request, _KitchenAction::"Revoke Serving", false));
    end;

    procedure CreateOrderReadyNotifications(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        KitchenOrder: Record "NPR NPRE Kitchen Order";
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Restaurant: Record "NPR NPRE Restaurant";
        Body: JsonObject;
        OrderId: BigInteger;
    begin
        Body := BodyObject(Request);
        if not ParseOrderId(Request, OrderId) then
            exit(Response.RespondBadRequest('Invalid orderId format'));
        if not ValidateFieldTypes(Body, 'restaurantId,lastServerId', Response) then
            exit(Response);
        if not ResolveRestaurant(GetText(Body, 'restaurantId'), Restaurant, Response) then
            exit(Response);
        KitchenOrder.SetLoadFields("Restaurant Code");
        if not KitchenOrder.Get(OrderId) then
            exit(Response.RespondResourceNotFound());
        if KitchenOrder."Restaurant Code" <> Restaurant.Code then
            exit(Response.RespondResourceNotFound());

        exit(Response.RespondOK(KDSFrontendAssistImpl.CreateOrderReadyNotifications(OrderId, LastServerId(Request, Body))));
    end;

    local procedure RunKitchenAction(var Request: Codeunit "NPR API Request"; KitchenActionToRun: Option "Accept Change","Set Production Not Started","Start Production","End Production","Set OnHold","Resume","Set Served","Revoke Serving"; StationScoped: Boolean) Response: Codeunit "NPR API Response"
    var
        KitchenOrder: Record "NPR NPRE Kitchen Order";
        Restaurant: Record "NPR NPRE Restaurant";
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Body: JsonObject;
        OrderId: BigInteger;
        StationId: Text;
    begin
        Body := BodyObject(Request);
        if not ParseOrderId(Request, OrderId) then
            exit(Response.RespondBadRequest('Invalid orderId format'));
        if not ValidateFieldTypes(Body, 'restaurantId,stationId,lastServerId', Response) then
            exit(Response);
        if not ResolveRestaurant(GetText(Body, 'restaurantId'), Restaurant, Response) then
            exit(Response);
        if StationScoped then
            StationId := GetText(Body, 'stationId');
        if not ResolveStation(Restaurant.Code, StationId, Response) then
            exit(Response);
        KitchenOrder.SetLoadFields("Order ID");
        if not KitchenOrder.Get(OrderId) then
            exit(Response.RespondResourceNotFound());
        if not ActionScopeExists(OrderId, Restaurant.Code, StationId) then
            exit(Response.RespondResourceNotFound());

        exit(Response.RespondOK(
            KDSFrontendAssistImpl.RunKitchenAction(Restaurant.Code, StationId, 0, OrderId, KitchenActionToRun, LastServerId(Request, Body))));
    end;

    local procedure ActionScopeExists(OrderId: BigInteger; RestaurantCode: Code[20]; StationId: Text): Boolean
    var
        KitchenRequest: Record "NPR NPRE Kitchen Request";
        KitchenRequestStation: Record "NPR NPRE Kitchen Req. Station";
    begin
        if StationId = '' then begin
            KitchenRequest.SetRange("Order ID", OrderId);
            KitchenRequest.SetRange("Restaurant Code", RestaurantCode);
            exit(not KitchenRequest.IsEmpty());
        end;
        KitchenRequestStation.SetRange("Order ID", OrderId);
        KitchenRequestStation.SetRange("Production Restaurant Code", RestaurantCode);
        KitchenRequestStation.SetRange("Kitchen Station", StationId);
        exit(not KitchenRequestStation.IsEmpty());
    end;

    local procedure ResolveRestaurant(RestaurantId: Text; var Restaurant: Record "NPR NPRE Restaurant"; var Response: Codeunit "NPR API Response"): Boolean
    begin
        if RestaurantId = '' then begin
            Response := Response.RespondBadRequest('restaurantId is required');
            exit(false);
        end;
        if StrLen(RestaurantId) > MaxStrLen(Restaurant.Code) then begin
            Response := Response.RespondResourceNotFound();
            exit(false);
        end;
        if not Restaurant.Get(CopyStr(RestaurantId, 1, MaxStrLen(Restaurant.Code))) then begin
            Response := Response.RespondResourceNotFound();
            exit(false);
        end;
        exit(true);
    end;

    local procedure ResolveStation(RestaurantCode: Code[20]; StationId: Text; var Response: Codeunit "NPR API Response"): Boolean
    var
        KitchenStation: Record "NPR NPRE Kitchen Station";
    begin
        if StationId = '' then
            exit(true);
        if StrLen(StationId) > MaxStrLen(KitchenStation.Code) then begin
            Response := Response.RespondResourceNotFound();
            exit(false);
        end;
        if not KitchenStation.Get(RestaurantCode, CopyStr(StationId, 1, MaxStrLen(KitchenStation.Code))) then begin
            Response := Response.RespondResourceNotFound();
            exit(false);
        end;
        exit(true);
    end;

    local procedure ValidateFieldTypes(Body: JsonObject; FieldNames: Text; var Response: Codeunit "NPR API Response"): Boolean
    var
        Token: JsonToken;
        FieldName: Text;
    begin
        foreach FieldName in FieldNames.Split(',') do
            if Body.Get(FieldName, Token) then
                if not Token.IsValue() then begin
                    Response := Response.RespondBadRequest(StrSubstNo('Invalid %1 format', FieldName));
                    exit(false);
                end;
        exit(true);
    end;

    local procedure ParseOrderId(var Request: Codeunit "NPR API Request"; var OrderId: BigInteger): Boolean
    begin
        if not Evaluate(OrderId, Request.Paths().Get(3)) then
            exit(false);
        exit(OrderId > 0);
    end;

    local procedure LastServerId(var Request: Codeunit "NPR API Request"; Body: JsonObject) Value: Text
    begin
        Value := GetText(Body, 'lastServerId');
        if Value = '' then
            Value := QueryParam(Request, 'lastServerId');
        if Value = '' then
            if not Request.Headers().Get('x-server-cache-id', Value) then
                Value := '';
    end;

    local procedure BodyObject(var Request: Codeunit "NPR API Request") Body: JsonObject
    begin
        if Request.BodyJson().IsObject() then
            Body := Request.BodyJson().AsObject();
    end;

    local procedure QueryParam(var Request: Codeunit "NPR API Request"; Name: Text) Value: Text
    begin
        if not Request.QueryParams().Get(Name, Value) then
            Value := '';
    end;

    local procedure GetText(Body: JsonObject; Name: Text): Text
    var
        Token: JsonToken;
    begin
        if not TryGetValueToken(Body, Name, Token) then
            exit('');
        exit(Token.AsValue().AsText());
    end;

    local procedure TryGetBoolean(Body: JsonObject; Name: Text; var Value: Boolean): Boolean
    var
        Token: JsonToken;
    begin
        Value := false;
        if not TryGetValueToken(Body, Name, Token) then
            exit(true);
        case Token.AsValue().AsText().ToLower() of
            'true':
                Value := true;
            'false':
                Value := false;
            else
                exit(false);
        end;
        exit(true);
    end;

    local procedure TryGetDateTime(Body: JsonObject; Name: Text; var Value: DateTime): Boolean
    var
        Token: JsonToken;
    begin
        Value := 0DT;
        if not TryGetValueToken(Body, Name, Token) then
            exit(true);
        exit(Evaluate(Value, Token.AsValue().AsText(), 9));
    end;

    local procedure TryGetValueToken(Body: JsonObject; Name: Text; var Token: JsonToken): Boolean
    begin
        if not Body.Get(Name, Token) then
            exit(false);
        if not Token.IsValue() then
            exit(false);
        if Token.AsValue().IsNull() or Token.AsValue().IsUndefined() then
            exit(false);
        exit(true);
    end;
}

#endif
