codeunit 85673 "NPR NPRE New WPad Guests Tests"
{
    // [FEATURE] Number of guests when a new waiter pad is opened from RV_NEW_WAITER_PAD and NEW_WAITER_PAD
    Subtype = Test;

    var
        _POSStore: Record "NPR POS Store";
        _POSUnit: Record "NPR POS Unit";
        _Restaurant: Record "NPR NPRE Restaurant";
        _SeatingLocation: Record "NPR NPRE Seating Location";
        _Assert: Codeunit Assert;
        _LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        _LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        _POSSession: Codeunit "NPR POS Session";
        _POSInitialized: Boolean;
        _RestaurantInitialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_Registered_GuestsRequiredIsANoParameterByDefault()
    var
        TempPOSActionParameter: Record "NPR POS Action Parameter" temporary;
        POSActionRVNewWPad: Codeunit "NPR POSAction: RV New WPad";
        WorkflowConfig: Codeunit "NPR POS Workflow Config";
    begin
        // [SCENARIO] Restaurant View buttons that never set the new option keep accepting 0 guests
        // [GIVEN] The RV_NEW_WAITER_PAD action
        // [WHEN] Its workflow is registered
        POSActionRVNewWPad.Register(WorkflowConfig);

        // [THEN] NumberOfGuestsRequired is a Yes/No parameter that defaults to No
        WorkflowConfig.GetWorkflowActionParameters(TempPOSActionParameter);
        AssertGuestsRequiredParameter(TempPOSActionParameter);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_Registered_GuestsRequiredIsANoParameterByDefault()
    var
        TempPOSActionParameter: Record "NPR POS Action Parameter" temporary;
        POSActionNewWaPad: Codeunit "NPR POSAction: New Wa. Pad";
        WorkflowConfig: Codeunit "NPR POS Workflow Config";
    begin
        // [SCENARIO] Sale view buttons that never set the new option keep accepting 0 guests
        // [GIVEN] The NEW_WAITER_PAD action
        // [WHEN] Its workflow is registered
        POSActionNewWaPad.Register(WorkflowConfig);

        // [THEN] NumberOfGuestsRequired is a Yes/No parameter that defaults to No
        WorkflowConfig.GetWorkflowActionParameters(TempPOSActionParameter);
        AssertGuestsRequiredParameter(TempPOSActionParameter);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_ClickedTableDiffersFromLoadedTable_DefaultFromClickedTable()
    var
        ClickedSeating: Record "NPR NPRE Seating";
        LoadedSeating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] The guest popup in Restaurant View starts at the default of the table that was clicked
        // [GIVEN] Default Number of Guests = Seating Min Party Size, a table with min party size 2 loaded on the POS sale, and a table with min party size 4
        Initialize();
        SetSeatingLocationDefault(_SeatingLocation."Default Number of Guests"::"Min Party Size");
        CreateSeatingWithMinPartySize(LoadedSeating, 2);
        CreateSeatingWithMinPartySize(ClickedSeating, 4);
        StartSaleWithLoadedSeating(LoadedSeating.Code);
        Root := RVRequest(ClickedSeating.Code, true, false);

        // [WHEN] The waiter clicks the second table
        RunRVNewWaiterPad('checkSeating', Root, Context);

        // [THEN] The popup asks for guests and starts at 4, not at 2 and not at 0
        _Assert.AreEqual(4, GuestSettingValue(Context, 'value'), 'The popup should start at the min party size of the clicked table.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_SeatingChosenDiffersFromLoadedTable_DefaultFromChosenSeating()
    var
        ChosenSeating: Record "NPR NPRE Seating";
        LoadedSeating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] The guest popup of NEW_WAITER_PAD starts at the default of the seating chosen in the workflow
        // [GIVEN] Default Number of Guests = Seating Min Party Size, a table with min party size 2 loaded on the POS sale, and a seating with min party size 4 chosen in the workflow
        Initialize();
        SetSeatingLocationDefault(_SeatingLocation."Default Number of Guests"::"Min Party Size");
        CreateSeatingWithMinPartySize(LoadedSeating, 2);
        CreateSeatingWithMinPartySize(ChosenSeating, 4);
        StartSaleWithLoadedSeating(LoadedSeating.Code);
        Root := NewWaiterPadRequest(ChosenSeating.Code, true, false);

        // [WHEN] The popup is prepared after the seating was chosen
        RunNewWaiterPad('prepareWaiterPadInfo', Root, Context);

        // [THEN] The popup starts at 4, the min party size of the chosen seating
        _Assert.AreEqual(4, GuestSettingValue(Context, 'value'), 'The popup should start at the min party size of the chosen seating.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsRequiredWithoutAsk_PopupAsksForGuests()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] Requiring the number of guests shows the guest field even when Ask for number of guests is off
        // [GIVEN] A table and a button with NumberOfGuestsRequired on and AskForNumberOfGuests off
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, false, true);

        // [WHEN] The waiter clicks the table
        RunRVNewWaiterPad('checkSeating', Root, Context);

        // [THEN] The popup is requested and carries the guest field
        _Assert.IsTrue(Context.GetContextObject().Contains('waiterpadInfoConfig'), 'A required guest count should open the new waiter pad popup.');
        _Assert.AreEqual(1, GuestSettingValue(Context, 'value'), 'With the built-in default the guest field should start at one.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsRequiredAndPrefilled_ZeroCannotBeSelected()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] A prefilled required guest count cannot be lowered to 0 in the popup
        // [GIVEN] Default Number of Guests = One and a button with NumberOfGuestsRequired on
        Initialize();
        SetSeatingLocationDefault(_SeatingLocation."Default Number of Guests"::One);
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, true, true);

        // [WHEN] The waiter clicks the table
        RunRVNewWaiterPad('checkSeating', Root, Context);

        // [THEN] The guest field cannot go below 1
        _Assert.AreEqual(1, GuestSettingValue(Context, 'minValue'), 'A required prefilled guest count should not go below one.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsAskedButNotRequired_ZeroStaysSelectable()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] Asking for the number of guests without requiring it still allows 0
        // [GIVEN] Default Number of Guests = One and a button with only AskForNumberOfGuests on
        Initialize();
        SetSeatingLocationDefault(_SeatingLocation."Default Number of Guests"::One);
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, true, false);

        // [WHEN] The waiter clicks the table
        RunRVNewWaiterPad('checkSeating', Root, Context);

        // [THEN] The guest field can still go down to 0
        _Assert.AreEqual(0, GuestSettingValue(Context, 'minValue'), 'Without the requirement the guest field should still allow 0.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsRequiredWithZeroDefault_PopupStartsAtZero()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] With a Zero default the required guest count is not prefilled, so the waiter has to choose a number
        // [GIVEN] Default Number of Guests = Zero and a button with NumberOfGuestsRequired on
        Initialize();
        SetSeatingLocationDefault(_SeatingLocation."Default Number of Guests"::Zero);
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, true, true);

        // [WHEN] The waiter clicks the table
        RunRVNewWaiterPad('checkSeating', Root, Context);

        // [THEN] The guest field starts at 0 and 0 stays reachable, so confirming it is refused by the workflow rather than hidden
        _Assert.AreEqual(0, GuestSettingValue(Context, 'value'), 'With a Zero default the guest field should start at 0.');
        _Assert.AreEqual(0, GuestSettingValue(Context, 'minValue'), 'A guest field starting at 0 should allow 0.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_NoGuestPopup_WaiterPadWithOneGuest()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] A button that neither asks for nor requires guests keeps opening the table with one guest
        // [GIVEN] A table and a button with AskForNumberOfGuests and NumberOfGuestsRequired both off
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, false, false);

        // [WHEN] The waiter clicks the table
        RunRVNewWaiterPad('checkSeating', Root, Context);

        // [THEN] No popup is requested and the table has a waiter pad for one guest
        _Assert.IsFalse(Context.GetContextObject().Contains('waiterpadInfoConfig'), 'Without any question the new waiter pad popup should not be requested.');
        _Assert.AreEqual(1, NumberOfGuestsOnWaiterPad(Seating.Code), 'Without a guest count the waiter pad should keep the historical one guest.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsRequiredAndZeroEntered_Refused()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        Root: JsonObject;
    begin
        // [SCENARIO] The server refuses a required guest count of 0 from Restaurant View
        // [GIVEN] A table, a button with NumberOfGuestsRequired on, and 0 guests sent back from the popup
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, true, true);
        AddGuests(Root, '0');

        // [WHEN] The waiter pad is created
        asserterror RunRVNewWaiterPad('', Root, Context);

        // [THEN] The waiter is told to enter the number of guests
        _Assert.ExpectedError(WaiterPadPOSMgt.NumberOfGuestsRequiredMsg());
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsRequiredAndNoGuestsSent_Refused()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        Root: JsonObject;
    begin
        // [SCENARIO] A missing guest count is refused instead of falling back to one guest when it is required
        // [GIVEN] A table, a button with NumberOfGuestsRequired on, and a popup answer without a guest count
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, true, true);
        AddGuests(Root, '');

        // [WHEN] The waiter pad is created
        asserterror RunRVNewWaiterPad('', Root, Context);

        // [THEN] The waiter is told to enter the number of guests
        _Assert.ExpectedError(WaiterPadPOSMgt.NumberOfGuestsRequiredMsg());
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsRequiredAndThreeEntered_WaiterPadWithThreeGuests()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] A required guest count above 0 opens the table from Restaurant View
        // [GIVEN] A table, a button with NumberOfGuestsRequired on, and 3 guests sent back from the popup
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, true, true);
        AddGuests(Root, '3');

        // [WHEN] The waiter pad is created
        RunRVNewWaiterPad('', Root, Context);

        // [THEN] The table has a waiter pad for 3 guests
        _Assert.AreEqual(3, NumberOfGuestsOnWaiterPad(Seating.Code), 'The waiter pad should carry the entered number of guests.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure RVAction_GuestsNotRequiredAndZeroEntered_WaiterPadWithZeroGuests()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] Without the requirement a table can still be opened with 0 guests
        // [GIVEN] A table, a button with only AskForNumberOfGuests on, and 0 guests sent back from the popup
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := RVRequest(Seating.Code, true, false);
        AddGuests(Root, '0');

        // [WHEN] The waiter pad is created
        RunRVNewWaiterPad('', Root, Context);

        // [THEN] The table has a waiter pad with 0 guests
        _Assert.AreEqual(0, NumberOfGuestsOnWaiterPad(Seating.Code), 'Without the requirement a waiter pad with 0 guests should still be created.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_GuestsRequiredAndZeroEntered_Refused()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        Root: JsonObject;
    begin
        // [SCENARIO] The server refuses a required guest count of 0 from NEW_WAITER_PAD
        // [GIVEN] A seating, a button with NumberOfGuestsRequired on, and 0 guests sent back from the popup
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := NewWaiterPadRequest(Seating.Code, true, true);
        AddGuests(Root, '0');

        // [WHEN] The waiter pad is created
        asserterror RunNewWaiterPad('newWaiterPad', Root, Context);

        // [THEN] The waiter is told to enter the number of guests
        _Assert.ExpectedError(WaiterPadPOSMgt.NumberOfGuestsRequiredMsg());
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_GuestsRequiredAndThreeEntered_WaiterPadWithThreeGuests()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] A required guest count above 0 opens the seating from NEW_WAITER_PAD
        // [GIVEN] A seating, a button with NumberOfGuestsRequired on, and 3 guests sent back from the popup
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := NewWaiterPadRequest(Seating.Code, true, true);
        AddGuests(Root, '3');

        // [WHEN] The waiter pad is created
        RunNewWaiterPad('newWaiterPad', Root, Context);

        // [THEN] The seating has a waiter pad for 3 guests
        _Assert.AreEqual(3, NumberOfGuestsOnWaiterPad(Seating.Code), 'The waiter pad should carry the entered number of guests.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_NothingToAsk_PopupStepSkipped()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] A NEW_WAITER_PAD button that asks nothing tells the workflow to skip the popup round trip
        // [GIVEN] A button with AskForNumberOfGuests, NumberOfGuestsRequired and the customer requests all off
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := NewWaiterPadRequest(Seating.Code, false, false);

        // [WHEN] The workflow starts
        RunNewWaiterPad('addPresetValuesToContext', Root, Context);

        // [THEN] The workflow is told there is nothing to ask
        _Assert.IsFalse(ContextBoolean(Context, 'waiterPadInfoRequested'), 'A button that asks nothing should not request the popup step.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_OnlyGuestsRequired_PopupStepRequested()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] Requiring the number of guests alone is enough for NEW_WAITER_PAD to run the popup step
        // [GIVEN] A button with only NumberOfGuestsRequired on
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := NewWaiterPadRequest(Seating.Code, false, true);

        // [WHEN] The workflow starts
        RunNewWaiterPad('addPresetValuesToContext', Root, Context);

        // [THEN] The workflow is told to prepare the popup
        _Assert.IsTrue(ContextBoolean(Context, 'waiterPadInfoRequested'), 'A required guest count should request the popup step.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_GuestsRequiredWithoutAsk_PopupAsksForGuests()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] Requiring the number of guests on NEW_WAITER_PAD shows the guest field even when Ask for number of guests is off
        // [GIVEN] A seating and a button with NumberOfGuestsRequired on and AskForNumberOfGuests off
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := NewWaiterPadRequest(Seating.Code, false, true);

        // [WHEN] The popup is prepared after the seating was chosen
        RunNewWaiterPad('prepareWaiterPadInfo', Root, Context);

        // [THEN] The popup is requested and carries the guest field
        _Assert.IsTrue(Context.GetContextObject().Contains('waiterpadInfoConfig'), 'A required guest count should open the new waiter pad popup.');
        _Assert.AreEqual(1, GuestSettingValue(Context, 'value'), 'With the built-in default the guest field should start at one.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_GuestsRequiredAndPrefilled_ZeroCannotBeSelected()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        Root: JsonObject;
    begin
        // [SCENARIO] A prefilled required guest count on NEW_WAITER_PAD cannot be lowered to 0 in the popup
        // [GIVEN] Default Number of Guests = One and a button with NumberOfGuestsRequired on
        Initialize();
        SetSeatingLocationDefault(_SeatingLocation."Default Number of Guests"::One);
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := NewWaiterPadRequest(Seating.Code, true, true);

        // [WHEN] The popup is prepared after the seating was chosen
        RunNewWaiterPad('prepareWaiterPadInfo', Root, Context);

        // [THEN] The guest field cannot go below 1
        _Assert.AreEqual(1, GuestSettingValue(Context, 'minValue'), 'A required prefilled guest count should not go below one.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NewWaiterPadAction_GuestsRequiredAndNoGuestsSent_Refused()
    var
        Seating: Record "NPR NPRE Seating";
        Context: Codeunit "NPR POS JSON Helper";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        Root: JsonObject;
    begin
        // [SCENARIO] NEW_WAITER_PAD refuses a missing guest count instead of falling back to one guest when it is required
        // [GIVEN] A seating, a button with NumberOfGuestsRequired on, and a popup answer without a guest count
        Initialize();
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        StartSaleWithLoadedSeating('');
        Root := NewWaiterPadRequest(Seating.Code, true, true);
        AddGuests(Root, '');

        // [WHEN] The waiter pad is created
        asserterror RunNewWaiterPad('newWaiterPad', Root, Context);

        // [THEN] The waiter is told to enter the number of guests
        _Assert.ExpectedError(WaiterPadPOSMgt.NumberOfGuestsRequiredMsg());
    end;

    local procedure Initialize()
    var
        POSRestProfile: Record "NPR POS NPRE Rest. Profile";
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        ServFlowProfile: Record "NPR NPRE Serv.Flow Profile";
    begin
        _LibraryPOSMock.InitializeData(_POSInitialized, _POSUnit, _POSStore);
        if not _RestaurantInitialized then begin
            _LibraryRestaurant.CreateRestaurantSetup(RestaurantSetup);
            _LibraryRestaurant.CreateMealFlowStatuses();
            _LibraryRestaurant.CreateSeatingFlowStatuses();
            _LibraryRestaurant.CreateWaiterPadFlowStatuses();
            _LibraryRestaurant.CreateServiceFlowProfile(ServFlowProfile);
            _LibraryRestaurant.CreateRestaurant(_Restaurant, ServFlowProfile.Code);
            _LibraryRestaurant.CreatePOSRestaurantProfile(POSRestProfile, _Restaurant.Code);
            _LibraryRestaurant.CreateSeatingLocation(_SeatingLocation, _Restaurant.Code);

            _POSUnit."POS Restaurant Profile" := POSRestProfile.Code;
            _POSUnit.Modify();
            _RestaurantInitialized := true;
        end;

        // Restored per test, because tests in this codeunit share the seating location and set its default.
        SetSeatingLocationDefault(_SeatingLocation."Default Number of Guests"::Default);
    end;

    local procedure SetSeatingLocationDefault(DefaultNumberOfGuests: Enum "NPR NPRE Default No. of Guests")
    begin
        _SeatingLocation.Find();
        _SeatingLocation."Default Number of Guests" := DefaultNumberOfGuests;
        _SeatingLocation.Modify();
    end;

    local procedure CreateSeatingWithMinPartySize(var Seating: Record "NPR NPRE Seating"; MinPartySize: Integer)
    begin
        _LibraryRestaurant.CreateSeating(Seating, _SeatingLocation.Code);
        // Max Party Size has to clear Capacity before Min Party Size can be raised to meet it.
        Seating.Validate("Max Party Size", Seating.Capacity);
        Seating.Validate("Min Party Size", MinPartySize);
        Seating.Modify(true);
    end;

    local procedure StartSaleWithLoadedSeating(SeatingCode: Code[20])
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        if SeatingCode = '' then
            exit;
        POSSale.GetCurrentSale(SalePOS);
        SalePOS."NPRE Pre-Set Seating Code" := SeatingCode;
        POSSale.Refresh(SalePOS);
        POSSale.Modify(true, false);
    end;

    local procedure RVRequest(SeatingCode: Code[20]; AskForNumberOfGuests: Boolean; NumberOfGuestsRequired: Boolean) Root: JsonObject
    var
        Parameters: JsonObject;
    begin
        Parameters.Add('SeatingCode', SeatingCode);
        Parameters.Add('SwitchToSaleView', false);
        Parameters.Add('AskForNumberOfGuests', AskForNumberOfGuests);
        Parameters.Add('NumberOfGuestsRequired', NumberOfGuestsRequired);
        Parameters.Add('RequestCustomerName', false);
        Parameters.Add('RequestCustomerPhone', false);
        Parameters.Add('RequestCustomerEmail', false);
        Root.Add('parameters', Parameters);
    end;

    local procedure NewWaiterPadRequest(SeatingCode: Code[20]; AskForNumberOfGuests: Boolean; NumberOfGuestsRequired: Boolean) Root: JsonObject
    var
        Parameters: JsonObject;
    begin
        Parameters.Add('OpenWaiterPad', false);
        Parameters.Add('AskForNumberOfGuests', AskForNumberOfGuests);
        Parameters.Add('NumberOfGuestsRequired', NumberOfGuestsRequired);
        Parameters.Add('RequestCustomerName', false);
        Parameters.Add('RequestCustomerPhone', false);
        Parameters.Add('RequestCustomerEmail', false);
        Parameters.Add('HideConfirmDialog', true);
        Parameters.Add('HideCancel', false);
        Root.Add('parameters', Parameters);
        Root.Add('seatingCode', SeatingCode);
    end;

    /// <summary>
    /// Adds the popup answer. An empty GuestsInput sends an answer without a guest count.
    /// </summary>
    local procedure AddGuests(var Root: JsonObject; GuestsInput: Text)
    var
        WaiterPadInfo: JsonObject;
        Guests: Integer;
    begin
        if GuestsInput <> '' then begin
            Evaluate(Guests, GuestsInput);
            WaiterPadInfo.Add('guests', Guests);
        end;
        Root.Add('waiterpadInfo', WaiterPadInfo);
    end;

    local procedure RunRVNewWaiterPad(Step: Text; Root: JsonObject; var Context: Codeunit "NPR POS JSON Helper")
    var
        FrontEnd: Codeunit "NPR POS Front End Management";
        POSActionRVNewWPad: Codeunit "NPR POSAction: RV New WPad";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSetup: Codeunit "NPR POS Setup";
    begin
        Context.InitializeJObjectParser(Root);
        _POSSession.GetFrontEnd(FrontEnd, true);
        _POSSession.GetSale(POSSale);
        _POSSession.GetSaleLine(POSSaleLine);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSetup(POSSetup);
        POSActionRVNewWPad.RunWorkflow(Step, Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup);
    end;

    local procedure RunNewWaiterPad(Step: Text; Root: JsonObject; var Context: Codeunit "NPR POS JSON Helper")
    var
        FrontEnd: Codeunit "NPR POS Front End Management";
        POSActionNewWaPad: Codeunit "NPR POSAction: New Wa. Pad";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSetup: Codeunit "NPR POS Setup";
    begin
        Context.InitializeJObjectParser(Root);
        _POSSession.GetFrontEnd(FrontEnd, true);
        _POSSession.GetSale(POSSale);
        _POSSession.GetSaleLine(POSSaleLine);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSetup(POSSetup);
        POSActionNewWaPad.RunWorkflow(Step, Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup);
    end;

    local procedure GuestSettingValue(Context: Codeunit "NPR POS JSON Helper"; PropertyName: Text): Integer
    var
        Config: JsonToken;
        Setting: JsonToken;
        Settings: JsonToken;
        Value: JsonToken;
    begin
        _Assert.IsTrue(Context.GetContextObject().Get('waiterpadInfoConfig', Config), 'The new waiter pad popup was not requested.');
        Config.AsObject().Get('settings', Settings);
        foreach Setting in Settings.AsArray() do
            if Setting.AsObject().Get('id', Value) then
                if Value.AsValue().AsText() = 'guests' then begin
                    Setting.AsObject().Get(PropertyName, Value);
                    exit(Value.AsValue().AsInteger());
                end;
        _Assert.Fail('The new waiter pad popup has no guest field.');
    end;

    local procedure ContextBoolean(Context: Codeunit "NPR POS JSON Helper"; PropertyName: Text): Boolean
    var
        Value: JsonToken;
        MissingPropertyMsg: Label 'The workflow context has no %1.', Locked = true;
    begin
        _Assert.IsTrue(Context.GetContextObject().Get(PropertyName, Value), StrSubstNo(MissingPropertyMsg, PropertyName));
        exit(Value.AsValue().AsBoolean());
    end;

    local procedure AssertGuestsRequiredParameter(var TempPOSActionParameter: Record "NPR POS Action Parameter" temporary)
    begin
        TempPOSActionParameter.SetRange(Name, 'NumberOfGuestsRequired');
        _Assert.IsTrue(TempPOSActionParameter.FindFirst(), 'The action should register a NumberOfGuestsRequired parameter.');
        _Assert.AreEqual(TempPOSActionParameter."Data Type"::Boolean, TempPOSActionParameter."Data Type", 'NumberOfGuestsRequired should be a Yes/No parameter.');
        _Assert.AreEqual(Format(false, 0, 9), TempPOSActionParameter."Default Value", 'NumberOfGuestsRequired should default to No.');
    end;

    local procedure NumberOfGuestsOnWaiterPad(SeatingCode: Code[20]): Integer
    var
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        SeatingWaiterPadLink.SetRange("Seating Code", SeatingCode);
        _Assert.AreEqual(1, SeatingWaiterPadLink.Count(), 'Exactly one waiter pad should be created for the seating.');
        SeatingWaiterPadLink.FindFirst();
        WaiterPad.Get(SeatingWaiterPadLink."Waiter Pad No.");
        exit(WaiterPad."Number of Guests");
    end;
}
