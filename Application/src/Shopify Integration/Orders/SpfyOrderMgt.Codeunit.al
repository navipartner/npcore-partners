#if not BC17
codeunit 6184814 "NPR Spfy Order Mgt."
{
    Access = Internal;
    Permissions = tabledata "NPR Spfy Store" = rm, tabledata "NPR Spfy Data Sync. Pointer" = rim;
    TableNo = "Job Queue Entry";

    trigger OnRun()
    var
        ShopifyStore: Record "NPR Spfy Store";
        OrderStatus: Option Open,Closed,Cancelled;
        StartedAt: DateTime;
    begin
        SpfyIntegrationMgt.CheckIsEnabled("NPR Spfy Integration Area"::"Sales Orders", '');

        ShopifyStore.SetRange(Enabled, true);
        ShopifyStore.SetAutoCalcFields("Last Orders Imported At (FF)");
        if ShopifyStore.FindSet() then
            repeat
                if SpfyIntegrationMgt.IsEnabled("NPR Spfy Integration Area"::"Sales Orders", ShopifyStore) then begin
                    StartedAt := RoundDateTime(CurrentDateTime(), 1000, '<');

                    DownloadOrders(ShopifyStore, OrderStatus::Open);
                    if ShopifyStore."Delete on Cancellation" then
                        DownloadOrders(ShopifyStore, OrderStatus::Cancelled);
                    if ShopifyStore."Post on Completion" then
                        DownloadOrders(ShopifyStore, OrderStatus::Closed);

                    ShopifyStore.SetLastOrdersImportedAt(StartedAt);
                    Commit();
                end;
            until ShopifyStore.Next() = 0;
    end;

    var
        GLSetup: Record "General Ledger Setup";
        SpfyIntegrationEvents: Codeunit "NPR Spfy Integration Events";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        JsonHelper: Codeunit "NPR Json Helper";
        GLSetupRetrived: Boolean;

    local procedure DownloadOrders(ShopifyStore: Record "NPR Spfy Store"; OrderStatus: Option Open,Closed,Cancelled)
    var
        ImportType: Record "NPR Nc Import Type";
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
        Orders: JsonArray;
        Link: Text;
        NextLink: Text;
        OrderStatusesTxt: Label 'open,closed,cancelled', Locked = true, Comment = 'Do not translate!';
        Limit: Integer;
    begin
        Limit := 5;
        case OrderStatus of
            OrderStatus::Open:
                InitImportTypeCreate(ImportType);
            OrderStatus::Closed:
                InitImportTypePost(ImportType);
            OrderStatus::Cancelled:
                InitImportTypeDelete(ImportType);
        end;

        repeat
            if SpfyCommunicationHandler.TryDownloadOrders(ShopifyStore.Code, Link, GetFromDT(ShopifyStore) - 600 * 1000, Limit, SelectStr(OrderStatus + 1, OrderStatusesTxt), Orders, NextLink) then begin
                SaveOrders(ShopifyStore, Orders, OrderStatus, ImportType);
                Link := NextLink;
            end else
                Link := '';
        until Link = '';
    end;

    local procedure GetFromDT(ShopifyStore: Record "NPR Spfy Store"): DateTime
    begin
        if ShopifyStore."Last Orders Imported At (FF)" <> 0DT then
            exit(ShopifyStore."Last Orders Imported At (FF)");
        exit(GetDefaultFromDT(ShopifyStore));
    end;

    local procedure GetDefaultFromDT(ShopifyStore: Record "NPR Spfy Store"): DateTime
    begin
        if ShopifyStore."Get Orders Starting From" <> 0DT then
            exit(ShopifyStore."Get Orders Starting From");
        exit(CreateDateTime(DMY2Date(1, 1, 2022), 0T));
    end;

    local procedure SaveOrders(ShopifyStore: Record "NPR Spfy Store"; Orders: JsonArray; OrderStatus: Option Open,Closed,Cancelled; ImportType: Record "NPR Nc Import Type")
    var
        Order: JsonToken;
        DocName: Text[100];
        DocDT: DateTime;
    begin
        foreach Order in Orders do begin
            DocName := CopyStr(StrSubstNo('order%1.json', JsonHelper.GetJText(Order, 'order_number', true)), 1, MaxStrLen(DocName));
            case OrderStatus of
                OrderStatus::Open:
                    DocDT := JsonHelper.GetJDT(Order, 'created_at', false);
                OrderStatus::Closed:
                    DocDT := JsonHelper.GetJDT(Order, 'closed_at', false);
                OrderStatus::Cancelled:
                    DocDT := JsonHelper.GetJDT(Order, 'cancelled_at', false);
            end;

            SaveOrder(ShopifyStore, Order, OrderStatus, ImportType, DocName, DocDT);
        end;
    end;

    local procedure SaveOrder(ShopifyStore: Record "NPR Spfy Store"; Order: JsonToken; OrderStatus: Option Open,Closed,Cancelled; ImportType: Record "NPR Nc Import Type"; DocName: Text[100]; DocDT: DateTime)
    var
        ImportEntry: Record "NPR Nc Import Entry";
        OutStr: OutStream;
        Tags: List of [Text];
        SkipImport: Boolean;
    begin
#if not (BC18 or BC19 or BC20)
        if not EligibleSourceName(JsonHelper.GetJText(Order, 'source_name', true)) then
            exit;
#endif
        if not HasReadyState(ShopifyStore, Order, OrderStatus) then
            exit;
        if DocExists(ImportType, ShopifyStore.Code, DocName) then
            exit;

        GetOrderTags(Order, Tags);
        SpfyIntegrationEvents.OnCheckIfShouldSkipOrderDownload(ShopifyStore.Code, Order, MapOrderStatus(OrderStatus), Tags, SkipImport);
        if SkipImport then begin
            LogSkippedOrderDownload(ShopifyStore.Code, Order, MapOrderStatus(OrderStatus), Tags);
            exit;
        end;

        ImportEntry.Init();
        ImportEntry."Entry No." := 0;
        ImportEntry."Store Code" := ShopifyStore.Code;
        ImportEntry."Import Type" := ImportType.Code;
        ImportEntry."Document Name" := DocName;
        ImportEntry.Date := DocDT;
        ImportEntry."Document Source".CreateOutStream(OutStr, TextEncoding::UTF8);
        Order.WriteTo(OutStr);
        ImportEntry.Insert(true);
        Commit();
    end;

#if not (BC18 or BC19 or BC20)
    internal procedure EligibleSourceName(SourceName: text): Boolean
    var
        SpfySendBCTransaction: Codeunit "NPR Spfy Send BC Transaction";
    begin
        exit(SourceName <> SpfySendBCTransaction.NpRetailPOS_SourceName());
    end;
#endif

    internal procedure LogSkippedOrderDownload(ShopifyStoreCode: Code[20]; Order: JsonToken; OrderStatus: Enum "NPR SpfyAPIDocumentStatus"; Tags: List of [Text])
    var
        CustomDimensions: Dictionary of [Text, Text];
        UpdatedAt: Text;
        SkippedMsgLbl: Label 'Shopify order download skipped by subscriber', Locked = true;
    begin
        UpdatedAt := JsonHelper.GetJText(Order, 'updatedAt', false);
        if UpdatedAt = '' then
            UpdatedAt := JsonHelper.GetJText(Order, 'updated_at', false);

        CustomDimensions.Add('NPR_StoreCode', ShopifyStoreCode);
        CustomDimensions.Add('NPR_OrderId', JsonHelper.GetJText(Order, 'id', false));
        CustomDimensions.Add('NPR_OrderStatus', Format(OrderStatus));
        CustomDimensions.Add('NPR_UpdatedAt', UpdatedAt);
        CustomDimensions.Add('NPR_Tags', JoinTags(Tags));

        Session.LogMessage(
            'NPR_ShopifyOrderDownloadSkipped', SkippedMsgLbl, Verbosity::Warning,
            DataClassification::SystemMetadata, TelemetryScope::All, CustomDimensions);
    end;

    local procedure JoinTags(Tags: List of [Text]) Result: Text
    var
        Tag: Text;
    begin
        foreach Tag in Tags do begin
            if Result <> '' then
                Result += ',';
            Result += Tag;
        end;
    end;

    internal procedure GetOrderTags(Order: JsonToken; var Tags: List of [Text])
    var
        TagsToken: JsonToken;
        TagToken: JsonToken;
        RawTags: List of [Text];
        RawTag: Text;
    begin
        Clear(Tags);
        if not Order.IsObject() then
            exit;
        if not Order.AsObject().Get('tags', TagsToken) then
            exit;

        if TagsToken.IsArray() then begin
            foreach TagToken in TagsToken.AsArray() do
                if TagToken.IsValue() then
                    AddTag(Tags, TagToken.AsValue().AsText());
            exit;
        end;

        if not TagsToken.IsValue() then
            exit;
        RawTags := TagsToken.AsValue().AsText().Split(',');
        foreach RawTag in RawTags do
            AddTag(Tags, RawTag);
    end;

    local procedure AddTag(var Tags: List of [Text]; Tag: Text)
    begin
        Tag := Tag.Trim();
        if Tag = '' then
            exit;
        if Tags.Contains(Tag) then
            exit;
        Tags.Add(Tag);
    end;

    local procedure MapOrderStatus(OrderStatus: Option Open,Closed,Cancelled): Enum "NPR SpfyAPIDocumentStatus"
    begin
        case OrderStatus of
            OrderStatus::Open:
                exit("NPR SpfyAPIDocumentStatus"::Open);
            OrderStatus::Closed:
                exit("NPR SpfyAPIDocumentStatus"::Closed);
            OrderStatus::Cancelled:
                exit("NPR SpfyAPIDocumentStatus"::Cancelled);
        end;
        exit("NPR SpfyAPIDocumentStatus"::" ");
    end;

    local procedure HasReadyState(ShopifyStore: Record "NPR Spfy Store"; Order: JsonToken; OrderStatus: Option Open,Closed,Cancelled): Boolean
    begin
        case OrderStatus of
            OrderStatus::Open:
                exit(SpfyIntegrationMgt.IsAllowedFinancialStatus(JsonHelper.GetJText(Order, 'financial_status', false), ShopifyStore.Code));
            OrderStatus::Closed:
                exit(
                    (JsonHelper.GetJDate(Order, 'closed_at', false) >= DT2Date(GetDefaultFromDT(ShopifyStore))) and
                    (JsonHelper.GetJDate(Order, 'cancelled_at', false) = 0D));
            OrderStatus::Cancelled:
                exit(true);
        end;
        exit(false);
    end;

    local procedure InitImportTypeCreate(var ImportType: Record "NPR Nc Import Type")
    var
        ImportTypeDescTxt: Label 'Create Shopify Order', MaxLength = 50;
    begin
        InitImportType(
            ImportType, StrSubstNo('%1_CREATE_ORDER', ShopifyImportListTaskPrefix()), ImportTypeDescTxt,
            "NPR Nc IL Process Handler"::"Spfy Order Create", "NPR Nc IL Lookup Handler"::"Spfy Order Lookup");
    end;

    local procedure InitImportTypeDelete(var ImportType: Record "NPR Nc Import Type")
    var
        ImportTypeDescTxt: Label 'Delete Shopify Order', MaxLength = 50;
    begin
        InitImportType(
            ImportType, StrSubstNo('%1_DELETE_ORDER', ShopifyImportListTaskPrefix()), ImportTypeDescTxt,
            "NPR Nc IL Process Handler"::"Spfy Order Delete", "NPR Nc IL Lookup Handler"::"Spfy Order Lookup");
    end;

    local procedure InitImportTypePost(var ImportType: Record "NPR Nc Import Type")
    var
        ImportTypeDescTxt: Label 'Post Shopify Order', MaxLength = 50;
    begin
        InitImportType(
            ImportType, StrSubstNo('%1_POST_ORDER', ShopifyImportListTaskPrefix()), ImportTypeDescTxt,
            "NPR Nc IL Process Handler"::"Spfy Order Post", "NPR Nc IL Lookup Handler"::"Spfy Order Lookup");
    end;

    local procedure InitImportType(var ImportType: Record "NPR Nc Import Type"; ImportTypeCode: Text; ImportTypeDescription: Text; ProcessHandler: Enum "NPR Nc IL Process Handler"; LookupHandler: Enum "NPR Nc IL Lookup Handler")
    begin
        Clear(ImportType);
        ImportType.SetRange("Import List Process Handler", ProcessHandler);
        if ImportType.FindFirst() then
            exit;

        if ImportType.Get(ImportTypeCode) then
            ImportType.TestField("Import List Process Handler", ProcessHandler);

        ImportType.Init();
        ImportType.Code := CopyStr(ImportTypeCode, 1, MaxStrLen(ImportType.Code));
        ImportType.Description := CopyStr(ImportTypeDescription, 1, MaxStrLen(ImportType.Description));
        ImportType."Import List Process Handler" := ProcessHandler;
        ImportType."Import List Lookup Handler" := LookupHandler;
        ImportType.Insert(true);
        Commit();
    end;

    procedure SetupJobQueues()
    var
        SpfyLegacyReturnPollJQ: Codeunit "NPR Spfy Legacy Return Poll JQ";
    begin
        SpfyIntegrationMgt.SetRereadSetup();
        SetupJobQueues(SpfyIntegrationMgt.IsEnabledForAnyStore("NPR Spfy Integration Area"::"Sales Orders"));
        SpfyLegacyReturnPollJQ.SetupJobQueues();
    end;

    internal procedure SetupJobQueues(Enable: Boolean)
    var
        JobQueueEntry: Record "Job Queue Entry";
        JobQueueMgt: Codeunit "NPR Job Queue Management";
        JQParamStrMgt: Codeunit "NPR Job Queue Param. Str. Mgt.";
        NcImportListProcessing: Codeunit "NPR Nc Import List Processing";
        GetOrdersFromShopifyLbl: Label 'Get Sales Orders from Shopify';
        ParamNameAndValueLbl: Label '%1=%2', Locked = true;
    begin
        if Enable then begin
            //Sales order update job
            JobQueueMgt.SetProtected(true);
            if JobQueueMgt.InitRecurringJobQueueEntry(
                JobQueueEntry."Object Type to Run"::Codeunit, CurrCodeunitId(),
                '', GetOrdersFromShopifyLbl,
                JobQueueMgt.NowWithDelayInSeconds(300), 5,
                '', JobQueueEntry)
            then
                JobQueueMgt.StartJobQueueEntry(JobQueueEntry);

            //Import list processing job
            Clear(JQParamStrMgt);
            JQParamStrMgt.AddToParamDict(StrSubstNo(ParamNameAndValueLbl, NcImportListProcessing.ParamImportType(), ShopifyImportListTaskPrefix() + '*'));
            JQParamStrMgt.AddToParamDict(NcImportListProcessing.ParamProcessImport());

            JobQueueMgt.ScheduleNcImportListProcessing(JobQueueEntry, ShopifyImportListTaskPrefix() + '*', '', 5);
        end else
            JobQueueMgt.CancelNpManagedJobs(JobQueueEntry."Object Type to Run"::Codeunit, CurrCodeunitId());
    end;

    local procedure ShopifyImportListTaskPrefix(): Text
    begin
        exit(CopyStr(SpfyIntegrationMgt.DataProcessingHandlerID(true), 1, 10));
    end;

#if BC18 or BC19 or BC20 or BC21
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Job Queue Management", 'OnRefreshNPRJobQueueList', '', false, false)]
#else
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Job Queue Management", OnRefreshNPRJobQueueList, '', false, false)]
#endif
    local procedure RefreshJobQueueEntry()
    var
        ShopifySetup: Record "NPR Spfy Integration Setup";
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
        ShopifyEcommOrderExp: Codeunit "NPR Spfy Ecommerce Order Exp";
        SpfyOrderImportJQ: Codeunit "NPR Spfy Order Import JQ";
        SpfyEventDocProcessorJQ: Codeunit "NPR Spfy Event Doc ProcessorJQ";
#endif
    begin
        If ShopifySetup.IsEmpty() then
            exit;
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
        //With the ecom feature on, this refresh only removes jobs that should not exist: the ecom jobs when no store imports orders or returns, and the leftover legacy import job. It never re-creates the ecom jobs, so admin edits on them are kept.
        if ShopifyEcommOrderExp.IsFeatureEnabled() then begin
            SpfyOrderImportJQ.CancelJobQueueIfNotEligible();
            SpfyEventDocProcessorJQ.CancelJobQueueIfNotEligible();
            RemoveLegacyOrderImportJobs();
            exit;
        end;
        //With the ecom feature off, remove ecom jobs left behind before setting up the legacy jobs.
        SpfyOrderImportJQ.SetupJobQueue(false);
        SpfyEventDocProcessorJQ.SetupJobQueue(false);
#endif
        SetupJobQueues();
    end;

#if not (BC18 or BC19 or BC20 or BC21 or BC22)
    local procedure RemoveLegacyOrderImportJobs()
    var
        JobQueueEntry: Record "Job Queue Entry";
        MonitoredJQEntry: Record "NPR Monitored Job Queue Entry";
        JobQueueMgt: Codeunit "NPR Job Queue Management";
    begin
        JobQueueMgt.CancelNpManagedJobs(JobQueueEntry."Object Type to Run"::Codeunit, CurrCodeunitID());

        MonitoredJQEntry.SetCurrentKey("Object ID to Run", "Object Type to Run");
        MonitoredJQEntry.SetRange("Object ID to Run", CurrCodeunitID());
        MonitoredJQEntry.SetRange("Object Type to Run", MonitoredJQEntry."Object Type to Run"::Codeunit);
        if not MonitoredJQEntry.FindSet(true) then
            exit;
        repeat
            if not JobQueueEntry.Get(MonitoredJQEntry."Job Queue Entry ID") then
                MonitoredJQEntry.Delete(true);
        until MonitoredJQEntry.Next() = 0;
    end;
#endif

    local procedure DocExists(ImportType: Record "NPR Nc Import Type"; ShopifyStoreCode: Code[20]; DocName: Text[100]): Boolean
    var
        ImportEntry: Record "NPR Nc Import Entry";
    begin
        if DocName = '' then
            exit(false);

        ImportEntry.SetRange("Import Type", ImportType.Code);
        ImportEntry.SetRange("Store Code", ShopifyStoreCode);
        ImportEntry.SetRange("Document Name", DocName);
        exit(ImportEntry.FindFirst());
    end;

    procedure LoadOrder(var ImportEntry: Record "NPR Nc Import Entry"; var Order: JsonToken)
    var
        InStr: InStream;
        InvalidDocSourceErr: Label 'Invalid Document Source';
    begin
        if not ImportEntry."Document Source".HasValue() then
            Error(InvalidDocSourceErr);
        ImportEntry.CalcFields("Document Source");

        ImportEntry."Document Source".CreateInStream(InStr, TextEncoding::UTF8);
        if not Order.ReadFrom(InStr) then
            Error(InvalidDocSourceErr);
    end;

    procedure IsAnonymizedCustomerOrder(var ImportEntry: Record "NPR Nc Import Entry"; Order: JsonToken; AnonymizedCustomerMsg: Text): Boolean
    begin
        if not IsAnonymizedCustomerOrder(JsonHelper.GetJText(Order, 'customer.first_name', false), JsonHelper.GetJText(Order, 'customer.last_name', false)) then
            exit(false);

        SetImportEntryErrorMsg(ImportEntry, AnonymizedCustomerMsg);
        exit(true);
    end;

    internal procedure IsAnonymizedCustomerOrder(FirstName: text; LastName: text): Boolean
    begin
        if FirstName <> 'Anonymous' then
            exit(false);
        if LastName <> 'Customer' then
            exit(false);
        exit(true);
    end;

    /// <summary>
    /// True when Shopify has canceled the order since it was downloaded. The import entry then says why nothing was created.
    /// </summary>
    internal procedure IsCancelledOrder(var ImportEntry: Record "NPR Nc Import Entry"; Order: JsonToken): Boolean
    var
        SpfyOrderCancelCheck: Codeunit "NPR Spfy Order Cancel Check";
    begin
        if not SpfyOrderCancelCheck.IsCancelled(ImportEntry."Store Code", GetOrderID(Order)) then
            exit(false);

        SetImportEntryErrorMsg(ImportEntry, SpfyOrderCancelCheck.NoDocumentCreatedMsg());
        exit(true);
    end;

    procedure SetImportEntryErrorMsg(var ImportEntry: Record "NPR Nc Import Entry"; ErrorMsg: Text)
    var
        OutStr: OutStream;
    begin
        ImportEntry.Get(ImportEntry."Entry No.");
        ImportEntry."Error Message" := CopyStr(ErrorMsg, 1, MaxStrLen(ImportEntry."Error Message"));
        ImportEntry."Last Error Message".CreateOutStream(OutStr, TextEncoding::UTF8);
        OutStr.WriteText(ErrorMsg);
        ImportEntry.Modify(true);
    end;

    procedure OrderExists(ShopifyStoreCode: Code[20]; Order: JsonToken): Boolean
    var
        SalesHeader: Record "Sales Header";
        TempSalesInvHeader: Record "Sales Invoice Header" temporary;
    begin
        if FindSalesOrder(ShopifyStoreCode, Order, SalesHeader) then
            exit(true);

        exit(FindSalesInvoices(ShopifyStoreCode, Order, TempSalesInvHeader));
    end;

    procedure SkipOrderImport(ShopifyStoreCode: Code[20]; Order: JsonToken) SkipImport: Boolean
    begin
        SpfyIntegrationEvents.OnCheckIfShouldSkipOrderImport(ShopifyStoreCode, Order, SkipImport);
    end;

    procedure FindSalesOrder(ShopifyStoreCode: Code[20]; Order: JsonToken; var SalesHeader: Record "Sales Header"): Boolean
    var
        NpEcDocument: Record "NPR NpEc Document";
        NpEcStore: Record "NPR NpEc Store";
        OrderNo: Text[50];
    begin
        SelectLatestVersion();
        if FindSalesOrder(ShopifyStoreCode, GetOrderID(Order), SalesHeader) then
            exit(true);

        FindNpEcStore(ShopifyStoreCode, JsonHelper.GetJText(Order, 'source_name', true), NpEcStore);
        OrderNo := GetOrderNo(Order);
        if OrderNo = '' then
            exit(false);

        NpEcDocument.SetRange("Store Code", NpEcStore.Code);
        NpEcDocument.SetRange("Reference No.", OrderNo);
        NpEcDocument.SetRange("Document Type", NpEcDocument."Document Type"::"Sales Order");
#if not (BC18 or BC19 or BC20 or BC21)
        NpEcDocument.ReadIsolation := IsolationLevel::ReadUncommitted;
#endif
        if not NpEcDocument.FindFirst() then
            exit(false);

        exit(SalesHeader.Get(SalesHeader."Document Type"::Order, NpEcDocument."Document No."));
    end;

    procedure FindSalesOrder(ShopifyStoreCode: Code[20]; ShopifyOrderID: Text[30]; var SalesHeader: Record "Sales Header"): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        RecRef: RecordRef;
    begin
        Clear(SalesHeader);
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Header", "NPR Spfy ID Type"::"Entry ID", ShopifyOrderID, ShopifyAssignedID);
        if ShopifyAssignedID.FindFirst() then
            if RecRef.Get(ShopifyAssignedID."BC Record ID") then begin
                RecRef.SetTable(SalesHeader);
                exit(true);
            end;
    end;

    internal procedure SalesOrderExists(ShopifyStoreCode: Code[20]; ShopifyOrderID: Text[30]): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        RecRef: RecordRef;
    begin
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Header", "NPR Spfy ID Type"::"Entry ID", ShopifyOrderID, ShopifyAssignedID);
        if not ShopifyAssignedID.FindFirst() then
            exit(false);
        exit(RecRef.Get(ShopifyAssignedID."BC Record ID"));
    end;

    internal procedure PostedDocumentExists(ShopifyStoreCode: Code[20]; ShopifyOrderID: Text[30]; Invoice: Boolean): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        RecRef: RecordRef;
        TableID: Integer;
    begin
        if Invoice then
            TableID := Database::"Sales Invoice Header"
        else
            TableID := Database::"Sales Cr.Memo Header";

        SpfyAssignedIDMgt.FilterWhereUsedInTable(TableID, "NPR Spfy ID Type"::"Entry ID", ShopifyOrderID, ShopifyAssignedID);
        if not ShopifyAssignedID.FindFirst() then
            exit(false);
        exit(RecRef.Get(ShopifyAssignedID."BC Record ID"));
    end;


    procedure FindSalesInvoices(ShopifyStoreCode: Code[20]; Order: JsonToken; var TempSalesInvHeader: Record "Sales Invoice Header"): Boolean
    var
        NpEcDocument: Record "NPR NpEc Document";
        NpEcStore: Record "NPR NpEc Store";
        SalesInvHeader: Record "Sales Invoice Header";
        OrderNo: Text[50];
    begin
        if FindSalesInvoices(ShopifyStoreCode, GetOrderID(Order), TempSalesInvHeader) then
            exit(true);

        FindNpEcStore(ShopifyStoreCode, JsonHelper.GetJText(Order, 'source_name', true), NpEcStore);
        OrderNo := GetOrderNo(Order);
        if OrderNo = '' then
            exit(false);

        NpEcDocument.SetRange("Store Code", NpEcStore.Code);
        NpEcDocument.SetRange("Reference No.", OrderNo);
        NpEcDocument.SetRange("Document Type", NpEcDocument."Document Type"::"Posted Sales Invoice");
#if not (BC18 or BC19 or BC20 or BC21)
        NpEcDocument.ReadIsolation := IsolationLevel::ReadUncommitted;
#endif
        if NpEcDocument.IsEmpty() then
            exit(false);

        NpEcDocument.FindSet();
        repeat
            if SalesInvHeader.Get(NpEcDocument."Document No.") and not TempSalesInvHeader.Get(SalesInvHeader."No.") then begin
                TempSalesInvHeader := SalesInvHeader;
                if TempSalesInvHeader.Insert() then;
            end;
        until NpEcDocument.Next() = 0;
        exit(TempSalesInvHeader.FindFirst());
    end;

    procedure FindSalesInvoices(ShopifyStoreCode: Code[20]; ShopifyOrderID: Text[30]; var TempSalesInvHeader: Record "Sales Invoice Header"): Boolean
    var
        SalesInvHeader: Record "Sales Invoice Header";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        RecRef: RecordRef;
    begin
        if not TempSalesInvHeader.IsTemporary() then
            FunctionCallOnNonTempVarErr('FindSalesInvoices()');

        Clear(TempSalesInvHeader);
        TempSalesInvHeader.DeleteAll();

        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Invoice Header", "NPR Spfy ID Type"::"Entry ID", ShopifyOrderID, ShopifyAssignedID);
        if ShopifyAssignedID.FindSet() then
            repeat
                if RecRef.Get(ShopifyAssignedID."BC Record ID") then begin
                    RecRef.SetTable(SalesInvHeader);
                    TempSalesInvHeader := SalesInvHeader;
                    if TempSalesInvHeader.Insert() then;
                end;
            until ShopifyAssignedID.Next() = 0;
        if not TempSalesInvHeader.IsEmpty() then
            exit(true);
    end;

    procedure FindShipmentMapping(ShippingLine: JsonToken; var ShipmentMapping: Record "NPR Magento Shipment Mapping"; var DeliveryLocationId: Code[50]): Boolean
    var
        ShipmentMapping2: Record "NPR Magento Shipment Mapping";
        TempShipmentMapping: Record "NPR Magento Shipment Mapping" temporary;
        ShippingLineCodeJToken: JsonToken;
        ShippingLineCode: Text;
        ShippingMethodId: Text[50];
        Found: Boolean;
    begin
        clear(ShipmentMapping);
        ShippingLineCode := DelChr(JsonHelper.GetJText(ShippingLine, 'code', false), '=', '\');
        if ShippingLineCode = '' then
            exit;
        if ShippingLineCodeJToken.ReadFrom(ShippingLineCode) and ShippingLineCodeJToken.IsObject() then begin
#pragma warning disable AA0139
            ShippingMethodId := JsonHelper.GetJText(ShippingLineCodeJToken, 'shipping_rate_id', MaxStrLen(ShipmentMapping."External Shipment Method Code"), false);
            DeliveryLocationId := JsonHelper.GetJText(ShippingLineCodeJToken, 'drop_point.drop_point_id', MaxStrLen(DeliveryLocationId), false);
#pragma warning restore AA0139
        end else
            ShippingMethodId := CopyStr(ShippingLineCode, 1, MaxStrLen(ShipmentMapping."External Shipment Method Code"));
        if ShippingMethodId = '' then
            exit;

        ShipmentMapping."External Shipment Method Code" := ShippingMethodId;
        Found := ShipmentMapping.Find();
        if not Found and (ShippingMethodId <> '') then begin
            ShipmentMapping2.SetFilter("External Shipment Method Code", '<>%1', '');
            if ShipmentMapping2.FindSet() then begin
                TempShipmentMapping."External Shipment Method Code" := ShippingMethodId;
                TempShipmentMapping.Insert();
                repeat
                    TempShipmentMapping.SetFilter("External Shipment Method Code", ShipmentMapping2."External Shipment Method Code");
                    Found := TempShipmentMapping.Find();
                    if Found then
                        ShipmentMapping := ShipmentMapping2;
                until (ShipmentMapping2.Next() = 0) or Found;
            end;
        end;
        if DeliveryLocationId = '' then
            DeliveryLocationId := GetDeliveryLocationID(ShipmentMapping."External Shipment Method Code", ShippingMethodId);
        exit(Found);
    end;

    internal procedure FindNpEcStore(ShopifyStoreCode: Code[20]; StoreSourceName: Text; var NpEcStoreOut: Record "NPR NpEc Store")
    var
        NpEcStore: Record "NPR NpEc Store";
        DefaultECStoreCode: Code[20];
    begin
        NpEcStore.SetCurrentKey("Shopify Store Code", "Shopify Source Name");
        NpEcStore.SetRange("Shopify Store Code", ShopifyStoreCode);
        NpEcStore.SetRange("Shopify Source Name", CopyStr(StoreSourceName, 1, MaxStrLen(NpEcStore."Shopify Source Name")));
        if not NpEcStore.FindFirst() then begin
            DefaultECStoreCode := SpfyIntegrationMgt.DefaultECStoreCode(ShopifyStoreCode);
            if not ((DefaultECStoreCode <> '') and NpEcStore.Get(DefaultECStoreCode)) then
                NpEcStore.FindFirst();  //raise error
        end;
        NpEcStoreOut := NpEcStore;
    end;

    local procedure GetOrderNo(Order: JsonToken) OrderNo: Text[50]
    var
        FullOrderNo: Text;
        OrderNoLbl: Label 'order number';
    begin
        FullOrderNo := JsonHelper.GetJText(Order, 'order_number', true);
        ValidateMaxLength(FullOrderNo, MaxStrLen(OrderNo), OrderNoLbl);
        OrderNo := CopyStr(FullOrderNo, 1, MaxStrLen(OrderNo));
    end;

    local procedure GetOrderName(Order: JsonToken; MaxLen: Integer) OrderName: Text[50]
    var
        SpfyNoStorePrefixFeature: Codeunit "NPR Spfy No Store Code Prefix";
        FullOrderName: Text;
        OrderNameLbl: Label 'order name';
    begin
        if not SpfyNoStorePrefixFeature.IsFeatureEnabled() then
            exit('');
        FullOrderName := JsonHelper.GetJText(Order, 'name', true);
        ValidateMaxLength(FullOrderName, MaxLen, OrderNameLbl);
        OrderName := CopyStr(FullOrderName, 1, MaxStrLen(OrderName));
    end;

    internal procedure ValidateMaxLength(Value: Text; MaxLength: Integer; FieldCaption: Text)
    var
        TooLongValueErr: Label '%1 value "%2" exceeds maximum length of %3 characters.', Locked = true;
    begin
        if StrLen(Value) > MaxLength then
            Error(TooLongValueErr, FieldCaption, Value, MaxLength);
    end;

    local procedure GetOrderID(Order: JsonToken) OrderId: Text[30]
    var
        FullOrderId: Text;
        OrderIdLbl: Label 'order id';
    begin
        FullOrderId := Format(JsonHelper.GetJBigInteger(Order, 'id', true), 0, 9);
        ValidateMaxLength(FullOrderId, MaxStrLen(OrderId), OrderIdLbl);
        OrderId := CopyStr(FullOrderId, 1, MaxStrLen(OrderId));
    end;

    procedure InsertSalesHeader(ShopifyStoreCode: Code[20]; Order: JsonToken; var SalesHeader: Record "Sales Header")
    begin
        SalesHeader.Init();
        SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
        SalesHeader."No." := '';
        SalesHeader.Insert(true);

        UpdateSalesHeader(ShopifyStoreCode, Order, SalesHeader);
    end;

    procedure UpdateSalesHeader(ShopifyStoreCode: Code[20]; Order: JsonToken; var SalesHeader: Record "Sales Header")
    var
        NpEcDocument: Record "NPR NpEc Document";
        NpEcStore: Record "NPR NpEc Store";
        LocationMapping: Record "NPR Spfy Location Mapping";
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
#if not BC18 and not BC19 and not BC20 and not BC21 and not BC22
        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
#endif
        ClosedAt: Date;
        OrderNo: Text[50];
        IsShpmtMappingLocation: Boolean;
        IsShpmtMappingShipAgent: Boolean;
    begin
        FindNpEcStore(ShopifyStoreCode, JsonHelper.GetJText(Order, 'source_name', true), NpEcStore);
        NpEcStore.TestField("Salesperson/Purchaser Code");

        OrderNo := GetOrderNo(Order);

        NpEcDocument.SetCurrentKey("Document Type", "Document No.");
        NpEcDocument.SetRange("Document Type", NpEcDocument."Document Type"::"Sales Order");
        NpEcDocument.SetRange("Document No.", SalesHeader."No.");
        if not NpEcDocument.FindFirst() then begin
            NpEcDocument.Init();
            NpEcDocument."Document Type" := NpEcDocument."Document Type"::"Sales Order";
            NpEcDocument."Document No." := SalesHeader."No.";
            NpEcDocument."Entry No." := 0;
            NpEcDocument.Insert(true);
        end;
        if (NpEcDocument."Store Code" <> NpEcStore.Code) or (NpEcDocument."Reference No." <> OrderNo) then begin
            NpEcDocument."Store Code" := NpEcStore.Code;
            NpEcDocument."Reference No." := OrderNo;
            NpEcDocument.Modify();
        end;

        SpfyEventLogEntry.Init();
        SpfyEventLogEntry.Type := SpfyEventLogEntry.Type::"Incoming Sales Order";
        SpfyEventLogEntry."Store Code" := ShopifyStoreCode;
        SpfyEventLogEntry."Shopify ID" := GetOrderID(Order);
        SpfyEventLogEntry."Event Date-Time" := JsonHelper.GetJDT(Order, 'created_at', true);
#if not BC18 and not BC19 and not BC20 and not BC21 and not BC22
        SpfyEventLogMgt.MarkEntryCreatedOutSideEcommerceFlow(SpfyEventLogEntry, Order);
#endif
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID", SpfyEventLogEntry."Shopify ID", false);
        SpfyAssignedIDMgt.AssignShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Store Code", ShopifyStoreCode, false);

        SetSellToCustomer(NpEcStore, Order, SalesHeader);
        SetShipToCustomer(NpEcStore, Order, SalesHeader);
        SalesHeader."External Document No." := CopyStr(
            SpfyIntegrationMgt.BuildExternalDocumentNo(ShopifyStoreCode, OrderNo, GetOrderName(Order, MaxStrLen(SalesHeader."External Document No.")), MaxStrLen(SalesHeader."External Document No.")),
            1, MaxStrLen(SalesHeader."External Document No."));
        SalesHeader."NPR External Order No." := CopyStr(SalesHeader."External Document No.", 1, MaxStrLen(SalesHeader."NPR External Order No."));
        SalesHeader."Prices Including VAT" := true;

        SalesHeader.Validate("Posting Date", DT2Date(SpfyEventLogEntry."Event Date-Time"));
        SalesHeader.Validate("Document Date", SalesHeader."Posting Date");
        SalesHeader.Validate("Order Date", SalesHeader."Posting Date");
        ClosedAt := DT2Date(JsonHelper.GetJDT(Order, 'closed_at', false));
        if ClosedAt > SalesHeader."Posting Date" then
            SalesHeader.Validate("Posting Date", ClosedAt);
        SetCurrencyCode(Order, SalesHeader, SpfyEventLogEntry);

        SetShipmentMethod(Order, SalesHeader, IsShpmtMappingLocation, IsShpmtMappingShipAgent);
        if not (IsShpmtMappingLocation and IsShpmtMappingShipAgent) then begin
            FindLocationMapping(NpEcStore, LocationMapping, GetCountryCode(NpEcStore, Order, 'shipping_address.country_code', false), JsonHelper.GetJCode(Order, 'shipping_address.zip', MaxStrLen(LocationMapping."From Post Code"), false));
            if (LocationMapping."Location Code" <> '') and not IsShpmtMappingLocation then
                SalesHeader.Validate("Location Code", LocationMapping."Location Code");
            if (LocationMapping."Shipping Agent Code" <> '') and not IsShpmtMappingShipAgent then begin
                SalesHeader.Validate("Shipping Agent Code", LocationMapping."Shipping Agent Code");
                SalesHeader.Validate("Shipping Agent Service Code", LocationMapping."Shipping Agent Service Code");
            end;
        end;

        if NpEcStore."Salesperson/Purchaser Code" <> '' then
            SalesHeader.Validate("Salesperson Code", NpEcStore."Salesperson/Purchaser Code");
        if NpEcStore."Global Dimension 1 Code" <> '' then
            SalesHeader.Validate("Shortcut Dimension 1 Code", NpEcStore."Global Dimension 1 Code");
        IF NpEcStore."Global Dimension 2 Code" <> '' then
            SalesHeader.Validate("Shortcut Dimension 2 Code", NpEcStore."Global Dimension 2 Code");

        InsertComments(Order, SalesHeader);
        SpfyIntegrationEvents.OnUpdateSalesHeader(Order, SalesHeader);
        SalesHeader.Modify(true);

        SpfyEventLogEntry.RegisterShopifyEvent(SpfyEventLogEntry);
    end;

    local procedure SetCurrencyCode(Order: JsonToken; var SalesHeader: Record "Sales Header"; var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        Currency: Record Currency;
        CurrExchRate: Record "Currency Exchange Rate";
        PaymentLine: Record "NPR Magento Payment Line";
        SpfyDocumentRate: Codeunit "NPR Spfy Document Rate";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        PaymentMgt: Codeunit "NPR Magento Pmt. Mgt.";
        CurrencyFactor: Decimal;
        CurrencyBlankForLCY: Boolean;
        CurrentOrderCurrencyIsLCY: Boolean;
        PresentmentCurrencyCodeIsLCY: Boolean;
        StoreCurrencyCodeIsLCY: Boolean;
    begin
        SpfyEventLogEntry."Amount (PCY)" := JsonHelper.GetJDecimal(Order, 'total_price_set.presentment_money.amount', true);
        SpfyEventLogEntry."Presentment Currency Code" := SpfyPaymentGatewayHdlr.TranslateCurrencyCode(JsonHelper.GetJCode(Order, 'presentment_currency', false), false, PresentmentCurrencyCodeIsLCY);
        SpfyEventLogEntry."Amount (SCY)" := JsonHelper.GetJDecimal(Order, 'total_price_set.shop_money.amount', true);
        SpfyEventLogEntry."Store Currency Code" := SpfyPaymentGatewayHdlr.TranslateCurrencyCode(JsonHelper.GetJCode(Order, 'currency', false), false, StoreCurrencyCodeIsLCY);

        CurrencyBlankForLCY := SpfyIntegrationMgt.CurrencyBlankForLCY(SpfyEventLogEntry."Store Code");
        CurrentOrderCurrencyIsLCY := SpfyPaymentGatewayHdlr.IsLCY(SalesHeader."Currency Code");

        if (SalesHeader."Currency Code" <> SpfyEventLogEntry."Presentment Currency Code") and
           not (PresentmentCurrencyCodeIsLCY and CurrencyBlankForLCY and CurrentOrderCurrencyIsLCY)  //Skip currency change check when both presentment and current order are LCY and the store blanks LCY
        then begin
            TestCurrencyCodeChangePossible(SalesHeader);
            if PaymentMgt.HasMagentoPayment(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.", PaymentLine) then begin
                PaymentLine.FindSet();
                repeat
                    SpfyPaymentGatewayHdlr.KeepBillingEventIds(PaymentLine);
                until PaymentLine.Next() = 0;
                PaymentLine.DeleteAll();
            end;
        end;
        if not (PresentmentCurrencyCodeIsLCY and CurrencyBlankForLCY) then
            SalesHeader.Validate("Currency Code", SpfyEventLogEntry."Presentment Currency Code")
        else
            if not CurrentOrderCurrencyIsLCY then
                SalesHeader.Validate("Currency Code", '');

        if StoreCurrencyCodeIsLCY and not PresentmentCurrencyCodeIsLCY and
           (SpfyEventLogEntry."Amount (PCY)" <> 0) and (SpfyEventLogEntry."Amount (SCY)" <> 0)
        then begin
            if SpfyEventLogEntry."Amount (SCY)" = SpfyEventLogEntry."Amount (PCY)" then
                CurrencyFactor := 1
            else
                CurrencyFactor := SpfyEventLogEntry."Amount (PCY)" / SpfyEventLogEntry."Amount (SCY)";
            if CurrencyFactor <> SalesHeader."Currency Factor" then
                SalesHeader.Validate("Currency Factor", CurrencyFactor);
            SpfyDocumentRate.SetShopifyCurrencyFactor(SalesHeader);
        end else
            SpfyDocumentRate.ReleaseShopifyCurrencyFactor(SalesHeader);

        Currency.InitRoundingPrecision();
        case true of
            StoreCurrencyCodeIsLCY:
                SpfyEventLogEntry."Amount (LCY)" := SpfyEventLogEntry."Amount (SCY)";
            PresentmentCurrencyCodeIsLCY:
                SpfyEventLogEntry."Amount (LCY)" := SpfyEventLogEntry."Amount (PCY)";
            else
                SpfyEventLogEntry."Amount (LCY)" :=
                    CurrExchRate.ExchangeAmtFCYToLCY(
                        SalesHeader."Posting Date", SalesHeader."Currency Code", SpfyEventLogEntry."Amount (PCY)", SalesHeader."Currency Factor");
        end;
        SpfyEventLogEntry."Amount (LCY)" := Round(SpfyEventLogEntry."Amount (LCY)", Currency."Amount Rounding Precision");
    end;

    local procedure TestCurrencyCodeChangePossible(SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
        PartiallyPostedErr: Label 'It seems that the sales order %1 was created in the Shopify store currency and it has already been partially posted. It is not possible to change the document currency to the Shopify order presentment currency. You will need to finish posting of the document manually.', Comment = '%1 - BC sales order number';
    begin
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetFilter("Quantity Invoiced", '<>%1', 0);
        if not SalesLine.IsEmpty() then
            Error(PartiallyPostedErr, SalesHeader."No.");
    end;

    local procedure SetShipmentMethod(Order: JsonToken; var SalesHeader: Record "Sales Header"; var IsShpmtMappingLocation: Boolean; var IsShpmtMappingShipAgent: Boolean)
    var
        ShipmentMapping: Record "NPR Magento Shipment Mapping";
        ShippingLines: JsonToken;
        ShippingLine: JsonToken;
        FoundShipmentMapping: Boolean;
        DeliveryLocationId: Code[50];
    begin
        if Order.SelectToken('shipping_lines', ShippingLines) and ShippingLines.IsArray() then
            foreach ShippingLine in ShippingLines.AsArray() do begin
                FoundShipmentMapping := FindShipmentMapping(ShippingLine, ShipmentMapping, DeliveryLocationId);
                if FoundShipmentMapping then begin
                    SalesHeader.Validate("Shipment Method Code", ShipmentMapping."Shipment Method Code");
                    if DeliveryLocationId <> '' then
                        SalesHeader.Validate("NPR Delivery Location", DeliveryLocationId);
                    IsShpmtMappingShipAgent := ShipmentMapping."Shipping Agent Code" <> '';
                    if IsShpmtMappingShipAgent then begin
                        SalesHeader.Validate("Shipping Agent Code", ShipmentMapping."Shipping Agent Code");
                        SalesHeader.Validate("Shipping Agent Service Code", ShipmentMapping."Shipping Agent Service Code");
                    end;
                    IsShpmtMappingLocation := ShipmentMapping."Spfy Location Code" <> '';
                    UpdateLocationFromShippingMapping(ShipmentMapping, SalesHeader);
                    exit;
                end;
            end;
    end;

    internal procedure UpdateLocationFromShippingMapping(ShipmentMapping: Record "NPR Magento Shipment Mapping"; var SalesHeader: Record "Sales Header")
    var
        CollectStore: Record "NPR NpCs Store";
    begin
        if ShipmentMapping."Spfy Location Code" <> '' then
            SalesHeader.Validate("Location Code", ShipmentMapping."Spfy Location Code")
        else
            if ShipmentMapping."Spfy Collect Store" <> '' then
                if CollectStore.Get(ShipmentMapping."Spfy Collect Store") and (CollectStore."Location Code" <> '') then
                    SalesHeader.Validate("Location Code", CollectStore."Location Code");
        if ShipmentMapping."Spfy Collect Store" <> '' then
            SalesHeader.Validate("NPR Spfy Collect Store", ShipmentMapping."Spfy Collect Store");
    end;

    local procedure FindCustomer(NpEcStore: Record "NPR NpEc Store"; Order: JsonToken; var Customer: Record Customer)
    var
        SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link";
        CountryCode: Code[10];
        ShopifyCustomerID: Text[30];
        CustomerName: Text;
        BillingAdd1: Text;
        BillingAdd2: text;
        BillingCity: Text;
        Email: Text;
        Phone: Text;
        PostCode: Text;
        FirstName: Text;
        LastName: Text;
    begin
        //REST JSON Format
        GetCustomerIdentifiers(Order, Email, Phone, ShopifyCustomerID, 'customer.phone', false);
#pragma warning disable AA0139
        FirstName := JsonHelper.GetJText(Order, 'customer.first_name', false);
        LastName := JsonHelper.GetJText(Order, 'customer.last_name', false);
#pragma warning restore AA0139
        if TryFindCustomer(NpEcStore, Order, ShopifyCustomerID, Email, Phone, FirstName, LastName, Customer, SpfyStoreCustomerLink) then
            exit;
#pragma warning disable AA0139
        CountryCode := GetCountryCode(NpEcStore, Order, 'billing_address.country_code', false);
        PostCode := JsonHelper.GetJCode(Order, 'billing_address.zip', MaxStrLen(Customer."Post Code"), false);
        BillingAdd1 := JsonHelper.GetJText(Order, 'billing_address.address1', MaxStrLen(Customer.Address), false);
        BillingAdd2 := JsonHelper.GetJText(Order, 'billing_address.address2', MaxStrLen(Customer."Address 2"), false);
        BillingCity := JsonHelper.GetJText(Order, 'billing_address.city', MaxStrLen(Customer.City), false);
        CustomerName := FirstName + ' ' + LastName.Trim();
#pragma warning restore AA0139
        ResolveCustomer(NpEcStore, Email, Phone, BillingCity, BillingAdd1, BillingAdd2, CountryCode, PostCode, ShopifyCustomerID, CustomerName, Customer, SpfyStoreCustomerLink);
    end;

    internal procedure FindCustomerByShopifyID(NpEcStore: Record "NPR NpEc Store"; ShopifyCustomerID: Text[30]; Email: Text; Phone: Text; IgnoreEmailPhone: Boolean; var Customer: Record Customer; var SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link") Found: Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        RecRef: RecordRef;
    begin
        Clear(Customer);
        Found := false;
        if ShopifyCustomerID = '' then
            exit;
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR Spfy Store-Customer Link", "NPR Spfy ID Type"::"Entry ID", ShopifyCustomerID, ShopifyAssignedID);
        if ShopifyAssignedID.FindSet() then
            repeat
                RecRef := ShopifyAssignedID."BC Record ID".GetRecord();
                RecRef.SetTable(SpfyStoreCustomerLink);
                if SpfyStoreCustomerLink.Find() and (SpfyStoreCustomerLink."Shopify Store Code" = NpEcStore."Shopify Store Code") and
                   (SpfyStoreCustomerLink.Type = SpfyStoreCustomerLink.Type::Customer) and (SpfyStoreCustomerLink."No." <> '')
                then begin
                    Found := Customer.Get(SpfyStoreCustomerLink."No.") and (Customer.Blocked = Customer.Blocked::" ");
                    if Found and not IgnoreEmailPhone and
                       (NpEcStore."Customer Mapping" <> NpEcStore."Customer Mapping"::"Customer No.")
                    then
                        Found :=
                            ((NpEcStore."Customer Mapping" in [NpEcStore."Customer Mapping"::"E-mail", NpEcStore."Customer Mapping"::"E-mail OR Phone No."]) and (SpfyStoreCustomerLink."E-Mail" = Email)) or
                            ((NpEcStore."Customer Mapping" in [NpEcStore."Customer Mapping"::"Phone No.", NpEcStore."Customer Mapping"::"E-mail OR Phone No."]) and (SpfyStoreCustomerLink."Phone No." = Phone)) or
                            ((NpEcStore."Customer Mapping" = NpEcStore."Customer Mapping"::"E-mail AND Phone No.") and (SpfyStoreCustomerLink."E-Mail" = Email) and (SpfyStoreCustomerLink."Phone No." = Phone));
                end;
            until (ShopifyAssignedID.Next() = 0) or Found;
    end;

    internal procedure CreateCustomerFromTemplate(var Customer: Record Customer; CustomerTemplCode: Code[20])
    var
        CustomerTempl: Record "Customer Templ.";
        CustomerTemplMgt: Codeunit "Customer Templ. Mgt.";
    begin
        CustomerTempl.Get(CustomerTemplCode);

        Customer.SetInsertFromTemplate(true);
        Customer.Init();
#if BC18 or BC19
        InitCustomerNo(Customer, CustomerTempl);
#else
        CustomerTemplMgt.InitCustomerNo(Customer, CustomerTempl);
#endif
        Customer."Contact Type" := CustomerTempl."Contact Type";
        Customer.Insert(true);
        Customer.SetInsertFromTemplate(false);

        CustomerTemplMgt.ApplyCustomerTemplate(Customer, CustomerTempl);
    end;

#if BC18 or BC19
    procedure InitCustomerNo(var Customer: Record Customer; CustomerTempl: Record "Customer Templ.")
    var
        NoSeriesManagement: Codeunit NoSeriesManagement;
    begin
        if CustomerTempl."No. Series" = '' then
            exit;

        NoSeriesManagement.InitSeries(CustomerTempl."No. Series", '', 0D, Customer."No.", Customer."No. Series");
    end;
#endif

    internal procedure CustomerIsInSet(var CustomerSet: Record Customer; ShopifyStoreCode: Code[20]; ShopifyCustomerID: Text[30]; RaiseBlockedError: Boolean; var SelectedCustomer: Record Customer): Boolean
    var
        SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfySendCustomers: Codeunit "NPR Spfy Send Customers";
        SpfyStoreLinkMgt: Codeunit "NPR Spfy Store Link Mgt.";
        Found: Boolean;
    begin
        if ShopifyCustomerID = '' then
            exit(false);

        Clear(SelectedCustomer);
        if CustomerSet.FindSet() then
            repeat
                SpfyStoreLinkMgt.UpdateStoreCustomerLinks(CustomerSet);
                SpfyStoreCustomerLink.Type := SpfyStoreCustomerLink.Type::Customer;
                SpfyStoreCustomerLink."No." := CustomerSet."No.";
                SpfyStoreCustomerLink."Shopify Store Code" := ShopifyStoreCode;
                SpfyStoreCustomerLink.Find();
                Found := SpfyAssignedIDMgt.GetAssignedShopifyID(SpfyStoreCustomerLink.RecordId(), "NPR Spfy ID Type"::"Entry ID") in ['', ShopifyCustomerID];
                if Found then begin
                    SelectedCustomer := CustomerSet;
                    Found := SelectedCustomer.Blocked = SelectedCustomer.Blocked::" ";
                end;
            until (CustomerSet.Next() = 0) or Found;

        if Found then
            SpfySendCustomers.RetrieveShopifyCustomerAndUpdateBCCustomerWithDataFromShopify(SpfyStoreCustomerLink, ShopifyCustomerID, false, true, false)
        else
            if (SelectedCustomer."No." <> '') and RaiseBlockedError then
                SelectedCustomer.TestField(Blocked, SelectedCustomer.Blocked::" ");  //raise error

        exit(Found);
    end;

    local procedure SetSellToCustomer(NpEcStore: Record "NPR NpEc Store"; Order: JsonToken; var SalesHeader: Record "Sales Header")
    var
        Customer: Record Customer;
        Company: Text;
        SellToName: Text;
        BillingAddress: JsonToken;
        IsHandled: Boolean;
    begin
        IsHandled := false;
        SpfyIntegrationEvents.OnBeforeFindCustomer(Order, Customer, SalesHeader, IsHandled);
        if not IsHandled then
            FindCustomer(NpEcStore, Order, Customer);
        if SalesHeader."Sell-to Customer No." <> Customer."No." then
            SalesHeader.Validate("Sell-to Customer No.", Customer."No.");

        if Order.SelectToken('billing_address', BillingAddress) then begin
            SellToName := JsonHelper.GetJText(BillingAddress, 'first_name', false);
            if JsonHelper.GetJText(BillingAddress, 'last_name', false) <> '' then begin
                if SellToName <> '' then
                    SellToName += ' ';
                SellToName += JsonHelper.GetJText(BillingAddress, 'last_name', false);
            end;
            Company := JsonHelper.GetJText(BillingAddress, 'company', false);
            if Company = '' then begin
                SalesHeader."Sell-to Customer Name" := CopyStr(SellToName, 1, MaxStrLen(SalesHeader."Sell-to Customer Name"));
                SalesHeader."Sell-to Customer Name 2" := CopyStr(SellToName, StrLen(SalesHeader."Sell-to Customer Name") + 1, MaxStrLen(SalesHeader."Sell-to Customer Name 2"));
            end else begin
                SalesHeader."Sell-to Customer Name" := CopyStr(Company, 1, MaxStrLen(SalesHeader."Sell-to Customer Name"));
                SalesHeader."Sell-to Customer Name 2" := CopyStr(Company, StrLen(SalesHeader."Sell-to Customer Name") + 1, MaxStrLen(SalesHeader."Sell-to Customer Name 2"));
                SalesHeader."Sell-to Contact" := CopyStr(SellToName, 1, MaxStrLen(SalesHeader."Sell-to Contact"));
            end;
#pragma warning disable AA0139
            SalesHeader."Sell-to Address" := JsonHelper.GetJText(BillingAddress, 'address1', MaxStrLen(SalesHeader."Sell-to Address"), false);
            SalesHeader."Sell-to Address 2" := JsonHelper.GetJText(BillingAddress, 'address2', MaxStrLen(SalesHeader."Sell-to Address 2"), false);
            SalesHeader."Sell-to Post Code" := JsonHelper.GetJCode(BillingAddress, 'zip', MaxStrLen(SalesHeader."Sell-to Post Code"), false);
            SalesHeader."Sell-to City" := JsonHelper.GetJText(BillingAddress, 'city', MaxStrLen(SalesHeader."Sell-to City"), false);
#pragma warning restore AA0139
            SalesHeader.Validate("Sell-to Country/Region Code", GetCountryCode(NpEcStore, BillingAddress, 'country_code', false));
        end;
        if SalesHeader."Sell-to Contact" = '' then
            SalesHeader."Sell-to Contact" := SalesHeader."Sell-to Customer Name";

        SalesHeader."Bill-to Name" := SalesHeader."Sell-to Customer Name";
        SalesHeader."Bill-to Name 2" := SalesHeader."Sell-to Customer Name 2";
        SalesHeader."Bill-to Contact" := SalesHeader."Sell-to Contact";
        SalesHeader."Bill-to Address" := SalesHeader."Sell-to Address";
        SalesHeader."Bill-to Address 2" := SalesHeader."Sell-to Address 2";
        SalesHeader."Bill-to Post Code" := SalesHeader."Sell-to Post Code";
        SalesHeader."Bill-to City" := SalesHeader."Sell-to City";
        SalesHeader.Validate("Bill-to Country/Region Code", SalesHeader."Sell-to Country/Region Code");
#pragma warning disable AA0139
        SalesHeader."NPR Bill-to E-mail" := GetJTextWithFallback(Order, 'email', 'customer.email', MaxStrLen(SalesHeader."NPR Bill-to E-mail"));
        SalesHeader."NPR Bill-to Phone No." := GetJTextWithFallback(Order, 'phone', 'customer.phone', MaxStrLen(SalesHeader."NPR Bill-to Phone No."));
#pragma warning restore AA0139
    end;

    local procedure SetShipToCustomer(NpEcStore: Record "NPR NpEc Store"; Order: JsonToken; var SalesHeader: Record "Sales Header")
    var
        Company: Text;
        ShipToName: Text;
        ShippingAddress: JsonToken;
    begin
        SalesHeader."Ship-to Name" := SalesHeader."Sell-to Customer Name";
        SalesHeader."Ship-to Name 2" := SalesHeader."Sell-to Customer Name 2";
        SalesHeader."Ship-to Contact" := SalesHeader."Sell-to Contact";
        SalesHeader."Ship-to Address" := SalesHeader."Sell-to Address";
        SalesHeader."Ship-to Address 2" := SalesHeader."Sell-to Address 2";
        SalesHeader."Ship-to Post Code" := SalesHeader."Sell-to Post Code";
        SalesHeader."Ship-to City" := SalesHeader."Sell-to City";
        SalesHeader.Validate("Ship-to Country/Region Code", SalesHeader."Sell-to Country/Region Code");

        if not Order.SelectToken('shipping_address', ShippingAddress) or not ShippingAddress.IsObject() then
            exit;

        ShipToName := JsonHelper.GetJText(ShippingAddress, 'first_name', false);
        if JsonHelper.GetJText(ShippingAddress, 'last_name', false) <> '' then begin
            if ShipToName <> '' then
                ShipToName += ' ';
            ShipToName += JsonHelper.GetJText(ShippingAddress, 'last_name', false);
        end;
        Company := JsonHelper.GetJText(ShippingAddress, 'company', false);
        if Company = '' then begin
            SalesHeader."Ship-to Name" := CopyStr(ShipToName, 1, MaxStrLen(SalesHeader."Ship-to Name"));
            SalesHeader."Ship-to Name 2" := CopyStr(ShipToName, StrLen(SalesHeader."Ship-to Name") + 1, MaxStrLen(SalesHeader."Ship-to Name 2"));
        end else begin
            SalesHeader."Ship-to Name" := CopyStr(Company, 1, MaxStrLen(SalesHeader."Ship-to Name"));
            SalesHeader."Ship-to Name 2" := CopyStr(Company, StrLen(SalesHeader."Ship-to Name") + 1, MaxStrLen(SalesHeader."Ship-to Name 2"));
            SalesHeader."Ship-to Contact" := CopyStr(ShipToName, 1, MaxStrLen(SalesHeader."Ship-to Contact"));
        end;
#pragma warning disable AA0139
        SalesHeader."Ship-to Address" := JsonHelper.GetJText(ShippingAddress, 'address1', MaxStrLen(SalesHeader."Ship-to Address"), false);
        SalesHeader."Ship-to Address 2" := JsonHelper.GetJText(ShippingAddress, 'address2', MaxStrLen(SalesHeader."Ship-to Address 2"), false);
        SalesHeader."Ship-to Post Code" := JsonHelper.GetJCode(ShippingAddress, 'zip', MaxStrLen(SalesHeader."Ship-to Post Code"), false);
        SalesHeader."Ship-to City" := JsonHelper.GetJText(ShippingAddress, 'city', MaxStrLen(SalesHeader."Ship-to City"), false);
#if not (BC18 or BC19 or BC20 or BC21 or BC22 or BC23 or BC24)
        SalesHeader."Ship-to Phone No." := ResolveShipToPhoneNo(ShippingAddress, Order, SalesHeader."NPR Bill-to Phone No.");
#endif
#pragma warning restore AA0139
        SalesHeader.Validate("Ship-to Country/Region Code", GetCountryCode(NpEcStore, ShippingAddress, 'country_code', false));
    end;

#if not (BC18 or BC19 or BC20 or BC21 or BC22 or BC23 or BC24)
    local procedure ResolveShipToPhoneNo(ShippingAddress: JsonToken; Order: JsonToken; FallbackPhoneNo: Text[30]) PhoneNo: Text[30]
    begin
#pragma warning disable AA0139
        PhoneNo := JsonHelper.GetJText(ShippingAddress, 'phone', MaxStrLen(PhoneNo), false);
        if PhoneNo <> '' then
            exit;
        PhoneNo := JsonHelper.GetJText(Order, 'phone', MaxStrLen(PhoneNo), false);
        if PhoneNo <> '' then
            exit;
#pragma warning restore AA0139
        PhoneNo := FallbackPhoneNo;
    end;
#endif

    internal procedure GetCountryCode(NpEcStore: Record "NPR NpEc Store"; Token: JsonToken; Path: Text; MustExistInJson: Boolean) CountryCode: Code[10]
    begin
        CountryCode := SpfyIntegrationMgt.TranslateCountryCode(JsonHelper.GetJText(Token, Path, MustExistInJson));
        if CountryCode = '' then
            CountryCode := NpEcStore."Spfy Country/Region Code";
    end;

    procedure DeleteSalesLines(SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        ApplySalesLineFilter(SalesHeader, SalesLine);
        if not SalesLine.IsEmpty() then
            SalesLine.DeleteAll(true);
    end;

    procedure UpsertSalesLines(ShopifyStoreCode: Code[20]; Order: JsonToken; SalesHeader: Record "Sales Header"; ForPosting: Boolean)
    var
        TempFulfillmentLineBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        TempFulfillmEntryDetailBuffer: Record "NPR Spfy Fulfillm. Buf. Detail" temporary;
        OrderLines: JsonToken;
        OrderLine: JsonToken;
        LastLineNo: Integer;
    begin
        ClearQtyToShipAndInvoice(SalesHeader, LastLineNo);
        CalculateFulfillments(Order, TempFulfillmentLineBuffer, TempFulfillmEntryDetailBuffer);
        if Order.SelectToken('line_items', OrderLines) and OrderLines.IsArray() then
            foreach OrderLine in OrderLines.AsArray() do
                if MustUpsertLine(SalesHeader, Order, OrderLine) then
                    UpsertSalesLine(ShopifyStoreCode, OrderLine, TempFulfillmentLineBuffer, TempFulfillmEntryDetailBuffer, SalesHeader, ForPosting, LastLineNo);

        if Order.SelectToken('shipping_lines', OrderLines) and OrderLines.IsArray() then
            foreach OrderLine in OrderLines.AsArray() do
                InsertSalesLineShipmentFee(OrderLine, SalesHeader, ForPosting, LastLineNo);
    end;

    local procedure CalculateFulfillments(Order: JsonToken; var FulfillmentLineBuffer: Record "NPR Spfy Fulfillment Buffer"; var FulfillmEntryDetailBuffer: Record "NPR Spfy Fulfillm. Buf. Detail")
    var
        Fulfillment: JsonToken;
        FulfillmentLine: JsonToken;
        FulfillmentLines: JsonToken;
        Fulfillments: JsonToken;
        GiftCard: JsonToken;
        GiftCards: JsonToken;
        OrderLineID: Text[30];
        FulfilledQty: Decimal;
        LastEntryNo: Integer;
        LastDetEntryNo: Integer;
    begin
        if Order.SelectToken('fulfillments', Fulfillments) and Fulfillments.IsArray() then
            foreach Fulfillment in Fulfillments.AsArray() do
                if JsonHelper.GetJText(Fulfillment, 'status', true) = 'success' then begin
                    if Fulfillment.SelectToken('line_items', FulfillmentLines) and FulfillmentLines.IsArray() then
                        foreach FulfillmentLine in FulfillmentLines.AsArray() do
                            if JsonHelper.GetJText(FulfillmentLine, 'fulfillment_status', true) = 'fulfilled' then begin
                                FulfilledQty := JsonHelper.GetJDecimal(FulfillmentLine, 'quantity', false);
                                if FulfilledQty > 0 then begin
#pragma warning disable AA0139
                                    OrderLineID := JsonHelper.GetJText(FulfillmentLine, 'id', MaxStrLen(OrderLineID), true);
#pragma warning restore AA0139
                                    FulfillmentLineBuffer.SetRange("Order Line ID", OrderLineID);
                                    if not FulfillmentLineBuffer.FindFirst() then begin
                                        LastEntryNo += 1;
                                        FulfillmentLineBuffer.Init();
                                        FulfillmentLineBuffer."Order Line ID" := OrderLineID;
                                        FulfillmentLineBuffer."Entry No." := LastEntryNo;
                                        FulfillmentLineBuffer.Insert();
                                    end;
                                    FulfillmentLineBuffer."Fulfilled Quantity" += FulfilledQty;
                                    FulfillmentLineBuffer.Modify();
                                end;
                            end;

                    if Fulfillment.SelectToken('receipt.gift_cards', GiftCards) and GiftCards.IsArray() then
                        foreach GiftCard in GiftCards.AsArray() do begin
#pragma warning disable AA0139
                            OrderLineID := JsonHelper.GetJText(GiftCard, 'line_item_id', MaxStrLen(OrderLineID), true);
#pragma warning restore AA0139
                            FulfillmentLineBuffer.SetRange("Order Line ID", OrderLineID);
                            FulfillmentLineBuffer.FindFirst();
                            FulfillmentLineBuffer."Gift Card" := true;
                            FulfillmentLineBuffer.Modify();
                            FulfillmentLineBuffer.SetRange("Order Line ID");

                            LastDetEntryNo += 1;
                            FulfillmEntryDetailBuffer.Init();
                            FulfillmEntryDetailBuffer."Entry No." := LastDetEntryNo;
                            FulfillmEntryDetailBuffer."Parent Entry No." := FulFillmentLineBuffer."Entry No.";
#pragma warning disable AA0139
                            FulfillmEntryDetailBuffer."Gift Card ID" := JsonHelper.GetJText(GiftCard, 'id', MaxStrLen(FulfillmEntryDetailBuffer."Gift Card ID"), true);
                            FulfillmEntryDetailBuffer."Gift Card Reference No." := JsonHelper.GetJText(GiftCard, 'masked_code', MaxStrLen(FulfillmEntryDetailBuffer."Gift Card Reference No."), true);
                            if StrLen(FulfillmEntryDetailBuffer."Gift Card Reference No.") > 4 then
                                FulfillmEntryDetailBuffer."Gift Card Reference No." := CopyStr(FulfillmEntryDetailBuffer."Gift Card Reference No.", StrLen(FulfillmEntryDetailBuffer."Gift Card Reference No.") - 3);
                            FulfillmEntryDetailBuffer."Gift Card Reference No." := StrSubstNo('%1/%2', FulfillmEntryDetailBuffer."Gift Card ID", FulfillmEntryDetailBuffer."Gift Card Reference No.");
#pragma warning restore AA0139
                            FulfillmEntryDetailBuffer.Insert();
                        end;
                end;
    end;

    local procedure UpsertSalesLine(ShopifyStoreCode: Code[20]; OrderLine: JsonToken; var FulfillmentLineBuffer: Record "NPR Spfy Fulfillment Buffer"; var FulfillmEntryDetailBuffer: Record "NPR Spfy Fulfillm. Buf. Detail"; SalesHeader: Record "Sales Header"; ForPosting: Boolean; var LastLineNo: Integer)
    var
        ItemVariant: Record "Item Variant";
        NpEcDocument: Record "NPR NpEc Document";
        NpEcStore: Record "NPR NpEc Store";
        SalesLine: Record "Sales Line";
        xSalesLine: Record "Sales Line";
        VoucherType: Record "NPR NpRv Voucher Type";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyItemMgt: Codeunit "NPR Spfy Item Mgt.";
        PropertyDict: Dictionary of [Text, Text];
        UnitPrice: Decimal;
        OrderLineID: Text[30];
        Sku: Text;
        ExistingLineFound: Boolean;
        Handled: Boolean;
        IsGiftCard: Boolean;
        IsNPGiftCard: Boolean;
        UnknownIdErr: Label 'Unknown %1: %2%3';
    begin
        OrderLineID := GetOrderID(OrderLine);
        GetOrderLineProperties(OrderLine, PropertyDict, 'properties', 'name');
        IsGiftCard := OrderLineIsGiftCard(OrderLine, PropertyDict, IsNPGiftCard);
        if not IsGiftCard then
            if not SpfyItemMgt.ParseItemForDocumentImport(ShopifyStoreCode, OrderLine, ItemVariant, Sku) then
                Error(UnknownIdErr, 'sku', Sku, StrSubstNo(' (line ID: %1, name: %2)', OrderLineID, JsonHelper.GetJText(OrderLine, 'name', false)));

        UnitPrice := JsonHelper.GetJDecimal(OrderLine, 'price_set.presentment_money.amount', true);

        Clear(NpEcStore);
        NpEcDocument.SetCurrentKey("Document Type", "Document No.");
        NpEcDocument.SetRange("Document Type", NpEcDocument."Document Type"::"Sales Order");
        NpEcDocument.SetRange("Document No.", SalesHeader."No.");
#if not (BC18 or BC19 or BC20 or BC21)
        NpEcDocument.ReadIsolation := IsolationLevel::ReadUncommitted;
#endif
        if NpEcDocument.FindFirst() then
            if NpEcStore.Get(NpEcDocument."Store Code") then;

        ExistingLineFound := FindExistingSalesLine(SalesHeader."Document Type", OrderLineID, SalesLine);
        if not ExistingLineFound then begin
            LastLineNo += 10000;
            SalesLine.Init();
            SalesLine."Document Type" := SalesHeader."Document Type";
            SalesLine."Document No." := SalesHeader."No.";
            SalesLine."Line No." := LastLineNo;
            SalesLine.Insert(true);
            SpfyAssignedIDMgt.AssignShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", OrderLineID, false);
        end;
        xSalesLine := SalesLine;

        FulfillmentLineBuffer.SetRange("Order Line ID", OrderLineID);
        if not FulfillmentLineBuffer.FindFirst() then
            FulfillmentLineBuffer.Init();

        SpfyIntegrationEvents.OnBeforeFillInSalesLine(OrderLine, FulfillmentLineBuffer."Fulfilled Quantity", ForPosting, ItemVariant, SalesHeader, SalesLine, Handled);
        if not Handled then begin
            if IsGiftCard then begin
                GetVoucherType(ShopifyStoreCode, PropertyDict, VoucherType);
                if ExistingLineFound then begin
                    SalesLine.TestField(Type, SalesLine.Type::"G/L Account");
                    SalesLine.TestField("No.", VoucherType."Account No.");
                end else begin
                    SalesLine.Validate(Type, SalesLine.Type::"G/L Account");
                    SalesLine.Validate("No.", VoucherType."Account No.");
                end;
#pragma warning disable AA0139
                SalesLine.Description := JsonHelper.GetJText(OrderLine, 'name', MaxStrLen(SalesLine.Description), false);
#pragma warning restore AA0139
            end else begin
                if ExistingLineFound then begin
                    SalesLine.TestField(Type, SalesLine.Type::Item);
                    SalesLine.TestField("No.", ItemVariant."Item No.");
                    if ItemVariant.Code <> '' then
                        SalesLine.TestField("Variant Code", ItemVariant.Code);
                end else begin
                    SalesLine.Validate(Type, SalesLine.Type::Item);
                    SalesLine.Validate("No.", ItemVariant."Item No.");
                    if ItemVariant.Code <> '' then
                        SalesLine.Validate("Variant Code", ItemVariant.Code);
                end;
#pragma warning disable AA0139
                SalesLine.Description := JsonHelper.GetJText(OrderLine, 'title', MaxStrLen(SalesLine.Description), true);
                SalesLine."Description 2" := JsonHelper.GetJText(OrderLine, 'variant_title', MaxStrLen(SalesLine."Description 2"), false);
#pragma warning restore AA0139
            end;
            SetOrderLineAmounts(ShopifyStoreCode, OrderLine, SalesHeader, SalesLine, FulfillmentLineBuffer."Fulfilled Quantity", ForPosting, IsNPGiftCard and VoucherType."Spfy Auto-Fulfill", UnitPrice);
            if IsGiftCard and (not ExistingLineFound or (SalesLine."Outstanding Quantity" <> 0)) then begin
                SetRetailVoucher(SalesHeader, OrderLine, SalesLine, IsNPGiftCard, VoucherType, PropertyDict, FulfillmentLineBuffer, FulfillmEntryDetailBuffer);
                FulfillmEntryDetailBuffer.Reset();
            end;
            // Refunded before it shipped: no voucher is left to issue from this line.
            if IsGiftCard and ExistingLineFound and (SalesLine.Quantity = 0) then
                DeleteUnpostedVoucherLines(SalesLine);
        end;
        if Format(xSalesLine) <> Format(SalesLine) then
            SalesLine.Modify(true);

        SpfyIntegrationEvents.OnAfterUpsertSalesLine(SalesHeader, SalesLine, not ExistingLineFound, xSalesLine, LastLineNo);
    end;

    internal procedure SetOrderLineAmounts(ShopifyStoreCode: Code[20]; OrderLine: JsonToken; SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line"; FulfilledQty: Decimal; ForPosting: Boolean; AutoFulfill: Boolean; UnitPrice: Decimal)
    var
        Qty: Decimal;
    begin
        Qty := JsonHelper.GetJDecimal(OrderLine, 'fulfillable_quantity', true) + FulfilledQty;
        if Qty < SalesLine."Quantity Shipped" then
            Qty := SalesLine."Quantity Shipped";
        if SalesLine.Quantity <> Qty then
            SalesLine.Validate(Quantity, Qty);
        case true of
            AutoFulfill:
                if SalesLine."Qty. to Ship" <> SalesLine."Outstanding Quantity" then
                    SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity");
            ForPosting:
                begin
                    if SalesLine."Qty. to Ship" <> FulfilledQty - SalesLine."Quantity Shipped" then
                        if FulfilledQty - SalesLine."Quantity Shipped" <= 0 then
                            SalesLine.Validate("Qty. to Ship", 0)
                        else
                            SalesLine.Validate("Qty. to Ship", FulfilledQty - SalesLine."Quantity Shipped");
                end;
            else
                SalesLine.Validate("Qty. to Ship", 0);  //Will be reset after posting of auto-fulfillable lines (gift cards)
        end;
        SetOrderLineUnitPriceAndDiscount(SalesHeader, ShopifyStoreCode, UnitPrice, CalcLineDiscountAmount(OrderLine, SalesLine), SalesLine);
    end;

    internal procedure SetOrderLineUnitPriceAndDiscount(SalesHeader: Record "Sales Header"; ShopifyStoreCode: Code[20]; ActualUnitPrice: Decimal; LineDiscountAmount: Decimal; var SalesLine: Record "Sales Line")
    var
        SpfyProductPriceCalc: Codeunit "NPR Spfy Product Price Calc.";
        LineUnitPrice: Decimal;
        CompareAtPrice: Decimal;
    begin
        if (SalesLine.Type = SalesLine.Type::Item) and (SpfyIntegrationMgt.OrderLineSalesPriceType(ShopifyStoreCode) = Enum::"NPR Spfy Order Line Price Type"::"Compare-at-Price") then
            CompareAtPrice := SpfyProductPriceCalc.CalcCompareAtPrice(ShopifyStoreCode, SalesHeader."Currency Code", SalesLine."No.", SalesLine."Variant Code", SalesHeader."Posting Date");
        LineUnitPrice := ResolveUnitPriceAndDiscount(SalesLine.Type = SalesLine.Type::Item, CompareAtPrice, ActualUnitPrice, SalesLine.Quantity, LineDiscountAmount);

        GetGLSetup();
        if Round(SalesLine."Unit Price", GLSetup."Unit-Amount Rounding Precision") <> Round(LineUnitPrice, GLSetup."Unit-Amount Rounding Precision") then
            SalesLine.Validate("Unit Price", LineUnitPrice);

        if SalesLine."Unit Price" <> 0 then
            if Round(SalesLine."Line Discount Amount", GLSetup."Amount Rounding Precision") <> Round(LineDiscountAmount, GLSetup."Amount Rounding Precision") then
                SalesLine.Validate("Line Discount Amount", LineDiscountAmount);
    end;

    internal procedure ResolveUnitPriceAndDiscount(IsItem: Boolean; CompareAtPrice: Decimal; ActualUnitPrice: Decimal; LineQty: Decimal; var LineDiscountAmount: Decimal) LineUnitPrice: Decimal
    begin
        // Shared unit-price / discount resolution for both the Ecommerce-create and update-Sales paths,
        // so the compare-at logic never drifts between them. CompareAtPrice is 0 unless the store uses
        // Compare-at pricing for this item line; when it exceeds the actual Shopify price, the difference
        // is booked as line discount. (The caller owns the price date source and whether it Validates.)
        if IsItem then begin
            LineUnitPrice := CompareAtPrice;
            if LineUnitPrice < ActualUnitPrice then
                LineUnitPrice := ActualUnitPrice;
            if LineUnitPrice > ActualUnitPrice then
                LineDiscountAmount := LineDiscountAmount + LineUnitPrice * LineQty - ActualUnitPrice * LineQty;
        end else
            LineUnitPrice := ActualUnitPrice;
    end;

    internal procedure GetCustomerIdentifiers(Order: JsonToken; var Email: Text; var Phone: Text; var ShopifyCustomerID: Text[30]; CustomerDefaultPhonePath: Text; UseNumericId: Boolean)
    var
        ShopifyId: Text;
        ShopifyCustomerIDLbl: Label 'Shopify Customer Id';
    begin
        Clear(Email);
        Clear(Phone);
        Clear(ShopifyCustomerID);
        Email := JsonHelper.GetJText(Order, 'email', MaxStrLen(Email), false);
        if Email = '' then //fallback to REST JSON Format
            Email := JsonHelper.GetJText(Order, 'customer.email', MaxStrLen(Email), false);
        Phone := JsonHelper.GetJText(Order, 'phone', MaxStrLen(Phone), false);
        if Phone = '' then
            Phone := JsonHelper.GetJText(Order, CustomerDefaultPhonePath, MaxStrLen(Phone), false);
        if Phone = '' then //fallback to REST JSON Format
            Phone := JsonHelper.GetJText(Order, 'customer.default_address.phone', MaxStrLen(Phone), false);


        ShopifyId := JsonHelper.GetJText(Order, 'customer.id', false);
        if UseNumericId then
            if ShopifyId <> '' then
                ShopifyId := SpfyIntegrationMgt.RemoveUntil(ShopifyId, '/');
        ValidateMaxLength(ShopifyId, MaxStrLen(ShopifyCustomerID), ShopifyCustomerIDLbl);
        ShopifyCustomerID := CopyStr(ShopifyId, 1, MaxStrLen(ShopifyCustomerID));
    end;

    internal procedure GetJTextWithFallback(Token: JsonToken; PrimaryPath: Text; FallbackPath: Text; MaxLength: Integer) Value: Text
    begin
        Value := JsonHelper.GetJText(Token, PrimaryPath, MaxLength, false);
        if Value = '' then
            Value := JsonHelper.GetJText(Token, FallbackPath, MaxLength, false);
    end;

    internal procedure TryFindCustomer(NpEcStore: Record "NPR NpEc Store"; Order: JsonToken; ShopifyCustomerID: Text[30]; Email: Text; Phone: Text; FirstName: Text; LastName: Text; var Customer: Record Customer; var SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link"): Boolean
    var
        SpfySendCustomers: Codeunit "NPR Spfy Send Customers";
    begin
        if TryFindCustomerByShopifyID(NpEcStore, ShopifyCustomerID, Email, Phone, Customer, SpfyStoreCustomerLink) then begin
            if ShouldUpdateCustomerFromShopify(SpfyStoreCustomerLink, Email, Phone, FirstName, LastName) then
                SpfySendCustomers.RetrieveShopifyCustomerAndUpdateBCCustomerWithDataFromShopify(SpfyStoreCustomerLink, ShopifyCustomerID, false, true, false);
            exit(true);
        end;
        if Customer."No." <> '' then
            Customer.TestField(Blocked, Customer.Blocked::" ");
        if TryFindCustomerByMappingRules(NpEcStore, Email, Phone, ShopifyCustomerID, Customer) then
            exit(true);
        exit(false);
    end;

    local procedure TryFindCustomerByShopifyID(NpEcStore: Record "NPR NpEc Store"; ShopifyCustomerID: Text[30]; Email: Text; Phone: Text; var Customer: Record Customer; var SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link") Found: Boolean
    begin
        Found := FindCustomerByShopifyID(NpEcStore, ShopifyCustomerID, Email, Phone, false, Customer, SpfyStoreCustomerLink);
        if not Found and (NpEcStore."Customer Mapping" <> NpEcStore."Customer Mapping"::"Customer No.") then
            Found := FindCustomerByShopifyID(NpEcStore, ShopifyCustomerID, Email, Phone, true, Customer, SpfyStoreCustomerLink);
    end;

    local procedure TryFindCustomerByMappingRules(NpEcStore: Record "NPR NpEc Store"; Email: Text; Phone: Text; ShopifyCustomerID: Text[30]; var Customer: Record Customer): Boolean
    var
        Customer2: Record Customer;
    begin
        if ((NpEcStore."Customer Mapping" in [NpEcStore."Customer Mapping"::"E-mail", NpEcStore."Customer Mapping"::"E-mail OR Phone No."]) and (Email <> '')) or
            ((NpEcStore."Customer Mapping" in [NpEcStore."Customer Mapping"::"Phone No.", NpEcStore."Customer Mapping"::"E-mail OR Phone No."]) and (Phone <> '')) or
            ((NpEcStore."Customer Mapping" = NpEcStore."Customer Mapping"::"E-mail AND Phone No.") and (Email <> '') and (Phone <> ''))
         then begin
            case NpEcStore."Customer Mapping" of
                NpEcStore."Customer Mapping"::"E-mail":
                    begin
                        Customer2.SetRange("E-Mail", Email);
                    end;
                NpEcStore."Customer Mapping"::"E-mail AND Phone No.":
                    begin
                        Customer2.SetRange("E-Mail", Email);
                        Customer2.SetRange("Phone No.", Phone);
                    end;
                NpEcStore."Customer Mapping"::"E-mail OR Phone No.":
                    begin
                        if (Email <> '') and (Phone <> '') then begin
                            Customer2.SetRange("E-Mail", Email);
                            Customer2.SetRange("Phone No.", Phone);
                            if CustomerIsInSet(Customer2, NpEcStore."Shopify Store Code", ShopifyCustomerID, false, Customer) then
                                exit(true);
                            Customer2.Reset();
                        end;
                        Customer2.FilterGroup(-1);
                        if Email <> '' then
                            Customer2.SetRange("E-Mail", Email);
                        if Phone <> '' then
                            Customer2.SetRange("Phone No.", Phone);
                    end;
                NpEcStore."Customer Mapping"::"Phone No.":
                    begin
                        Customer2.SetRange("Phone No.", Phone);
                    end;
            end;
            if CustomerIsInSet(Customer2, NpEcStore."Shopify Store Code", ShopifyCustomerID, true, Customer) then
                exit(true);
        end;
    end;

    local procedure TryCreateCustomer(NpEcStore: Record "NPR NpEc Store"; Email: text; Phone: text; BillingCity: Text; BillingAdd1: text; BillingAdd2: text; CountryCode: Code[10]; PostCode: Text; var Customer: Record Customer; ShopifyCustomerID: Text[30]; CustomerName: text; var SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link"): Boolean
    var
        NpEcCustomerMapping: Record "NPR NpEc Customer Mapping";
        SpfyStoreLinkMgt: Codeunit "NPR Spfy Store Link Mgt.";
        SpfySendCustomers: Codeunit "NPR Spfy Send Customers";
    begin
        if not NpEcStore."Allow Create Customers" then
            exit(false);

        if not (NpEcCustomerMapping.Get(NpEcStore.Code, CountryCode, PostCode) and (NpEcCustomerMapping."Config. Template Code" <> '')) then
            if not NpEcCustomerMapping.Get(NpEcStore.Code, CountryCode, '') then
                Clear(NpEcCustomerMapping);
        if NpEcCustomerMapping."Config. Template Code" <> '' then
            NpEcStore."Customer Config. Template Code" := NpEcCustomerMapping."Config. Template Code";
        NpEcStore.TestField("Customer Config. Template Code");
        CreateCustomerFromTemplate(Customer, NpEcStore."Customer Config. Template Code");
#pragma warning disable AA0139
        Customer.Name := CopyStr(CustomerName, 1, MaxStrLen(Customer.Name)).Trim();
        Customer."Name 2" := CopyStr(CustomerName, MaxStrLen(Customer.Name) + 1, MaxStrLen(Customer."Name 2")).Trim();
        Customer."E-Mail" := Email;
        Customer."Phone No." := Phone;
        Customer.Address := BillingAdd1;
        Customer."Address 2" := BillingAdd2;
        Customer.City := BillingCity;
        Customer."Post Code" := PostCode;
#pragma warning restore AA0139
        Customer."Country/Region Code" := CountryCode;
        Customer.Modify();
        SpfyStoreLinkMgt.UpdateStoreCustomerLinks(Customer);
        SpfyStoreCustomerLink.Type := SpfyStoreCustomerLink.Type::Customer;
        SpfyStoreCustomerLink."No." := Customer."No.";
        SpfyStoreCustomerLink."Shopify Store Code" := NpEcStore."Shopify Store Code";
        SpfyStoreCustomerLink.Find();
        SpfySendCustomers.RetrieveShopifyCustomerAndUpdateBCCustomerWithDataFromShopify(SpfyStoreCustomerLink, ShopifyCustomerID, false, true, false);
        exit(true);
    end;

    local procedure GetFallbackCustomer(NpEcStore: Record "NPR NpEc Store"; CountryCode: Code[10]; PostCode: Text; var Customer: Record Customer)
    var
        NpEcCustomerMapping: Record "NPR NpEc Customer Mapping";
    begin
        if NpEcCustomerMapping.Get(NpEcStore.Code, CountryCode, PostCode) then begin
            NpEcCustomerMapping.TestField("Spfy Customer No.");
            Customer.Get(NpEcCustomerMapping."Spfy Customer No.");
            exit;
        end;
        if NpEcCustomerMapping.Get(NpEcStore.Code, CountryCode, '') then begin
            NpEcCustomerMapping.TestField("Spfy Customer No.");
            Customer.Get(NpEcCustomerMapping."Spfy Customer No.");
            exit;
        end;

        NpEcStore.Testfield("Spfy Customer No.");
        Customer.Get(NpEcStore."Spfy Customer No.");
    end;

    internal procedure ResolveCustomer(var Store: Record "NPR NpEc Store"; Email: Text; Phone: Text; BillingCity: Text; BillingAdd1: Text; BillingAdd2: Text; CountryCode: Code[10]; PostCode: Text; ShopifyCustomerID: Text[30]; CustomerName: Text; var Customer: Record Customer; var SpfyStoreCustomerLink: Record "NPR Spfy Store-Customer Link")
    begin
        if TryCreateCustomer(Store, Email, Phone, BillingCity, BillingAdd1, BillingAdd2, CountryCode, PostCode, Customer, ShopifyCustomerID, CustomerName, SpfyStoreCustomerLink) then
            exit;

        GetFallbackCustomer(Store, CountryCode, PostCode, Customer);
    end;

    local procedure ShouldUpdateCustomerFromShopify(Link: Record "NPR Spfy Store-Customer Link"; Email: Text; Phone: text; FirstName: Text; LastName: text): Boolean
    begin
        if (Link."E-Mail" <> Email) and (Email <> '') then
            exit(true);
        if (Link."Phone No." <> Phone) and (Phone <> '') then
            exit(true);
        if Link."First Name" <> FirstName then
            exit(true);
        if Link."Last Name" <> LastName then
            exit(true);

        exit(false);
    end;

    internal procedure GetGLSetup()
    begin
        if not GLSetupRetrived then
            GLSetup.Get();
        GLSetupRetrived := true;
    end;

    local procedure SetRetailVoucher(SalesHeader: Record "Sales Header"; OrderLine: JsonToken; var SalesLine: Record "Sales Line"; IsNpGiftCard: Boolean; VoucherType: Record "NPR NpRv Voucher Type"; PropertyDict: Dictionary of [Text, Text]; FulfillmentLineBuffer: Record "NPR Spfy Fulfillment Buffer"; var FulfillmEntryDetailBuffer: Record "NPR Spfy Fulfillm. Buf. Detail")
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        Voucher: Record "NPR NpRv Voucher";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        SpfySuspendVouchRefVal: Codeunit "NPR Spfy Suspend Vouch.Ref.Val";
        VoucherMgt: Codeunit "NPR NpRv Voucher Mgt.";
    begin
        DeleteUnpostedVoucherLines(SalesLine);

        if not (FulfillmentLineBuffer."Gift Card" or IsNpGiftCard) then
            exit;

        NpRvSalesLine.Init();
        NpRvSalesLine.Id := CreateGuid();
        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Sales Document";
        NpRvSalesLine."Document Type" := SalesLine."Document Type";
        NpRvSalesLine."Document No." := SalesLine."Document No.";
        NpRvSalesLine."Document Line No." := SalesLine."Line No.";
        NpRvSalesLine."External Document No." := SalesHeader."NPR External Order No.";
        NpRvSalesLine."Voucher Type" := VoucherType.Code;
        NpRvSalesLine.Type := NpRvSalesLine.Type::"Top-up";
        NpRvSalesLine.Description := CopyStr(SalesLine.Description, 1, MaxStrLen(NpRvSalesLine.Description));
        NpRvSalesLine."Spfy Initiated in Shopify" := not IsNpGiftCard;
        // What Shopify booked the card at in the shop currency, tied to the unit price it belongs to so an edited line falls back to conversion.
        NpRvSalesLine."Spfy Amount (Store Currency)" := JsonHelper.GetJDecimal(OrderLine, 'price_set.shop_money.amount', false);
        if NpRvSalesLine."Spfy Amount (Store Currency)" <> 0 then begin
            NpRvSalesLine."Spfy Store Currency Code" := SpfyPaymentGatewayHdlr.TranslateCurrencyCode(JsonHelper.GetJText(OrderLine, 'price_set.shop_money.currency_code', false));
            NpRvSalesLine."Spfy Captured Unit Price" := SalesLine."Unit Price";
        end;
        NpRvSalesLine.Validate("Customer No.", SalesHeader."Sell-to Customer No.");
        UpdateVoucherRecipient(PropertyDict, IsNpGiftCard, NpRvSalesLine);
        NpRvSalesLine.Insert(true);

        FulfillmEntryDetailBuffer.SetRange("Parent Entry No.", FulfillmentLineBuffer."Entry No.");
        FulfillmEntryDetailBuffer.SetFilter("Gift Card ID", '<>%1', '');
        if not FulfillmEntryDetailBuffer.FindSet() then
            exit;
        repeat
            SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR NpRv Voucher", "NPR Spfy ID Type"::"Entry ID", FulfillmEntryDetailBuffer."Gift Card ID", ShopifyAssignedID);
            if ShopifyAssignedID.FindLast() then
                Voucher.Get(ShopifyAssignedID."BC Record ID")
            else begin
                BindSubscription(SpfySuspendVouchRefVal);
                VoucherMgt.InitVoucher(VoucherType, '', FulfillmEntryDetailBuffer."Gift Card Reference No.", 0DT, true, Voucher);
                UnbindSubscription(SpfySuspendVouchRefVal);
                SpfyAssignedIDMgt.AssignShopifyID(Voucher.RecordId(), "NPR Spfy ID Type"::"Entry ID", FulfillmEntryDetailBuffer."Gift Card ID", false);
            end;

            NpRvSalesDocMgt.InsertNpRVSalesLineReference(NpRvSalesLine, Voucher);
        until FulfillmEntryDetailBuffer.Next() = 0;
    end;

    internal procedure DeleteUnpostedVoucherLines(SalesLine: Record "Sales Line")
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
    begin
        NpRvSalesLine.SetRange("Document Source", NpRvSalesLine."Document Source"::"Sales Document");
        NpRvSalesLine.SetRange("Document Type", SalesLine."Document Type");
        NpRvSalesLine.SetRange("Document No.", SalesLine."Document No.");
        NpRvSalesLine.SetRange("Document Line No.", SalesLine."Line No.");
        NpRvSalesLine.SetRange(Posted, false);
        if not NpRvSalesLine.IsEmpty() then
            NpRvSalesLine.DeleteAll(true);
    end;

    local procedure OrderLineIsGiftCard(OrderLine: JsonToken; PropertyDict: Dictionary of [Text, Text]; var IsNPGiftCard: Boolean): Boolean
    var
        SpfyOrderApiHelper: Codeunit "NPR Spfy Order ApiHelper";
        PropertyValue: Text;
    begin
        IsNPGiftCard := false;
        if JsonHelper.GetJBoolean(OrderLine, 'gift_card', false) then
            exit(true);
        if PropertyDict.Get('is_giftcard', PropertyValue) then
            IsNPGiftCard := SpfyOrderApiHelper.IsGiftCardPropertyValue(PropertyValue);
        exit(IsNPGiftCard);
    end;

    internal procedure GetOrderLineProperties(OrderLine: JsonToken; var PropertyDict: Dictionary of [Text, Text]; PropertObjName: text; PropertyKey: text): Boolean
    var
        OrderLineProperties: JsonToken;
        OrderLineProperty: JsonToken;
        PropertyName: Text;
        PropertyValue: Text;
    begin
        Clear(PropertyDict);
        if not JsonHelper.GetJsonToken(OrderLine, PropertObjName, OrderLineProperties) or not OrderLineProperties.IsArray() then
            exit(false);
        foreach OrderLineProperty in OrderLineProperties.AsArray() do begin
            PropertyName := JsonHelper.GetJText(OrderLineProperty, PropertyKey, false).TrimStart('_');
            if PropertyName <> '' then begin
                PropertyValue := JsonHelper.GetJText(OrderLineProperty, 'value', false);
                AddPropertyToDict(PropertyName, PropertyValue, PropertyDict);
            end;
        end;
    end;

    local procedure AddPropertyToDict(PropertyName: Text; PropertyValue: Text; var PropertyDict: Dictionary of [Text, Text])
    var
        Properties: JsonToken;
        PropertyKeys: List of [Text];
        PropertyKey: Text;
    begin
        if PropertyValue = '' then
            exit;
        if PropertyName.ToLower() = 'json_data' then begin
            Properties.ReadFrom(PropertyValue);
            if Properties.IsObject() then begin
                PropertyKeys := Properties.AsObject().Keys();
                foreach PropertyKey in PropertyKeys do begin
                    PropertyValue := JsonHelper.GetJText(Properties, PropertyKey, false);
                    AddPropertyToDict(PropertyKey, PropertyValue, PropertyDict);
                end;
                exit;
            end;
        end;

        PropertyName := AdjustPropertyName(PropertyName);
        if not PropertyDict.ContainsKey(PropertyName) then
            PropertyDict.Add(PropertyName, PropertyValue);
    end;

    local procedure AdjustPropertyName(PropertyName: Text): Text
    begin
        case PropertyName.ToLower() of
            'recipient email':
                exit('recipient_email');
            'recipient name':
                exit('recipient_name');
            'template suffix':
                exit('template_suffix');
            'send on':
                exit('send_on');
            else
                exit(PropertyName.ToLower());
        end;
    end;

    internal procedure GetVoucherType(ShopifyStoreCode: Code[20]; PropertyDict: Dictionary of [Text, Text]; var VoucherType: Record "NPR NpRv Voucher Type")
    var
        ShopifyStore: Record "NPR Spfy Store";
        PropertyValue: Text;
        VoucherTypeCode: Code[20];
    begin
        if PropertyDict.Get('np_voucher_type', PropertyValue) then
            VoucherTypeCode := CopyStr(PropertyValue, 1, MaxStrLen(VoucherTypeCode));
        if (VoucherTypeCode = '') or not VoucherType.Get(VoucherTypeCode) then begin
            ShopifyStore.Get(ShopifyStoreCode);
            ShopifyStore.TestField("Voucher Type (Sold at Shopify)");
            VoucherType.Get(ShopifyStore."Voucher Type (Sold at Shopify)");
        end;
        VoucherType.TestField("Account No.");
    end;

    internal procedure UpdateVoucherRecipient(PropertyDict: Dictionary of [Text, Text]; IsNpGiftCard: Boolean; var NpRvSalesLine: Record "NPR NpRv Sales Line")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        PropertyKey: Text;
        PropertyValue: Text;
    begin
        VoucherType.Get(NpRvSalesLine."Voucher Type");
        NpRvSalesLine."Spfy Send from Shopify" := IsNpGiftCard and not VoucherType."Spfy Send Vouchers from BC";
        NpRvSalesLine."Spfy Liquid Template Suffix" := '';
        NpRvSalesLine."Spfy Send on" := 0DT;

        foreach PropertyKey in PropertyDict.Keys() do begin
            PropertyValue := PropertyDict.Get(PropertyKey);
            if PropertyValue <> '' then
                case PropertyKey of
                    'recipient_email':
                        NpRvSalesLine."Spfy Recipient E-mail" := CopyStr(PropertyValue, 1, MaxStrLen(NpRvSalesLine."Spfy Recipient E-mail"));
                    'recipient_name':
                        NpRvSalesLine."Spfy Recipient Name" := CopyStr(PropertyValue, 1, MaxStrLen(NpRvSalesLine."Spfy Recipient Name"));
                    'message':
                        NpRvSalesLine."Voucher Message" := CopyStr(PropertyValue, 1, MaxStrLen(NpRvSalesLine."Voucher Message"));
                    'template_suffix':
                        NpRvSalesLine."Spfy Liquid Template Suffix" := CopyStr(PropertyValue, 1, MaxStrLen(NpRvSalesLine."Spfy Liquid Template Suffix"));
                    'send_on':
                        if Evaluate(NpRvSalesLine."Spfy Send on", PropertyValue, 9) then;
                end;
        end;

        if (IsNpGiftCard and VoucherType."Spfy Send Vouchers from BC") then begin
            if (NpRvSalesLine."Spfy Recipient Name".Trim() <> '') then
                NpRvSalesLine."Name" := CopyStr(NpRvSalesLine."Spfy Recipient Name".Trim(), 1, MaxStrLen(NpRvSalesLine."Name"));
            if (NpRvSalesLine."Spfy Recipient E-mail".Trim() <> '') then
                NpRvSalesLine."E-mail" := CopyStr(NpRvSalesLine."Spfy Recipient E-mail".Trim(), 1, MaxStrLen(NpRvSalesLine."E-mail"));
        end;

        if IsNpGiftCard then
            NpRvSalesLine.UpdateIsSendViaEmail();
    end;

    local procedure InsertSalesLineShipmentFee(ShippingLine: JsonToken; SalesHeader: Record "Sales Header"; ForPosting: Boolean; var LastLineNo: Integer)
    var
        SalesLine: Record "Sales Line";
        xSalesLine: Record "Sales Line";
        ShipmentMapping: Record "NPR Magento Shipment Mapping";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SalesLineType: Enum "Sales Line Type";
        LineDiscountAmount: Decimal;
        ShipmentFee: Decimal;
        ShippingLineID: Text[30];
        ShipmentFeeTitle: Text;
        ExistingLineFound: Boolean;
        DeliveryLocationId: Code[50];
    begin
        ShipmentFee := JsonHelper.GetJDecimal(ShippingLine, 'price_set.presentment_money.amount', false);
        if ShipmentFee <= 0 then
            exit;

        FindShipmentMapping(ShippingLine, ShipmentMapping, DeliveryLocationId);
        ShipmentMapping.TestField("Shipment Fee No.");
        ShipmentFeeTitle := JsonHelper.GetJText(ShippingLine, 'title', false);

        ShippingLineID := GetOrderID(ShippingLine);

        ExistingLineFound := FindExistingSalesLine(SalesHeader."Document Type", ShippingLineID, SalesLine);
        if not ExistingLineFound then begin
            LastLineNo += 10000;
            SalesLine.Init();
            SalesLine."Document Type" := SalesHeader."Document Type";
            SalesLine."Document No." := SalesHeader."No.";
            SalesLine."Line No." := LastLineNo;
            SalesLine.Insert(true);
            SpfyAssignedIDMgt.AssignShopifyID(SalesLine.RecordId(), "NPR Spfy ID Type"::"Entry ID", ShippingLineID, false);
        end;
        xSalesLine := SalesLine;

        case ShipmentMapping."Shipment Fee Type" of
            ShipmentMapping."Shipment Fee Type"::"Charge (Item)":
                SalesLineType := SalesLine.Type::"Charge (Item)";
            ShipmentMapping."Shipment Fee Type"::"Fixed Asset":
                SalesLineType := SalesLine.Type::"Fixed Asset";
            ShipmentMapping."Shipment Fee Type"::"G/L Account":
                SalesLineType := SalesLine.Type::"G/L Account";
            ShipmentMapping."Shipment Fee Type"::Item:
                SalesLineType := SalesLine.Type::Item;
            ShipmentMapping."Shipment Fee Type"::Resource:
                SalesLineType := SalesLine.Type::Resource;
        end;
        if ExistingLineFound then begin
            SalesLine.TestField(Type, SalesLineType);
            SalesLine.TestField("No.", ShipmentMapping."Shipment Fee No.");
        end else begin
            SalesLine.Validate(Type, SalesLineType);
            SalesLine.Validate("No.", ShipmentMapping."Shipment Fee No.");
        end;

        if SalesLine.Quantity <> 1 then
            SalesLine.Validate(Quantity, 1);
        if ForPosting then
            SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity")
        else
            SalesLine.Validate("Qty. to Ship", 0);
        if SalesLine."Unit Price" <> ShipmentFee then
            SalesLine.Validate("Unit Price", ShipmentFee);
        LineDiscountAmount := CalcLineDiscountAmount(ShippingLine, SalesLine);
        if SalesLine."Line Discount Amount" <> LineDiscountAmount then
            SalesLine.validate("Line Discount Amount", LineDiscountAmount);
        if ShipmentFeeTitle <> '' then begin
            SalesLine.Description := CopyStr(ShipmentFeeTitle, 1, MaxStrLen(SalesLine.Description));
            SalesLine."Description 2" := CopyStr(ShipmentFeeTitle, MaxStrLen(SalesLine.Description) + 1, MaxStrLen(SalesLine."Description 2"));
        end;
        if Format(xSalesLine) <> Format(SalesLine) then
            SalesLine.Modify(true);

        SpfyIntegrationEvents.OnAfterUpsertSalesLineShipmentFee(SalesHeader, SalesLine, not ExistingLineFound, xSalesLine, LastLineNo);
    end;

    procedure InsertPaymentLines(ShopifyStoreCode: Code[20]; Order: JsonToken; var SalesHeader: Record "Sales Header")
    var
        NcTask: Record "NPR Nc Task";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        Handled: Boolean;
    begin
        SpfyIntegrationEvents.OnBeforeInsertPaymentLines(ShopifyStoreCode, Order, SalesHeader, Handled);
        if not Handled then
            if SpfyIntegrationMgt.CreatePmtLinesOnOrderImport(ShopifyStoreCode) then begin
                Clear(NcTask);
                NcTask."Record ID" := SalesHeader.RecordId();
                NcTask."Record Value" := CopyStr(SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID"), 1, MaxStrLen(NcTask."Record Value"));
                NcTask."Store Code" := ShopifyStoreCode;
                SpfyCapturePayment.GetTransactionsAndUpdatePmtLines(NcTask, true);
            end;

        Handled := false;
        SpfyIntegrationEvents.OnAfterInsertPaymentLines(ShopifyStoreCode, Order, SalesHeader, Handled);
    end;

    local procedure CalcLineDiscountAmount(OrderLine: JsonToken; SalesLine: Record "Sales Line") LineDiscountAmount: Decimal
    var
        Discount: JsonToken;
        Discounts: JsonToken;
        OriginalOrderQty: Decimal;
    begin
        LineDiscountAmount := 0;
        if OrderLine.SelectToken('discount_allocations', Discounts) and Discounts.IsArray() then
            foreach Discount in Discounts.AsArray() do
                LineDiscountAmount += JsonHelper.GetJDecimal(Discount, 'amount_set.presentment_money.amount', false);

        if LineDiscountAmount = 0 then
            exit;

        OriginalOrderQty := JsonHelper.GetJDecimal(OrderLine, 'quantity', false);
        if (SalesLine.Quantity < OriginalOrderQty) and (OriginalOrderQty <> 0) then
            LineDiscountAmount := LineDiscountAmount / OriginalOrderQty * SalesLine.Quantity;
    end;

    internal procedure FindLocationMapping(NpEcStore: Record "NPR NpEc Store"; var LocationMapping: Record "NPR Spfy Location Mapping"; CountryCode: Text; PostCode: Text)
    begin
        LocationMapping.SetRange("Store Code", NpEcStore.Code);
        LocationMapping.SetRange("Country/Region Code", CountryCode);
        LocationMapping.SetFilter("From Post Code", '..%1', PostCode);
        LocationMapping.SetFilter("To Post Code", '%1|%2..', '', PostCode);
        LocationMapping.SetFilter("Location Code", '<>%1', '');
        if LocationMapping.IsEmpty() then
            LocationMapping.SetFilter("Country/Region Code", '%1|%2', '', CountryCode);
        if LocationMapping.FindFirst() then
            exit;

        NpEcStore.TestField(LocationCode);
        Clear(LocationMapping);
        LocationMapping."Location Code" := NpEcStore.LocationCode;
    end;

    internal procedure InsertComments(Order: JsonToken; SalesHeader: Record "Sales Header")
    var
        RecordLink: Record "Record Link";
        RecordLinkMgt: Codeunit "Record Link Management";
        CommentLine: Text;
        LinkID: Integer;
    begin
        CommentLine := JsonHelper.GetJText(Order, 'note', false);
        if CommentLine = '' then
            exit;
        LinkID := SalesHeader.AddLink('', SalesHeader."No.");
        RecordLink.Get(LinkID);
        RecordLink.Type := RecordLink.Type::Note;
        RecordLink."User ID" := SpfyIntegrationMgt.DataProcessingHandlerID(true);
        RecordLinkMgt.WriteNote(RecordLink, CommentLine);
        RecordLink.Modify(true);
    end;

    local procedure SkipLine(OrderLine: JsonToken): Boolean
    var
        Handled: Boolean;
        Skip: Boolean;
        FulfilledTok: Label 'fulfilled', Locked = true, Comment = 'Do not translate!';
    begin
        SpfyIntegrationEvents.OnCheckIfSkipLine(OrderLine, Skip, Handled);
        if not Handled then
            Skip :=
                (LowerCase(JsonHelper.GetJText(OrderLine, 'fulfillment_status', false)) <> FulfilledTok) and
                (JsonHelper.GetJDecimal(OrderLine, 'fulfillable_quantity', true) = 0);
        exit(Skip);
    end;

    local procedure MustUpsertLine(SalesHeader: Record "Sales Header"; Order: JsonToken; OrderLine: JsonToken): Boolean
    var
        SalesLine: Record "Sales Line";
        OrderLineID: Text[30];
    begin
        if not SkipLine(OrderLine) then
            exit(true);
        OrderLineID := GetOrderID(OrderLine);
        // Units in an open or pending fulfillment are in transit, not refunded: leave the line alone.
        if LineHasFulfillmentInFlight(Order, OrderLineID) then
            exit(false);
        // A skipped line already on the order is still sized from Shopify, or it keeps a quantity nobody will ship.
        exit(FindExistingSalesLine(SalesHeader."Document Type", OrderLineID, SalesLine));
    end;

    local procedure LineHasFulfillmentInFlight(Order: JsonToken; OrderLineID: Text[30]): Boolean
    var
        Fulfillment: JsonToken;
        FulfillmentLine: JsonToken;
        FulfillmentLines: JsonToken;
        Fulfillments: JsonToken;
        FulfillmentStatus: Text;
    begin
        if not (Order.SelectToken('fulfillments', Fulfillments) and Fulfillments.IsArray()) then
            exit(false);
        foreach Fulfillment in Fulfillments.AsArray() do begin
            FulfillmentStatus := LowerCase(JsonHelper.GetJText(Fulfillment, 'status', false));
            if (FulfillmentStatus = 'open') or (FulfillmentStatus = 'pending') then
                if Fulfillment.SelectToken('line_items', FulfillmentLines) and FulfillmentLines.IsArray() then
                    foreach FulfillmentLine in FulfillmentLines.AsArray() do
                        if JsonHelper.GetJText(FulfillmentLine, 'id', false) = OrderLineID then
                            exit(true);
        end;
        exit(false);
    end;

    procedure PostOrder(var SalesHeader: Record "Sales Header"): Boolean
    var
        SalesPost: Codeunit "Sales-Post";
        WebPostDateCheck: Codeunit "NPR Web Post Date Check";
    begin
        if not CheckThereAreLinesToPost(SalesHeader) then
            exit(false);

        WebPostDateCheck.UpdatePostingDateIfWebOrder(SalesHeader);

        SalesHeader.Ship := true;
        SalesHeader.Invoice := true;
        SalesPost.Run(SalesHeader);
        exit(true);
    end;

    local procedure ClearQtyToShipAndInvoice(SalesHeader: Record "Sales Header"; var LastLineNo: Integer)
    var
        SalesLine: Record "Sales Line";
    begin
        LastLineNo := 0;
        ApplySalesLineFilter(SalesHeader, SalesLine);
        if SalesLine.IsEmpty() then
            exit;

        SalesLine.SuspendStatusCheck(true);
        SalesLine.FindSet(true);
        repeat
            SalesLine."Qty. to Ship" := 0;
            SalesLine."Qty. to Ship (Base)" := 0;
            SalesLine."Qty. to Invoice" := 0;
            SalesLine."Qty. to Invoice (Base)" := 0;
            SalesLine.Modify(true);
        until SalesLine.Next() = 0;
        LastLineNo := Round(SalesLine."Line No.", 10000, '<');
    end;

    internal procedure SetMaxQtyToShipAndInvoice(SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
        SalesSetup: Record "Sales & Receivables Setup";
    begin
        if SalesSetup.Get() then
            if SalesSetup."Default Quantity to Ship" = SalesSetup."Default Quantity to Ship"::Blank then
                exit;

        ApplySalesLineFilter(SalesHeader, SalesLine);
        if SalesLine.IsEmpty() then
            exit;

        SalesLine.SuspendStatusCheck(true);
        SalesLine.FindSet(true);
        repeat
            SalesLine.Validate("Qty. to Ship", SalesLine."Outstanding Quantity");
            SalesLine.Modify(true);
        until SalesLine.Next() = 0;
        Commit();
    end;

    internal procedure CheckThereAreLinesToPost(SalesHeader: Record "Sales Header"): Boolean
    var
        SalesLine: Record "Sales Line";
    begin
        ApplySalesLineFilter(SalesHeader, SalesLine);
        SalesLine.FilterGroup(-1);
        SalesLine.SetFilter("Qty. to Ship", '<>%1', 0);
        SalesLine.SetFilter("Qty. to Invoice", '<>%1', 0);
        SalesLine.FilterGroup(0);
        exit(not SalesLine.IsEmpty());
    end;

    local procedure ApplySalesLineFilter(SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line")
    begin
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
    end;

    internal procedure FindExistingSalesLine(DocumentType: Enum "Sales Document Type"; OrderLineID: Text[30]; var SalesLine: Record "Sales Line"): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        ExistingLineFound: Boolean;
    begin
        // A Return Order line carries the Shopify id of the order line it returns, so only a line of the document type being imported counts.
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Line", "NPR Spfy ID Type"::"Entry ID", OrderLineID, ShopifyAssignedID);
        if ShopifyAssignedID.Find('+') then
            repeat
                if SalesLine.Get(ShopifyAssignedID."BC Record ID") then
                    ExistingLineFound := SalesLine."Document Type" = DocumentType
                else
                    ShopifyAssignedID.Delete(true);
            until ExistingLineFound or (ShopifyAssignedID.Next(-1) = 0);

        exit(ExistingLineFound);
    end;

    local procedure GetDeliveryLocationID(ShippingLineCode: Code[50]; ShippingMethodId: Text[50]) DeliveryLocationID: Code[50]
    var
        ReplaceCharacterPosition: Integer;
    begin
        if (ShippingLineCode = '') or (ShippingLineCode = '') then
            exit;
        ReplaceCharacterPosition := StrPos(ShippingLineCode, '*');
        if ReplaceCharacterPosition = 0 then
            exit;
#pragma warning disable AA0139
        DeliveryLocationID := CopyStr(ShippingMethodId, ReplaceCharacterPosition);
#pragma warning restore AA0139
    end;

    local procedure FunctionCallOnNonTempVarErr(ProcedureName: Text)
    begin
        SpfyIntegrationMgt.FunctionCallOnNonTempVarErr(StrSubstNo('[Codeunit::NPR Spfy Order Mgt.(%1)].%2', CurrCodeunitID(), ProcedureName));
    end;

    local procedure CurrCodeunitID(): Integer
    begin
        exit(Codeunit::"NPR Spfy Order Mgt.");
    end;

    internal procedure HandleClickCollectOrder(ShopifyStoreCode: Code[20]; SalesHeader: Record "Sales Header")
    var
        NpCsWorkflow: Record "NPR NpCs Workflow";
        NpCsStore: Record "NPR NpCs Store";
        NpCsDocument: Record "NPR NpCs Document";
        NpCsCollectMgt: Codeunit "NPR NpCs Collect Mgt.";
    begin
        if CheckIfClickCollectOrder(ShopifyStoreCode, SalesHeader, NpCsStore, NpCsWorkflow) then begin
            NpCsCollectMgt.InitSendToStoreDocument(SalesHeader, NpCsStore, NpCsWorkflow, NpCsDocument);
            UpdateNotificationsAndRunWorkflow(SalesHeader, NpCsDocument);
        end;
    end;

    local procedure CheckIfClickCollectOrder(ShopifyStoreCode: Code[20]; SalesHeader: Record "Sales Header"; var NpCsStore: Record "NPR NpCs Store"; var NpCsWorkflow: Record "NPR NpCs Workflow"): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        if SalesHeader."NPR Spfy Collect Store" = '' then
            exit(false);
        if not NpCsStore.Get(SalesHeader."NPR Spfy Collect Store") then
            exit(false);

        ShopifyStore.Get(ShopifyStoreCode);
        ShopifyStore.TestField("Spfy C&C Order Workflow Code");
        NpCsWorkflow.Get(ShopifyStore."Spfy C&C Order Workflow Code");

        exit(true);
    end;

    local procedure UpdateNotificationsAndRunWorkflow(SalesHeader: Record "Sales Header"; var NpCsDocument: Record "NPR NpCs Document")
    var
        NpCsWorkflowMgt: Codeunit "NPR NpCs Workflow Mgt.";
        PaymentLines: Record "NPR Magento Payment Line";
    begin
        NpCsDocument."Customer No." := SalesHeader."Sell-to Customer No.";
        NpCsDocument."Salesperson Code" := SalesHeader."Salesperson Code";
        NpCsDocument."From Store Code" := NpCsDocument."To Store Code";
        NpCsDocument."To Document Type" := NpCsDocument."To Document Type"::Order;
        NpCsDocument."Customer E-mail" := SalesHeader."NPR Bill-to E-mail";
        NpCsDocument."Notify Customer via E-mail" := NpCsDocument."Customer E-mail" <> '';
        NpCsDocument."Customer Phone No." := SalesHeader."NPR Bill-to Phone No.";
        NpCsDocument."Notify Customer via Sms" := SalesHeader."NPR Bill-to Phone No." <> '';
        if not NpCsDocument."Notify Customer via Sms" then
            NpCsDocument."Notify Customer via E-mail" := true;

        PaymentLines.SetRange("Document No.", SalesHeader."No.");
        PaymentLines.SetRange("Document Type", PaymentLines."Document Type"::Order);
        PaymentLines.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLines.CalcSums(Amount);
        NpCsDocument."Prepaid Amount" := PaymentLines.Amount;
        NpCsDocument.Modify(true);

        NpCsWorkflowMgt.ScheduleRunWorkflow(NpCsDocument);
    end;

    internal procedure GetNumericId(GlobalId: Text) ShopifyId: Text[30]
    var
        FullShopifyId: Text;
        ShopifyIdLbl: Label 'Shopify Id';
    begin
        FullShopifyId := SpfyIntegrationMgt.RemoveUntil(GlobalId, '/');
        ValidateMaxLength(FullShopifyId, MaxStrLen(ShopifyId), ShopifyIdLbl);
        ShopifyId := CopyStr(FullShopifyId, 1, MaxStrLen(ShopifyId));
    end;

#if BC18 or BC19 or BC20 or BC21
    [EventSubscriber(ObjectType::Table, Database::"Sales Line", 'OnAfterCopyFromItem', '', true, false)]
#else
    [EventSubscriber(ObjectType::Table, Database::"Sales Line", OnAfterCopyFromItem, '', true, false)]
#endif
    local procedure CopyAdditionalDataFromItem(var SalesLine: Record "Sales Line"; Item: Record Item)
    begin
        SalesLine.Validate("Purchasing Code", Item."NPR Purchasing Code");
    end;

#if not (BC18 or BC19)
#if BC20 or BC21
    [EventSubscriber(ObjectType::Table, Database::"Sales Header", 'OnBeforeUpdateSellToEmail', '', false, false)]
#else
    [EventSubscriber(ObjectType::Table, Database::"Sales Header", OnBeforeUpdateSellToEmail, '', false, false)]
#endif
    local procedure SupressConfirmEmptyEmailQst(var SalesHeader: Record "Sales Header"; Contact: Record Contact; var IsHandled: Boolean)
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        // A Shopify order is stamped with its Entry ID, a Shopify return with its Return ID.
        if SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Entry ID") = '' then
            if SpfyAssignedIDMgt.GetAssignedShopifyID(SalesHeader.RecordId(), "NPR Spfy ID Type"::"Return ID") = '' then
                exit;
        SalesHeader.Validate("Sell-to E-Mail", Contact."E-Mail");
        IsHandled := true;
    end;
#endif
}
#endif