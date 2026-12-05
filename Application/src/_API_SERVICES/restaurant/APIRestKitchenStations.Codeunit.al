#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6184841 "NPR API Rest. Kitchen Stations"
{
    Access = Internal;

    procedure GetKitchenStations(var Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        KitchenStation: Record "NPR NPRE Kitchen Station";
        Restaurant: Record "NPR NPRE Restaurant";
        Json: Codeunit "NPR JSON Builder";
        RestaurantId: Guid;
    begin
        Request.SkipCacheIfNonStickyRequest(GetTableIds());

        if not Evaluate(RestaurantId, Request.Paths().Get(2)) then
            exit(Response.RespondBadRequest('Invalid restaurantId format'));

        Restaurant.ReadIsolation := IsolationLevel::ReadCommitted;
        if not Restaurant.GetBySystemId(RestaurantId) then
            exit(Response.RespondResourceNotFound());

        KitchenStation.ReadIsolation := IsolationLevel::ReadCommitted;
        KitchenStation.SetRange("Restaurant Code", Restaurant.Code);
        KitchenStation.SetLoadFields(Code, Description, "Description 2", "Restaurant Code");

        Json.StartArray();
        if KitchenStation.FindSet() then
            repeat
                Json.StartObject('')
                    .AddProperty('id', Format(KitchenStation.SystemId, 0, 4).ToLower())
                    .AddProperty('code', KitchenStation.Code)
                    .AddProperty('description', KitchenStation.Description)
                    .AddProperty('description2', KitchenStation."Description 2")
                    .AddProperty('restaurantCode', KitchenStation."Restaurant Code")
                    .AddProperty('restaurantId', Format(Restaurant.SystemId, 0, 4).ToLower())
                .EndObject();
            until KitchenStation.Next() = 0;
        Json.EndArray();

        exit(Response.RespondOK(Json.BuildAsArray()));
    end;

    local procedure GetTableIds() TableIds: List of [Integer]
    begin
        TableIds.Add(Database::"NPR NPRE Restaurant");
        TableIds.Add(Database::"NPR NPRE Kitchen Station");
    end;
}

#endif
