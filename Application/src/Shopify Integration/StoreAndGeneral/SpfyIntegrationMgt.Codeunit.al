#if not BC17
codeunit 6184810 "NPR Spfy Integration Mgt."
{
    Access = Internal;
    SingleInstance = true;
    Permissions = tabledata "NPR Spfy Integration Setup" = rim;

    var
        _ShopifySetup: Record "NPR Spfy Integration Setup";
        _ShopifyStore: Record "NPR Spfy Store";
#if not (BC18 or BC19 or BC20)
        _BCCustomerTransactionSyncStatus: Option Undefined,Disabled,Enabled;
#endif
        _ConfirmedInvalidPhoneNos: List of [Text];
        _ApplyingConfigPackage: Boolean;

    procedure CheckIsEnabled(IntegrationArea: Enum "NPR Spfy Integration Area"; ShopifyStoreCode: Code[20])
    var
        IntegrationDisabledErr: Label 'NaviPartner BC-Shopify integration is disabled. Please open the "Shopify Integration Setup" page and enable the integration.';
        IntegrationDisabledAllStoresErr: Label 'NaviPartner BC-Shopify integration must be enabled for at least one Shopify store. Please open the "Shopify Store" page and enable the integration.';
        IntegrationDisabledStoreErr: Label 'NaviPartner BC-Shopify integration is disabled for the "%1" Shopify store. Please open the "Shopify Store" page and enable the integration.', Comment = '%1 - Shopify store code';
        IntegrationAreaDisabledAllStoresErr: Label 'The "%1" area/option of NaviPartner BC-Shopify integration must be enabled for at least one Shopify store.', Comment = '%1 - integration area name';
        IntegrationAreaDisabledStoreErr: Label 'The "%1" area/option of NaviPartner BC-Shopify integration for the "%2" Shopify store is disabled.', Comment = '%1 - integration area name, %2 - Shopify store code';
    begin
        _ShopifySetup.GetRecordOnce(false);
        if not _ShopifySetup."Enable Integration" then
            Error(IntegrationDisabledErr);

        if ShopifyStoreCode = '' then begin
            if IsEnabledForAnyStore(IntegrationArea) then
                exit;
            if IntegrationArea = IntegrationArea::" " then
                Error(IntegrationDisabledAllStoresErr)
            else
                Error(IntegrationAreaDisabledAllStoresErr, Format(IntegrationArea));
        end;

        if IsEnabled(IntegrationArea, ShopifyStoreCode) then
            exit;
        if IntegrationArea = IntegrationArea::" " then
            Error(IntegrationDisabledStoreErr, ShopifyStoreCode)
        else
            Error(IntegrationAreaDisabledStoreErr, Format(IntegrationArea), ShopifyStoreCode);
    end;

    procedure IsEnabled(IntegrationArea: Enum "NPR Spfy Integration Area"; ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(IsEnabled(IntegrationArea, _ShopifyStore));
    end;

    procedure IsEnabled(IntegrationArea: Enum "NPR Spfy Integration Area"; ShopifyStore: Record "NPR Spfy Store"): Boolean
    var
        SpfyIntegrationEvents: Codeunit "NPR Spfy Integration Events";
        AreaIsEnabled: Boolean;
        Handled: Boolean;
    begin
        SpfyIntegrationEvents.OnBeforeCheckIfStoreIntegrationAreaIsEnabled(IntegrationArea, ShopifyStore.Code, AreaIsEnabled, Handled);
        if Handled then
            exit(AreaIsEnabled);

        _ShopifySetup.GetRecordOnce(false);
        if not _ShopifySetup."Enable Integration" or ((ShopifyStore.Code = '') and (IntegrationArea = IntegrationArea::" ")) then
            exit(_ShopifySetup."Enable Integration");

        if not ShopifyStore.Enabled or (IntegrationArea = IntegrationArea::" ") then
            exit(ShopifyStore.Enabled);
        case IntegrationArea of
            IntegrationArea::Items:
                exit(ShopifyStore."Item List Integration");
            IntegrationArea::"Inventory Levels":
                exit(ShopifyStore."Send Inventory Updates");
            IntegrationArea::"Item Prices":
                exit(not ShopifyStore."Do Not Sync. Sales Prices");
            IntegrationArea::"Item Categories":
                exit(ShopifyStore."Item Category as Metafield");
            IntegrationArea::"Sales Orders":
                exit(ShopifyStore."Sales Order Integration");
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
            IntegrationArea::"Sales Returns":
                exit(ShopifyStore."Sales Return Order Integration");
#endif
            IntegrationArea::"Order Fulfillments":
                exit(ShopifyStore."Send Order Fulfillments");
            IntegrationArea::"Payment Capture Requests":
                exit(ShopifyStore."Send Payment Capture Requests");
            IntegrationArea::"Close Order Requests":
                exit(ShopifyStore."Send Close Order Requets");
            IntegrationArea::"Retail Vouchers":
                exit(ShopifyStore."Retail Voucher Integration");
            IntegrationArea::"Loyalty Points":
                exit(ShopifyStore."Loyalty Points as Metafield");
#if not (BC18 or BC19 or BC20)
            IntegrationArea::"BC Customer Transactions":
                exit(ShopifyStore."BC Customer Transactions");
#endif
            IntegrationArea::"Order Ready for Pickup":
                exit(ShopifyStore."Send Order Ready for Pickup");
            else begin
                AreaIsEnabled := false;
                SpfyIntegrationEvents.OnCheckIfStoreIntegrationAreaIsEnabled(IntegrationArea, ShopifyStore.Code, AreaIsEnabled, Handled);
                if Handled then
                    exit(AreaIsEnabled);
            end;
        end;
    end;

    procedure IsEnabledForAnyStore(IntegrationArea: Enum "NPR Spfy Integration Area"): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        exit(IsEnabledForAnyStore(IntegrationArea, ShopifyStore));
    end;

    procedure IsEnabledForAnyStore(IntegrationArea: Enum "NPR Spfy Integration Area"; var ShopifyStore: Record "NPR Spfy Store"): Boolean
    begin
        if _ShopifySetup.IsEmpty() then
            exit(false);
        _ShopifySetup.GetRecordOnce(false);
        if not _ShopifySetup."Enable Integration" then
            exit(false);

#if not (BC18 or BC19 or BC20 or BC21)
        if ShopifyStore.ReadIsolation = IsolationLevel::Default then
            ShopifyStore.ReadIsolation := IsolationLevel::ReadUncommitted;
#endif
        if ShopifyStore.Find('-') then
            repeat
                if IsEnabled(IntegrationArea, ShopifyStore) then
                    exit(true);
            until ShopifyStore.Next() = 0;
    end;

#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    procedure IsEnabledForAnyStore(IntegrationArea: Enum "NPR Spfy Integration Area"; ExcludedSystemIds: List of [Guid]): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
        ExcludedId: Guid;
        ExclusionFilter: Text;
        NotEqualLbl: Label '<>%1', Locked = true;
        AndLbl: Label '&', Locked = true;
    begin
        if _ShopifySetup.IsEmpty() then
            exit(false);
        _ShopifySetup.GetRecordOnce(false);
        if not _ShopifySetup."Enable Integration" then
            exit(false);

        ShopifyStore.ReadIsolation := IsolationLevel::ReadUncommitted;

        foreach ExcludedId in ExcludedSystemIds do begin
            if ExclusionFilter <> '' then
                ExclusionFilter += AndLbl;
            ExclusionFilter += StrSubstNo(NotEqualLbl, ExcludedId);
        end;
        if ExclusionFilter <> '' then
            ShopifyStore.SetFilter(SystemId, ExclusionFilter);

        if ShopifyStore.Find('-') then
            repeat
                if IsEnabled(IntegrationArea, ShopifyStore) then
                    exit(true);
            until ShopifyStore.Next() = 0;
    end;
#endif

    procedure ShopifyApiVersion(): Text
    begin
        _ShopifySetup.GetRecordOnce(false);
        _ShopifySetup.TestField("Shopify Api Version");
        exit(_ShopifySetup."Shopify Api Version");
    end;

    procedure ShopifyApiVersionIsAtLeast(ApiVersionToCheck: Text): Boolean
    var
        CheckMonth: Integer;
        CheckYear: Integer;
        CurrentMonth: Integer;
        CurrentYear: Integer;
        CurrentApiVersion: Text;
    begin
        CurrentApiVersion := ShopifyApiVersion();

        if not TryParseShopifyApiVersion(ApiVersionToCheck, CheckYear, CheckMonth) then
            exit(false);

        if not TryParseShopifyApiVersion(CurrentApiVersion, CurrentYear, CurrentMonth) then
            exit(false);

        if CheckYear > CurrentYear then
            exit(false);

        if CheckYear < CurrentYear then
            exit(true);

        exit(CheckMonth <= CurrentMonth);
    end;

    local procedure TryParseShopifyApiVersion(ApiVersion: Text; var Year: Integer; var Month: Integer): Boolean
    var
        YearText: Text;
        MonthText: Text;
    begin
        Year := 0;
        Month := 0;

        if StrLen(ApiVersion) <> 7 then
            exit(false);

        if StrPos(ApiVersion, '-') <> 5 then
            exit(false);

        YearText := CopyStr(ApiVersion, 1, 4);
        MonthText := CopyStr(ApiVersion, 6, 2);

        if not Evaluate(Year, YearText) then
            exit(false);

        if not Evaluate(Month, MonthText) then
            exit(false);

        exit(true);
    end;

    procedure IsSendSalesPrices(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(IsSendSalesPrices(_ShopifyStore));
    end;

    procedure IsSendSalesPrices(ShopifyStoreIn: Record "NPR Spfy Store"): Boolean
    begin
        exit(not ShopifyStoreIn."Do Not Sync. Sales Prices");
    end;

    procedure OrderLineSalesPriceType(ShopifyStoreCode: Code[20]): Enum "NPR Spfy Order Line Price Type"
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Sales Price on Order Lines");
    end;

    procedure IsSendShopifyNameAndDescription(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Set Shopify Name/Descr. in BC");
    end;

    procedure DefaultNewProductStatus(ShopifyStoreCode: Code[20]): Enum "NPR Spfy Product Status"
    begin
        GetStore(ShopifyStoreCode);
        if not (_ShopifyStore."New Product Status" in [_ShopifyStore."New Product Status"::DRAFT, _ShopifyStore."New Product Status"::ACTIVE]) then
            exit(_ShopifyStore."New Product Status"::DRAFT);
        exit(_ShopifyStore."New Product Status");
    end;

    procedure DefaultECStoreCode(ShopifyStoreCode: Code[20]): Code[20]
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Default Ec Store Code");
    end;

    procedure IsAllowedFinancialStatus(FinancialStatus: Text; ShopifyStoreCode: Code[20]): Boolean
    var
        SpfyAllowedFinStatus: Record "NPR Spfy Allowed Fin. Status";
        OrderFinancialStatus: Enum "NPR Spfy Order FinancialStatus";
    begin
        case FinancialStatus of
            'pending':
                OrderFinancialStatus := OrderFinancialStatus::Pending;
            'authorized':
                OrderFinancialStatus := OrderFinancialStatus::Authorized;
            'paid':
                OrderFinancialStatus := OrderFinancialStatus::Paid;
            'partially_paid':
                OrderFinancialStatus := OrderFinancialStatus::"Partially Paid";
            else
                exit(false);
        end;
        exit(SpfyAllowedFinStatus.Get(ShopifyStoreCode, OrderFinancialStatus));
    end;

    procedure SelectAllowedFinancialStatuses(ShopifyStoreCode: Code[20])
    var
        SpfyAllowedFinStatus: Record "NPR Spfy Allowed Fin. Status";
        TempSpfyAllowedFinStatus: Record "NPR Spfy Allowed Fin. Status" temporary;
        SpfySelectFinStatuses: Page "NPR Spfy Select Fin. Statuses";
        Ordinal: Integer;
    begin
        foreach Ordinal in Enum::"NPR Spfy Order FinancialStatus".Ordinals() do begin
            TempSpfyAllowedFinStatus.Init();
            TempSpfyAllowedFinStatus."Shopify Store Code" := ShopifyStoreCode;
            TempSpfyAllowedFinStatus."Order Financial Status" := Enum::"NPR Spfy Order FinancialStatus".FromInteger(Ordinal);
            TempSpfyAllowedFinStatus.Insert();
        end;
        SpfyAllowedFinStatus.SetRange("Shopify Store Code", ShopifyStoreCode);
        if SpfyAllowedFinStatus.FindSet() then
            repeat
                if TempSpfyAllowedFinStatus.Get(ShopifyStoreCode, SpfyAllowedFinStatus."Order Financial Status") then
                    TempSpfyAllowedFinStatus.Mark(true);
            until SpfyAllowedFinStatus.Next() = 0;

        Clear(SpfySelectFinStatuses);
        SpfySelectFinStatuses.SetDataset(TempSpfyAllowedFinStatus);
        SpfySelectFinStatuses.LookupMode(true);
        if SpfySelectFinStatuses.RunModal() <> Action::LookupOK then
            exit;
        SpfySelectFinStatuses.GetDataset(TempSpfyAllowedFinStatus);

        if not SpfyAllowedFinStatus.IsEmpty() then
            SpfyAllowedFinStatus.DeleteAll();
        TempSpfyAllowedFinStatus.MarkedOnly(true);
        if TempSpfyAllowedFinStatus.FindSet() then
            repeat
                SpfyAllowedFinStatus := TempSpfyAllowedFinStatus;
                SpfyAllowedFinStatus.Insert();
            until TempSpfyAllowedFinStatus.Next() = 0;
    end;

    procedure GetAllowedFinancialStatusesAsCommaString(ShopifyStoreCode: Code[20]): Text
    var
        SpfyAllowedFinStatus: Record "NPR Spfy Allowed Fin. Status";
        AllowedFinancialStatuses: Text;
    begin
        SpfyAllowedFinStatus.SetRange("Shopify Store Code", ShopifyStoreCode);
        if SpfyAllowedFinStatus.FindSet() then
            repeat
                if AllowedFinancialStatuses <> '' then
                    AllowedFinancialStatuses += ', ';
                AllowedFinancialStatuses += Format(SpfyAllowedFinStatus."Order Financial Status");
            until SpfyAllowedFinStatus.Next() = 0;
        exit(AllowedFinancialStatuses);
    end;

    procedure CreatePmtLinesOnOrderImport(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Get Payment Lines from Shopify" in
                 [_ShopifyStore."Get Payment Lines from Shopify"::ON_ORDER_IMPORT, _ShopifyStore."Get Payment Lines from Shopify"::ON_IMPORT_AND_CAPTURE]);
    end;

    procedure ShouldUpdatePaymentLinesOnCapture(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Get Payment Lines from Shopify" in
                [_ShopifyStore."Get Payment Lines from Shopify"::ON_CAPTURE, _ShopifyStore."Get Payment Lines from Shopify"::ON_IMPORT_AND_CAPTURE]);
    end;

    procedure CurrencyBlankForLCY(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Currency Blank for LCY");
    end;

    /// <summary>The store's currency code, or the LCY code when the store has none.</summary>
    procedure StoreCurrencyCode(ShopifyStoreCode: Code[20]): Code[10]
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
        ShopifyStore: Record "NPR Spfy Store";
    begin
        ShopifyStore.Get(ShopifyStoreCode);
        if ShopifyStore."Currency Code" <> '' then
            exit(ShopifyStore."Currency Code");
        GeneralLedgerSetup.Get();
        exit(GeneralLedgerSetup."LCY Code");
    end;

    /// <summary>The currency's amount rounding precision, the G/L setup's for a blank code or a currency without one, and 0.01 when neither is set.</summary>
    procedure AmountRoundingPrecision(CurrencyCode: Code[10]): Decimal
    var
        Currency: Record Currency;
        GeneralLedgerSetup: Record "General Ledger Setup";
    begin
        if CurrencyCode <> '' then
            if Currency.Get(CurrencyCode) then
                if Currency."Amount Rounding Precision" <> 0 then
                    exit(Currency."Amount Rounding Precision");
        GeneralLedgerSetup.Get();
        if GeneralLedgerSetup."Amount Rounding Precision" <> 0 then
            exit(GeneralLedgerSetup."Amount Rounding Precision");
        exit(0.01);
    end;

    procedure IsSendNegativeInventory(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Send Negative Inventory");
    end;

    procedure IncludeTrasferOrders(ShopifyStoreCode: Code[20]): Option No,Outbound,All
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Include Transfer Orders");
    end;

    procedure IncludeTrasferOrdersAnyStore(): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        ShopifyStore.SetFilter("Include Transfer Orders", '<>%1', ShopifyStore."Include Transfer Orders"::No);
        exit(not ShopifyStore.IsEmpty());
    end;

    procedure DeleteAfterFinalPosting(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Delete After Final Post");
    end;

    procedure IsSetLocationFromFulfillment(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Set Location from Fulfillment");
    end;

    procedure BuildExternalDocumentNo(ShopifyStoreCode: Code[20]; OrderNo: Text; OrderName: Text; MaxLen: Integer): Text
    var
        SpfyNoStorePrefixFeature: Codeunit "NPR Spfy No Store Code Prefix";
    begin
        if SpfyNoStorePrefixFeature.IsFeatureEnabled() then
            exit(CopyStr(OrderName, 1, MaxLen));
        exit(CopyStr(ShopifyStoreCode + '-' + OrderNo, 1, MaxLen));
    end;

    procedure GetLanguageCode(ShopifyStoreCode: Code[20]): Code[10]
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Language Code");
    end;

    procedure DataProcessingHandlerID(AutoCreate: Boolean): Code[20]
    begin
        if not AutoCreate then
            if _ShopifySetup.IsEmpty() then
                exit('');

        _ShopifySetup.GetRecordOnce(false);
        if _ShopifySetup."Data Processing Handler ID" = '' then begin
            SelectLatestVersion();
            _ShopifySetup.GetRecordOnce(true);
            if _ShopifySetup."Data Processing Handler ID" = '' then begin
                _ShopifySetup.SetDataProcessingHandlerIDToDefaultValue();
                _ShopifySetup.Modify();
            end;
        end;
        exit(_ShopifySetup."Data Processing Handler ID");
    end;

    /// <summary>
    /// True while this environment still detects Shopify changes with the Data Log, i.e. the Shopify Data Log
    /// subscriber rows exist. Deliberately NOT cached: the RowVersion cutover removes those rows mid-session.
    /// </summary>
    internal procedure RunsShopifyOnDataLog(): Boolean
    var
        DataLogSubscriber: Record "NPR Data Log Subscriber";
        SpfyHandlerId: Code[20];
    begin
        SpfyHandlerId := DataProcessingHandlerID(false);
        if SpfyHandlerId = '' then
            exit(false);
        DataLogSubscriber.SetRange(Code, SpfyHandlerId);
        exit(not DataLogSubscriber.IsEmpty());
    end;

    /// <summary>
    /// True once this environment has exchanged anything with Shopify - Data Log wiring, an assigned Shopify ID, or
    /// a link marked for synchronization. Both managed switches read it to decide whether an adoption is still
    /// undone, so it is deliberately conservative: any one of those classes is enough.
    /// </summary>
    internal procedure HasSyncedShopifyData(): Boolean
    var
        SpfyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link";
        SpfyStoreItemLink: Record "NPR Spfy Store-Item Link";
    begin
        if RunsShopifyOnDataLog() then
            exit(true);
        if not SpfyAssignedID.IsEmpty() then
            exit(true);
        SpfyStoreItemLink.SetRange("Synchronization Is Enabled", true);
        if not SpfyStoreItemLink.IsEmpty() then
            exit(true);
        SpfyStoreCustomerLink.SetRange("Synchronization Is Enabled", true);
        if not SpfyStoreCustomerLink.IsEmpty() then
            exit(true);
        exit(false);
    end;

#if not (BC18 or BC19 or BC20)
    procedure BCCustomerTransactionSyncIsEnabledForAnyStore(): Boolean
    begin
        if _BCCustomerTransactionSyncStatus = _BCCustomerTransactionSyncStatus::Undefined then
            if IsEnabledForAnyStore("NPR Spfy Integration Area"::"BC Customer Transactions") then
                _BCCustomerTransactionSyncStatus := _BCCustomerTransactionSyncStatus::Enabled
            else
                _BCCustomerTransactionSyncStatus := _BCCustomerTransactionSyncStatus::Disabled;
        exit(_BCCustomerTransactionSyncStatus = _BCCustomerTransactionSyncStatus::Enabled);
    end;

    procedure IsAutoSendHistBCOrders(ShopifyStoreCode: Code[20]; var CutOffDate: Date): Boolean
    begin
        GetStore(ShopifyStoreCode);
        CutOffDate := _ShopifyStore."Historical Data Cut-Off Date";
        exit(_ShopifyStore."Auto-Send Historical BC Orders" and IsEnabled("NPR Spfy Integration Area"::"BC Customer Transactions", _ShopifyStore));
    end;
#endif

    procedure IsUpdateCustPhoneNoFromBC(ShopifyStoreCode: Code[20]): Boolean
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Update Cust. Phone No. from BC");
    end;

    local procedure IsUpdateCustPhoneNoFromBCForAnyStore(): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
#if not (BC18 or BC19 or BC20 or BC21)
        ShopifyStore.ReadIsolation := IsolationLevel::ReadUncommitted;
#endif
        ShopifyStore.SetRange("Update Cust. Phone No. from BC", true);
        exit(not ShopifyStore.IsEmpty());
    end;

    procedure DefaultWeightUnit(ShopifyStoreCode: Code[20]): Enum "NPR Spfy Weight Unit"
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Default Weight Unit");
    end;

    procedure GetShopifyCustomerNoPrice(ShopifyStoreCode: Code[20]): Code[20]
    begin
        GetStore(ShopifyStoreCode);
        exit(_ShopifyStore."Customer No. (Price)");
    end;

    procedure SetRereadSetup()
    begin
        Clear(_ShopifySetup);
        Clear(_ShopifyStore);
#if not (BC18 or BC19 or BC20)
        _BCCustomerTransactionSyncStatus := _BCCustomerTransactionSyncStatus::Undefined;
#endif
        SelectLatestVersion();
    end;

    local procedure GetStore(ShopifyStoreCode: Code[20])
    begin
        if ShopifyStoreCode = _ShopifyStore.Code then
            exit;
        if ShopifyStoreCode = '' then
            Clear(_ShopifyStore)
        else
            _ShopifyStore.Get(ShopifyStoreCode);
    end;

    procedure TestShopifyStoreConnection(ShopifyStoreCode: Code[20])
    var
        ShopifyStore: Record "NPR Spfy Store";
        xShopifyStore: Record "NPR Spfy Store";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
        ShopifyResponse: JsonToken;
        Window: Dialog;
        ShopifyStoreID: Text[30];
        QueryingShopifyLbl: Label 'Querying Shopify...';
    begin
        Window.Open(QueryingShopifyLbl);
        ClearLastError();
        if not SpfyCommunicationHandler.GetShopifyStoreConfiguration(ShopifyStoreCode, ShopifyResponse) then
            Error(GetLastErrorText());
        Window.Close();

        ShopifyStore.Get(ShopifyStoreCode);
        xShopifyStore := ShopifyStore;
        ClearLastError();
        if not UpdateShopifyStoreWithDataFromShopify(ShopifyStore, ShopifyStoreID, ShopifyResponse, true) then
            Error(GetLastErrorText());
        if Format(ShopifyStore) <> Format(xShopifyStore) then
            ShopifyStore.Modify();
        SpfyAssignedIDMgt.AssignShopifyID(ShopifyStore.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShopifyStoreID, true);
    end;

    [TryFunction]
    procedure UpdateShopifyStoreWithDataFromShopify(var ShopifyStore: Record "NPR Spfy Store"; var ShopifyStoreID: Text[30]; ShopifyResponse: JsonToken; WithDialog: Boolean)
    var
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        ShopifyPlan: JsonToken;
        RetrievedFieldValue: Text;
        SuccessLbl: Label 'Connection to Shopify store %1 has been successfully established. Do you want to update the store card with the data received from Shopify?', Comment = '%1 - Shopify store code';
    begin
        ShopifyResponse.SelectToken('data.shop', ShopifyResponse);
        if WithDialog and GuiAllowed() then
            if Confirm(SuccessLbl, true, ShopifyStore.Code) then begin
                RetrievedFieldValue := JsonHelper.GetJText(ShopifyResponse, 'name', false);
                if RetrievedFieldValue <> '' then
                    ShopifyStore.Description := CopyStr(RetrievedFieldValue, 1, MaxStrLen(ShopifyStore.Description));
                RetrievedFieldValue := JsonHelper.GetJText(ShopifyResponse, 'currencyCode', false);
                if RetrievedFieldValue <> '' then
                    ShopifyStore."Currency Code" := SpfyPaymentGatewayHdlr.TranslateCurrencyCode(RetrievedFieldValue);
            end;

        if ShopifyResponse.AsObject().Get('plan', ShopifyPlan) then begin
            RetrievedFieldValue := JsonHelper.GetJText(ShopifyPlan, 'displayName', false);
            if RetrievedFieldValue <> '' then
                ShopifyStore."Plan Display Name" := CopyStr(RetrievedFieldValue, 1, MaxStrLen(ShopifyStore."Plan Display Name"));
            ShopifyStore."Shopify Plus Subscription" := JsonHelper.GetJBoolean(ShopifyPlan, 'shopifyPlus', false);
        end;

        RetrievedFieldValue := JsonHelper.GetJText(ShopifyResponse, 'id', false);
        if RetrievedFieldValue <> '' then
            ShopifyStoreID := CopyStr(CopyStr(RetrievedFieldValue, RetrievedFieldValue.LastIndexOf('/') + 1, StrLen(RetrievedFieldValue)), 1, MaxStrLen(ShopifyStoreID));
    end;

    procedure SetResponse(var NcTask: Record "NPR Nc Task"; ResponseTxt: Text)
    begin
        SetResponse(NcTask, CurrentDateTime(), 0DT, ResponseTxt);
    end;

    procedure SetResponse(var NcTask: Record "NPR Nc Task"; ProcessingStartedAt: DateTime; ProcessingCompletedAt: DateTime; ResponseTxt: Text)
    var
        OutStr: OutStream;
    begin
        NcTask.Response.CreateOutStream(OutStr, TextEncoding::UTF8);
        OutStr.WriteText(ResponseTxt);
        if ProcessingStartedAt <> 0DT then
            NcTask."Last Processing Started at" := ProcessingStartedAt;
        if ProcessingCompletedAt <> 0DT then
            NcTask."Last Processing Completed at" := ProcessingCompletedAt;
    end;

    procedure SetResponse(var SpfyTask: Record "NPR Spfy Task"; ResponseTxt: Text)
    begin
        SetResponse(SpfyTask, CurrentDateTime(), 0DT, ResponseTxt);
    end;

    procedure SetResponse(var SpfyTask: Record "NPR Spfy Task"; ProcessingStartedAt: DateTime; ProcessingCompletedAt: DateTime; ResponseTxt: Text)
    var
        OutStr: OutStream;
    begin
        SpfyTask.Response.CreateOutStream(OutStr, TextEncoding::UTF8);
        OutStr.WriteText(ResponseTxt);
        if ProcessingStartedAt <> 0DT then
            SpfyTask."Last Processing Started at" := ProcessingStartedAt;
        if ProcessingCompletedAt <> 0DT then
            SpfyTask."Last Processing Completed at" := ProcessingCompletedAt;
    end;

    internal procedure RemoveUntil(Input: Text; UntilChr: Char) Output: Text
    var
        Position: Integer;
    begin
        Position := Input.LastIndexOf(UntilChr);
        if Position <= 0 then
            exit(Input);

        Output := DelStr(Input, 1, Position);
        exit(Output);
    end;

    procedure LowerFirstLetter(TextStringIn: Text): Text
    begin
        if TextStringIn = '' then
            exit;
        exit(LowerCase(CopyStr(TextStringIn, 1, 1)) + CopyStr(TextStringIn, 2));
    end;

    procedure UnsupportedIntegrationTable(NcTask: Record "NPR Nc Task"; CallerFunction: Text)
    var
        UnsupportedErr: Label '%1: unsupported integration table %2 %3';
    begin
        NcTask.CalcFields("Table Name");
        Error(UnsupportedErr, CallerFunction, NcTask."Table No.", NcTask."Table Name");
    end;

    procedure UnsupportedIntegrationTable(SpfyTask: Record "NPR Spfy Task"; CallerFunction: Text)
    var
        UnsupportedTableErr: Label '%1: unsupported integration table %2 %3', Comment = '%1 - calling function name, %2 - table no., %3 - table name';
    begin
        SpfyTask.CalcFields("Table Name");
        Error(UnsupportedTableErr, CallerFunction, SpfyTask."Table No.", SpfyTask."Table Name");
    end;

    procedure LongRunningProcessConfirmQst(): Text
    var
        ConfirmQst: Label 'The process might take significant amount of time to complete. Are you sure you want to continue?';
    begin
        exit(ConfirmQst);
    end;

#if not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    internal procedure GetMaxDocRetryCount(): Integer
    begin
        _ShopifySetup.GetRecordOnce(false);
        exit(_ShopifySetup."Max Doc Process Retry Count");
    end;

#endif
    internal procedure ProductVariantSortingEnabled(): Boolean
    begin
        _ShopifySetup.GetRecordOnce(false);
        exit(_ShopifySetup."Enable Product Variant Sorting");
    end;

    procedure FunctionCallOnNonTempVarErr(ObjectAndProcedureName: Text)
    var
        NotTempErr: Label '%1: function call on a non-temporary variable. This is a programming bug, not a user error. Please contact system vendor.', Comment = '%1 - object and procedure names';
    begin
        Error(NotTempErr, ObjectAndProcedureName);
    end;

    #region Country Code Translation - Shopify expects country codes to be in 'ISO 3166-1 alpha-2' format
    internal procedure TranslateCountryCode(ShopifyCountryCode: Text): Code[10]
    var
        Country: Record "Country/Region";
        Found: Boolean;
    begin
        ShopifyCountryCode := ShopifyCountryCode.Trim().ToUpper();
        if ShopifyCountryCode = '' then
            exit('');

        Country.SetLoadFields(Code, "ISO Code");
        if StrLen(ShopifyCountryCode) <= MaxStrLen(Country."ISO Code") then begin
            Country.SetRange("ISO Code", ShopifyCountryCode);
            Found := Country.FindFirst();
            Country.SetRange("ISO Code");
        end;
        if not Found then begin
            if StrLen(ShopifyCountryCode) <= MaxStrLen(Country.Code) then
                Found := Country.Get(ShopifyCountryCode);
            if not Found then
                Country.Code := CopyStr(ShopifyCountryCode, 1, MaxStrLen(Country.Code));
        end;

        exit(Country.Code);
    end;

    internal procedure CountryISOCode(CountryCode: Code[10]): Code[2]
    var
        Country: Record "Country/Region";
    begin
        if CountryCode = '' then
            exit('');

        Country.SetLoadFields(Code, "ISO Code");
        if not Country.Get(CountryCode) then begin
            Clear(Country);
            Country.Code := CountryCode;
        end;
        if Country."ISO Code" = '' then begin
            if StrLen(CountryCode) <= MaxStrLen(Country."ISO Code") then
                Country."ISO Code" := CopyStr(CountryCode, 1, MaxStrLen(Country."ISO Code"));
            Country.TestField("ISO Code");
        end;

        exit(Country."ISO Code");
    end;
    #endregion

    #region Phone number validation
    /// <summary>
    /// Minimal sanity check that a phone number is in a shape Shopify will accept (E.164-style).
    /// Shopify rejects entire requests when the phone is malformed, so we filter rather than send a
    /// known-bad value.
    /// Rules enforced:
    ///   - must start with '+'
    ///   - after the '+', only digits and the separators ' ', '-', '(', ')' are allowed
    ///   - 7..15 digits in total after the '+'
    /// This is intentionally not a full E.164 validator (which would require country-specific rules
    /// or an external service); it catches the common formatting mistakes that Shopify rejects.
    /// </summary>
    internal procedure IsValidShopifyPhoneNo(PhoneNo: Text): Boolean
    var
        Trimmed: Text;
        Ch: Char;
        DigitCount: Integer;
        i: Integer;
    begin
        Trimmed := PhoneNo.Trim();
        if (Trimmed = '') or (Trimmed[1] <> '+') then
            exit(false);

        for i := 2 to StrLen(Trimmed) do begin
            Ch := Trimmed[i];
            if (Ch >= '0') and (Ch <= '9') then
                DigitCount += 1
            else
                if not (Ch in [' ', '-', '(', ')']) then
                    exit(false);
        end;

        exit((DigitCount >= 7) and (DigitCount <= 15));
    end;

    /// <summary>
    /// During interactive entry of a phone number, asks the user to confirm a value that Shopify would
    /// reject. Active only while the Shopify Integration feature is enabled in the environment and at
    /// least one Shopify store has "Update Cust. Phone No. from BC" enabled, regardless of whether the
    /// edited record is currently synced to any Shopify store. Declining raises a blank Error to roll
    /// back the field change. No-op when the feature is disabled, no store updates customer phone numbers
    /// from BC, the value is unchanged or blank, the session is non-interactive, or the value already
    /// passes IsValidShopifyPhoneNo.
    /// </summary>
    /// <param name="PhoneNo">The newly entered phone number.</param>
    /// <param name="xPhoneNo">The previous phone number (xRec value); used to skip unchanged values.</param>
    internal procedure ConfirmInvalidShopifyPhoneNoOnChange(PhoneNo: Text; xPhoneNo: Text)
    var
        SpfyIntegrationFeature: Codeunit "NPR Spfy Integration Feature";
        ConfirmInvalidPhoneLbl: Label 'The phone number %1 does not meet Shopify’s format requirements (it must start with ‘+’ followed by the country code and digits, optionally separated by spaces, dashes, or parentheses). Shopify will reject this value when the record is synchronized. Are you sure you want to continue?', Comment = '%1 - the entered phone number';
    begin
        if PhoneNo in ['', xPhoneNo] then
            exit;
        if not GuiAllowed() then
            exit;
        if not SpfyIntegrationFeature.IsFeatureEnabled() then
            exit;
        if IsValidShopifyPhoneNo(PhoneNo) then
            exit;
        if not IsUpdateCustPhoneNoFromBCForAnyStore() then
            exit;
        if _ConfirmedInvalidPhoneNos.Contains(PhoneNo) then
            exit;
        if not Confirm(ConfirmInvalidPhoneLbl, false, PhoneNo) then
            Error('');
        _ConfirmedInvalidPhoneNos.Add(PhoneNo);
    end;
    #endregion

    #region Azure AD application
    internal procedure RegisterWebhookHandlingAzureEntraApp()
    var
        AADApplicationMgt: Codeunit "NPR AAD Application Mgt.";
        SpfyWebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover";
        ClientId: Guid;
        PermissionSets: List of [Code[20]];
        ErrorTxt: Text;
        ResultText: Text;
    begin
        //Register the NaviPartner Shopify Entra application of this environment (production and sandboxes have one each) and try to grant permissions
        ClientId := SpfyWebhookWorker.HandlerAppClientId();
        PermissionSets.Add('NPR Spfy Webhook');
        AADApplicationMgt.RegisterAzureADApplication(ClientId, SpfyWebhookWorker.HandlerAppDisplayName(), PermissionSets);
        if not AADApplicationMgt.TryGrantConsentToApp(ClientId, 'common', ErrorTxt) then
            Error(ErrorTxt);
        Commit();
        // The service signs in to a Business Central server with a user and a password, so the app changes nothing for the subscriptions there.
        if SpfyWebhookWorker.IsOnPrem() then
            exit;
        ResultText := MoveWebhookSubscriptionsAfterAppRegistration(SpfyWHServiceMover);
        if ResultText <> '' then
            Message(ResultText);
    end;

    /// <summary>
    /// Moves the webhook subscriptions of this company to the Shopify webhook service right after the app that the service signs in with was registered,
    /// so that nobody has to wait for the job. Returns what to tell the user, or an empty text when this company has no webhook subscriptions.
    /// A store that the Shopify integration is not enabled for is left alone, as the job leaves it, and the user is told so.
    /// </summary>
    internal procedure MoveWebhookSubscriptionsAfterAppRegistration(var SpfyWHServiceMover: Codeunit "NPR Spfy WH Service Mover") ResultText: Text
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        ErrorText: Text;
        StoresLeftAlone: Integer;
        MovedMsg: Label 'The webhook handler app is registered, and the webhook subscriptions that Shopify holds for this company deliver through the Shopify webhook service. You can check them with the action "Webhook Subscriptions" on the Shopify Store card.';
        MovedWhereInUseMsg: Label 'The webhook handler app is registered, and the webhook subscriptions that Shopify holds for this company deliver through the Shopify webhook service where the Shopify integration is enabled for the store. You can check them with the action "Webhook Subscriptions" on the Shopify Store card.';
        NotAllMovedMsg: Label 'The webhook handler app is registered, but not every webhook subscription of this company delivers through the Shopify webhook service yet. Those keep delivering to their current address, and the change is tried again every hour. The following error occurred: %1', Comment = '%1 - Error message';
        StoresLeftAloneMsg: Label 'The webhook subscriptions of %1 store(s) were left as they are, because the Shopify integration is not enabled for those stores. They are moved after it is enabled.', Comment = '%1 - Number of stores';
    begin
        if SpfyWebhookSubscription.IsEmpty() then
            exit('');
        case true of
            not SpfyWHServiceMover.MoveAllStores(ErrorText, StoresLeftAlone):
                ResultText := StrSubstNo(NotAllMovedMsg, ErrorText);
            StoresLeftAlone = 0:
                ResultText := MovedMsg;
            else
                ResultText := MovedWhereInUseMsg;
        end;
        if StoresLeftAlone > 0 then
            ResultText += ' ' + StrSubstNo(StoresLeftAloneMsg, StoresLeftAlone);
    end;

    /// <summary>
    /// Tells the user of a sandbox that uses Shopify webhooks when the app that the Shopify webhook service signs in with is not registered in it, with an action that registers it.
    /// The pages on which someone would look for missing webhooks call this when they open.
    /// </summary>
    internal procedure NotifyWhenWebhookHandlerAppIsMissing()
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
        SpfyWebhookWorker: Codeunit "NPR Spfy Webhook Worker";
        HandlerAppNotification: Notification;
        NotificationId: Guid;
        MissingText: Text;
        NotificationIdTok: Label '{7a1f5d2c-3b0e-4c8a-9e56-0d4f2b6a9c31}', Locked = true;
        RegisterAppLbl: Label 'Register';
    begin
        Evaluate(NotificationId, NotificationIdTok);
        HandlerAppNotification.Id := NotificationId;
        if HandlerAppNotification.Recall() then;
        if SpfyWebhookSubscription.IsEmpty() then
            exit;
        MissingText := SpfyWebhookWorker.HandlerAppMissingText();
        if MissingText = '' then
            exit;
        HandlerAppNotification.Message := MissingText;
        HandlerAppNotification.Scope := NotificationScope::LocalScope;
        HandlerAppNotification.AddAction(RegisterAppLbl, Codeunit::"NPR Spfy Integration Mgt.", 'RegisterWebhookHandlerAppFromNotification');
        HandlerAppNotification.Send();
    end;

    internal procedure RegisterWebhookHandlerAppFromNotification(HandlerAppNotification: Notification)
    begin
        RegisterWebhookHandlingAzureEntraApp();
        if HandlerAppNotification.Recall() then;
    end;
    #endregion

#if not BC18
    #region clear configuration on company/environment copy
#if BC19 or BC20 or BC21
    [EventSubscriber(ObjectType::Report, Report::"Copy Company", 'OnAfterCreatedNewCompanyByCopyCompany', '', false, false)]
#else
    [EventSubscriber(ObjectType::Report, Report::"Copy Company", OnAfterCreatedNewCompanyByCopyCompany, '', false, false)]
#endif
    local procedure SpfyOnAfterCreatedNewCompanyByCopyCompany(NewCompanyName: Text[30])
    begin
        DisableIntegration(NewCompanyName);
        DeleteWebhookSubscriptions(NewCompanyName);
    end;

#if BC19 or BC20 or BC21
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Environment Cleanup", 'OnClearCompanyConfig', '', false, false)]
#else
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Environment Cleanup", OnClearCompanyConfig, '', false, false)]
#endif
    local procedure SpfyOnClearCompanyConfiguration(CompanyName: Text; SourceEnv: Enum "Environment Type"; DestinationEnv: Enum "Environment Type")
    begin
        DisableIntegration(CompanyName);
        DeleteWebhookSubscriptions(CompanyName);
    end;

    local procedure DisableIntegration(NewCompanyName: Text)
    var
        ShopifySetup: Record "NPR Spfy Integration Setup";
        ShopifyStore: Record "NPR Spfy Store";
    begin
        if (NewCompanyName <> '') and (NewCompanyName <> CompanyName()) then begin
            ShopifyStore.ChangeCompany(NewCompanyName);
            ShopifySetup.ChangeCompany(NewCompanyName)
        end;
        if ShopifySetup.Get() and ShopifySetup."Enable Integration" then begin
            ShopifySetup."Enable Integration" := false;
            ShopifySetup.Modify();
        end;
        if ShopifyStore.FindSet(true) then
            repeat
                ShopifyStore.Enabled := false;
                ShopifyStore.Modify();
            until ShopifyStore.Next() = 0;
    end;

    local procedure DeleteWebhookSubscriptions(NewCompanyName: Text)
    var
        SpfyWebhookSubscription: Record "NPR Spfy Webhook Subscription";
    begin
        if (NewCompanyName <> '') and (NewCompanyName <> CompanyName()) then
            SpfyWebhookSubscription.ChangeCompany(NewCompanyName);
        SpfyWebhookSubscription.DeleteAll();
    end;
    #endregion

    #region Suppress per-record confirmations during RapidStart configuration package apply
    internal procedure ApplyingConfigPackage(): Boolean
    begin
        exit(_ApplyingConfigPackage);
    end;

    internal procedure ResetConfigPackageApplyState()
    begin
        _ApplyingConfigPackage := false;
    end;

#if not BC18
    // OnBeforeApplyPackageRecords / OnAfterApplyPackageRecords arrived with the parallel RapidStart apply in BC19, so
    // they do not exist on Config. Package Management in BC18 (BC17 is already excluded module-wide). On BC18 the flag
    // stays false and the confirmation keeps its previous behaviour - acceptable for that out-of-support version.
#if BC19 or BC20 or BC21
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Config. Package Management", 'OnBeforeApplyPackageRecords', '', false, false)]
#else
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Config. Package Management", OnBeforeApplyPackageRecords, '', false, false)]
#endif
    local procedure SetApplyingConfigPackageOnBeforeApplyPackageRecords()
    begin
        _ApplyingConfigPackage := true;
    end;

#if BC19 or BC20 or BC21
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Config. Package Management", 'OnAfterApplyPackageRecords', '', false, false)]
#else
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Config. Package Management", OnAfterApplyPackageRecords, '', false, false)]
#endif
    local procedure ClearApplyingConfigPackageOnAfterApplyPackageRecords()
    begin
        _ApplyingConfigPackage := false;
    end;
#endif
    #endregion

#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    /// <summary>
    /// Recomputes ecommerce Shopify JQ setup after a store is deleted. OnDelete fires while the row is still
    /// readable, so the scan excludes it explicitly by SystemId.
    /// </summary>
    internal procedure SetupJobQueuesOnStoreDeletion(DeletedStore: Record "NPR Spfy Store")
    var
        ShopifyEcommOrderExp: Codeunit "NPR Spfy Ecommerce Order Exp";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        SpfyLegacyReturnPollJQ: Codeunit "NPR Spfy Legacy Return Poll JQ";
        ExcludedSystemIds: List of [Guid];
        EcomEligible: Boolean;
    begin
        ExcludedSystemIds.Add(DeletedStore.SystemId);
        SetRereadSetup();

        EcomEligible :=
            IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Orders", ExcludedSystemIds) or
            IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Returns", ExcludedSystemIds);

        if ShopifyEcommOrderExp.IsFeatureEnabled() then begin
            SpfyOrderImportJQ.SetupJobQueue(EcomEligible);
            SpfyEventDocProcessorJQ.SetupJobQueue(EcomEligible);
            exit;
        end;

        // Legacy path: pass an explicit Sales-Orders eligibility computed with the deleted store excluded, so
        // deleting the last enabled store does not transiently re-create the NP-protected legacy job queue.
        OrderMgt.SetupJobQueues(IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Orders", ExcludedSystemIds));
        SpfyLegacyReturnPollJQ.SetupJobQueues(false, ExcludedSystemIds);
    end;

    internal procedure SetupSpfyJQWithConfirmation(JQCodeunitId: Integer)
    var
        JobQueueEntry: Record "Job Queue Entry";
        ShopifyEcommOrderExp: Codeunit "NPR Spfy Ecommerce Order Exp";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        EnableJobQueue: Boolean;
        FeatureDisabledLbl: Label 'Shopify Ecommerce Order Experience feature is disabled. Enable it before configuring the job queue.';
        IntegrationDisabledLbl: Label 'Enable Shopify integration first, then configure the job queue. Any existing Shopify %1 Job Queue entry has been removed.', Comment = '%1 = friendly name of the job queue (Order Import / Document Processing)';
        NoEligibleStoreLbl: Label 'No enabled Shopify store has Sales Order Integration or Sales Return Order Integration turned on. Enable at least one store before configuring the job queue. Any existing Shopify %1 Job Queue entry has been removed.', Comment = '%1 = friendly name of the job queue (Order Import / Document Processing)';
        JobRunningLbl: Label 'Shopify %1 Job Queue is now running.', Comment = '%1 = friendly name of the job queue (Order Import / Document Processing)';
        JobOnHoldLbl: Label 'Shopify %1 Job Queue was created but is on hold. Start it manually from the Job Queue Entries page.', Comment = '%1 = friendly name of the job queue (Order Import / Document Processing)';
    begin
        if not ShopifyEcommOrderExp.IsFeatureEnabled() then begin
            Message(FeatureDisabledLbl);
            exit;
        end;

        // The store area gate decides, not the caller: with the integration off or no eligible store the job
        // queue entry and its orphaned monitored rows are torn down, the same way the master switch does it.
        SetRereadSetup();
        EnableJobQueue :=
            IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Orders") or
            IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Returns");

        case JQCodeunitId of
            SpfyOrderImportJQ.CurrCodeunitId():
                SpfyOrderImportJQ.SetupJobQueue(EnableJobQueue);
            SpfyEventDocProcessorJQ.CurrCodeunitId():
                SpfyEventDocProcessorJQ.SetupJobQueue(EnableJobQueue);
            else
                Error('Unknown Shopify JQ codeunit id %1. This is a programming bug', JQCodeunitId);
        end;

        // Read back from the entry, never from the gate: the gate says what was asked for, not what runs.
        JobQueueEntry.SetCurrentKey("Object Type to Run", "Object ID to Run");
        JobQueueEntry.SetRange("Object Type to Run", JobQueueEntry."Object Type to Run"::Codeunit);
        JobQueueEntry.SetRange("Object ID to Run", JQCodeunitId);
        JobQueueEntry.SetFilter(Status, '%1|%2', JobQueueEntry.Status::Ready, JobQueueEntry.Status::"In Process");
        if not JobQueueEntry.IsEmpty() then begin
            Message(JobRunningLbl, GetJQFriendlyName(JQCodeunitId));
            exit;
        end;

        if not IsEnabledIntegration() then begin
            Message(IntegrationDisabledLbl, GetJQFriendlyName(JQCodeunitId));
            exit;
        end;
        if not EnableJobQueue then begin
            Message(NoEligibleStoreLbl, GetJQFriendlyName(JQCodeunitId));
            exit;
        end;
        Message(JobOnHoldLbl, GetJQFriendlyName(JQCodeunitId));
    end;

    local procedure IsEnabledIntegration(): Boolean
    begin
        if _ShopifySetup.IsEmpty() then
            exit(false);
        _ShopifySetup.GetRecordOnce(false);
        exit(_ShopifySetup."Enable Integration");
    end;

    local procedure GetJQFriendlyName(JQCodeunitId: Integer): Text
    var
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
        OrderImportLbl: Label 'Order Import';
        DocumentProcessingLbl: Label 'Document Processing';
    begin
        case JQCodeunitId of
            SpfyOrderImportJQ.CurrCodeunitId():
                exit(OrderImportLbl);
            SpfyEventDocProcessorJQ.CurrCodeunitId():
                exit(DocumentProcessingLbl);
            else
                Error('Unknown Shopify JQ codeunit id %1. This is a programming bug', JQCodeunitId);
        end;
    end;
#endif
#endif
}
#endif