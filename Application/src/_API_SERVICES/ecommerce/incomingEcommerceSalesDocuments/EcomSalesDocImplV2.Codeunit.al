#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248609 "NPR Ecom Sales Doc Impl V2"
{
    Access = Internal;

    var
        SpfyEcomSalesDocPrcssr: Codeunit "NPR Spfy Event Log DocProcessr";
        DimMgt: Codeunit DimensionManagement;
        IsShopifyDocument: Boolean;
        CustomerModeCreationErrorLbl: Label 'Customer Create is not allowed when Customer Update Mode is %1';

    procedure Process(var EcomSalesHeader: Record "NPR Ecom Sales Header") Success: Boolean
    var
        SalesHeader: Record "Sales Header";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        IncEcomSalesWebhook: Codeunit "NPR Inc Ecom Sales Webhooks";
    begin
        //lock table
        EcomSalesHeader.ReadIsolation := EcomSalesHeader.ReadIsolation::UpdLock;
        EcomSalesHeader.Get(EcomSalesHeader.RecordId);

        IsShopifyDocument := SpfyEcomSalesDocPrcssr.IsShopifyDocument(EcomSalesHeader);

        CheckIfDocumentCanBeProcessed(EcomSalesHeader);
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        EcomSalesHeader."Created Date" := 0D;
        EcomSalesHeader."Created Time" := 0T;
        EcomSalesHeader."Posting Retry Count" := 0;
        EcomSalesHeader."Last Posting Retry At" := 0DT;
        EcomSalesHeader.Modify();

        InsertSalesDocument(EcomSalesHeader, SalesHeader);

        Success := true;

        case EcomSalesHeader."Document Type" of
            EcomSalesHeader."Document Type"::Order:
                IncEcomSalesWebhook.OnSalesOrderCreated(SalesHeader.SystemId, SalesHeader."External Document No.", SalesHeader."NPR External Order No.", SalesHeader."NPR Inc Ecom Sale Id");
            EcomSalesHeader."Document Type"::"Return Order":
                IncEcomSalesWebhook.OnSalesReturnOrderCreated(SalesHeader.SystemId, SalesHeader."External Document No.", SalesHeader."NPR External Order No.", SalesHeader."NPR Inc Ecom Sale Id");
        end;

        // A failed post must not fail the conversion: the document is created, and a retry would fail as already created.
        PostEcomSalesDoc(EcomSalesHeader, SalesHeader);
        EcomSalesDocImplEvents.OnAfterProcess(EcomSalesHeader, Success);
    end;

    [CommitBehavior(CommitBehavior::Error)]
    local procedure InsertSalesDocument(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header") Success: Boolean
    var
        IncEcomSalesHeader: Record "NPR Inc Ecom Sales Header";
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        IncEcomSalesDocImplEvents: Codeunit "NPR IncEcomSalesDocImplEvents";
        ReleaseSalesDoc: Codeunit "Release Sales Document";
    begin
        if not IncEcomSalesDocSetup.Get() then
            IncEcomSalesDocSetup.Init();

        InsertSalesHeader(EcomSalesHeader, SalesHeader);
        InsertSalesLines(EcomSalesHeader, SalesHeader);
        TransferCapturedPayments(EcomSalesHeader, SalesHeader);
        InsertPaymentLines(EcomSalesHeader, SalesHeader);
        InsertCommentLines(EcomSalesHeader, SalesHeader);
        if EcomSalesHeader."Document Type" = EcomSalesHeader."Document Type"::Order then
            UpdateExtCouponReservations(EcomSalesHeader, SalesHeader);

        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.FinalizeSalesOrder(SalesHeader, EcomSalesHeader);
        //this event is here just for backwards compatiblity it should not be used.
        IncEcomSalesDocImplEvents.OnProcessBeforeRelease(IncEcomSalesHeader, SalesHeader);
        EcomSalesDocImplEvents.OnProcessBeforeRelease(EcomSalesHeader, SalesHeader);

        if (IncEcomSalesDocSetup."Release Sale Ord After Prc" and (SalesHeader."Document Type" = SalesHeader."Document Type"::Order)) or
           (IncEcomSalesDocSetup."Release Sale Ret Ord After Prc" and (SalesHeader."Document Type" = SalesHeader."Document Type"::"Return Order"))
        then
            if not IsShopifyDocument then
                ReleaseSalesDoc.PerformManualRelease(SalesHeader)
            else
                if SpfyEcomSalesDocPrcssr.CheckIfShouldReleaseOrder(EcomSalesHeader) then
                    ReleaseSalesDoc.PerformManualRelease(SalesHeader);

        Success := true;

        EcomSalesDocImplEvents.OnAfterInsertSalesDocument(EcomSalesHeader, SalesHeader, Success)
    end;

    local procedure InsertSalesHeader(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header");
    var
        Customer: Record Customer;
        ShipmentMapping: Record "NPR Magento Shipment Mapping";
        PaymentMapping: Record "NPR Magento Payment Mapping";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        EcomDocManualSubs: Codeunit "NPR Ecom Doc Manual Subs";
        LocationCode: Code[10];
        RecordRef: RecordRef;
        PaymentMethodCodeUpdated: Boolean;
        IsShopifyOrder: Boolean;
    begin
        if not IsShopifyDocument then begin
            BindSubscription(EcomDocManualSubs);
            InsertCustomer(EcomSalesHeader, Customer);
            UnbindSubscription(EcomDocManualSubs);
        end else
            Customer.Get(EcomSalesHeader."Sell-to Customer No.");

        SalesHeader.Init();
        case EcomSalesHeader."Document Type" of
            EcomSalesHeader."Document Type"::Order:
                SalesHeader."Document Type" := SalesHeader."Document Type"::Order;
            EcomSalesHeader."Document Type"::"Return Order":
                SalesHeader."Document Type" := SalesHeader."Document Type"::"Return Order";
        end;

        SalesHeader."No." := '';


        SalesHeader."NPR External Order No." := EcomSalesHeader."External No.";
        SalesHeader."External Document No." := EcomSalesHeader."External Document No.";
        if SalesHeader."External Document No." = '' then
            SalesHeader."External Document No." := SalesHeader."NPR External Order No.";

        if SalesHeader."Document Type" = SalesHeader."Document Type"::Order then
            SalesHeader."Your Reference" := EcomSalesHeader."Your Reference";
        EcomSalesDocImplEvents.OnAfterPopulateGeneralSalesHeaderInformation(EcomSalesHeader, SalesHeader);
        SalesHeader.Insert(true);

        //Checked before the validate: the platform blocked customer errors quote Customer."No.", which the
        //customer mapping may have derived from a personal identifier such as the phone no.
        CheckCustomerNotBlocked(Customer, SalesHeader."Document Type");

        SalesHeader.Validate("Sell-to Customer No.", Customer."No.");
        PopulateSalesHeaderSellToNameFromEcomSalesHeader(EcomSalesHeader, SalesHeader);
        SalesHeader."Sell-to Address" := EcomSalesHeader."Sell-to Address";
        SalesHeader."Sell-to Address 2" := EcomSalesHeader."Sell-to Address 2";
        SalesHeader."Sell-to Post Code" := EcomSalesHeader."Sell-to Post Code";
        SalesHeader."Sell-to County" := EcomSalesHeader."Sell-to County";
        SalesHeader."Sell-to City" := EcomSalesHeader."Sell-to City";
        SalesHeader."Sell-to Country/Region Code" := EcomSalesHeader."Sell-to Country Code";
        SalesHeader."Sell-to Contact" := EcomSalesHeader."Sell-to Contact";

        SalesHeader."Sell-to Phone No." := EcomSalesHeader."Sell-to Phone No.";

        RecordRef.GetTable(SalesHeader);

        //"OIOUBL-Sell-to Contact Phone No."
        SetFieldText(RecordRef, 13635, EcomSalesHeader."Sell-to Phone No.");
        //"OIOUBL-Sell-to Contact E-Mail"
        SetFieldText(RecordRef, 13637, EcomSalesHeader."Sell-to Email");
        //"OIOUBL-GLN"
        SetFieldText(RecordRef, 13630, EcomSalesHeader."Sell-to EAN");
        RecordRef.SetTable(SalesHeader);

        SalesHeader."NPR Bill-to Phone No." := EcomSalesHeader."Sell-to Invoice Phone No.";
        SalesHeader."Bill-to Name" := SalesHeader."Sell-to Customer Name";
        SalesHeader."Bill-to Name 2" := SalesHeader."Sell-to Customer Name 2";
        SalesHeader."Bill-to Address" := SalesHeader."Sell-to Address";
        SalesHeader."Bill-to Address 2" := SalesHeader."Sell-to Address 2";
        SalesHeader."Bill-to Post Code" := SalesHeader."Sell-to Post Code";
        SalesHeader."Bill-to City" := SalesHeader."Sell-to City";
        SalesHeader."Bill-to Contact" := SalesHeader."Sell-to Contact";
        SalesHeader."Bill-to Contact No." := SalesHeader."Sell-to Contact No.";
        SalesHeader."Bill-to Country/Region Code" := SalesHeader."Sell-to Country/Region Code";
        SalesHeader."Bill-to County" := SalesHeader."Sell-to County";
        SalesHeader."NPR Bill-to E-mail" := EcomSalesHeader."Sell-to Email";

        if EcomSalesHeader."Sell-to Invoice Email" <> '' then
            SalesHeader."NPR Bill-to E-mail" := EcomSalesHeader."Sell-to Invoice Email";

        SalesHeader."Ship-to Name" := SalesHeader."Sell-to Customer Name";
        SalesHeader."Ship-to Name 2" := SalesHeader."Sell-to Customer Name 2";
        SalesHeader."Ship-to Address" := SalesHeader."Sell-to Address";
        SalesHeader."Ship-to Address 2" := SalesHeader."Sell-to Address 2";
        SalesHeader."Ship-to Post Code" := SalesHeader."Sell-to Post Code";
        SalesHeader."Ship-to City" := SalesHeader."Sell-to City";
        SalesHeader."Ship-to Country/Region Code" := SalesHeader."Sell-to Country/Region Code";
        SalesHeader."Ship-to Contact" := SalesHeader."Sell-to Contact";
        SalesHeader."Ship-to County" := SalesHeader."Sell-to County";


        SalesHeader."Prices Including VAT" := not EcomSalesHeader."Price Excl. VAT";

        if IncomingSalesHeaderHasShipmentInformation(EcomSalesHeader) then begin
            PopulateSalesHeaderShipToNameFromEcomSalesHeader(EcomSalesHeader, SalesHeader);
            SalesHeader."Ship-to Address" := EcomSalesHeader."Ship-to Address";
            SalesHeader."Ship-to Address 2" := EcomSalesHeader."Ship-to Address 2";
            SalesHeader."Ship-to Post Code" := EcomSalesHeader."Ship-to Post Code";
            SalesHeader."Ship-to County" := EcomSalesHeader."Ship-to County";
            SalesHeader."Ship-to City" := EcomSalesHeader."Ship-to City";
            SalesHeader."Ship-to Country/Region Code" := EcomSalesHeader."Ship-to Country Code";
            SalesHeader."Ship-to Contact" := EcomSalesHeader."Ship-to Contact";
#if not (BC23 or BC24)
            if EcomSalesHeader."Ship-to Phone No." <> '' then
                SalesHeader."Ship-to Phone No." := EcomSalesHeader."Ship-to Phone No.";
#endif
        end else begin
            SalesHeader."Ship-to Name" := SalesHeader."Sell-to Customer Name";
            SalesHeader."Ship-to Name 2" := SalesHeader."Sell-to Customer Name 2";
            SalesHeader."Ship-to Address" := EcomSalesHeader."Sell-to Address";
            SalesHeader."Ship-to Address 2" := EcomSalesHeader."Sell-to Address 2";
            SalesHeader."Ship-to Post Code" := EcomSalesHeader."Sell-to Post Code";
            SalesHeader."Ship-to County" := EcomSalesHeader."Sell-to County";
            SalesHeader."Ship-to City" := EcomSalesHeader."Sell-to City";
            SalesHeader."Ship-to Country/Region Code" := EcomSalesHeader."Sell-to Country Code";
            SalesHeader."Ship-to Contact" := EcomSalesHeader."Sell-to Contact";
        end;

        SalesHeader.Validate("Salesperson Code", Customer."Salesperson Code");

        LocationCode := EcomSalesDocUtils.GetSalesLocationCode(EcomSalesHeader);
        if LocationCode <> '' then
            SalesHeader.Validate("Location Code", LocationCode);

        if EcomSalesHeader."Shipment Method Code" <> '' then begin
            ShipmentMapping.SetRange("External Shipment Method Code", EcomSalesHeader."Shipment Method Code");
            ShipmentMapping.FindFirst();

            SalesHeader.Validate("Shipment Method Code", ShipmentMapping."Shipment Method Code");
            SalesHeader.Validate("Shipping Agent Code", ShipmentMapping."Shipping Agent Code");
            SalesHeader.Validate("Shipping Agent Service Code", ShipmentMapping."Shipping Agent Service Code");
            SalesHeader."NPR Delivery Location" := EcomSalesHeader."Shipment Service";
        end;

        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.RefreshShopifySalesHeaderShipmentAndLocationFields(SalesHeader, EcomSalesHeader, ShipmentMapping);
        IsShopifyOrder := IsShopifyDocument and (EcomSalesHeader."Document Type" = EcomSalesHeader."Document Type"::Order);
        if (SalesHeader."Payment Method Code" = '') or IsShopifyOrder then begin
            Clear(PaymentMethodCodeUpdated);

            EcomSalesPmtLine.Reset();
            EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
            EcomSalesPmtLine.SetRange("Payment Method Type", EcomSalesPmtLine."Payment Method Type"::"Payment Method");
            EcomSalesPmtLine.SetLoadFields("External Payment Method Code", "External Payment Type", "External Payment Gateway", "Card Brand");
            if EcomSalesPmtLine.FindSet() then
                repeat
                    PaymentMapping.Reset();
                    PaymentMapping.SetRange("External Payment Method Code", EcomSalesPmtLine."External Payment Method Code");
                    PaymentMapping.SetRange("External Payment Type", EcomSalesPmtLine."External Payment Type");
                    if not PaymentMapping.FindFirst() then
                        if IsShopifyOrder then
                            SpfyEcomSalesDocPrcssr.GetShopifyOrderPaymentMapping(EcomSalesHeader, EcomSalesPmtLine, PaymentMapping)
                        else begin
                            PaymentMapping.SetRange("External Payment Type");
                            PaymentMapping.FindFirst();
                        end;
                    if (PaymentMapping."Payment Method Code" <> '') then begin
                        SalesHeader.Validate("Payment Method Code", PaymentMapping."Payment Method Code");
                        PaymentMethodCodeUpdated := true;
                    end;
                until (EcomSalesPmtLine.Next() = 0) or PaymentMethodCodeUpdated
            else
                if IsShopifyOrder then
                    SpfyEcomSalesDocPrcssr.SetPaymentMethodFromPendingManualSale(SalesHeader, EcomSalesHeader);
        end;
        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.RefreshShopifySalesHeaderPostingDate(SalesHeader, EcomSalesHeader);

        SalesHeader.Validate("Currency Code", EcomSalesHeader."Currency Code");
        if SalesHeader."Document Type" = SalesHeader."Document Type"::Order then
            if SalesHeader."Currency Code" <> '' then begin
                if EcomSalesHeader."Currency Exchange Rate" > 0 then
                    SalesHeader.Validate("Currency Factor", EcomSalesHeader."Currency Exchange Rate");
            end;
        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.KeepShopifySalesHeaderCurrencyFactor(SalesHeader, EcomSalesHeader);

        if EcomSalesHeader."Language Code" <> '' then
            SalesHeader.Validate("Language Code", EcomSalesHeader."Language Code");

        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.AssignShopifyIDAndRefreshShopifySalesHeaderDimensions(SalesHeader, EcomSalesHeader);

        SalesHeader."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        EcomSalesDocImplEvents.OnInsertSalesHeaderBeforeFinalizeSalesHeader(EcomSalesHeader, SalesHeader);

        if EcomSalesHeader."Dimension Set ID" <> 0 then begin
            SalesHeader."Dimension Set ID" := MergeEcomDimSetID(SalesHeader."Dimension Set ID", EcomSalesHeader."Dimension Set ID");
            DimMgt.UpdateGlobalDimFromDimSetID(SalesHeader."Dimension Set ID", SalesHeader."Shortcut Dimension 1 Code", SalesHeader."Shortcut Dimension 2 Code");
        end;

        SalesHeader.Modify(true);

        EcomSalesHeader."Created Doc No." := SalesHeader."No.";
        EcomSalesHeader.Modify(true);

        EcomSalesDocImplEvents.OnAfterInsertSalesHeader(EcomSalesHeader, SalesHeader);
    end;

    // Combines two dimension sets into one. Order matters: later entries in the array replace
    // earlier ones per dimension code, so the ecom set passed second wins any conflict.
    local procedure MergeEcomDimSetID(BaseDimSetID: Integer; EcomDimSetID: Integer): Integer
    var
        DimSetIDArr: array[10] of Integer;
        ShortcutDim1Code: Code[20];
        ShortcutDim2Code: Code[20];
    begin
        DimSetIDArr[1] := BaseDimSetID;
        DimSetIDArr[2] := EcomDimSetID;
        exit(DimMgt.GetCombinedDimensionSetID(DimSetIDArr, ShortcutDim1Code, ShortcutDim2Code));
    end;

    // Merges the ecom line's dimensions onto the sales line created from it: the ecom line wins
    // where both carry the same dimension code, everything else is combined. Must be called last
    // in each insert path - every Validate can recreate the default dimensions and would discard
    // this, and running after the BeforeFinalize event keeps a subscriber's work intact.
    local procedure ApplyEcomSalesLineDimensions(EcomSalesLine: Record "NPR Ecom Sales Line"; var SalesLine: Record "Sales Line")
    begin
        if EcomSalesLine."Dimension Set ID" = 0 then
            exit;
        SalesLine."Dimension Set ID" := MergeEcomDimSetID(SalesLine."Dimension Set ID", EcomSalesLine."Dimension Set ID");
        DimMgt.UpdateGlobalDimFromDimSetID(SalesLine."Dimension Set ID", SalesLine."Shortcut Dimension 1 Code", SalesLine."Shortcut Dimension 2 Code");
    end;

    //Mirrors Customer.CheckBlockedCustOnDocs for the Shipment = false, Transaction = false call that the
    //Sell-to Customer No. validate makes, privacy first and in the same order, so a value-free label is
    //raised wherever the platform would raise one quoting Customer."No.".
    local procedure CheckCustomerNotBlocked(Customer: Record Customer; DocumentType: Enum "Sales Document Type")
    var
        CustomerBlockedErr: Label 'The %1 assigned to this order is blocked (%2 = %3).', Comment = '%1 = Customer table caption, %2 = Blocked field caption, %3 = the Blocked value';
        CustomerPrivacyBlockedErr: Label 'The %1 assigned to this order is blocked for privacy (%2).', Comment = '%1 = Customer table caption, %2 = Privacy Blocked field caption';
        IsBlocked: Boolean;
    begin
        if Customer."Privacy Blocked" then
            Error(CustomerPrivacyBlockedErr, Customer.TableCaption(), Customer.FieldCaption("Privacy Blocked"));

        case Customer.Blocked of
            Customer.Blocked::All:
                IsBlocked := true;
            Customer.Blocked::Invoice,
            Customer.Blocked::Ship:
                IsBlocked := DocumentType = DocumentType::Order;
        end;

        if IsBlocked then
            Error(CustomerBlockedErr, Customer.TableCaption(), Customer.FieldCaption(Blocked), Format(Customer.Blocked));
    end;

    local procedure InsertCustomer(EcomSalesHeader: Record "NPR Ecom Sales Header"; var Customer: Record Customer) Success: Boolean
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        UpdateContFromCust: Codeunit "CustCont-Update";
        NewCustomer: Boolean;
        CustomerUpdateHandled: Boolean;
        ConfigTemplateCode: Code[10];
        CustomerTemplateCode: Code[20];
        VATBusPostingGroupCode: Code[20];
        CustomerNoInUseErr: Label 'A %1 with the number derived from the order already exists.', Comment = '%1 = Customer table caption';
    begin
        if not IncEcomSalesDocSetup.Get() then
            Clear(IncEcomSalesDocSetup);

        if GetContactCustomer(EcomSalesHeader."Sell-to Customer No.", Customer) then
            exit;

        NewCustomer := not GetCustomer(EcomSalesHeader, Customer);

        EcomSalesDocImplEvents.OnAfterDecideNewCustomer(EcomSalesHeader, Customer, NewCustomer);

        EcomSalesDocUtils.GetCustomerTemplateAndConfigCode(EcomSalesHeader, CustomerTemplateCode, ConfigTemplateCode);

        if NewCustomer then begin
            if not (IncEcomSalesDocSetup."Customer Update Mode" in [IncEcomSalesDocSetup."Customer Update Mode"::"Create and Update", IncEcomSalesDocSetup."Customer Update Mode"::Create]) then
                Error(CustomerModeCreationErrorLbl, IncEcomSalesDocSetup."Customer Update Mode");


            InitCustomer(EcomSalesHeader, Customer);

            Customer."NPR External Customer No." := EcomSalesHeader."Sell-to Customer No.";

            InitCustomerFromTemplate(Customer, CustomerTemplateCode);

            //Conditional insert rather than a read first: the platform duplicate key error quotes
            //Customer."No.", which the customer mapping may have derived from a personal identifier such as
            //the phone no., and a separate read would leave a window for a concurrent import deriving the
            //same number to lose the race to it.
            if not Customer.Insert(true) then
                Error(CustomerNoInUseErr, Customer.TableCaption());

            Customer."Post Code" := EcomSalesHeader."Sell-to Post Code";
            Customer."Country/Region Code" := EcomSalesHeader."Sell-to Country Code";

            UpdateCustomerFromTemplates(Customer, CustomerTemplateCode, ConfigTemplateCode);
        end;

        EcomSalesDocImplEvents.OnBeforeHandleCustomerUpdateMode(EcomSalesHeader, CustomerTemplateCode, VATBusPostingGroupCode, IncEcomSalesDocSetup, Customer, NewCustomer, CustomerUpdateHandled);

        if not CustomerUpdateHandled then
            case IncEcomSalesDocSetup."Customer Update Mode" of
                IncEcomSalesDocSetup."Customer Update Mode"::Create:
                    if not NewCustomer then
                        exit;
                IncEcomSalesDocSetup."Customer Update Mode"::None:
                    exit;
            end;

        Customer."Post Code" := EcomSalesHeader."Sell-to Post Code";
        Customer."Country/Region Code" := EcomSalesHeader."Sell-to Country Code";


        PopulateCustomerNameFromEcomSalesHeader(EcomSalesHeader, Customer);
        Customer.Address := EcomSalesHeader."Sell-to Address";
        Customer."Address 2" := EcomSalesHeader."Sell-to Address 2";
        Customer."Post Code" := EcomSalesHeader."Sell-to Post Code";
        Customer.County := EcomSalesHeader."Sell-to County";
        Customer.City := EcomSalesHeader."Sell-to City";
        Customer."Country/Region Code" := EcomSalesHeader."Sell-to Country Code";
        Customer.Contact := EcomSalesHeader."Sell-to Contact";
        // The stored address is normalised, so overwriting on a casing-only difference would lower-case the card.
        if LowerCase(Customer."E-Mail") <> EcomSalesHeader."Sell-to Email" then
            Customer."E-Mail" := EcomSalesHeader."Sell-to Email";
        Customer."Phone No." := EcomSalesHeader."Sell-to Phone No.";
        Customer.GLN := EcomSalesHeader."Sell-to EAN";
        if Customer.GLN <> '' then begin
            if Customer.Contact = '' then
                Customer.Contact := 'X';
        end;

        Customer."VAT Registration No." := EcomSalesHeader."Sell-to VAT Registration No.";
        Customer."Prices Including VAT" := not EcomSalesHeader."Price Excl. VAT";

        EcomSalesDocImplEvents.OnInsertCustomerBeforeFinalizeCustomer(EcomSalesHeader, NewCustomer, Customer);
        Customer.Modify(true);

        UpdateContFromCust.OnModify(Customer);

        Success := true;
    end;

    local procedure InitCustomer(EcomSalesHeader: Record "NPR Ecom Sales Header"; var Customer: Record Customer)
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        if not IncEcomSalesDocSetup.Get() then
            IncEcomSalesDocSetup.Init();

        Customer.Init();
        Customer."No." := '';
        case IncEcomSalesDocSetup."Customer Mapping" of
            IncEcomSalesDocSetup."Customer Mapping"::"Customer No.":
                Customer."No." := EcomSalesHeader."Sell-to Customer No.";
            IncEcomSalesDocSetup."Customer Mapping"::"Phone No. to Customer No.":
                Customer."No." := EcomSalesHeader."Sell-to Phone No.";
        end;

        EcomSalesDocImplEvents.OnAfterInitCustomer(EcomSalesHeader, Customer);
    end;

    local procedure GetContactCustomer(ContactNo: Code[20]; var Customer: Record Customer) Found: Boolean
    var
        Contact: Record Contact;
        ContactBusinessRelation: Record "Contact Business Relation";
    begin
        if not Contact.Get(ContactNo) then
            exit;

        ContactBusinessRelation.SetRange("Contact No.", Contact."Company No.");
        ContactBusinessRelation.SetRange("Link to Table", ContactBusinessRelation."Link to Table"::Customer);
        ContactBusinessRelation.SetFilter("No.", '<>%1', '');
        ContactBusinessRelation.SetLoadFields("No.");
        if not ContactBusinessRelation.FindFirst() then
            exit;

        Found := Customer.Get(ContactBusinessRelation."No.");
    end;

    local procedure GetCustomer(EcomSalesHeader: Record "NPR Ecom Sales Header"; var Customer: Record Customer) Found: Boolean
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
    begin
        if not IncEcomSalesDocSetup.Get() then
            IncEcomSalesDocSetup.Init();

        Clear(Customer);

        // A blank e-mail or phone is not looked up: its filter would only match cards with that
        // field blank, and the found-record checks reject those anyway.
        case IncEcomSalesDocSetup."Customer Mapping" of
            IncEcomSalesDocSetup."Customer Mapping"::"E-mail":
                if EcomSalesHeader."Sell-to Email" <> '' then begin
                    EcomSalesDocUtils.SetCustomerEmailFilter(Customer, EcomSalesHeader."Sell-to Email");
                    Found := EcomSalesDocUtils.FindCustomerPreferNotBlocked(Customer, EcomSalesHeader."Document Type") and (Customer."E-Mail" <> '');
                end;
            IncEcomSalesDocSetup."Customer Mapping"::"Phone No.":
                if EcomSalesHeader."Sell-to Phone No." <> '' then begin
                    Customer.SetRange("Phone No.", EcomSalesHeader."Sell-to Phone No.");
                    Found := EcomSalesDocUtils.FindCustomerPreferNotBlocked(Customer, EcomSalesHeader."Document Type") and (Customer."Phone No." <> '');
                end;
            IncEcomSalesDocSetup."Customer Mapping"::"E-mail AND Phone No.":
                if (EcomSalesHeader."Sell-to Email" <> '') and (EcomSalesHeader."Sell-to Phone No." <> '') then begin
                    EcomSalesDocUtils.SetCustomerEmailFilter(Customer, EcomSalesHeader."Sell-to Email");
                    Customer.SetRange("Phone No.", EcomSalesHeader."Sell-to Phone No.");
                    Found := EcomSalesDocUtils.FindCustomerPreferNotBlocked(Customer, EcomSalesHeader."Document Type") and (Customer."E-Mail" <> '') and (Customer."Phone No." <> '');
                end;
            IncEcomSalesDocSetup."Customer Mapping"::"E-mail OR Phone No.":
                begin
                    if EcomSalesHeader."Sell-to Email" <> '' then begin
                        EcomSalesDocUtils.SetCustomerEmailFilter(Customer, EcomSalesHeader."Sell-to Email");
                        Found := EcomSalesDocUtils.FindCustomerPreferNotBlocked(Customer, EcomSalesHeader."Document Type") and (Customer."E-Mail" <> '');
                        if Found then
                            exit;
                        Customer.SetRange("E-Mail");
                    end;
                    if EcomSalesHeader."Sell-to Phone No." <> '' then begin
                        Customer.SetRange("Phone No.", EcomSalesHeader."Sell-to Phone No.");
                        Found := EcomSalesDocUtils.FindCustomerPreferNotBlocked(Customer, EcomSalesHeader."Document Type") and (Customer."Phone No." <> '');
                    end;
                end;
            IncEcomSalesDocSetup."Customer Mapping"::"Customer No.":
                begin
                    if EcomSalesHeader."Sell-to Customer No." = '' then
                        exit;
                    Found := Customer.Get(EcomSalesHeader."Sell-to Customer No.");
                end;
            IncEcomSalesDocSetup."Customer Mapping"::"Phone No. to Customer No.":
                begin
                    if EcomSalesHeader."Sell-to Phone No." = '' then
                        exit;
                    Found := Customer.Get(EcomSalesHeader."Sell-to Phone No.");
                end;
        end;
    end;

    local procedure SetFieldText(var RecRef: RecordRef; FieldNo: Integer; Value: Text)
    var
        "Field": Record "Field";
        FieldObsolete: Record "Field";
        RecRefObsolete: RecordRef;
        FieldRef: FieldRef;
        FieldRefObsolete: FieldRef;
    begin
        if not Field.Get(RecRef.Number, FieldNo) then
            exit;

        RecRefObsolete.GetTable(Field);
        if FieldObsolete.Get(RecRefObsolete.Number, 25) then begin
            FieldRefObsolete := RecRefObsolete.Field(25);
            if Format(FieldRefObsolete.Value, 0, 2) <> '0' then
                exit;
        end;
        FieldRef := RecRef.Field(FieldNo);
        FieldRef.Value := Value;
    end;

    local procedure IncomingSalesHeaderHasShipmentInformation(EcomSalesHeader: Record "NPR Ecom Sales Header") HasShipmentInformation: Boolean
    var
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        HasShipmentInformation := (EcomSalesHeader."Ship-to Address" <> '') or
                                  (EcomSalesHeader."Ship-to Address 2" <> '') or
                                  (EcomSalesHeader."Ship-to City" <> '') or
                                  (EcomSalesHeader."Ship-to Contact" <> '') or
                                  (EcomSalesHeader."Ship-to Country Code" <> '') or
                                  (EcomSalesHeader."Ship-to County" <> '') or
                                  (EcomSalesHeader."Ship-to Name" <> '') or
                                  (EcomSalesHeader."Ship-to Post Code" <> '');

        EcomSalesDocImplEvents.OnAfterIncomingSalesHeaderHasShipmentInformation(EcomSalesHeader, HasShipmentInformation);
    end;


    local procedure InsertSalesLines(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        SaleLine: Record "Sales Line";
        ClearNonInventoryLocation: Boolean;
    begin
        EcomSalesLine.Reset();
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if not EcomSalesLine.FindSet() then
            exit;

        if IsShopifyDocument then
            ClearNonInventoryLocation := SpfyEcomSalesDocPrcssr.IsSetLocationFromFulfillment(EcomSalesHeader);
        repeat
            Clear(SaleLine);
            case EcomSalesLine.Type of
                EcomSalesLine.Type::Item:
                    InsertSalesLineItem(EcomSalesHeader, SalesHeader, EcomSalesLine, SaleLine);
                EcomSalesLine.Type::Comment:
                    InsertSalesLineComment(EcomSalesHeader, SalesHeader, EcomSalesLine, SaleLine);
                EcomSalesLine.Type::"Shipment Fee":
                    InsertSalesLineShipmentFee(EcomSalesHeader, SalesHeader, EcomSalesLine, SaleLine);
                EcomSalesLine.Type::Voucher:
                    InsertSalesLineVoucher(EcomSalesHeader, SalesHeader, EcomSalesLine, SaleLine);
            end;
            if IsShopifyDocument then begin
                SpfyEcomSalesDocPrcssr.AssignShopifyIdToSalesLine(SaleLine, EcomSalesLine);
                if ClearNonInventoryLocation then
                    SpfyEcomSalesDocPrcssr.ClearLocationOnNonInventoryLine(SaleLine);
            end;
        until EcomSalesLine.Next() = 0;
    end;

    local procedure InsertSalesLineItem(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; var SalesLine: Record "Sales Line")
    var
        ItemVariant: Record "Item Variant";
        EcomSalesDocCrtImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        ItemNo: Code[20];
        VariantCode: Code[10];
        ItemDoesntExistErrorLbl: Label 'Item %1 in %2 does not exist.', Comment = '%1 - external no., %2 - inc sales line record id';
    begin
        if EcomSalesLine.Type <> EcomSalesLine.Type::Item then
            exit;

        if not EcomSalesDocUtils.GetItemNoAndVariantNoFromEcomSalesLine(EcomSalesLine, ItemNo, VariantCode) then
            Error(ItemDoesntExistErrorLbl, EcomSalesLine."No.", Format(EcomSalesLine.RecordId));

        if not ItemVariant.Get(ItemNo, VariantCode) then
            Clear(ItemVariant);

        SalesLine.Init();
        SalesLine."Document Type" := SalesHeader."Document Type";
        SalesLine."Document No." := SalesHeader."No.";
        SalesLine."Line No." := EcomSalesDocUtils.GetInternalSalesDocumentLastLineNo(SalesHeader) + 10000;
        SalesLine.Insert(true);

        SalesLine.Validate(Type, SalesLine.Type::Item);
        SalesLine.Validate("No.", ItemNo);
        PopulateSalesLineDescriptionFromEcomSalesLine(EcomSalesLine, SalesLine);

        SalesLine."Variant Code" := VariantCode;
        if (VariantCode <> '') and (SalesLine."Description 2" = '') then
            SalesLine."Description 2" := CopyStr(ItemVariant.Description, 1, MaxStrLen(SalesLine."Description 2"));

        if EcomSalesLine."Location Code" <> '' then
            SalesLine.Validate("Location Code", EcomSalesLine."Location Code")
        else
            if SalesHeader."Location Code" <> '' then
                SalesLine.Validate("Location Code", SalesHeader."Location Code");
        SalesLine.Validate(Quantity, EcomSalesLine.Quantity);

        if EcomSalesHeader."Document Type" = EcomSalesHeader."Document Type"::Order then
            if EcomSalesLine."Requested Delivery Date" <> 0D then
                SalesLine.Validate("Requested Delivery Date", EcomSalesLine."Requested Delivery Date");

        if EcomSalesLine."Unit of Measure Code" <> '' then
            SalesLine.Validate("Unit of Measure Code", EcomSalesLine."Unit of Measure Code");

        if EcomSalesLine."Unit Price" > 0 then
            SalesLine.Validate("Unit Price", EcomSalesLine."Unit Price")
        else
            SalesLine."Unit Price" := EcomSalesLine."Unit Price";
        SalesLine.Validate("VAT Prod. Posting Group");
        SalesLine.Validate("VAT %", EcomSalesLine."VAT %");

        if SalesLine."Unit Price" <> 0 then
            SalesLine.Validate("Line Amount", EcomSalesLine."Line Amount");

        SalesLine."NPR Inc Ecom Sales Line Id" := EcomSalesLine.SystemId;
        EcomSalesDocCrtImplEvents.OnInsertSalesLineItemBeforeFinalizeSalesLine(EcomSalesHeader, SalesHeader, EcomSalesLine, SalesLine);
        ApplyEcomSalesLineDimensions(EcomSalesLine, SalesLine);
        SalesLine.Modify(true);
    end;

    local procedure InsertSalesLineComment(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; var SalesLine: Record "Sales Line")
    var
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
    begin
        if EcomSalesLine.Type <> EcomSalesLine.Type::Comment then
            exit;

        SalesLine.Init();
        SalesLine."Document Type" := SalesHeader."Document Type";
        SalesLine."Document No." := SalesHeader."No.";
        SalesLine."Line No." := EcomSalesDocUtils.GetInternalSalesDocumentLastLineNo(SalesHeader) + 10000;
        SalesLine.Insert(true);
        SalesLine.Validate(Type, SalesLine.Type::" ");
        PopulateSalesLineDescriptionFromEcomSalesLine(EcomSalesLine, SalesLine);
        SalesLine."NPR Inc Ecom Sales Line Id" := EcomSalesLine.SystemId;
        EcomSalesDocImplEvents.OnInsertSalesLineCommentBeforeFinalizeSalesLine(EcomSalesHeader, SalesHeader, EcomSalesLine, SalesLine);
        ApplyEcomSalesLineDimensions(EcomSalesLine, SalesLine);
        SalesLine.Modify(true);
    end;

    local procedure InsertSalesLineShipmentFee(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; EcomEcomSalesLine: Record "NPR Ecom Sales Line"; var SalesLine: Record "Sales Line")
    var
        SalesCommentLine: Record "Sales Comment Line";
        ShipmentMapping: Record "NPR Magento Shipment Mapping";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
    begin
        if EcomEcomSalesLine.Type <> EcomEcomSalesLine.Type::"Shipment Fee" then
            exit;

        if (EcomEcomSalesLine.Quantity = 0) and (EcomEcomSalesLine."Line Amount" = 0) then begin
            InsertSalesLineShipmentFeeAsComment(EcomSalesHeader, SalesHeader, EcomEcomSalesLine, SalesCommentLine);
            exit;
        end;

        SalesLine.Init();
        SalesLine."Document Type" := SalesHeader."Document Type";
        SalesLine."Document No." := SalesHeader."No.";
        SalesLine."Line No." := EcomSalesDocUtils.GetInternalSalesDocumentLastLineNo(SalesHeader) + 10000;
        SalesLine.Insert(true);

        ShipmentMapping.SetRange("External Shipment Method Code", EcomEcomSalesLine."No.");
        ShipmentMapping.SetLoadFields("Shipment Fee Type", "Shipment Fee No.", Description);
        ShipmentMapping.FindFirst();

        case ShipmentMapping."Shipment Fee Type" of
            ShipmentMapping."Shipment Fee Type"::"G/L Account":
                SalesLine.Validate(Type, SalesLine.Type::"G/L Account");
            ShipmentMapping."Shipment Fee Type"::Item:
                SalesLine.Validate(Type, SalesLine.Type::Item);
            ShipmentMapping."Shipment Fee Type"::Resource:
                SalesLine.Validate(Type, SalesLine.Type::Resource);
            ShipmentMapping."Shipment Fee Type"::"Fixed Asset":
                SalesLine.Validate(Type, SalesLine.Type::"Fixed Asset");
            ShipmentMapping."Shipment Fee Type"::"Charge (Item)":
                SalesLine.Validate(Type, SalesLine.Type::"Charge (Item)");
            else
                EcomSalesDocImplEvents.OnInsertSalesLineShipmentFeeSelectShippingFee(EcomSalesHeader, SalesHeader, EcomEcomSalesLine, SalesLine, ShipmentMapping);
        end;

        SalesLine.Validate("No.", ShipmentMapping."Shipment Fee No.");
        if EcomEcomSalesLine.Quantity <> 0 then
            SalesLine.Validate(Quantity, EcomEcomSalesLine.Quantity);

        SalesLine.Validate("VAT %", EcomEcomSalesLine."VAT %");

        SalesLine.Validate("Unit Price", EcomEcomSalesLine."Unit Price");
        PopulateSalesLineDescriptionFromEcomSalesLine(EcomEcomSalesLine, SalesLine);

        if ShipmentMapping.Description <> '' then
            Salesline.Description := ShipmentMapping.Description;

        SalesLine."NPR Inc Ecom Sales Line Id" := EcomEcomSalesLine.SystemId;
        EcomSalesDocImplEvents.OnInsertSalesLineShipmentFeeBeforeFinalizeLine(EcomSalesHeader, SalesHeader, EcomEcomSalesLine, SalesLine);
        ApplyEcomSalesLineDimensions(EcomEcomSalesLine, SalesLine);
        SalesLine.Modify(true);
    end;

    local procedure InsertSalesLineVoucher(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; var SalesLine: Record "Sales Line")
    var
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        EcomSalesVoucherLink: Record "NPR Ecom Sales Voucher Link";
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvArchVoucher: Record "NPR NpRv Arch. Voucher";
        NpRvVoucherType: Record "NPR NpRv Voucher Type";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        LinkExists: Boolean;
        VoucherTypeCode: Code[20];
        VoucherDoesntExistErr: Label 'Voucher %1 doesn''t exist.', Comment = '%1 - voucher No.';
    begin
        if EcomSalesLine.Type <> EcomSalesLine.Type::Voucher then
            exit;

        EcomSalesVoucherLink.SetCurrentKey("Source System Id", "Source Line System Id");
        EcomSalesVoucherLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesVoucherLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        LinkExists := not EcomSalesVoucherLink.IsEmpty();

        if (not LinkExists) and (EcomSalesLine."No." = '') then
            exit;

        if LinkExists then begin
            EcomSalesVoucherLink.FindFirst();
            VoucherTypeCode := EcomSalesVoucherLink."Voucher Type";
        end else begin
            if not NpRvVoucher.Get(EcomSalesLine."No.") then begin
                NpRvArchVoucher.SetCurrentKey("Arch. No.");
                NpRvArchVoucher.SetRange("Arch. No.", EcomSalesLine."No.");
                if NpRvArchVoucher.IsEmpty() then
                    Error(VoucherDoesntExistErr, EcomSalesLine."No.");
            end;
            VoucherTypeCode := EcomSalesLine."Voucher Type";
        end;
        NpRvVoucherType.Get(VoucherTypeCode);

        SalesLine.Init();
        SalesLine."Document Type" := SalesHeader."Document Type";
        SalesLine."Document No." := SalesHeader."No.";
        SalesLine."Line No." := EcomSalesDocUtils.GetInternalSalesDocumentLastLineNo(SalesHeader) + 10000;
        SalesLine.Insert(true);

        SalesLine.Validate(Type, SalesLine.Type::"G/L Account");
        SalesLine.Validate("No.", NpRvVoucherType."Account No.");
        SalesLine.Description := CopyStr(StrSubstNo('%1 %2', ResolveLineDescriptor(EcomSalesLine, EcomSalesVoucherLink, LinkExists), NpRvVoucherType.Description), 1, MaxStrLen(SalesLine.Description));
        SalesLine.Validate(Quantity, EcomSalesLine.Quantity);
        SalesLine.Validate("VAT %", EcomSalesLine."VAT %");
        SalesLine.Validate("Unit Price", EcomSalesLine."Unit Price");
        if SalesLine."Unit Price" <> 0 then
            SalesLine.Validate("Line Amount", EcomSalesLine."Line Amount");
        SalesLine."NPR Inc Ecom Sales Line Id" := EcomSalesLine.SystemId;

        NpRvSalesLine.SetRange("Document Source", NpRvSalesLine."Document Source"::"Sales Document");
        NpRvSalesLine.SetRange("NPR Inc Ecom Sales Line Id", EcomSalesLine.SystemId);
        if NpRvSalesLine.FindSet() then
            repeat
                NpRvSalesLine."Document Type" := SalesLine."Document Type";
                NpRvSalesLine."Document No." := SalesLine."Document No.";
                NpRvSalesLine."Document Line No." := SalesLine."Line No.";
                NpRvSalesLine.Modify(true);
            until NpRvSalesLine.Next() = 0;

        EcomSalesDocImplEvents.OnInsertSalesLineVoucherBeforeFinalizeLine(EcomSalesHeader, SalesHeader, EcomSalesLine, SalesLine);
        ApplyEcomSalesLineDimensions(EcomSalesLine, SalesLine);
        SalesLine.Modify(true);
    end;

    local procedure ResolveLineDescriptor(EcomSalesLine: Record "NPR Ecom Sales Line"; var EcomSalesVoucherLink: Record "NPR Ecom Sales Voucher Link"; LinkExists: Boolean): Text
    var
        FirstReferenceNo: Text[50];
        LinkCount: Integer;
    begin
        if not LinkExists then
            exit(EcomSalesLine."Barcode No.");
        LinkCount := EcomSalesVoucherLink.Count();
        FirstReferenceNo := EcomSalesVoucherLink."Reference No.";
        if LinkCount = 1 then
            exit(FirstReferenceNo);
        exit(StrSubstNo('%1 +%2', FirstReferenceNo, LinkCount - 1));
    end;

    local procedure PopulateSalesLineDescriptionFromEcomSalesLine(EcomSalesLine: Record "NPR Ecom Sales Line"; var SalesLine: Record "Sales Line")
    begin
        if EcomSalesLine.Description = '' then
            exit;

        SalesLine.Description := CopyStr(EcomSalesLine.Description, 1, MaxStrLen(SalesLine.Description));
        if StrLen(EcomSalesLine.Description) > MaxStrLen(SalesLine.Description) then
            SalesLine."Description 2" := CopyStr(EcomSalesLine.Description, MaxStrLen(SalesLine.Description) + 1, MaxStrLen(SalesLine."Description 2"));
    end;

    local procedure PopulateSalesHeaderSellToNameFromEcomSalesHeader(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header")
    begin
        if EcomSalesHeader."Sell-to Name" = '' then
            exit;

        SalesHeader."Sell-to Customer Name" := CopyStr(EcomSalesHeader."Sell-to Name", 1, MaxStrLen(SalesHeader."Sell-to Customer Name"));
        if StrLen(EcomSalesHeader."Sell-to Name") > MaxStrLen(SalesHeader."Sell-to Customer Name") then
            SalesHeader."Sell-to Customer Name 2" := CopyStr(EcomSalesHeader."Sell-to Name", MaxStrLen(SalesHeader."Sell-to Customer Name") + 1, MaxStrLen(SalesHeader."Sell-to Customer Name 2"));
    end;

    local procedure PopulateSalesHeaderShipToNameFromEcomSalesHeader(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header")
    begin
        if EcomSalesHeader."Ship-to Name" = '' then
            exit;

        SalesHeader."Ship-to Name" := CopyStr(EcomSalesHeader."Ship-to Name", 1, MaxStrLen(SalesHeader."Ship-to Name"));
        if StrLen(EcomSalesHeader."Ship-to Name") > MaxStrLen(SalesHeader."Ship-to Name") then
            SalesHeader."Ship-to Name 2" := CopyStr(EcomSalesHeader."Ship-to Name", MaxStrLen(SalesHeader."Ship-to Name") + 1, MaxStrLen(SalesHeader."Ship-to Name 2"));
    end;

    local procedure PopulateCustomerNameFromEcomSalesHeader(EcomSalesHeader: Record "NPR Ecom Sales Header"; var Customer: Record Customer)
    begin
        if EcomSalesHeader."Sell-to Name" = '' then
            exit;

        Customer."Name" := CopyStr(EcomSalesHeader."Sell-to Name", 1, MaxStrLen(Customer."Name"));
        if StrLen(EcomSalesHeader."Sell-to Name") > MaxStrLen(Customer."Name") then
            Customer."Name 2" := CopyStr(EcomSalesHeader."Sell-to Name", MaxStrLen(Customer."Name") + 1, MaxStrLen(Customer."Name 2"));
    end;

    local procedure InsertSalesLineShipmentFeeAsComment(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; var SalesCommentLine: Record "Sales Comment Line")
    var
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
    begin
        SalesCommentLine.Init();
        SalesCommentLine."Document Type" := SalesHeader."Document Type";
        SalesCommentLine."No." := SalesHeader."No.";
        SalesCommentLine."Document Line No." := 0;
        SalesCommentLine."Line No." := EcomSalesDocUtils.GetInternalSalesDocumentCommentLastLineNo(SalesHeader);
        SalesCommentLine.Date := Today();
        SalesCommentLine.Comment := CopyStr(EcomSalesLine.Description, 1, MaxStrLen(SalesCommentLine.Comment));
        EcomSalesDocImplEvents.OnInsertSalesLineShipmentFeeAsCommentBeforeFinalizeComment(EcomSalesHeader, SalesHeader, EcomSalesLine, SalesCommentLine);
        SalesCommentLine.Insert(true);
    end;

    local procedure InsertPaymentLines(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        EcomSalesPmtLine.Reset();
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if not EcomSalesPmtLine.FindSet() then
            exit;

        repeat
            Clear(PaymentLine);
            case EcomSalesPmtLine."Payment Method Type" of
                EcomSalesPmtLine."Payment Method Type"::"Payment Method":
                    InsertPaymentLinePaymentMethod(EcomSalesHeader, SalesHeader, EcomSalesPmtLine, PaymentLine);
                EcomSalesPmtLine."Payment Method Type"::Voucher:
                    InsertPaymentLineVoucher(EcomSalesHeader, SalesHeader, EcomSalesPmtLine, PaymentLine);
                else
                    EcomSalesPmtLine.FieldError("Payment Method Type");
            end;
        until EcomSalesPmtLine.Next() = 0;
    end;

    local procedure TransferCapturedPayments(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
    begin
        EcomSalesPmtLine.Reset();
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesPmtLine.SetFilter("Captured Amount", '<>0');
        if not EcomSalesPmtLine.FindSet() then
            exit;

        repeat
            TransferCapturedPaymentLines(EcomSalesPmtLine, SalesHeader);
            if EcomSalesPmtLine."Payment Method Type" = EcomSalesPmtLine."Payment Method Type"::Voucher then
                TransferCapturedVoucherSalesLines(EcomSalesPmtLine, SalesHeader);
        until EcomSalesPmtLine.Next() = 0;
    end;

    local procedure InsertCommentLines(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        IncEcomSalesHeader: Record "NPR Inc Ecom Sales Header";
        RecordLinkManagement: Codeunit "Record Link Management";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        IncEcomSalesDocImplEvents: Codeunit "NPR IncEcomSalesDocImplEvents";
    begin
        RecordLinkManagement.CopyLinks(EcomSalesHeader, SalesHeader);
        //this event is here just for backwards compatability it should not be used
        IncEcomSalesDocImplEvents.OnAfterInsertCommentLines(IncEcomSalesHeader, SalesHeader);
        EcomSalesDocImplEvents.OnAfterInsertCommentLines(EcomSalesHeader, SalesHeader);
    end;

    local procedure InsertPaymentLinePaymentMethod(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; var PaymentLine: Record "NPR Magento Payment Line")
    var
        PaymentMapping: Record "NPR Magento Payment Mapping";
        PaymentMethod: Record "Payment Method";
        EcomSalesDocCrtImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        LoyaltyDiscountMngt: Codeunit "NPR NP Loyalty Discount Mgt";
        CardPaymentInstrumentTypeLbl: Label 'Card';
    begin
        if EcomSalesPmtLine."Payment Method Type" <> EcomSalesPmtLine."Payment Method Type"::"Payment Method" then
            exit;

        if EcomSalesPmtLine.Amount = 0 then
            exit;


        if EcomSalesPmtLine.Amount <= EcomSalesPmtLine."Captured Amount" then
            exit; // Payment already captured

        PaymentMapping.Reset();
        PaymentMapping.SetRange("External Payment Method Code", EcomSalesPmtLine."External Payment Method Code");
        PaymentMapping.SetRange("External Payment Type", EcomSalesPmtLine."External Payment Type");
        PaymentMapping.SetLoadFields("Allow Adjust Payment Amount", "Payment Gateway Code", "Payment Method Code", "Captured Externally");
        if not PaymentMapping.FindFirst() then begin
            PaymentMapping.SetRange("External Payment Type");
            PaymentMapping.FindFirst();
        end;

        PaymentMapping.TestField("Payment Method Code");
        PaymentMethod.Get(PaymentMapping."Payment Method Code");

        PaymentLine."Document Table No." := DATABASE::"Sales Header";
        PaymentLine."Document Type" := SalesHeader."Document Type";
        PaymentLine."Document No." := SalesHeader."No.";
        PaymentLine."Line No." := EcomSalesDocUtils.GetInternalSalesDocumentPaymentLastLineNo(SalesHeader) + 10000;
        PaymentLine.Description := CopyStr(PaymentMethod.Description + ' ' + SalesHeader."NPR External Order No.", 1, MaxStrLen(PaymentLine.Description));
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine."Account Type" := PaymentMethod."Bal. Account Type";
        PaymentLine."Account No." := PaymentMethod."Bal. Account No.";
        PaymentLine."No." := CopyStr(EcomSalesPmtLine."Payment Reference", 1, MaxStrLen(PaymentLine."No."));
        PaymentLine."Transaction ID" := EcomSalesPmtLine."Payment Reference";
        PaymentLine."Posting Date" := SalesHeader."Posting Date";
        PaymentLine."Source Table No." := DATABASE::"Payment Method";
        PaymentLine."Source No." := PaymentMethod.Code;
        PaymentLine.Amount := EcomSalesPmtLine.Amount - EcomSalesPmtLine."Captured Amount";
        PaymentLine."Requested Amount" := PaymentLine.Amount;
        PaymentLine."Allow Adjust Amount" := PaymentMapping."Allow Adjust Payment Amount";
        PaymentLine."Payment Gateway Code" := PaymentMapping."Payment Gateway Code";
        PaymentLine."Payment Gateway Shopper Ref." := EcomSalesPmtLine."PAR Token";
        PaymentLine."Payment Token" := EcomSalesPmtLine."PSP Token";
        PaymentLine."Expiry Date Text" := EcomSalesPmtLine."Card Expiry Date";
        PaymentLine.Brand := EcomSalesPmtLine."Card Brand";
        PaymentLine."Payment Instrument Type" := CopyStr(CardPaymentInstrumentTypeLbl, 1, MaxStrLen(PaymentLine."Payment Instrument Type"));
        PaymentLine."Masked PAN" := EcomSalesPmtLine."Masked Card Number";
#pragma warning disable AA0139
        if Strlen(PaymentLine."Masked PAN") >= 4 then
            PaymentLine."Card Summary" := CopyStr(PaymentLine."Masked PAN", Strlen(PaymentLine."Masked PAN") - 3)
        else
            PaymentLine."Card Summary" := PaymentLine."Masked PAN";
#pragma warning restore AA0139
        PaymentLine."Card Alias Token" := EcomSalesPmtLine."Card Alias Token";
        PaymentLine."NPR Inc Ecom Sales Pmt Line Id" := EcomSalesPmtLine.SystemId;
        PaymentLine."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        if PaymentMapping."Captured Externally" then
            PaymentLine."Date Captured" := GetDate(SalesHeader."Order Date", SalesHeader."Posting Date");

        if EcomSalesPmtLine."Points Payment" then
            PaymentLine."Points Payment" := true;

        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.RefreshShopifyPaymentLinePaymentMethodFields(PaymentLine, EcomSalesHeader, EcomSalesPmtLine);

        EcomSalesDocCrtImplEvents.OnInsertPaymentLinePaymentMethodBeforeFinalizeLine(EcomSalesHeader, SalesHeader, EcomSalesPmtLine, PaymentLine);
        PaymentLine.Insert(true);

        if EcomSalesPmtLine."Points Payment" then
            LoyaltyDiscountMngt.CreateDiscountSalesLine(PaymentLine, SalesHeader);
    end;

    local procedure TransferCapturedPaymentLines(EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        NewPaymentLine: Record "NPR Magento Payment Line";
        LoyaltyDiscountMngt: Codeunit "NPR NP Loyalty Discount Mgt";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"NPR Ecom Sales Header");
        PaymentLine.SetRange("Document No.", EcomSalesPmtLine."External Document No.");
        PaymentLine.SetRange("Document Type", EcomSalesPmtLine."Document Type");
        PaymentLine.SetRange("NPR Inc Ecom Sales Pmt Line Id", EcomSalesPmtLine.SystemId);
        if not PaymentLine.FindSet() then
            exit;

        repeat
            NewPaymentLine.Init();
            NewPaymentLine := PaymentLine;
            NewPaymentLine."Document Table No." := Database::"Sales Header";
            NewPaymentLine."Document Type" := SalesHeader."Document Type";
            NewPaymentLine."Document No." := SalesHeader."No.";
            NewPaymentLine.SystemId := PaymentLine.SystemId;
            If IsShopifyDocument then
                SpfyAssignedIDMgt.CopyAssignedShopifyID(PaymentLine.RecordId(), NewPaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID");
            PaymentLine.Delete();
            NewPaymentLine.Insert(false, true);
            if EcomSalesPmtLine."Points Payment" then
                LoyaltyDiscountMngt.CreateDiscountSalesLine(NewPaymentLine, SalesHeader);
        until PaymentLine.Next() = 0;
    end;

    local procedure TransferCapturedVoucherSalesLines(EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; SalesHeader: Record "Sales Header")
    var
        VoucherSalesLine: Record "NPR NpRv Sales Line";
    begin
        VoucherSalesLine.Reset();
        VoucherSalesLine.SetRange("NPR Inc Ecom Sales Pmt Line Id", EcomSalesPmtLine.SystemId);
        if VoucherSalesLine.FindSet() then
            repeat
                VoucherSalesLine."Document Type" := SalesHeader."Document Type";
                VoucherSalesLine."Document No." := SalesHeader."No.";
                VoucherSalesLine.Modify(true);
            until VoucherSalesLine.Next() = 0;
    end;

    local procedure UpdateExtCouponReservations(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header")
    var
        NpDcExtCouponReservation: Record "NPR NpDc Ext. Coupon Reserv.";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        NpDcExtCouponReservation.Reset();
        NpDcExtCouponReservation.SetRange("External Document No.", SalesHeader."NPR External Order No.");
        NpDcExtCouponReservation.SetRange("Document No.", '');
        if NpDcExtCouponReservation.IsEmpty then
            exit;

        NpDcExtCouponReservation.ModifyAll("Document Type", SalesHeader."Document Type");
        NpDcExtCouponReservation.ModifyAll("Document No.", SalesHeader."No.");

        EcomSalesDocImplEvents.OnAfterUpdateExtCouponReservations(EcomSalesHeader, SalesHeader);
    end;

    local procedure GetDate(Date1: Date; Date2: Date): Date
    begin
        if Date1 <> 0D then
            exit(Date1);
        if Date2 <> 0D then
            exit(Date2);
        exit(WorkDate());
    end;

    internal procedure UpdateSaleDocumentPostingStatusFromSalesHeader(SalesHeader: Record "Sales Header")
    begin
        UpdateSaleDocumentPostingStatusFromSalesHeader(SalesHeader, false);
    end;

    internal procedure UpdateSaleDocumentPostingStatusFromSalesHeader(SalesHeader: Record "Sales Header"; CommittedLinesOnly: Boolean)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SaleLine: Record "Sales Line";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        if not EcomSalesHeader.GetBySystemId(SalesHeader."NPR Inc Ecom Sale Id") then
            exit;

        if EcomSalesHeader."API Version Date" <> GetApiVersion() then
            exit;

        SaleLine.Reset();
        if CommittedLinesOnly then
            SaleLine.ReadIsolation := IsolationLevel::ReadCommitted;
        SaleLine.SetRange("Document Type", SalesHeader."Document Type");
        SaleLine.SetRange("Document No.", SalesHeader."No.");
        if SaleLine.IsEmpty then begin
            if EcomSalesHeader."Posting Status" <> EcomSalesHeader."Posting Status"::Invoiced then begin
                EcomSalesHeader."Posting Status" := EcomSalesHeader."Posting Status"::Invoiced;
                EcomSalesDocImplEvents.OnUpdateSalesDocumentPostingStatusFromSalesHeaderBeforeFinalizeUpdate(SalesHeader, EcomSalesHeader);
                EcomSalesHeader.Modify();
            end;
        end else begin
            if EcomSalesHeader."Posting Status" <> EcomSalesHeader."Posting Status"::"Partially Invoiced" then begin
                EcomSalesHeader."Posting Status" := EcomSalesHeader."Posting Status"::"Partially Invoiced";
                EcomSalesDocImplEvents.OnUpdateSalesDocumentPostingStatusFromSalesHeaderBeforeFinalizeUpdate(SalesHeader, EcomSalesHeader);
                EcomSalesHeader.Modify();
            end;
        end;

        SendWebhookPostedStatus(SalesHeader, EcomSalesHeader);
        EcomSalesDocImplEvents.OnAfterUpdateSalesDocumentPostingStatusFromSalesHeader(SalesHeader, EcomSalesHeader);

    end;

    local procedure UpdateSalesDocumentLinePostingInformationSalesInvoice(SalesInvLine: Record "Sales Invoice Line")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomSalesDocCrtImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        if not EcomSalesLine.GetBySystemId(SalesInvLine."NPR Inc Ecom Sales Line Id") then
            exit;

        EcomSalesHeader.SetLoadFields("Price Excl. VAT", "API Version Date", "Document Type");
        if not EcomSalesHeader.Get(EcomSalesLine."Document Entry No.") then
            exit;

        if (EcomSalesHeader."API Version Date" <> GetApiVersion()) then
            exit;

        if EcomSalesHeader."Document Type" <> EcomSalesHeader."Document Type"::Order then
            exit;

        EcomSalesLine."Invoiced Qty." += SalesInvLine.Quantity;
        if EcomSalesHeader."Price Excl. VAT" then
            EcomSalesLine."Invoiced Amount" += SalesInvLine.Amount
        else
            EcomSalesLine."Invoiced Amount" += SalesInvLine."Amount Including VAT";
        EcomSalesDocCrtImplEvents.OnUpdateSalesDocumentLinePostingInformationBeforeFinalizeRecordSalesInvoice(SalesInvLine, EcomSalesHeader, EcomSalesLine);
        EcomSalesLine.Modify();
    end;

    local procedure UpdateSalesDocumentLinePostingInformationSalesCreditMemo(SalesCrMemoLine: Record "Sales Cr.Memo Line")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        if not EcomSalesLine.GetBySystemId(SalesCrMemoLine."NPR Inc Ecom Sales Line Id") then
            exit;

        EcomSalesHeader.SetLoadFields("Price Excl. VAT", "API Version Date", "Document Type");
        if not EcomSalesHeader.Get(EcomSalesLine."Document Entry No.") then
            exit;

        if (EcomSalesHeader."API Version Date" <> GetApiVersion()) then
            exit;

        if EcomSalesHeader."Document Type" <> EcomSalesHeader."Document Type"::"Return Order" then
            exit;

        EcomSalesLine."Invoiced Qty." += SalesCrMemoLine.Quantity;
        if EcomSalesHeader."Price Excl. VAT" then
            EcomSalesLine."Invoiced Amount" += SalesCrMemoLine.Amount
        else
            EcomSalesLine."Invoiced Amount" += SalesCrMemoLine."Amount Including VAT";
        EcomSalesDocImplEvents.OnUpdateSalesDocumentLinePostingInformationBeforeFinalizeRecordSalesCreditMemo(SalesCrMemoLine, EcomSalesHeader, EcomSalesLine);
        EcomSalesLine.Modify();
    end;

    local procedure CancelPointsPaymentLines(IncEcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        if IncEcomSalesHeader."Document Type" = IncEcomSalesHeader."Document Type"::Order then
            if not SalesHeader.Get(SalesHeader."Document Type"::Order, IncEcomSalesHeader."Created Doc No.") then
                exit;

        if IncEcomSalesHeader."Document Type" = IncEcomSalesHeader."Document Type"::"Return Order" then
            if not SalesHeader.Get(SalesHeader."Document Type"::"Return Order", IncEcomSalesHeader."Created Doc No.") then
                exit;

        PaymentLine.SetRange("Document Table No.", DATABASE::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        if PaymentLine.FindSet() then
            repeat
                CancelPointsPaymentLine(PaymentLine);
            until PaymentLine.Next() = 0;
    end;

    local procedure CancelPointsPaymentLine(PaymentLine: Record "NPR Magento Payment Line")
    var
        PaymentGateway: Record "NPR Magento Payment Gateway";
        MagentpPmtMngt: Codeunit "NPR Magento Pmt. Mgt.";
    begin
        if PaymentLine."Payment Gateway Code" = '' then
            exit;

        if not PaymentGateway.Get(PaymentLine."Payment Gateway Code") then
            exit;

        if PaymentGateway."Integration Type" <> PaymentGateway."Integration Type"::NPLoyalty_Discount then
            exit;

        MagentpPmtMngt.CancelPaymentLine(PaymentLine);
    end;

    local procedure InsertPaymentLineVoucher(EcomSalesHeader: Record "NPR Ecom Sales Header"; SalesHeader: Record "Sales Header"; EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; PaymentLine: Record "NPR Magento Payment Line")
    var
        NpRvVoucher: Record "NPR NpRv Voucher";
        NpRvSalesLine: Record "NPR NpRv Sales Line";
        NpRvVoucherMngt: Codeunit "NPR NpRv Voucher Mgt.";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        AvailableAmount: Decimal;
        AvailableAmountLCY: Decimal;
        PaymentAmountLCY: Decimal;
        AmountValidated: Boolean;
        Precalculated: Boolean;
        VoucherPaymentAmountError: Label 'Voucher payment amount %1 %2 exceeds available voucher amount %3.', Comment = '%1 - Payment amount, %2 - Payment currency code, %3 - Voucher available amount in payment currency';
    begin
        if EcomSalesPmtLine."Payment Method Type" <> EcomSalesPmtLine."Payment Method Type"::Voucher then
            exit;

        if EcomSalesPmtLine.Amount = 0 then
            exit;


        if EcomSalesPmtLine."Captured Amount" >= EcomSalesPmtLine.Amount then
            exit; // Payment already captured

        EcomVirtualItemMgt.FindVoucher(EcomSalesPmtLine, NpRvVoucher);

        NpRvSalesLine.Reset();
        NpRvSalesLine.SetRange("Document Source", NpRvSalesLine."Document Source"::"Sales Document");
        NpRvSalesLine.SetRange("External Document No.", SalesHeader."NPR External Order No.");
        NpRvSalesLine.SetRange("Voucher Type", NpRvVoucher."Voucher Type");
        NpRvSalesLine.SetRange("Voucher No.", NpRvVoucher."No.");
        NpRvSalesLine.SetRange(Type, NpRvSalesLine.Type::Payment);
        NpRvSalesLine.SetRange("Document Line No.", 0);
        if not NpRvSalesLine.FindFirst() then begin
            NpRvSalesLine.Init();
            NpRvSalesLine.Id := CreateGuid();
            NpRvSalesLine."External Document No." := SalesHeader."NPR External Order No.";
            NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Sales Document";
            NpRvSalesLine."Document Type" := SalesHeader."Document Type";
            NpRvSalesLine."Document No." := SalesHeader."No.";
            NpRvSalesLine.Type := NpRvSalesLine.Type::Payment;
            NpRvSalesLine."Voucher Type" := NpRvVoucher."Voucher Type";
            NpRvSalesLine."Voucher No." := NpRvVoucher."No.";
            NpRvSalesLine."Reference No." := NpRvVoucher."Reference No.";
            NpRvSalesLine.Description := NpRvVoucher.Description;
            NpRvSalesLine.Insert(true);
        end;

        PaymentLine.Init();
        PaymentLine."Document Table No." := DATABASE::"Sales Header";
        PaymentLine."Document Type" := SalesHeader."Document Type";
        PaymentLine."Document No." := SalesHeader."No.";
        PaymentLine."Line No." := EcomSalesDocUtils.GetInternalSalesDocumentPaymentLastLineNo(SalesHeader) + 10000;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::Voucher;
        PaymentLine.Description := NpRvVoucher.Description;
        PaymentLine."Account No." := NpRvVoucher."Account No.";
        PaymentLine."No." := NpRvVoucher."Reference No.";
        PaymentLine."Posting Date" := SalesHeader."Posting Date";
        PaymentLine."Source Table No." := DATABASE::"NPR NpRv Voucher";
        PaymentLine."Source No." := NpRvVoucher."No.";
        PaymentLine.Amount := EcomSalesPmtLine.Amount - EcomSalesPmtLine."Captured Amount";
        PaymentLine."NPR Inc Ecom Sales Pmt Line Id" := EcomSalesPmtLine.SystemId;
        PaymentLine."NPR Inc Ecom Sale Id" := EcomSalesHeader.SystemId;
        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.RefreshShopifyPaymentLineVoucherFields(PaymentLine, EcomSalesHeader, EcomSalesPmtLine, EcomSalesPmtLine.Amount);
        PaymentLine.Insert();

        // The voucher "Reserved Amount" flowfield is in LCY, so store the converted amount on the reservation line.
        PaymentAmountLCY := EcomSalesDocUtils.ConvertTransactionCurrencyAmtToLCY(PaymentLine.Amount, SalesHeader."Currency Code", SalesHeader."Currency Factor", SalesHeader."Posting Date", Precalculated);

        NpRvSalesLine."Document Source" := NpRvSalesLine."Document Source"::"Payment Line";
        NpRvSalesLine."Document Type" := SalesHeader."Document Type";
        NpRvSalesLine."Document No." := SalesHeader."No.";
        NpRvSalesLine."Document Line No." := PaymentLine."Line No.";
        NpRvSalesLine.Amount := PaymentAmountLCY;
        NpRvSalesLine."Reservation Line Id" := PaymentLine.SystemId;
        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.RefreshShopifyPaymentLineVoucherSalesLineFields(NpRvSalesLine);
        NpRvSalesLine.Modify(true);

        AmountValidated := NpRvVoucherMngt.ValidateAmount(NpRvVoucher, PaymentLine.SystemId, PaymentAmountLCY, AvailableAmountLCY);
        if not AmountValidated and not Precalculated then
            AmountValidated := Abs(AvailableAmountLCY - PaymentAmountLCY) <= NpRvVoucherMngt.AllowedCurrencyConversionRoundingDifference(); //Allow small rounding difference when the LCY voucher payment amount is calculated from the transaction FCY amount
        if not AmountValidated then begin
            AvailableAmount := EcomSalesDocUtils.ConvertLCYAmtToTransactionCurrency(AvailableAmountLCY, SalesHeader."Currency Code", SalesHeader."Currency Factor");
            Error(VoucherPaymentAmountError, PaymentLine.Amount, EcomSalesDocUtils.AdjustCurrencyCode(SalesHeader."Currency Code"), AvailableAmount);
        end;

        EcomSalesDocImplEvents.OnAfterInsertPaymentLineVoucher(EcomSalesHeader, SalesHeader, EcomSalesPmtLine, PaymentLine, NpRvSalesLine);
    end;

    internal procedure UpdateSalesDocumentPaymentLinePostingInformation(PaymentLine: Record "NPR Magento Payment Line")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        if not EcomSalesPmtLine.GetBySystemId(PaymentLine."NPR Inc Ecom Sales Pmt Line Id") then
            exit;

        EcomSalesPmtLine."Invoiced Amount" += PaymentLine.Amount;
        EcomSalesDocImplEvents.OnUpdateSalesDocumentPaymentLinePostingInformationBeforeFinalizeRecord(PaymentLine, EcomSalesPmtLine);
        EcomSalesPmtLine.Modify();
    end;

    internal procedure UpdateSalesDocumentPaymentLineCaptureInformation(PaymentLine: Record "NPR Magento Payment Line")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
    begin
        if not EcomSalesPmtLine.GetBySystemId(PaymentLine."NPR Inc Ecom Sales Pmt Line Id") then
            exit;

        EcomSalesPmtLine."Captured Amount" += PaymentLine.Amount;
        EcomSalesDocImplEvents.OnUpdateSalesDocumentPaymentLineCaptureInformationBeforeFinalizeRecord(PaymentLine, EcomSalesPmtLine);
        EcomSalesPmtLine.Modify();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Copy Document Mgt.", 'OnBeforeInsertToSalesLine', '', true, false)]
    local procedure OnBeforeInsertToSalesLine(var ToSalesLine: Record "Sales Line"; var FromSalesLine: Record "Sales Line"; FromDocType: Option; RecalcLines: Boolean; var ToSalesHeader: Record "Sales Header"; DocLineNo: Integer; var NextLineNo: Integer; RecalculateAmount: Boolean; var IsHandled: Boolean)
    begin
        if not IsNullGuid(ToSalesLine."NPR Inc Ecom Sales Line Id") then
            Clear(ToSalesLine."NPR Inc Ecom Sales Line Id");
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Copy Document Mgt.", 'OnBeforeModifySalesHeader', '', true, false)]
    local procedure OnBeforeModifySalesHeader(var ToSalesHeader: Record "Sales Header"; FromDocType: Option; FromDocNo: Code[20]; IncludeHeader: Boolean; FromDocOccurenceNo: Integer; FromDocVersionNo: Integer; RecalculateLines: Boolean; FromSalesHeader: Record "Sales Header"; FromSalesInvoiceHeader: Record "Sales Invoice Header"; FromSalesCrMemoHeader: Record "Sales Cr.Memo Header"; OldSalesHeader: Record "Sales Header")
    begin
        if not IsNullGuid(ToSalesHeader."NPR Inc Ecom Sale Id") then
            Clear(ToSalesHeader."NPR Inc Ecom Sale Id");
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterPostSalesLine', '', true, false)]
    local procedure OnAfterPostSalesLine(var SalesInvLine: Record "Sales Invoice Line"; var SalesCrMemoLine: Record "Sales Cr.Memo Line")
    begin
        UpdateSalesDocumentLinePostingInformationSalesInvoice(SalesInvLine);
        UpdateSalesDocumentLinePostingInformationSalesCreditMemo(SalesCrMemoLine);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterFinalizePosting', '', true, false)]
    local procedure OnAfterFinalizePosting(var SalesHeader: Record "Sales Header")
    begin
        UpdateSaleDocumentPostingStatusFromSalesHeader(SalesHeader)
    end;

    local procedure SendWebhookPostedStatus(SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        IncEcomSalesWebhook: Codeunit "NPR Inc Ecom Sales Webhooks";
        PostedStatusText: Text[50];
    begin
        // Only handle actual posting statuses, exclude pending
        if not (EcomSalesHeader."Posting Status" in [
            EcomSalesHeader."Posting Status"::"Partially Invoiced",
            EcomSalesHeader."Posting Status"::Invoiced]) then
            exit;

        // Determine posted status text
        if EcomSalesHeader."Posting Status" = EcomSalesHeader."Posting Status"::Invoiced then
            PostedStatusText := 'fullyInvoiced'
        else
            PostedStatusText := 'partiallyInvoiced';

        // Call appropriate webhook based on document type
        case SalesHeader."Document Type" of
            SalesHeader."Document Type"::Order:
                IncEcomSalesWebhook.OnSalesOrderPosted(
                    SalesHeader.SystemId,
                    SalesHeader."External Document No.",
                    SalesHeader."NPR External Order No.",
                    SalesHeader."NPR Inc Ecom Sale Id",
                    PostedStatusText);
            SalesHeader."Document Type"::"Return Order":
                IncEcomSalesWebhook.OnSalesReturnOrderPosted(
                    SalesHeader.SystemId,
                    SalesHeader."External Document No.",
                    SalesHeader."NPR External Order No.",
                    SalesHeader."NPR Inc Ecom Sale Id",
                    PostedStatusText);
        end;
    end;

    [EventSubscriber(ObjectType::Table, Database::"Sales Header", 'OnBeforeDeleteEvent', '', true, true)]
    local procedure OnBeforeDeleteSalesHeader(var Rec: Record "Sales Header"; RunTrigger: Boolean)
    var
        SalesInvoice: Record "Sales Invoice Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        IncEcomSalesWebhook: Codeunit "NPR Inc Ecom Sales Webhooks";
        IsPosted: Boolean;
    begin
        if Rec.IsTemporary() then
            exit;

        if IsNullGuid(Rec."NPR Inc Ecom Sale Id") then
            exit;

        if not EcomSalesHeader.GetBySystemId(Rec."NPR Inc Ecom Sale Id") then
            exit;

        if EcomSalesHeader."API Version Date" <> GetApiVersion() then
            exit;

        if RunTrigger and not Rec.GetSkipEcomPaidVirtualItemsCheck() then
            CheckPaidVirtualItemsAreInvoiced(Rec, EcomSalesHeader);

        // Check if the document was already posted to avoid triggering cancellation during posting
        case Rec."Document Type" of
            Rec."Document Type"::Order:
                begin
                    SalesInvoice.SetRange("NPR Inc Ecom Sale Id", Rec."NPR Inc Ecom Sale Id");
                    SalesInvoice.SetRange("Order No.", Rec."No.");
                    IsPosted := not SalesInvoice.IsEmpty();
                end;
            Rec."Document Type"::"Return Order":
                begin
                    SalesCrMemoHeader.SetRange("NPR Inc Ecom Sale Id", Rec."NPR Inc Ecom Sale Id");
                    SalesCrMemoHeader.SetRange("Return Order No.", Rec."No.");
                    IsPosted := not SalesCrMemoHeader.IsEmpty();
                end;
        end;

        if IsPosted then
            exit;

        CancelPointsPaymentLines(EcomSalesHeader);

        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Canceled;
        EcomSalesHeader."Last Posting Error Message" := '';
        EcomSalesHeader.Modify(true);

        // Call appropriate webhook based on document type
        case Rec."Document Type" of
            Rec."Document Type"::Order:
                IncEcomSalesWebhook.OnSalesOrderCancelled(Rec.SystemId, Rec."External Document No.", Rec."NPR External Order No.", Rec."NPR Inc Ecom Sale Id");
            Rec."Document Type"::"Return Order":
                IncEcomSalesWebhook.OnSalesReturnOrderCancelled(Rec.SystemId, Rec."External Document No.", Rec."NPR External Order No.", Rec."NPR Inc Ecom Sale Id");
        end;
    end;

    internal procedure CheckPaidVirtualItemsAreInvoiced(SalesHeader: Record "Sales Header"; EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        PaidVirtualItemsNotInvoicedErr: Label '%1 %2 cannot be deleted because it has virtual items that are paid and issued but not invoiced yet. Post the %1 to invoice them.', Comment = '%1 = sales document type, %2 = sales document number';
    begin
        if SalesHeader."Document Type" <> SalesHeader."Document Type"::Order then
            exit;

        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if PaidVirtualItemNotInvoicedExists(EcomSalesLine) then
            Error(PaidVirtualItemsNotInvoicedErr, SalesHeader."Document Type", SalesHeader."No.");
    end;

    [EventSubscriber(ObjectType::Table, Database::"Sales Header", 'OnDeleteSalesLinesOnBeforeDeleteLine', '', true, true)]
    local procedure OnDeleteSalesLinesOnBeforeDeleteLine(var SalesLine: Record "Sales Line")
    begin
        SalesLine.SetSkipEcomPaidVirtualLineCheck(true);
    end;

    [EventSubscriber(ObjectType::Table, Database::"Sales Line", 'OnBeforeDeleteEvent', '', true, true)]
    local procedure OnBeforeDeleteSalesLine(var Rec: Record "Sales Line"; RunTrigger: Boolean)
    begin
        if Rec.IsTemporary() then
            exit;

        if not RunTrigger then
            exit;

        if Rec.GetSkipEcomPaidVirtualLineCheck() then
            exit;

        CheckPaidVirtualLineIsInvoiced(Rec);
    end;

    local procedure CheckPaidVirtualLineIsInvoiced(SalesLine: Record "Sales Line")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        PaidVirtualLineNotInvoicedErr: Label '%1 ''%2'' on %3 %4 cannot be deleted because it is a virtual item that is paid and issued but not invoiced yet. Post the %3 to invoice it.', Comment = '%1 = sales line table caption, %2 = sales line description, %3 = sales document type, %4 = sales document number';
    begin
        if SalesLine."Document Type" <> SalesLine."Document Type"::Order then
            exit;

        if IsNullGuid(SalesLine."NPR Inc Ecom Sales Line Id") then
            exit;

        EcomSalesLine.SetRange(SystemId, SalesLine."NPR Inc Ecom Sales Line Id");
        if not PaidVirtualItemNotInvoicedExists(EcomSalesLine) then
            exit;

        EcomSalesHeader.SetLoadFields("API Version Date");
        if not EcomSalesHeader.Get(EcomSalesLine."Document Entry No.") then
            exit;

        if EcomSalesHeader."API Version Date" <> GetApiVersion() then
            exit;

        Error(PaidVirtualLineNotInvoicedErr, SalesLine.TableCaption(), SalesLine.Description, SalesLine."Document Type", SalesLine."Document No.");
    end;

    local procedure PaidVirtualItemNotInvoicedExists(var EcomSalesLine: Record "NPR Ecom Sales Line"): Boolean
    var
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
    begin
        EcomSalesLine.FilterGroup(-1);
        EcomVirtualItemMgt.SetVirtualItemSubtypeFilter(EcomSalesLine);
        EcomSalesLine.SetRange("Is Attraction Wallet", true);
        EcomSalesLine.FilterGroup(0);
        EcomSalesLine.SetFilter(Quantity, '<>%1', 0);
        EcomSalesLine.SetFilter("Unit Price", '<>%1', 0);
        EcomSalesLine.SetLoadFields(Quantity, "Invoiced Qty.");
        if not EcomSalesLine.FindSet() then
            exit(false);

        repeat
            if EcomSalesLine."Invoiced Qty." < EcomSalesLine.Quantity then
                exit(true);
        until EcomSalesLine.Next() = 0;
    end;

    local procedure InitCustomerFromTemplate(var Customer: Record Customer; CustomerTemplateCode: Code[20])
    var
        CustomerTemplate: Record "Customer Templ.";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
    begin
        if CustomerTemplateCode = '' then
            exit;
        if not CustomerTemplate.Get(CustomerTemplateCode) then
            exit;
        EcomSalesDocUtils.InitCustomerFromTemplate(Customer, CustomerTemplate);
    end;

    local procedure UpdateCustomerFromTemplates(var Customer: Record Customer; CustomerTemplateCode: Code[20]; ConfigTemplateCode: Code[10])
    var
        CustomerTemplate: Record "Customer Templ.";
        ConfigTemplateHeader: Record "Config. Template Header";
        ConfigTemplateMgt: Codeunit "Config. Template Management";
        CustomerTemplMgt: Codeunit "Customer Templ. Mgt.";
        RecRef: RecordRef;
    begin
        if CustomerTemplateCode <> '' then begin
            if CustomerTemplate.Get(CustomerTemplateCode) then
                CustomerTemplMgt.ApplyCustomerTemplate(Customer, CustomerTemplate);
        end else if ConfigTemplateCode <> '' then begin
            if ConfigTemplateHeader.Get(ConfigTemplateCode) then begin
                RecRef.GetTable(Customer);
                ConfigTemplateMgt.UpdateRecord(ConfigTemplateHeader, RecRef);
                RecRef.SetTable(Customer);
                Customer.Modify(true);
            end;
        end;
    end;

    local procedure CheckIfDocumentCanBeProcessed(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        Handled: Boolean;
        UnprocessedVirtualItemsErrorLbl: Label 'There is unprocessed virtual item on %1. Type: %2, no.: %3', Comment = '%1 - recordid, %2 - virtual item type, $3 - virtual item no.';
        CreatedDocumentErrorLbl: Label 'Sales document %1 has already been created from ecom document %2.', Comment = '%1 - sales document record id, %2 - ecom document record id';
        SubtypeNotSetErr: Label 'Line No. %1 has no Subtype set.', Comment = '%1 - Line No.';
        UnprocessedAttractionWalletErrorLbl: Label 'Unprocessed attraction wallets exist for ecom document %1.', Comment = '%1 - ecom document record id';
    begin
        EcomSalesDocImplEvents.OnBeforeCheckIfDocumentCanBeProcessed(EcomSalesHeader, Handled);
        if Handled then
            exit;

        if EcomSalesHeader."Creation Status" = EcomSalesHeader."Creation Status"::Created then
            EcomSalesHeader.FieldError("Creation Status");
        EcomSalesDocUtils.ValidateDocBySource(EcomSalesHeader);

        SalesHeader.Reset();
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        if not SalesHeader.IsEmpty then
            Error(CreatedDocumentErrorLbl, SalesHeader.RecordId, EcomSalesHeader.RecordId);

        SalesInvoiceHeader.Reset();
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        if not SalesInvoiceHeader.IsEmpty then
            Error(CreatedDocumentErrorLbl, SalesInvoiceHeader.RecordId, EcomSalesHeader.RecordId);

        SalesCrMemoHeader.Reset();
        SalesCrMemoHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        if not SalesCrMemoHeader.IsEmpty then
            Error(CreatedDocumentErrorLbl, SalesCrMemoHeader.RecordId, EcomSalesHeader.RecordId);

        if IsShopifyDocument then
            SpfyEcomSalesDocPrcssr.IsSalesDocumentCreated(EcomSalesHeader);

        EcomSalesLine.Reset();
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetFilter(Type, '%1|%2', EcomSalesLine.Type::Item, EcomSalesLine.Type::Voucher);
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::" ");
        if EcomSalesLine.FindFirst() then
            Error(SubtypeNotSetErr, EcomSalesLine."Line No.");

        EcomSalesLine.Reset();
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomVirtualItemMgt.SetVirtualItemSubtypeFilter(EcomSalesLine);
        if EcomSalesLine.IsEmpty then
            exit;

        EcomSalesLine.SetFilter("Virtual Item Process Status", '%1|%2', EcomSalesLine."Virtual Item Process Status"::Error, EcomSalesLine."Virtual Item Process Status"::" ");
        if EcomSalesLine.FindFirst() then
            Error(UnprocessedVirtualItemsErrorLbl, EcomSalesLine.RecordId, EcomSalesLine.Type, EcomSalesLine."No.");

        EcomSalesLine.Reset();
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange("Is Attraction Wallet", true);
        EcomSalesLine.SetFilter("Attr. Wallet Processing Status", '<>%1', EcomSalesLine."Attr. Wallet Processing Status"::Processed);
        if not EcomSalesLine.IsEmpty() then
            Error(UnprocessedAttractionWalletErrorLbl, EcomSalesHeader.RecordId());

        EcomSalesDocImplEvents.OnAfterCheckIfDocumentCanBeProcessed(EcomSalesHeader);
    end;

    internal procedure PostEcomSalesDoc(var EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header") Success: Boolean;
    var
        EcomSalesDocPost: Codeunit "NPR Ecom Sales Doc Post";
        EcomSalesDocImplEvents: Codeunit "NPR EcomSalesDocImplEvents";
        EcomPostingResult: Codeunit "NPR Ecom Posting Result";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        Outcome: Enum "NPR Ecom Post Outcome";
        Handled: Boolean;
        SalesOrderNotFound: Boolean;
        PostRunSucceeded: Boolean;
        SalesPostFailed: Boolean;
        PostedNew: Boolean;
        PostedBefore: Integer;
        ErrorText: Text;
        ErrorCode: Text;
        ErrorCallStack: Text;
        SalesOrderNotFoundLbl: Label 'No sales order was found for ecommerce document %1, so it was not posted.', Comment = '%1 = ecommerce document external no.';
    begin
        EcomSalesDocImplEvents.OnBeforePostEcomSalesDoc(EcomSalesHeader, SalesHeader, Handled);
        if Handled then
            exit;

        if not (EcomSalesHeader."Virtual Items Exist" or EcomSalesHeader."Attraction Wallets Exist") then
            exit;

        if EcomSalesHeader."Creation Status" <> EcomSalesHeader."Creation Status"::Created then
            exit;

        Commit();
        PostedBefore := EcomPostingResult.CountPostedDocuments(SalesHeader);
        Clear(EcomSalesDocPost);
        PostRunSucceeded := EcomSalesDocPost.Run(EcomSalesHeader);
        if not PostRunSucceeded then begin
            ErrorText := GetLastErrorText();
            ErrorCode := GetLastErrorCode();
            ErrorCallStack := GetLastErrorCallStack();
        end else begin
            EcomSalesDocPost.GetResult(ErrorText, ErrorCode, ErrorCallStack, SalesOrderNotFound, SalesPostFailed);
            if SalesOrderNotFound then
                ErrorText := StrSubstNo(SalesOrderNotFoundLbl, EcomSalesHeader."External No.");
        end;
        Outcome := EcomPostingResult.SavePostingResult(EcomSalesHeader, SalesHeader, PostedBefore, (not PostRunSucceeded) or SalesPostFailed, ErrorText, PostedNew);
        Success := Outcome in [Outcome::Posted, Outcome::NothingToRecord];
        EcomSentry.LogPostingFailure(EcomSalesHeader, SalesHeader, Outcome, PostedNew, PostRunSucceeded, SalesOrderNotFound, ErrorCode, ErrorCallStack);
    end;

    internal procedure GetApiVersion(): Date
    begin
        exit(20251019D);
    end;
}
#endif
