codeunit 6150679 "NPR NPRE Frontend Assistant"
{
    Access = Internal;

    var
        _JsonHelper: Codeunit "NPR Json Helper";
        _KitchenAction: Option "Accept Change","Set Production Not Started","Start Production","End Production","Set OnHold","Resume","Set Served","Revoke Serving";
        _OrderIdTok: label 'orderId', Locked = true;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS UI Management", 'OnConfigureReusableWorkflows', '', true, true)]
    local procedure OnConfigureReusableWorkflows(var Sender: Codeunit "NPR POS UI Management"; POSSession: Codeunit "NPR POS Session"; Setup: Codeunit "NPR POS Setup")
    var
        TempPOSAction: Record "NPR POS Action" temporary;
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        ConfigureReusableWorkflowLbl: Label '%1, %2', Locked = true;
    begin
        if not RestaurantSetup.Get() then
            exit;

        if RestaurantSetup."New Waiter Pad Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."New Waiter Pad Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("New Waiter Pad Action")), RestaurantSetup.FieldNo("New Waiter Pad Action"));
        end;

        if RestaurantSetup."Select Waiter Pad Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Select Waiter Pad Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Select Waiter Pad Action")), RestaurantSetup.FieldNo("Select Waiter Pad Action"));
        end;

        if (RestaurantSetup."Select Table Behaviour" = RestaurantSetup."Select Table Behaviour"::"Run POS Action") and (RestaurantSetup."Select Table Action" <> '') then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Select Table Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Select Table Action")), RestaurantSetup.FieldNo("Select Table Action"));
        end;

        if RestaurantSetup."Select Restaurant Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Select Restaurant Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Select Restaurant Action")), RestaurantSetup.FieldNo("Select Restaurant Action"));
        end;

        if RestaurantSetup."Save Layout Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Save Layout Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Save Layout Action")), RestaurantSetup.FieldNo("Save Layout Action"));
        end;

        if RestaurantSetup."Set Waiter Pad Status Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Set Waiter Pad Status Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Set Waiter Pad Status Action")), RestaurantSetup.FieldNo("Set Waiter Pad Status Action"));
        end;

        if RestaurantSetup."Set Table Status Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Set Table Status Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Set Table Status Action")), RestaurantSetup.FieldNo("Set Table Status Action"));
        end;

        if RestaurantSetup."Set Number of Guests Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Set Number of Guests Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Set Number of Guests Action")), RestaurantSetup.FieldNo("Set Number of Guests Action"));
        end;

        if RestaurantSetup."Go to POS Action" <> '' then begin
            POSSession.RetrieveSessionAction(RestaurantSetup."Go to POS Action", TempPOSAction);
            Sender.ConfigureReusableWorkflow(
                TempPOSAction, POSSession, StrSubstNo(ConfigureReusableWorkflowLbl, RestaurantSetup.TableCaption, RestaurantSetup.FieldCaption("Go to POS Action")), RestaurantSetup.FieldNo("Go to POS Action"));
        end;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS UI Management", 'OnSetOptions', '', true, true)]
    local procedure OnSetOptions(Setup: Codeunit "NPR POS Setup"; var Options: JsonObject)
    var
        POSRestaurantProfile: Record "NPR POS NPRE Rest. Profile";
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        SeatingLocation: Record "NPR NPRE Seating Location";
        POSActionParameterMgt: Codeunit "NPR POS Action Param. Mgt.";
    begin
        if not RestaurantSetup.Get() then
            exit;

        if RestaurantSetup."New Waiter Pad Action" <> '' then begin
            Options.Add('npre_NewWaiterPadAction', RestaurantSetup."New Waiter Pad Action");
            Options.Add('npre_NewWaiterPadActionParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("New Waiter Pad Action")));
        end;

        if RestaurantSetup."Select Waiter Pad Action" <> '' then begin
            Options.Add('npre_SelectWaiterPadAction', RestaurantSetup."Select Waiter Pad Action");
            Options.Add('npre_SelectWaiterPadActionParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Select Waiter Pad Action")));
        end;

        if (RestaurantSetup."Select Table Behaviour" = RestaurantSetup."Select Table Behaviour"::"Run POS Action") and (RestaurantSetup."Select Table Action" <> '') then begin
            Options.Add('npre_SelectTableAction', RestaurantSetup."Select Table Action");
            Options.Add('npre_SelectTableActionParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Select Table Action")));
        end;

        if RestaurantSetup."Select Restaurant Action" <> '' then begin
            Options.Add('npre_SelectRestaurantAction', RestaurantSetup."Select Restaurant Action");
            Options.Add('npre_SelectRestaurantActionParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Select Restaurant Action")));
        end;

        if RestaurantSetup."Save Layout Action" <> '' then begin
            Options.Add('npre_SaveLayoutAction', RestaurantSetup."Save Layout Action");
            Options.Add('npre_SaveLayoutActionParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Save Layout Action")));
        end;

        if RestaurantSetup."Set Waiter Pad Status Action" <> '' then begin
            Options.Add('npre_SetWaiterPadStatusAction', RestaurantSetup."Set Waiter Pad Status Action");
            Options.Add('npre_SetWaiterPadStatusParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Set Waiter Pad Status Action")));
        end;

        if RestaurantSetup."Set Table Status Action" <> '' then begin
            Options.Add('npre_SetTableStatusAction', RestaurantSetup."Set Table Status Action");
            Options.Add('npre_SetTableStatusParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Set Table Status Action")));
        end;

        if RestaurantSetup."Set Number of Guests Action" <> '' then begin
            Options.Add('npre_SetNumberOfGuestsAction', RestaurantSetup."Set Number of Guests Action");
            Options.Add('npre_SetNumberOfGuestsParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Set Number of Guests Action")));
        end;

        if RestaurantSetup."Go to POS Action" <> '' then begin
            Options.Add('npre_GotoPOSAction', RestaurantSetup."Go to POS Action");
            Options.Add('npre_GotoPOSParameters', POSActionParameterMgt.GetParametersAsJson(RestaurantSetup.RecordId, RestaurantSetup.FieldNo("Go to POS Action")));
        end;

        Setup.GetPOSRestProfile(POSRestaurantProfile);
        if POSRestaurantProfile."Restaurant Code" <> '' then
            SeatingLocation.SetRange("Restaurant Code", POSRestaurantProfile."Restaurant Code");
        if POSRestaurantProfile."Default Seating Location" <> '' then
            SeatingLocation.SetRange(Code, POSRestaurantProfile."Default Seating Location");
        if SeatingLocation.FindFirst() then begin
            Options.Add('npre_DefaultLocationId', SeatingLocation.Code);
            Options.Add('npre_DefaultRestaurantId', SeatingLocation."Restaurant Code");
        end;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS JavaScript Interface", 'OnCustomMethod', '', true, true)]
    local procedure OnRequestRestaurantViewData(Method: Text; Context: JsonObject; POSSession: Codeunit "NPR POS Session"; FrontEnd: Codeunit "NPR POS Front End Management"; var Handled: Boolean)
    var
        LocationCode: Code[20];
    begin
        if Method in
            ['RequestWaiterPadData',
             'RequestRestaurantLayout',
             'RequestRestaurantViewSetup',
             'RequestRestaurantViewUpdate',
             'RestaurantLayoutType',
             'RequestKitchenOrders',
             'RequestKDSData',
             'KDS_GetSetups',
             'KDS_AcceptChange',
             'KDS_SetProductionNotStarted',
             'KDS_SetProductionStarted',
             'KDS_SetProductionFinished',
             'KDS_SetOnHold',
             'KDS_Resume',
             'KDS_SetServed',
             'KDS_SendOrderReadyNotifications',
             'KDS_RevokeServing']
        then
            Handled := true;

        case Method of
            'RequestWaiterPadData':
                begin
                    LocationCode := CopyStr(_JsonHelper.GetJText(Context.AsToken(), 'locationId', false), 1, MaxStrLen(LocationCode));
                    RefreshWaiterPadData(POSSession, FrontEnd, GetRestaurantCode(Context, false), LocationCode);
                end;
            'RequestRestaurantLayout':
                RefreshRestaurantLayout(FrontEnd, GetRestaurantCode(Context, false));
            'RequestRestaurantViewSetup':
                RefreshRestaurantViewSetup(FrontEnd, GetRestaurantCode(Context, false));
            'RequestRestaurantViewUpdate':
                RefreshRestaurantViewUpdate(
                    FrontEnd, GetRestaurantCode(Context, false), _JsonHelper.GetJText(Context.AsToken(), 'layoutVersion', false));
            'RestaurantLayoutType':
                GetRestaurantLayoutType(Context, FrontEnd);
            'RequestKitchenOrders':
                RefreshCustomerDisplayKitchenOrders(Context, FrontEnd);
            'RequestKDSData':
                RefreshKDSData(Context, FrontEnd);
            'KDS_GetSetups':
                GetSetups(Context, FrontEnd);

            'KDS_AcceptChange':
                RunKitchenAction(Context, _KitchenAction::"Accept Change");
            'KDS_SetProductionNotStarted':
                RunKitchenAction(Context, _KitchenAction::"Set Production Not Started");
            'KDS_SetProductionStarted':
                RunKitchenAction(Context, _KitchenAction::"Start Production");
            'KDS_SetProductionFinished':
                RunKitchenAction(Context, _KitchenAction::"End Production");
            'KDS_SetOnHold':
                RunKitchenAction(Context, _KitchenAction::"Set OnHold");
            'KDS_Resume':
                RunKitchenAction(Context, _KitchenAction::"Resume");
            'KDS_SetServed':
                RunKitchenAction(Context, _KitchenAction::"Set Served");
            'KDS_RevokeServing':
                RunKitchenAction(Context, _KitchenAction::"Revoke Serving");
            'KDS_SendOrderReadyNotifications':
                CreateOrderReadyNotifications(Context);
        end;
    end;

    local procedure GetRestaurantCode(Context: JsonObject; Required: Boolean) RestaurantCode: Code[20]
    begin
        RestaurantCode := CopyStr(_JsonHelper.GetJText(Context.AsToken(), 'restaurantId', Required), 1, MaxStrLen(RestaurantCode));
    end;

    [Obsolete('We will not need it anymore when we have switched to using the separate KDS API endpoint (codeunit "NPR KDS Frontend Assistant") decoupled from Dragonglass', '2024-04-28')]
    local procedure GetKitchenStationIDFilter(Context: JsonObject): Text
    begin
        exit(_JsonHelper.GetJText(Context.AsToken(), 'stationId', false));
    end;

    internal procedure RefreshWaiterPadData(POSSession: Codeunit "NPR POS Session"; FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantCode: Code[20]; LocationCode: Code[20])
    var
        Seating: Record "NPR NPRE Seating";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.pos-restview.refresh-wp-data');

        PushWaiterPadData(FrontEnd, RestaurantCode, Seating);

        Seating.MarkedOnly(true);
        if not Seating.IsEmpty() then
            RefreshStatus(FrontEnd, RestaurantCode, '', Seating.GetSelectionFilter());

        Span.Finish();
    end;

    /// <summary>
    /// Pushes the pads and their seating links. Seatings that carry an open pad come back marked, so the caller can
    /// follow up with a status refresh narrowed to them.
    /// </summary>
    local procedure PushWaiterPadData(FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantCode: Code[20]; var Seating: Record "NPR NPRE Seating")
    var
        SeatingLocation: Record "NPR NPRE Seating Location";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Request: Codeunit "NPR Front-End: Generic";
        WaiterPadList: JsonArray;
        WaiterPadContent: JsonObject;
        WaiterPadSeatingList: JsonArray;
        WaiterPadSeatingContent: JsonObject;
    begin
        Request.SetMethod('UpdateWaiterPadData');

        if RestaurantCode <> '' then begin
            SeatingLocation.SetCurrentKey("Restaurant Code");
            SeatingLocation.SetRange("Restaurant Code", RestaurantCode);
        end;
        //if LocationCode <> '' then
        //    SeatingLocation.SetRange(Code, LocationCode);

        SeatingWaiterPadLink.SetCurrentKey(Closed);
        SeatingWaiterPadLink.SetRange(Closed, false);
        if SeatingLocation.FindSet() then
            repeat
                Seating.SetCurrentKey("Seating Location");
                Seating.SetRange("Seating Location", SeatingLocation.Code);
                if Seating.FindSet() then
                    repeat
                        SeatingWaiterPadLink.SetRange("Seating Code", Seating.Code);
                        if SeatingWaiterPadLink.FindSet() then begin
                            repeat
                                Clear(WaiterPadSeatingContent);
                                Clear(WaiterPadContent);
                                WaiterPad.Get(SeatingWaiterPadLink."Waiter Pad No.");

                                WaiterPadSeatingContent.Add('restaurantId', SeatingLocation."Restaurant Code");
                                WaiterPadSeatingContent.Add('locationId', SeatingLocation.Code);
                                WaiterPadSeatingContent.Add('seatingId', SeatingWaiterPadLink."Seating Code");
                                WaiterPadSeatingContent.Add('waiterPadId', SeatingWaiterPadLink."Waiter Pad No.");
                                WaiterPadSeatingContent.Add('primary', SeatingWaiterPadLink.Primary);
                                WaiterPadSeatingList.Add(WaiterPadSeatingContent);

                                WaiterPadContent.Add('id', WaiterPad."No.");
                                WaiterPadContent.Add('restaurantId', SeatingLocation."Restaurant Code");
                                if WaiterPad.Description <> '' then
                                    WaiterPadContent.Add('caption', WaiterPad.Description)
                                else
                                    WaiterPadContent.Add('caption', WaiterPad."No.");
                                WaiterPadContent.Add('numberOfGuests', WaiterPad."Number of Guests");
                                WaiterPadList.Add(WaiterPadContent);
                            until SeatingWaiterPadLink.Next() = 0;
                            Seating.Mark(true);
                        end;
                    until Seating.Next() = 0;
            until SeatingLocation.Next() = 0;

        Request.GetContent().Add('waiterPads', WaiterPadList);
        Request.GetContent().Add('waiterPadSeatingLinks', WaiterPadSeatingList);

        FrontEnd.InvokeFrontEndMethod2(Request);
    end;

    local procedure RefreshRestaurantLayout(FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantCode: Code[20])
    var
        StatusResolver: Codeunit "NPR NPRE View Status Resolver";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.pos-restview.refresh-layout');

        StatusResolver.SetRestaurantScope(RestaurantCode);
        PushRestaurantLayout(FrontEnd, RestaurantCode, StatusResolver);
        PushStatusUpdate(FrontEnd, StatusResolver, RestaurantCode, '', '');

        Span.Finish();
    end;

    /// <summary>
    /// Loads the whole restaurant view. Called once, when the front end first mounts the view in a POS session.
    /// </summary>
    internal procedure RefreshRestaurantViewSetup(FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantCode: Code[20])
    var
        Seating: Record "NPR NPRE Seating";
        StatusResolver: Codeunit "NPR NPRE View Status Resolver";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.pos-restview.setup');

        StatusResolver.SetRestaurantScope(RestaurantCode);
        PushRestaurantLayout(FrontEnd, RestaurantCode, StatusResolver);
        PushWaiterPadData(FrontEnd, RestaurantCode, Seating);
        PushStatusUpdate(FrontEnd, StatusResolver, RestaurantCode, '', '');

        Span.Finish();
    end;

    /// <summary>
    /// Brings the restaurant view up to date. Called on every later switch back into the view, and by any polling the
    /// front end does while it is open.
    /// </summary>
    /// <param name="KnownLayoutVersion">The layout version the front end was last given. Blank on a caller that has none.</param>
    internal procedure RefreshRestaurantViewUpdate(FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantCode: Code[20]; KnownLayoutVersion: Text)
    var
        Seating: Record "NPR NPRE Seating";
        StatusResolver: Codeunit "NPR NPRE View Status Resolver";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.pos-restview.update');

        StatusResolver.SetRestaurantScope(RestaurantCode);

        // Self-healing rather than reporting staleness back: the front end echoes the version it holds and never has to
        // reason about whether it is current. A layout edited in Business Central or on another POS arrives here as a
        // version that no longer matches, and the full layout goes out ahead of the operational payload.
        if (KnownLayoutVersion = '') or (KnownLayoutVersion <> CurrentLayoutVersion(RestaurantCode, StatusResolver)) then
            PushRestaurantLayout(FrontEnd, RestaurantCode, StatusResolver);

        PushWaiterPadData(FrontEnd, RestaurantCode, Seating);
        PushStatusUpdate(FrontEnd, StatusResolver, RestaurantCode, '', '');

        Span.Finish();
    end;

    /// <summary>
    /// Assembles and pushes the static part of the restaurant view: the restaurants on offer, their seating locations,
    /// the components drawn on each, and the status catalogue the front end paints from.
    /// </summary>
    local procedure PushRestaurantLayout(FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantCode: Code[20]; var StatusResolver: Codeunit "NPR NPRE View Status Resolver")
    var
        FlowStatus: Record "NPR NPRE Flow Status";
        LocationLayout: Record "NPR NPRE Location Layout";
        TempRestaurant: Record "NPR NPRE Restaurant" temporary;
        Seating: Record "NPR NPRE Seating";
        SeatingLocation: Record "NPR NPRE Seating Location";
        Request: Codeunit "NPR Front-End: Generic";
        ComponentList: JsonArray;
        LocationList: JsonArray;
        RestaurantList: JsonArray;
        StatusObjectList: JsonArray;
        ComponentContent: JsonObject;
        FrontEndProperties: JsonObject;
        LocationContent: JsonObject;
        RestaurantContent: JsonObject;
        SeatingFrontEndSetup: JsonObject;
        StatusContent: JsonObject;
        Instr: InStream;
        LayoutVersion: Text;
        PropertiesString: Text;
        AddToList: Boolean;
        IsTable: Boolean;
    begin
        GetRestaurantsInScope(RestaurantCode, TempRestaurant);
        if RestaurantCode <> '' then begin
            SeatingLocation.FilterGroup(2);
            SeatingLocation.SetRange("Restaurant Code", RestaurantCode);
            SeatingLocation.FilterGroup(0);
        end;
        SeatingLocation.SetCurrentKey("Restaurant Code");

        ReportMissingRestaurant(RestaurantCode, TempRestaurant);

        // Three passes, and the order is the whole point.
        //
        // The backfill writes, and those writes move the timestamps the version is built from, so the version cannot be
        // taken before it. The assembly reads, and a setup change committed by another session while it runs would be
        // absent from the payload, so the version cannot be taken after it either: the front end would store an older
        // payload under a current token and every later update would match, pinning the stale layout on screen until
        // some unrelated edit moved the timestamp again.
        //
        // Between the two is the only safe place. A change that lands during assembly then makes the payload newer than
        // its token, which costs one redundant reload on the next update and corrects itself.
        BackfillLayoutRows(TempRestaurant, SeatingLocation);
        LayoutVersion := CurrentLayoutVersion(RestaurantCode, StatusResolver);

        Request.SetMethod('UpdateRestaurantLayout');

        if TempRestaurant.FindSet() then
            repeat
                Clear(RestaurantContent);
                RestaurantContent.Add('id', TempRestaurant.Code);
                RestaurantContent.Add('caption', TempRestaurant.Name);
                RestaurantList.Add(RestaurantContent);

                SeatingLocation.SetRange("Restaurant Code", TempRestaurant.Code);
                if SeatingLocation.FindSet() then
                    repeat
                        Clear(LocationContent);
                        LocationContent.Add('id', SeatingLocation.Code);
                        LocationContent.Add('caption', SeatingLocation.Description);
                        LocationContent.Add('restaurantId', SeatingLocation."Restaurant Code");

                        Clear(ComponentList);
                        LocationLayout.SetCurrentKey("Seating Location");
                        LocationLayout.SetRange("Seating Location", SeatingLocation.Code);
                        if LocationLayout.FindSet() then
                            repeat
                                IsTable := LocationLayout.Type = 'table';
                                if IsTable then
                                    AddToList := Seating.Get(LocationLayout.Code)
                                else
                                    AddToList := true;

                                if AddToList then begin
                                    Clear(ComponentContent);
                                    ComponentContent.Add('id', LocationLayout.Code);
                                    ComponentContent.Add('user_friendly_id', LocationLayout."Seating No.");
                                    ComponentContent.Add('type', LocationLayout.Type);
                                    ComponentContent.Add('caption', LocationLayout.Description);
                                    if LocationLayout."Frontend Properties".HasValue() then begin
                                        Clear(PropertiesString);
                                        Clear(FrontEndProperties);
                                        LocationLayout.CalcFields("Frontend Properties");
                                        LocationLayout."Frontend Properties".CreateInStream(Instr);
                                        Instr.Read(PropertiesString);
                                        if IsTable then
                                            if FrontEndProperties.ReadFrom(PropertiesString) then
                                                if FrontEndProperties.Contains('chairs') then begin
                                                    SeatingFrontEndSetup := _JsonHelper.GetJsonToken(FrontEndProperties.AsToken(), 'chairs').AsObject();
                                                    if SeatingFrontEndSetup.Contains('count') then
                                                        SeatingFrontEndSetup.Remove('count');
                                                    SeatingFrontEndSetup.Add('count', Seating.Capacity);
                                                    if SeatingFrontEndSetup.Contains('min') then
                                                        SeatingFrontEndSetup.Remove('min');
                                                    SeatingFrontEndSetup.Add('min', Seating."Min Party Size");
                                                    if SeatingFrontEndSetup.Contains('max') then
                                                        SeatingFrontEndSetup.Remove('max');
                                                    SeatingFrontEndSetup.Add('max', Seating."Max Party Size");
                                                    FrontEndProperties.Replace('chairs', SeatingFrontEndSetup);
                                                    FrontEndProperties.WriteTo(PropertiesString);
                                                end;
                                        ComponentContent.Add('blob', PropertiesString);
                                    end else
                                        ComponentContent.Add('blob', '');

                                    if IsTable then begin
                                        ComponentContent.Add('blocked', Seating.Blocked);
                                        ComponentContent.Add('statusId', Seating.Status);
                                        ComponentContent.Add('capacity', Seating.Capacity);
                                        ComponentContent.Add('color', StatusResolver.SeatingColorHex(Seating.Code, Seating.Status, true));
                                    end;

                                    ComponentList.Add(ComponentContent);
                                end;
                            until LocationLayout.Next() = 0;

                        LocationContent.Add('components', ComponentList);
                        LocationList.Add(LocationContent);
                    until SeatingLocation.Next() = 0;
            until TempRestaurant.Next() = 0;

        FlowStatus.SetRange("Status Object", FlowStatus."Status Object"::Seating);
        FlowStatus.SetRange("Available in Front-End", true);
        SelectStatusObjects(FlowStatus, StatusObjectList);
        StatusContent.Add('seating', StatusObjectList);

        FlowStatus.SetFilter("Status Object", '%1|%2', FlowStatus."Status Object"::WaiterPad, FlowStatus."Status Object"::WaiterPadLineMealFlow);
        FlowStatus.SetRange("Available in Front-End", true);
        SelectStatusObjects(FlowStatus, StatusObjectList);
        StatusContent.Add('waiterPad', StatusObjectList);

        Request.GetContent().Add('restaurants', RestaurantList);
        Request.GetContent().Add('locations', LocationList);
        Request.GetContent().Add('statuses', StatusContent);

        // Emitted on every layout push, not only the ones the new methods make. SetRestaurant reaches this through
        // RefreshRestaurantLayout when an operator picks a restaurant or saves a floor plan, and a migrated front end
        // receiving a layout with no version beside it has no good option: keeping its old token pins a token that the
        // save just invalidated, and dropping it turns the optimisation off for the rest of the session. An unmigrated
        // front end ignores a JSON property it does not know.
        Request.GetContent().Add('layoutVersion', LayoutVersion);

        FrontEnd.InvokeFrontEndMethod2(Request);
    end;

    /// <summary>
    /// Materialises a layout row for any seating that lacks one, so the assembly pass that follows is a pure read.
    /// </summary>
    local procedure BackfillLayoutRows(var TempRestaurant: Record "NPR NPRE Restaurant" temporary; var SeatingLocation: Record "NPR NPRE Seating Location")
    var
        LocationLayout: Record "NPR NPRE Location Layout";
        Seating: Record "NPR NPRE Seating";
    begin
        if not TempRestaurant.FindSet() then
            exit;
        repeat
            SeatingLocation.SetRange("Restaurant Code", TempRestaurant.Code);
            if SeatingLocation.FindSet() then
                repeat
                    Seating.SetCurrentKey("Seating Location");
                    Seating.SetRange("Seating Location", SeatingLocation.Code);
                    if Seating.FindSet() then
                        repeat
                            // The whole row is written on the insert rather than left for the sync below to correct.
                            // Inserting a blank "Seating Location" and fixing it a moment later cost two writes per
                            // backfilled seating and two passes through the subscriber that stamps the restaurant.
                            if not LocationLayout.Get(Seating.Code) then begin
                                LocationLayout.Init();
                                LocationLayout.Code := Seating.Code;
                                LocationLayout.Type := 'table';
                                LocationLayout."Seating No." := Seating."Seating No.";
                                LocationLayout.Description := Seating.Description;
                                LocationLayout."Seating Location" := SeatingLocation.Code;
                                LocationLayout.Insert();
                            end else
                                if (LocationLayout."Seating No." <> Seating."Seating No.") or
                                   (LocationLayout.Description <> Seating.Description) or
                                   (LocationLayout."Seating Location" <> SeatingLocation.Code)
                                then begin
                                    LocationLayout."Seating No." := Seating."Seating No.";
                                    LocationLayout.Description := Seating.Description;
                                    LocationLayout."Seating Location" := SeatingLocation.Code;
                                    LocationLayout.Modify();
                                end;
                        until Seating.Next() = 0;
                until SeatingLocation.Next() = 0;
        until TempRestaurant.Next() = 0;
    end;

    /// <summary>
    /// Reports a request naming a restaurant that is not there. The view degrades to an empty floor plan rather than
    /// erroring, so without this the only trace would be a till showing nothing.
    /// </summary>
    local procedure ReportMissingRestaurant(RestaurantCode: Code[20]; var TempRestaurant: Record "NPR NPRE Restaurant" temporary)
    var
        Sentry: Codeunit "NPR Sentry";
        MissingRestaurantTok: Label 'The POS restaurant view was requested for restaurant %1, which does not exist. An empty floor plan was pushed instead.', Locked = true;
    begin
        if RestaurantCode = '' then
            exit;
        if not TempRestaurant.IsEmpty() then
            exit;
        Sentry.AddError(StrSubstNo(MissingRestaurantTok, RestaurantCode));
    end;

    /// <summary>
    /// The restaurants the front end may switch between, which is the whole list unless the user is pinned to one.
    /// </summary>
    local procedure GetRestaurantsInScope(RestaurantCode: Code[20]; var TempRestaurant: Record "NPR NPRE Restaurant" temporary)
    var
        Restaurant: Record "NPR NPRE Restaurant";
        UserSetup: Record "User Setup";
        SetupProxy: Codeunit "NPR NPRE Restaur. Setup Proxy";
    begin
        if not UserSetup.Get(UserId()) then
            Clear(UserSetup);

        if (RestaurantCode <> '') and not UserSetup."NPR Allow Restaurant Switch" then begin
            // A pinned restaurant that no longer exists leaves the list empty instead of erroring. The update method is
            // called on every switch back into the view and may be polled while it is open, so a deleted restaurant
            // would otherwise throw on every tick rather than once.
            if Restaurant.Get(RestaurantCode) then begin
                TempRestaurant := Restaurant;
                TempRestaurant.Insert();
            end;
            // Returns here even when nothing was found. Falling through would hand a POS that is pinned to one
            // restaurant the full list, and with it another restaurant's floor plan.
            exit;
        end;

        if TempRestaurant.IsEmpty() then begin
            SetupProxy.GetRestaurantList(TempRestaurant);
            if UserSetup."NPR Restaurant Switch Filter" <> '' then
                TempRestaurant.SetFilter(Code, UserSetup."NPR Restaurant Switch Filter");
        end;
    end;

    /// <summary>
    /// A token covering everything the layout payload is assembled from. The front end hands back the one it last
    /// received and gets a fresh layout whenever it no longer matches.
    /// </summary>
    local procedure CurrentLayoutVersion(RestaurantCode: Code[20]; var StatusResolver: Codeunit "NPR NPRE View Status Resolver"): Text
    var
        TempRestaurant: Record "NPR NPRE Restaurant" temporary;
        SetupVersion: Codeunit "NPR NPRE View Setup Version";
        StatusSetupLastModifiedAt: DateTime;
        StatusSetupRowCount: Integer;
    begin
        GetRestaurantsInScope(RestaurantCode, TempRestaurant);
        StatusResolver.GetStatusSetupFingerprint(StatusSetupRowCount, StatusSetupLastModifiedAt);
        exit(SetupVersion.Calculate(RestaurantCode, TempRestaurant, StatusSetupRowCount, StatusSetupLastModifiedAt));
    end;

    local procedure GetRestaurantLayoutType(Context: JsonObject; FrontEnd: Codeunit "NPR POS Front End Management")
    var
        SetupProxy: Codeunit "NPR NPRE Restaur. Setup Proxy";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
        Response: JsonObject;
        RestLayoutType: Enum "NPR NPRE Restaur. Layout Type";
        RestLayoutTypeText: Text;
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.pos-restview.get-layout-type');

        RestLayoutType := SetupProxy.GetRestaurantLayoutType();
        RestLayoutType.Names().Get(RestLayoutType.Ordinals().IndexOf(RestLayoutType.AsInteger()), RestLayoutTypeText);
        Response.Add('restaurantLayoutType', RestLayoutTypeText);
        FrontEnd.RespondToFrontEndMethod(Context, Response, FrontEnd);

        Span.Finish();
    end;

    internal procedure RefreshWaiterPadContent(POSSession: Codeunit "NPR POS Session"; FrontEnd: Codeunit "NPR POS Front End Management"; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        Request: Codeunit "NPR Front-End: Generic";
        WaiterPadList: JsonArray;
        WaiterPadContent: JsonObject;
        WaiterPadLineList: JsonArray;
        WaiterPadLineContent: JsonObject;
        WaiterPadSeatingList: JsonArray;
        WaiterPadSeatingContent: JsonObject;
    begin
        //Not currently used
        Request.SetMethod('UpdateWaiterPadContent');

        if WaiterPad.FindSet() then
            repeat
                // head
                WaiterPad.CalcFields("Status Description FF");

                Clear(WaiterPadContent);
                WaiterPadContent.Add('id', WaiterPad."No.");
                if WaiterPad.Description <> '' then
                    WaiterPadContent.Add('caption', WaiterPad.Description)
                else
                    WaiterPadContent.Add('caption', WaiterPad."No.");
                WaiterPadContent.Add('numberOfGuests', WaiterPad."Number of Guests");

                // links to tables
                Clear(WaiterPadSeatingList);
                SeatingWaiterPadLink.SetRange("Waiter Pad No.", WaiterPad."No.");
                SeatingWaiterPadLink.SetRange(Closed, false);
                if SeatingWaiterPadLink.FindSet() then
                    repeat
                        Seating.Get(SeatingWaiterPadLink."Seating Code");
                        Clear(WaiterPadSeatingContent);
                        WaiterPadSeatingContent.Add('id', SeatingWaiterPadLink."Seating Code");
                        WaiterPadSeatingContent.Add('description', Seating.Description);
                        WaiterPadSeatingContent.Add('statusId', Seating.Status);
                        WaiterPadSeatingContent.Add('primary', SeatingWaiterPadLink.Primary);
                        WaiterPadSeatingList.Add(WaiterPadSeatingContent);
                        Seating.Mark(true);
                    until SeatingWaiterPadLink.Next() = 0;
                WaiterPadContent.Add('seatings', WaiterPadSeatingList);

                // Lines
                Clear(WaiterPadLineList);
                WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
                if WaiterPadLine.FindSet() then
                    repeat
                        Clear(WaiterPadLineContent);
                        WaiterPadLineContent.Add('id', FORMAT(WaiterPadLine."Line No.", 0, 9));
                        WaiterPadLineContent.Add('type', FORMAT(WaiterPadLine."Line Type"));
                        WaiterPadLineContent.Add('itemNo', WaiterPadLine."No.");
                        WaiterPadLineContent.Add('quantity', WaiterPadLine.Quantity);
                        WaiterPadLineContent.Add('unitPrice', FORMAT(WaiterPadLine."Unit Price"));
                        WaiterPadLineContent.Add('amountExclVat', FORMAT(WaiterPadLine."Amount Excl. VAT"));
                        WaiterPadLineContent.Add('amountInclVat', FORMAT(WaiterPadLine."Amount Incl. VAT"));
                        WaiterPadLineContent.Add('priceIncludesVat', WaiterPadLine."Price Includes VAT");
                        if WaiterPadLine."Price Includes VAT" then
                            WaiterPadLineContent.Add('amount', FORMAT(WaiterPadLine."Amount Incl. VAT"))
                        else
                            WaiterPadLineContent.Add('amount', FORMAT(WaiterPadLine."Amount Excl. VAT"));
                        WaiterPadLineContent.Add('lineStatus', WaiterPadLine."Line Status");
                        WaiterPadLineContent.Add('description', WaiterPadLine.Description);
                        WaiterPadLineContent.Add('description2', WaiterPadLine."Description 2");
                        WaiterPadLineContent.Add('variantCode', WaiterPadLine."Variant Code");
                        WaiterPadLineList.Add(WaiterPadLineContent);
                    until WaiterPadLine.Next() = 0;
                WaiterPadContent.Add('lines', WaiterPadLineList);

                WaiterPadList.Add(WaiterPadContent);
            until WaiterPad.Next() = 0;

        Request.GetContent().Add('waiterPads', WaiterPadList);
        FrontEnd.InvokeFrontEndMethod2(Request);

        Seating.MarkedOnly(true);
        if Seating.IsEmpty() then
            exit;
        RefreshStatus(FrontEnd, '', '', Seating.GetSelectionFilter());
    end;

    procedure RefreshStatus(FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantFilter: Text; SeatingLocationFilter: Text; SeatingFilter: Text)
    var
        StatusResolver: Codeunit "NPR NPRE View Status Resolver";
    begin
        // Most callers here are refreshing one table after a status tap, or the handful a waiter pad touches. Handing
        // the resolver that scope keeps it from reading every open link in the company to answer for one seating, which
        // is the shape the per-seating reads it replaced already had right.
        StatusResolver.SetSeatingFilter(SeatingFilter);
        PushStatusUpdate(FrontEnd, StatusResolver, RestaurantFilter, SeatingLocationFilter, SeatingFilter);
    end;

    /// <summary>
    /// Takes the resolver from the caller so that a refresh which has already built its own payload does not load the
    /// status and colour setup a second time for this push. The per-seating resolution itself does run again, since the
    /// resolver caches the sets it reads rather than the answers it gives; the saving is the database work behind them.
    /// </summary>
    local procedure PushStatusUpdate(FrontEnd: Codeunit "NPR POS Front End Management"; var StatusResolver: Codeunit "NPR NPRE View Status Resolver"; RestaurantFilter: Text; SeatingLocationFilter: Text; SeatingFilter: Text)
    var
        Seating: Record "NPR NPRE Seating";
        SeatingLocation: Record "NPR NPRE Seating Location";
        Request: Codeunit "NPR Front-End: Generic";
        SeatingStatus: JsonObject;
        WaiterPadStatus: JsonObject;
        WaiterPadNos: List of [Code[20]];
        WaiterPadNo: Code[20];
    begin
        Request.SetMethod('UpdateRestaurantStatuses');

        if RestaurantFilter <> '' then
            SeatingLocation.SetFilter("Restaurant Code", RestaurantFilter);
        if SeatingLocationFilter <> '' then
            SeatingLocation.SetFilter(Code, SeatingLocationFilter);
        if SeatingFilter <> '' then
            Seating.SetFilter(Code, SeatingFilter);

        if SeatingLocation.FindSet() then
            repeat
                Seating.SetRange("Seating Location", SeatingLocation.Code);
                if Seating.FindSet() then
                    repeat
                        if not SeatingStatus.Contains(Seating.Code) then
                            SeatingStatus.Add(Seating.Code, StatusAndColor(Seating.Status, StatusResolver.SeatingColorHex(Seating.Code, Seating.Status, false)));

                        StatusResolver.GetOpenWaiterPadNos(Seating.Code, WaiterPadNos);
                        foreach WaiterPadNo in WaiterPadNos do
                            if not WaiterPadStatus.Contains(WaiterPadNo) then
                                WaiterPadStatus.Add(
                                    WaiterPadNo,
                                    StatusAndColor(StatusResolver.WaiterPadFrontEndStatus(WaiterPadNo), StatusResolver.WaiterPadColorHex(WaiterPadNo, false)));
                    until Seating.Next() = 0;
            until SeatingLocation.Next() = 0;

        Request.GetContent().Add('seating', SeatingStatus);
        Request.GetContent().Add('waiterPad', WaiterPadStatus);

        FrontEnd.InvokeFrontEndMethod2(Request);
    end;

    local procedure StatusAndColor(StatusCode: Code[10]; RGBColorCodeHex: Text): JsonObject
    var
        SeatingProperties: JsonObject;
    begin
        SeatingProperties.Add('status', StatusCode);
        SeatingProperties.Add('color', RGBColorCodeHex);
        exit(SeatingProperties);
    end;

    internal procedure SetRestaurant(POSSession: Codeunit "NPR POS Session"; FrontEnd: Codeunit "NPR POS Front End Management"; RestaurantCode: Code[20])
    var
        Request: Codeunit "NPR Front-End: Generic";
        Setup: Codeunit "NPR POS Setup";
    begin
        if RestaurantCode = '' then begin
            POSSession.GetSetup(Setup);
            RestaurantCode := Setup.RestaurantCode();
            if RestaurantCode = '' then
                exit;
        end;

        Request.SetMethod('SetRestaurant');
        Request.GetContent().Add('restaurantId', RestaurantCode);
        FrontEnd.InvokeFrontEndMethod2(Request);

        RefreshRestaurantLayout(FrontEnd, RestaurantCode);
    end;

    local procedure SelectStatusObjects(var NPREFlowStatus: Record "NPR NPRE Flow Status"; var StatusObjectList: JsonArray)
    var
        ColorTable: Record "NPR NPRE Color Table";
        StatusObjectContent: JsonObject;
    begin
        Clear(StatusObjectList);
        if NPREFlowStatus.FindSet() then
            repeat
                Clear(StatusObjectContent);
                StatusObjectContent.Add('id', NPREFlowStatus.Code);
                StatusObjectContent.Add('ordinal', NPREFlowStatus."Flow Order");
                StatusObjectContent.Add('caption', NPREFlowStatus.Description);
                if ColorTable.Get(NPREFlowStatus.Color) then
                    StatusObjectContent.Add('color', ColorTable.RGBHexCode(false))
                else
                    StatusObjectContent.Add('color', '');
                StatusObjectContent.Add('icon', NPREFlowStatus."Icon Class");
                StatusObjectList.Add(StatusObjectContent);
            until NPREFlowStatus.Next() = 0;
    end;

    [Obsolete('Use the separate KDS API endpoint (codeunit "NPR KDS Frontend Assistant") decoupled from Dragonglass', '2024-04-28')]
    local procedure RefreshCustomerDisplayKitchenOrders(Context: JsonObject; FrontEnd: Codeunit "NPR POS Front End Management")
    var
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.frontend-assistant.obsolete.refresh-customer-display');
        KDSFrontendAssistImpl.SetSkipServerIDCheck(true);
        FrontEnd.RespondToFrontEndMethod(Context, KDSFrontendAssistImpl.RefreshCustomerDisplayKitchenOrders(GetRestaurantCode(Context, false), ''), FrontEnd);
        Span.Finish();
    end;

    [Obsolete('Use the separate KDS API endpoint (codeunit "NPR KDS Frontend Assistant") decoupled from Dragonglass', '2024-04-28')]
    local procedure GetSetups(Context: JsonObject; FrontEnd: Codeunit "NPR POS Front End Management")
    var
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.frontend-assistant.obsolete.get-setups');
        KDSFrontendAssistImpl.SetSkipServerIDCheck(true);
        FrontEnd.RespondToFrontEndMethod(Context, KDSFrontendAssistImpl.GetSetups(''), FrontEnd);
        Span.Finish();
    end;

    [Obsolete('Use the separate KDS API endpoint (codeunit "NPR KDS Frontend Assistant") decoupled from Dragonglass', '2024-04-28')]
    local procedure RefreshKDSData(Context: JsonObject; FrontEnd: Codeunit "NPR POS Front End Management")
    var
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.frontend-assistant.obsolete.refresh-kds-data');
        KDSFrontendAssistImpl.SetSkipServerIDCheck(true);
        FrontEnd.RespondToFrontEndMethod(
            Context,
            KDSFrontendAssistImpl.RefreshKDSData(
                GetRestaurantCode(Context, true),
                GetKitchenStationIDFilter(Context),
                _JsonHelper.GetJBoolean(Context.AsToken(), 'includeFinished', false),
                _JsonHelper.GetJDT(Context.AsToken(), 'startingFrom', false),
                ''),
            FrontEnd);
        Span.Finish();
    end;

    [Obsolete('Use the separate KDS API endpoint (codeunit "NPR KDS Frontend Assistant") decoupled from Dragonglass', '2024-04-28')]
    local procedure RunKitchenAction(Context: JsonObject; ActionToRun: Option)
    var
        KDSFrontendAssistImpl: Codeunit "NPR KDS Frontend Assist. Impl.";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
        RestaurantCode: Code[20];
        KitchenStationFilter: Text;
        KitchenRequestId: BigInteger;
        OrderID: BigInteger;
        KitchenRequestIdTok: label 'kitchenRequestId', Locked = true;
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.frontend-assistant.obsolete.run-kitchen-action');
        KitchenRequestId := _JsonHelper.GetJBigInteger(Context.AsToken(), KitchenRequestIdTok, false);
        OrderID := _JsonHelper.GetJBigInteger(Context.AsToken(), _OrderIdTok, KitchenRequestId = 0);
        KitchenStationFilter := GetKitchenStationIDFilter(Context);
        RestaurantCode := GetRestaurantCode(Context, true);

        KDSFrontendAssistImpl.SetSkipServerIDCheck(true);
        KDSFrontendAssistImpl.RunKitchenAction(RestaurantCode, KitchenStationFilter, KitchenRequestId, OrderID, ActionToRun, '');
        Span.Finish();
    end;

    [Obsolete('Use the separate KDS API endpoint (codeunit "NPR KDS Frontend Assistant") decoupled from Dragonglass', '2024-04-28')]
    local procedure CreateOrderReadyNotifications(Context: JsonObject)
    var
        KitchenOrder: Record "NPR NPRE Kitchen Order";
        NotificationHandler: Codeunit "NPR NPRE Notification Handler";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
        OrderID: BigInteger;
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.frontend-assistant.obsolete.create-order-ready-notifications');
        OrderID := _JsonHelper.GetJBigInteger(Context.AsToken(), _OrderIdTok, true);
        KitchenOrder.Get(OrderID);
        NotificationHandler.CreateOrderNotifications(KitchenOrder, "NPR NPRE Notification Trigger"::KDS_ORDER_READY_FOR_SERVING, 0DT);
        Span.Finish();
    end;
}
