#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248601 "NPR Ecom Sales Doc Utils"
{
    Access = Internal;

    internal procedure GetTotalAmountCaption(CurrencyCode: Code[10]): Text
    var
        TotalAmountLbl: Label 'Total Amount';
    begin
        exit(GetCaptionClassWithCurrencyCode(TotalAmountLbl, CurrencyCode));
    end;

    internal procedure GetPaymentAmountCaption(CurrencyCode: Code[10]): Text
    var
        PaymentAmountLbl: Label 'Payment Amount';
    begin
        exit(GetCaptionClassWithCurrencyCode(PaymentAmountLbl, CurrencyCode));
    end;

    internal procedure GetCapturedPaymentAmountCaption(CurrencyCode: Code[10]): Text
    var
        PaymentAmountLbl: Label 'Captured Payment Amount';
    begin
        exit(GetCaptionClassWithCurrencyCode(PaymentAmountLbl, CurrencyCode));
    end;

    local procedure GetCaptionClassWithCurrencyCode(CaptionWithoutCurrencyCode: Text; CurrencyCode: Code[10]): Text
    begin
        exit('3,' + GetCaptionWithCurrencyCode(CaptionWithoutCurrencyCode, CurrencyCode));
    end;

    local procedure GetCaptionWithCurrencyCode(CaptionWithoutCurrencyCode: Text; CurrencyCode: Code[10]): Text
    var
        GLSetup: Record "General Ledger Setup";
    begin
        if CurrencyCode = '' then begin
            GLSetup.Get();
            CurrencyCode := GLSetup.GetCurrencyCode(CurrencyCode);
        end;

        if CurrencyCode <> '' then
            exit(CaptionWithoutCurrencyCode + StrSubstNo(' (%1)', CurrencyCode));

        exit(CaptionWithoutCurrencyCode);
    end;

    internal procedure OpenRelatedSalesDocumentsFromEcomDoc(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomRelatedDocMgt: Codeunit "NPR Ecom Related Doc Mgt";
    begin
        EcomRelatedDocMgt.OpenRelatedSalesDocumentsFromEcomDoc(EcomSalesHeader);
    end;

    internal procedure GetSalesDocLastPaymentLineLineNo(EcomSalesHeader: Record "NPR Ecom Sales Header") LastLineNo: Integer;
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
    begin
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesPmtLine.SetLoadFields("Line No.");
        if not EcomSalesPmtLine.FindLast() then
            exit;

        LastLineNo := EcomSalesPmtLine."Line No.";
    end;

    internal procedure GetSalesDocLastSalesLineLineNo(EcomSalesHeader: Record "NPR Ecom Sales Header") LastLineNo: Integer;
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
    begin
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetLoadFields("Line No.");
        if not EcomSalesLine.FindLast() then
            exit;

        LastLineNo := EcomSalesLine."Line No.";
    end;

    internal procedure DeleteSalesDocPaymentLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
    begin
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if not EcomSalesPmtLine.IsEmpty then
            EcomSalesPmtLine.DeleteAll(true);
    end;

    internal procedure DeleteSalesDocSalesLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
    begin
        EcomSalesLine.Reset();
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if not EcomSalesLine.IsEmpty then
            EcomSalesLine.DeleteAll(true);
    end;

    internal procedure SetSalesDocCreationStatusCreated(var EcomSalesHeader: Record "NPR Ecom Sales Header"; ModifyRecord: Boolean)
    var
        EcomSalesDocEvents: Codeunit "NPR Ecom Sales Doc Events";
    begin
        EcomSalesHeader."Created Date" := Today;
        EcomSalesHeader."Created Time" := Time;
        EcomSalesHeader."Created By User Name" := CopyStr(UserId, 1, MaxStrLen(EcomSalesHeader."Created By User Name"));
        EcomSalesHeader."Created By User Id" := UserSecurityId();
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Created;
        ClearEcomSalesHeaderErrorProcessingFields(EcomSalesHeader);
        EcomSalesDocEvents.OnSetSalesDocCreationStatusCreatedBeforeModifyRecord(EcomSalesHeader, ModifyRecord);
        if ModifyRecord then
            EcomSalesHeader.Modify(true);
    end;

    internal procedure SetSalesDocCreationStatusError(var EcomSalesHeader: Record "NPR Ecom Sales Header"; ErrorMessage: Text[500]; UpdateStatus: Boolean; ModifyRecord: Boolean)
    var
        EcomSalesDocEvents: Codeunit "NPR Ecom Sales Doc Events";
    begin
        EcomSalesHeader."Last Error Date" := Today;
        EcomSalesHeader."Last Error Time" := Time;
        EcomSalesHeader."Last Error Rcvd By User Name" := CopyStr(UserId, 1, MaxStrLen(EcomSalesHeader."Last Error Rcvd By User Name"));
        EcomSalesHeader."Last Error Message" := ErrorMessage;
        EcomSalesHeader."Last Error Rcvd By User Id" := UserSecurityId();

        if UpdateStatus then
            EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Error;

        EcomSalesDocEvents.OnSetSalesDocCreationStatusErrorBeforeModifyRecord(EcomSalesHeader, ErrorMessage, UpdateStatus, ModifyRecord);
        if ModifyRecord then
            EcomSalesHeader.Modify(true);
    end;

    local procedure SetSalesDocStatusPending(var EcomSalesHeader: Record "NPR Ecom Sales Header"; ModifyRecord: Boolean)
    var
        EcomSalesDocEvents: Codeunit "NPR Ecom Sales Doc Events";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        RelatedSalesHeaderExistsErrorLbl: Label 'You cannot change the status of document no.: %1 to pending because there are related documents to it.', Comment = '%1 - document no.';
    begin
        if FindRelatedSalesHeaders(EcomSalesHeader, SalesHeader) then
            Error(RelatedSalesHeaderExistsErrorLbl, EcomSalesHeader."External No.");

        if FindRelatedSalesInvoiceHeaders(EcomSalesHeader, SalesInvoiceHeader) then
            Error(RelatedSalesHeaderExistsErrorLbl, EcomSalesHeader."External No.");

        ClearEcomSalesHeaderProcessingFields(EcomSalesHeader);
        EcomSalesDocEvents.OnSetSalesDocStatusPendingBeforeModifyRecord(EcomSalesHeader, ModifyRecord);
        if ModifyRecord then
            EcomSalesHeader.Modify();
    end;

    internal procedure SetSalesDocStatusPendingWithConfirmation(var EcomSalesHeader: Record "NPR Ecom Sales Header"; ModifyRecord: Boolean)
    var
        ConfirmManagement: Codeunit "Confirm Management";
        PendingConfirmLbl: Label 'Are you sure you want to set the status of %1 external no. %2 to pending?', Comment = '%1 - document type, %2 - external no';
    begin
        if not ConfirmManagement.GetResponseOrDefault(StrSubstNo(PendingConfirmLbl, EcomSalesHeader."Document Type", EcomSalesHeader."External No."), true) then
            exit;

        SetSalesDocStatusPending(EcomSalesHeader, ModifyRecord);
    end;

    local procedure ClearEcomSalesHeaderProcessingFields(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader."Creation Status" := EcomSalesHeader."Creation Status"::Pending;
        EcomSalesHeader."Created Doc No." := '';
        EcomSalesHeader."Created Date" := 0D;
        EcomSalesHeader."Created Time" := 0T;
        EcomSalesHeader."Created By User Name" := '';
        Clear(EcomSalesHeader."Created By User Id");

        ClearEcomSalesHeaderErrorProcessingFields(EcomSalesHeader);
        EcomSalesHeader."Last Posting Error Message" := '';
        EcomSalesHeader."Posting Retry Count" := 0;
        EcomSalesHeader."Last Posting Retry At" := 0DT;

        EcomSalesHeader."Process Retry Count" := 0;
    end;

    local procedure ClearEcomSalesHeaderErrorProcessingFields(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        EcomSalesHeader."Last Error Message" := '';
        EcomSalesHeader."Last Error Date" := 0D;
        EcomSalesHeader."Last Error Time" := 0T;
        EcomSalesHeader."Last Error Rcvd By User Name" := '';
        Clear(EcomSalesHeader."Last Error Rcvd By User Id");
    end;


    local procedure FindRelatedSalesHeaders(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesHeader: Record "Sales Header") Found: Boolean;
    begin
        SalesHeader.Reset();
        SalesHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        Found := not SalesHeader.IsEmpty;
    end;

    local procedure FindRelatedSalesInvoiceHeaders(EcomSalesHeader: Record "NPR Ecom Sales Header"; var SalesInvoiceHeader: Record "Sales Invoice Header") Found: Boolean;
    begin
        SalesInvoiceHeader.Reset();
        SalesInvoiceHeader.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        Found := not SalesInvoiceHeader.IsEmpty;
    end;

    internal procedure GetIncEcomSalesHeaderCreationStatusStyle(EcomSalesHeader: Record "NPR Ecom Sales Header") StyleText: Text
    begin
        case EcomSalesHeader."Creation Status" of
            EcomSalesHeader."Creation Status"::Error:
                StyleText := 'Unfavorable';
            EcomSalesHeader."Creation Status"::Created:
                StyleText := 'Favorable';
        end;
    end;

    internal procedure GetIncEcomSalesHeaderErrorInformationStyle(EcomSalesHeader: Record "NPR Ecom Sales Header") StyleText: Text
    begin
        case EcomSalesHeader."Creation Status" of
            EcomSalesHeader."Creation Status"::Error:
                StyleText := 'Unfavorable';
        end;
    end;

    internal procedure OpenSalesDocumentCard(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader.Get(EcomSalesLine."Document Entry No.");
        Page.Run(Page::"NPR Ecom Sales Document", EcomSalesHeader);
    end;

    internal procedure OpenPaymentLines(EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line")
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetFilter("NPR Inc Ecom Sales Pmt Line Id", EcomSalesPmtLine.SystemId);

        Page.Run(0, PaymentLine);
    end;

    internal procedure OpenPostedSalesInvoiceLines(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        SalesInvoiceLine: Record "Sales Invoice Line";
    begin
        SalesInvoiceLine.Reset();
        SalesInvoiceLine.SetRange("NPR Inc Ecom Sales Line Id", EcomSalesLine.SystemId);

        Page.Run(0, SalesInvoiceLine);
    end;

    internal procedure OpenFailedSalesOrders()
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader.Reset();
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetRange("Creation Status", EcomSalesHeader."Creation Status"::Error);

        Page.Run(0, EcomSalesHeader);
    end;

    internal procedure OpenSalesOrders(DateFilter: Text)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
    begin
        EcomSalesHeader.Reset();
        EcomSalesHeader.SetRange("Document Type", EcomSalesHeader."Document Type"::Order);
        EcomSalesHeader.SetFilter("Received Date", DateFilter);

        Page.Run(0, EcomSalesHeader);
    end;

    internal procedure OpenCreatedDocumentFromEcomSalesHeader(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        SalesHeader: Record "Sales Header";
    begin
        case EcomSalesHeader."Document Type" of
            EcomSalesHeader."Document Type"::Order:
                begin
                    SalesHeader.Reset();
                    SalesHeader.SetRange("Document Type", SalesHeader."Document Type"::Order);
                    SalesHeader.SetRange("No.", EcomSalesHeader."Created Doc No.");
                    Page.Run(page::"Sales Order", SalesHeader);
                end;
            EcomSalesHeader."Document Type"::"Return Order":
                begin
                    SalesHeader.Reset();
                    SalesHeader.SetRange("Document Type", SalesHeader."Document Type"::"Return Order");
                    SalesHeader.SetRange("No.", EcomSalesHeader."Created Doc No.");
                    Page.Run(page::"Sales Return Order", SalesHeader);
                end;
        end;
    end;

    internal procedure GetInternalSalesDocumentCommentLastLineNo(SalesHeader: Record "Sales Header") LastLineNo: Integer;
    var
        SalesCommentLine: Record "Sales Comment Line";
    begin
        SalesCommentLine.Reset();
        SalesCommentLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesCommentLine.SetRange("No.", SalesHeader."No.");
        SalesCommentLine.SetLoadFields("Line No.");
        if not SalesCommentLine.FindLast() then
            exit;

        LastLineNo := SalesCommentLine."Line No.";
    end;

    internal procedure GetInternalSalesDocumentLastLineNo(SalesHeader: Record "Sales Header") LastLineNo: Integer;
    var
        SalesLine: Record "Sales Line";
    begin
        SalesLine.Reset();
        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetLoadFields("Line No.");
        if not SalesLine.FindLast() then
            exit;

        LastLineNo := SalesLine."Line No.";
    end;

    internal procedure GetInternalSalesDocumentPaymentLastLineNo(SalesHeader: Record "Sales Header") LastLineNo: Integer;
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetLoadFields("Line No.");
        if not PaymentLine.FindLast() then
            exit;

        LastLineNo := PaymentLine."Line No.";
    end;

    internal procedure GetItemNoAndVariantNoFromEcomSalesLine(EcomSalesLine: Record "NPR Ecom Sales Line"; var ItemNo: Code[20]; var VariantCode: Code[10]) Found: Boolean
    var
        ItemReference: Record "Item Reference";
        EcomSalesDocEvents: Codeunit "NPR Ecom Sales Doc Events";
        Handled: Boolean;
    begin
        EcomSalesDocEvents.OnBeforeGetItemNoAndVariantNoFromExternalNo(EcomSalesLine, ItemNo, VariantCode, Found, Handled);
        if Handled then
            exit;
#pragma warning disable AA0139
        ItemNo := EcomSalesLine."No.";
#pragma warning restore AA0139
        VariantCode := EcomSalesLine."Variant Code";
        Found := ItemNo <> '';
        if Found then
            exit;

        if EcomSalesLine."Barcode No." = '' then
            exit;

        ItemReference.Reset();
        ItemReference.SetRange("Reference Type", ItemReference."Reference Type"::"Bar Code");
        ItemReference.SetRange("Reference No.", EcomSalesLine."Barcode No.");
        ItemReference.SetLoadFields("Item No.", "Variant Code");
        if not ItemReference.FindFirst() then
            exit;

        ItemNo := ItemReference."Item No.";
        VariantCode := ItemReference."Variant Code";
        Found := true;
    end;

    internal procedure CheckIncomingSalesDocumentAlreadyExists(EcomSalesDocType: Enum "NPR Ecom Sales Doc Type"; EcomSalesDocumentNo: Text[20])
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        DocumentAlreadyExistsErrorLbl: Label 'Sales document with type %1 and no %2 already exists.', Comment = '%1 - ecom sales document no, %2 - ecom sales document no', Locked = true;
    begin
        EcomSalesHeader.SetRange("External No.", EcomSalesDocumentNo);
        EcomSalesHeader.SetRange("Document Type", EcomSalesDocType);
        if EcomSalesHeader.IsEmpty then
            exit;
        Error(DocumentAlreadyExistsErrorLbl, EcomSalesDocType, EcomSalesDocumentNo);
    end;

    internal procedure GetSalesLocationCode(EcomSalesHeader: Record "NPR Ecom Sales Header") LocationCode: Code[10]
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
    begin
        LocationCode := EcomSalesHeader."Location Code";
        if LocationCode <> '' then
            exit;

        IncEcomSalesDocSetup.SetLoadFields("Def. Sales Location Code");
        if not IncEcomSalesDocSetup.Get() then
            exit;

        LocationCode := IncEcomSalesDocSetup."Def. Sales Location Code";
    end;

    internal procedure OpenPaymentMethodMapping()
    var
        MagentoPaymentMapping: Record "NPR Magento Payment Mapping";
    begin
        Page.Run(Page::"NPR Magento Payment Mapping", MagentoPaymentMapping);
    end;

    internal procedure OpenShipmentMethodMapping()
    var
        MagentoShipmentMapping: Record "NPR Magento Shipment Mapping";
    begin
        Page.Run(Page::"NPR Magento Shipment Mapping", MagentoShipmentMapping);
    end;

    internal procedure GetCustConfigTemplate(TaxClass: Text) ConfigTemplateCode: Code[10]
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
        MagentoTaxClass: Record "NPR Magento Tax Class";
    begin
        if not IncEcomSalesDocSetup.Get() then
            IncEcomSalesDocSetup.Init();

        ConfigTemplateCode := IncEcomSalesDocSetup."Def Cust Config Template Code";
        if MagentoTaxClass.Get(TaxClass, MagentoTaxClass.Type::Customer) and (MagentoTaxClass."Customer Config. Template Code" <> '') then
            ConfigTemplateCode := MagentoTaxClass."Customer Config. Template Code";

        exit(ConfigTemplateCode);
    end;

    internal procedure GetCustTemplate(Customer: Record Customer) TemplateCode: Code[20]
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
    begin
        if not IncEcomSalesDocSetup.Get() then
            exit;

        TemplateCode := IncEcomSalesDocSetup."Def. Customer Template Code";
    end;

    internal procedure InitCustomerFromTemplate(var Customer: Record Customer; CustomerTemplate: Record "Customer Templ.")
    var
        CustomerTemplMgt: Codeunit "Customer Templ. Mgt.";
    begin
        // A number derived from the order is kept; the template series only numbers customers without one.
        if Customer."No." = '' then
            CustomerTemplMgt.InitCustomerNo(Customer, CustomerTemplate);
        Customer."Contact Type" := CustomerTemplate."Contact Type";
    end;

    internal procedure GetCustomerTemplateAndConfigCode(EcomSalesHeader: Record "NPR Ecom Sales Header"; var CustTemplateCode: Code[20]; var ConfigTemplateCode: Code[10])
    var
        IncEcomSalesDocSetup: Record "NPR Inc Ecom Sales Doc Setup";
    begin
        if EcomSalesHeader."Customer Template" <> '' then begin
            CustTemplateCode := EcomSalesHeader."Customer Template";
            ConfigTemplateCode := ''; // Ignore config. template if customer template is set
        end else begin
            if EcomSalesHeader."Configuration Template" <> '' then begin
                CustTemplateCode := '';
                ConfigTemplateCode := EcomSalesHeader."Configuration Template";
            end else begin
                if not IncEcomSalesDocSetup.Get() then
                    IncEcomSalesDocSetup.Init();
                CustTemplateCode := IncEcomSalesDocSetup."Def. Customer Template Code";
                ConfigTemplateCode := IncEcomSalesDocSetup."Def Cust Config Template Code";
            end;
        end;
    end;

    internal procedure GetApiVersionDateByRequest(RequestedApiVersion: Date): Date
    var
        EcomSalesDocImpl: Codeunit "NPR Ecom Sales Doc Impl";
        EcomSalesDocImplV2: Codeunit "NPR Ecom Sales Doc Impl V2";
    begin
        case true of
            RequestedApiVersion >= EcomSalesDocImplV2.GetApiVersion():
                exit(EcomSalesDocImplV2.GetApiVersion());
            else
                exit(EcomSalesDocImpl.GetApiVersion());
        end;
    end;

    internal procedure GetInternalEcomDocumentPaymentLastLineNo(EcomSalesHeader: Record "NPR Ecom Sales Header") LastLineNo: Integer;
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"NPR Ecom Sales Header");
        case EcomSalesHeader."Document Type" of
            EcomSalesHeader."Document Type"::Order:
                PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
            EcomSalesHeader."Document Type"::"Return Order":
                PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::"Return Order");
        end;
        PaymentLine.SetRange("Document No.", EcomSalesHeader."External No.");
        PaymentLine.SetLoadFields("Line No.");
        if not PaymentLine.FindLast() then
            exit;

        LastLineNo := PaymentLine."Line No.";
    end;

    internal procedure DeleteMagentoPaymentLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        MagentoPaymentLine.Reset();
        MagentoPaymentLine.SetRange("NPR Inc Ecom Sale Id", EcomSalesHeader.SystemId);
        MagentoPaymentLine.SetRange("Source Table No.", EcomSalesHeader.RecordId.TableNo);
        if MagentoPaymentLine.IsEmpty then
            exit;
        MagentoPaymentLine.DeleteAll(true);
    end;

    internal procedure DeleteVoucherSalesLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
    begin
        NpRvSalesLine.Reset();
        NpRvSalesLine.SetRange("Document Source", NpRvSalesLine."Document Source"::"Sales Document");
        NpRvSalesLine.SetRange("External Document No.", EcomSalesHeader."External No.");
        NpRvSalesLine.SetRange("Document No.", '');
        NpRvSalesLine.SetRange(Type, NpRvSalesLine.Type::Payment);
        NpRvSalesLine.SetRange("Document Line No.", 0);
        if not NpRvSalesLine.IsEmpty then
            NpRvSalesLine.DeleteAll(true);
    end;

    internal procedure DeleteVoucherLinks(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesVoucherLink: Record "NPR Ecom Sales Voucher Link";
    begin
        EcomSalesVoucherLink.SetCurrentKey("Source System Id");
        EcomSalesVoucherLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesVoucherLink.DeleteAll(false);
    end;

    internal procedure DeleteMembershipLinks(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesMembershipLink: Record "NPR Ecom Sales Membership Link";
    begin
        EcomSalesMembershipLink.SetCurrentKey("Source System Id", "Source Line System Id");
        EcomSalesMembershipLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesMembershipLink.DeleteAll(false);
    end;

    internal procedure GetJTextMaxLength(Token: JsonToken; Path: Text; MaxLength: Integer; Required: Boolean): Text
    var
        JsonHelper: Codeunit "NPR Json Helper";
        Value: Text;
        MaxLengthErr: Label 'The value of property: %1 is too long. Maximum length: %2. Current length: %3.', Comment = '%1 - path, %2 - max. length, %3 - current length', Locked = true;
    begin
        Value := JsonHelper.GetJText(Token, Path, Required);
        if MaxLength <= 0 then
            exit(Value);

        if StrLen(Value) > MaxLength then
            Error(MaxLengthErr, Path, MaxLength, StrLen(Value));

        exit(Value);
    end;

    internal procedure CheckPartialVoucherAllowed(var EcomSalesLine: Record "NPR Ecom Sales Line"; SalesLineJsonToken: JsonToken; VoucherModuleCode: Code[20])
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        JsonHelper: Codeunit "NPR Json Helper";
        PropertyErrorText: Label 'Property %1 has unsupported value: %2.', Comment = '%1 - absolute path, %2 - type', Locked = true;
    begin
        if EcomSalesLine.Type <> EcomSalesLine.Type::Voucher then
            exit;

        VoucherType.SetLoadFields("Apply Payment Module");
        if not VoucherType.Get(EcomSalesLine."Voucher Type") then
            Error(PropertyErrorText, JsonHelper.GetAbsolutePath(SalesLineJsonToken, 'voucherType'), EcomSalesLine."Voucher Type");

        if VoucherType."Apply Payment Module" = VoucherModuleCode then
            Error(PropertyErrorText, JsonHelper.GetAbsolutePath(SalesLineJsonToken, 'voucherType'), EcomSalesLine."Voucher Type");
    end;

    internal procedure CheckPartialVoucherAllowed(var EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line"; VoucherSalesLine: Record "NPR NpRv Sales Line"; VoucherModuleCode: Code[20])
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        VoucherTypeNotFoundErr: Label 'Voucher type %1 does not exist.', Comment = '%1 - Voucher Type', Locked = true;
        VoucherNotPartialErr: Label 'Voucher type %1 cannot be used as payment because only vouchers with partial payment application are allowed.', Comment = '%1 - Voucher Type', Locked = true;
    begin
        if EcomSalesPmtLine."Payment Method Type" <> EcomSalesPmtLine."Payment Method Type"::Voucher then
            exit;

        VoucherType.SetLoadFields("Apply Payment Module");
        if not VoucherType.Get(VoucherSalesLine."Voucher Type") then
            Error(VoucherTypeNotFoundErr, VoucherSalesLine."Voucher Type");

        if VoucherType."Apply Payment Module" = VoucherModuleCode then
            Error(VoucherNotPartialErr, VoucherSalesLine."Voucher Type");
    end;

    internal procedure ValidateDocBySource(EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        if EcomSalesHeader."Document Type" <> EcomSalesHeader."Document Type"::Order then
            exit;
        if EcomSalesHeader."Ecommerce Store Code" = '' then
            exit;
        ValidateImportedOrder(EcomSalesHeader);
    end;

    internal procedure ValidateImportedOrder(EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        ValidateImportedHeader(EcomSalesHeader);
        ValidateImportedLines(EcomSalesHeader);
        ValidateImportedPaymentLines(EcomSalesHeader);
        ValidateSubscriptionDocumentRequirements(EcomSalesHeader);
    end;

    internal procedure ValidateSubscriptionDocumentRequirements(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        MissingEmailErr: Label 'Line %1 has %2 enabled, which requires a customer email, but %3 is empty on document %4.', Comment = '%1 = line no., %2 = Subscription field caption, %3 = Sell-to Email field caption, %4 = external document no.';
        MissingTokenPaymentErr: Label 'Line %1 has %2 enabled, which requires a card payment with a payment token, gateway shopper reference and a positive amount, but document %3 has no such payment line.', Comment = '%1 = line no., %2 = Subscription field caption, %3 = external document no.';
    begin
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Subscription, true);
        if not EcomSalesLine.FindFirst() then
            exit;

        if EcomSalesHeader."Sell-to Email" = '' then
            Error(MissingEmailErr, EcomSalesLine."Line No.", EcomSalesLine.FieldCaption(Subscription), EcomSalesHeader.FieldCaption("Sell-to Email"), EcomSalesHeader."External No.");

        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesPmtLine.SetRange("Payment Method Type", EcomSalesPmtLine."Payment Method Type"::"Payment Method");
        EcomSalesPmtLine.SetFilter("PSP Token", '<>%1', '');
        EcomSalesPmtLine.SetFilter("PAR Token", '<>%1', '');
        EcomSalesPmtLine.SetFilter(Amount, '>%1', 0);
        if EcomSalesPmtLine.IsEmpty() then
            Error(MissingTokenPaymentErr, EcomSalesLine."Line No.", EcomSalesLine.FieldCaption(Subscription), EcomSalesHeader."External No.");
    end;

    local procedure ValidateImportedHeader(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomCreateTicketImpl: Codeunit "NPR EcomCreateTicketImpl";
    begin
        EcomSalesHeader.TestField("External No.");
        if EcomSalesHeader."Ticket Reservation Token" <> '' then
            EcomCreateTicketImpl.ValidateTicketRequest(EcomSalesHeader);
        ValidateLanguage(EcomSalesHeader);
    end;

    local procedure ValidateImportedLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        EcomCreateCouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if EcomSalesLine.FindSet() then
            repeat
                ValidateImportedLine(EcomSalesHeader, EcomSalesLine);
            until EcomSalesLine.Next() = 0;

        ValidateBundleIntegrity(EcomSalesHeader);
        EcomCreateCouponImpl.EnsureNoAttractionCouponsOutsideWallets(EcomSalesHeader);
        UpdateIndentation(EcomSalesHeader);
        EnsureNoUnsupportedAssetsInWallets(EcomSalesHeader);
    end;

    local procedure ValidateImportedLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomCreateMMShipImpl: Codeunit "NPR EcomCreateMMShipImpl";
        EcomCreateTicketImpl: Codeunit "NPR EcomCreateTicketImpl";
        EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        CouldNotIdentifyCouponTypeErr: Label 'The type of coupon on line %1 could not be identified. Please ensure that the item number or barcode corresponds to a valid coupon item.', Comment = '%1 - line no.';
        FractionalQtyErr: Label 'Whole numbers only are accepted as the quantity for ticket, membership or coupon lines. Received quantity on line %1: %2.', Comment = '%1 - line no., %2 - received quantity';
        MissingItemNoErr: Label 'Item number is missing on line %1.', Comment = '%1 - line no.';
        MissingTicketReservationLineErr: Label '%1 is set on the document, but ticket line %2 is missing %3.', Comment = '%1 - token field caption, %2 - line no., %3 - reservation line id field caption';
        MissingSubtypeErr: Label 'Line subtype is not set for line %1 because the item was not recognized during import.', Comment = '%1 - line no.';
        UnsupportedWalletItemErr: Label 'Item %1 belongs to a wallet, but items with subtype Item are not supported in wallets.', Comment = '%1 - Item no.';
    begin
        case EcomSalesLine.Type of
            EcomSalesLine.Type::Item:
                begin
                    case EcomSalesLine.Subtype of
                        EcomSalesLine.Subtype::Item:
                            begin
                                if (EcomSalesLine."No." = '') and (EcomSalesLine."Barcode No." = '') then
                                    Error(MissingItemNoErr, EcomSalesLine."Line No.");
                                if EcomSalesline."Parent Ext. Line ID" <> '' then
                                    Error(UnsupportedWalletItemErr, EcomSalesLine."No.");
                            end;
                        EcomSalesLine.Subtype::Ticket:
                            begin
                                ValidateImportedVItemNo(EcomSalesLine);
                                if (EcomSalesHeader."Ticket Reservation Token" = '') then
                                    exit;
                                if IsNullGuid(EcomSalesLine."Ticket Reservation Line Id") then
                                    Error(MissingTicketReservationLineErr, EcomSalesHeader.FieldCaption("Ticket Reservation Token"), EcomSalesLine."Line No.", EcomSalesLine.FieldCaption("Ticket Reservation Line Id"));
                                EcomCreateTicketImpl.CheckTicketReservationLineForValidation(EcomSalesHeader, EcomSalesLine);
                            end;
                        EcomSalesLine.Subtype::Membership:
                            begin
                                ValidateImportedVItemNo(EcomSalesLine);
                                EcomCreateMMShipImpl.ValidateMembershipOperation(EcomSalesLine, EcomSalesHeader);

                            end;
                        EcomSalesLine.Subtype::Coupon:
                            begin
                                if not EcomVirtualItemMgt.IsCouponItem(EcomSalesLine, true) then
                                    Error(CouldNotIdentifyCouponTypeErr, EcomSalesLine."Line No.");
                            end;
                        else
                            Error(MissingSubtypeErr, EcomSalesLine."Line No.");
                    end;
                end;
            EcomSalesLine.Type::Voucher:
                ValidateImportedVoucherLine(EcomSalesLine);
        end;

        if EcomSalesLine.Type <> EcomSalesLine.Type::Comment then
            EcomSalesLine.TestField(Quantity);

        if EcomSalesLine.Subtype in [EcomSalesLine.Subtype::Coupon, EcomSalesLine.Subtype::Ticket, EcomSalesLine.Subtype::Membership] then
            if EcomSalesLine.Quantity <> Round(EcomSalesLine.Quantity, 1) then  // quantity must be a whole number
                Error(FractionalQtyErr, EcomSalesLine."Line No.", EcomSalesLine.Quantity);
    end;

    local procedure ValidateImportedVItemNo(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        Item: Record Item;
        ItemCode: Code[20];
        ItemNotFoundErr: Label 'Item with SKU %1 does not exist.', Comment = '%1 - SKU';
        ItemNotExistErr: Label 'Item does not exist.';
    begin
        if EcomSalesLine."No." = '' then
            Error(ItemNotExistErr);

        if not Evaluate(ItemCode, EcomSalesLine."No.") then
            Error(ItemNotFoundErr, EcomSalesLine."No.");

        if not Item.Get(ItemCode) then
            Error(ItemNotFoundErr, EcomSalesLine."No.");
    end;

    local procedure ValidateImportedVoucherLine(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        VoucherType: Record "NPR NpRv Voucher Type";
        ModulePayDefault: Codeunit "NPR NpRv Module Pay.: Default";
        ModulePayLimit: Codeunit "NPR NpRv Module Pay.: Limit";
        MissingVoucherTypeErr: Label 'Missing voucher type on voucher sales line %1.', Comment = '%1=Line No.';
        VoucherTypeNotFoundErr: Label '%1 %2 does not exist.', Comment = '%1=Voucher Type table caption, %2=Voucher Type code';
        VoucherModuleNotPartialErr: Label '%1 %2 cannot be sold through an imported ecommerce order because %3 %4 does not support partial payment application.', Comment = '%1=Voucher Type table caption, %2=Voucher Type code, %3=Apply Payment Module field caption, %4=Apply Payment Module code';
    begin
        if (EcomSalesLine."Barcode No." = '') then
            if (EcomSalesLine."Voucher Type" = '') then
                Error(MissingVoucherTypeErr, EcomSalesLine."Line No.");
        EcomSalesLine.TestField("Unit Price");

        if EcomSalesLine."Voucher Type" = '' then
            exit;

        VoucherType.SetLoadFields("Apply Payment Module");
        if not VoucherType.Get(EcomSalesLine."Voucher Type") then
            Error(VoucherTypeNotFoundErr, VoucherType.TableCaption, EcomSalesLine."Voucher Type");

        if VoucherType."Apply Payment Module" in [ModulePayDefault.ModuleCode(), ModulePayLimit.ModuleCode()] then
            Error(VoucherModuleNotPartialErr, VoucherType.TableCaption, VoucherType.Code, VoucherType.FieldCaption("Apply Payment Module"), VoucherType."Apply Payment Module");
    end;

    local procedure ValidateImportedPaymentLines(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line";
        NoPaymentLinesErr: Label 'Document %1 has no payment lines.', Comment = '%1 - document no.';
    begin
        EcomSalesPmtLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        if EcomSalesPmtLine.FindSet() then
            repeat
                if (EcomSalesPmtLine."Captured Amount" <> EcomSalesPmtLine.Amount) then
                    ValidateImportedPaymentLine(EcomSalesHeader, EcomSalesPmtLine);
            until EcomSalesPmtLine.Next() = 0
        else begin
            EcomSalesHeader.CalcFields(Amount);
            if EcomSalesHeader.Amount = 0 then
                exit; // Allow zero-value orders without payment lines.

            Error(NoPaymentLinesErr, EcomSalesHeader."External No.");
        end;
    end;

    local procedure ValidateImportedPaymentLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line")
    var
        NotSupportPaymentTypeErr: Label 'Payment type: %1 is not supported.', Comment = '%1 - payment type';
    begin
        case EcomSalesPmtLine."Payment Method Type" of
            EcomSalesPmtLine."Payment Method Type"::"Payment Method":
                ValidatePaymentMethodPayment(EcomSalesPmtLine);
            EcomSalesPmtLine."Payment Method Type"::Voucher:
                ValidateVoucherPayment(EcomSalesHeader, EcomSalesPmtLine);
            else
                Error(NotSupportPaymentTypeErr, EcomSalesPmtLine."Payment Method Type");
        end;

    end;

    local procedure ValidateVoucherPayment(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line")
    var
        Voucher: Record "NPR NpRv Voucher";
        VoucherSalesLine: Record "NPR NpRv Sales Line";
    begin
        if EcomSalesPmtLine."Payment Method Type" <> EcomSalesPmtLine."Payment Method Type"::Voucher then
            exit;
        _EcomVirtualItemMgt.FindVoucher(EcomSalesPmtLine, Voucher);
        _EcomSalesDocApiAgentV2.FindOrValidateVoucherSalesLine(EcomSalesHeader, Voucher, VoucherSalesLine);
    end;

    local procedure ValidatePaymentMethodPayment(EcomSalesPmtLine: Record "NPR Ecom Sales Pmt. Line")
    var
        PaymentMethod: Record "Payment Method";
        PaymentMapping: Record "NPR Magento Payment Mapping";
    begin
        if EcomSalesPmtLine."Payment Method Type" <> EcomSalesPmtLine."Payment Method Type"::"Payment Method" then
            exit;
        EcomSalesPmtLine.TestField("Payment Reference");
        _EcomSalesDocApiAgentV2.ValidatePaymentMethod(EcomSalesPmtLine, PaymentMethod, PaymentMapping);
    end;

    internal procedure ValidateBundleIntegrity(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        LineIds: List of [Text[100]];
        xParentExtLineId: Text[100];
        DuplicateLineIdErr: Label 'Duplicate line ID %1 found in ecom sales document %2.', Comment = '%1 - external line id, %2 - external document number', Locked = true;
        NonExistentParentLineErr: Label 'Parent line with line ID %1 does not exist in document %2.', Comment = '%1 - parent external line id, %2 - external document number', Locked = true;
        ReferenceItselfErr: Label 'Line with line ID %1 cannot reference itself as parent line in document %2.', Comment = '%1 - external line id, %2 - external document number', Locked = true;
    begin
        // Check all Line IDs are unique within the document
        Clear(LineIds);
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetFilter("External Line ID", '<>%1', '');
        EcomSalesLine.SetLoadFields("External Line ID");
        if EcomSalesLine.FindSet() then
            repeat
                if LineIds.Contains(EcomSalesLine."External Line ID") then
                    Error(DuplicateLineIdErr, EcomSalesLine."External Line ID", EcomSalesHeader."External No.");
                LineIds.Add(EcomSalesLine."External Line ID");
            until EcomSalesLine.Next() = 0;

        // Check bundle components reference a parent line that exists
        EcomSalesLine.Reset();
        EcomSalesLine.SetCurrentKey("Document Entry No.", "Parent Ext. Line ID");
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetFilter("Parent Ext. Line ID", '<>%1', '');
        if EcomSalesLine.IsEmpty() then
            exit; // If there are no lines with a parent line id, skip the rest of the validation

        EcomSalesLine.SetLoadFields("External Line ID", "Parent Ext. Line ID");
        if EcomSalesLine.FindSet() then
            repeat
                if EcomSalesLine."Parent Ext. Line ID" <> xParentExtLineId then begin
                    if not LineIds.Contains(EcomSalesLine."Parent Ext. Line ID") then
                        Error(NonExistentParentLineErr, EcomSalesLine."Parent Ext. Line ID", EcomSalesHeader."External No.");
                    xParentExtLineId := EcomSalesLine."Parent Ext. Line ID";
                end;
                if EcomSalesLine."External Line ID" = EcomSalesLine."Parent Ext. Line ID" then
                    Error(ReferenceItselfErr, EcomSalesLine."External Line ID", EcomSalesHeader."External No.");
            until EcomSalesLine.Next() = 0;

        // Check bundle components do not reference each other in a circular manner
        EcomSalesLine.Reset();
        EcomSalesLine.SetCurrentKey("Document Entry No.", "Parent Ext. Line ID", "External Line ID");
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetFilter("External Line ID", '<>%1', '');
        EcomSalesLine.SetLoadFields("External Line ID");
        if EcomSalesLine.FindSet() then
            repeat
                Clear(LineIds);
                LineIds.Add(EcomSalesLine."External Line ID");
                CheckBundleComponentLinesForCircularReferences(EcomSalesLine, LineIds);
            until EcomSalesLine.Next() = 0;
    end;

    local procedure ValidateLanguage(EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        if (EcomSalesHeader."Language Tag" = '') then
            exit;
        ValidateLanguageTag(EcomSalesHeader."Language Tag");
        if (EcomSalesHeader."Language Code" <> '') then
            EcomSalesHeader.Validate("Language Code");
    end;

    local procedure CheckBundleComponentLinesForCircularReferences(ParentEcomSalesLine: Record "NPR Ecom Sales Line"; var BundleLineIds: List of [Text[100]])
    var
        BundleComponentLine: Record "NPR Ecom Sales Line";
        CircularReferenceErr: Label 'Circular reference detected in bundle components for line ID %1', Comment = '%1 - external line id', Locked = true;
    begin
        if ParentEcomSalesLine."External Line ID" = '' then
            exit; // Lines without a Line ID cannot be the parent of a bundle, so skip processing

        BundleComponentLine.SetCurrentKey("Document Entry No.", "Parent Ext. Line ID", "External Line ID");
        BundleComponentLine.SetRange("Document Entry No.", ParentEcomSalesLine."Document Entry No.");
        BundleComponentLine.SetRange("Parent Ext. Line ID", ParentEcomSalesLine."External Line ID");
        BundleComponentLine.SetFilter("External Line ID", '<>%1&<>%2', '', ParentEcomSalesLine."External Line ID");
        BundleComponentLine.SetLoadFields("External Line ID", "Parent Ext. Line ID");
        if BundleComponentLine.FindSet() then
            repeat
                if BundleLineIds.Contains(BundleComponentLine."External Line ID") then
                    Error(CircularReferenceErr, BundleComponentLine."External Line ID");
                BundleLineIds.Add(BundleComponentLine."External Line ID");

                CheckBundleComponentLinesForCircularReferences(BundleComponentLine, BundleLineIds);
            until BundleComponentLine.Next() = 0;
    end;

    internal procedure UpdateIndentation(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
    begin
        EcomSalesLine.SetCurrentKey("Document Entry No.", "Parent Ext. Line ID");
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetFilter(Indentation, '<>%1', 0);
        if not EcomSalesLine.IsEmpty() then
            EcomSalesLine.ModifyAll(Indentation, 0);
        EcomSalesLine.SetRange(Indentation);
        EcomSalesLine.SetFilter("Parent Ext. Line ID", '<>%1', '');
        if EcomSalesLine.IsEmpty() then
            exit; // If there are no lines with a parent line id, skip the rest of the processing

        EcomSalesLine.Reset();
        EcomSalesLine.SetCurrentKey("Document Entry No.", "Parent Ext. Line ID", "External Line ID");
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange("Parent Ext. Line ID", '');
        EcomSalesLine.SetFilter("External Line ID", '<>%1', '');
        EcomSalesLine.SetLoadFields("External Line ID", Indentation);
        if EcomSalesLine.FindSet() then
            repeat
                UpdateIndentation(EcomSalesLine);
            until EcomSalesLine.Next() = 0;
    end;

    local procedure UpdateIndentation(ParentEcomSalesLine: Record "NPR Ecom Sales Line")
    var
        BundleComponentLine: Record "NPR Ecom Sales Line";
        BundleComponentLine2: Record "NPR Ecom Sales Line";
    begin
        if ParentEcomSalesLine."External Line ID" = '' then
            exit; // Lines without a Line ID cannot be the parent of a bundle, so skip processing

        BundleComponentLine2.ReadIsolation := IsolationLevel::UpdLock;

        BundleComponentLine.SetCurrentKey("Document Entry No.", "Parent Ext. Line ID", "External Line ID");
        BundleComponentLine.SetRange("Document Entry No.", ParentEcomSalesLine."Document Entry No.");
        BundleComponentLine.SetRange("Parent Ext. Line ID", ParentEcomSalesLine."External Line ID");
        BundleComponentLine.SetFilter("External Line ID", '<>%1', ParentEcomSalesLine."External Line ID");
        BundleComponentLine.SetLoadFields("External Line ID", "Parent Ext. Line ID", Indentation);
        if BundleComponentLine.FindSet() then
            repeat
                if BundleComponentLine.Indentation <> ParentEcomSalesLine.Indentation + 1 then begin
                    BundleComponentLine2.Get(BundleComponentLine.RecordId());
                    BundleComponentLine2.Indentation := ParentEcomSalesLine.Indentation + 1;
                    BundleComponentLine2.Modify();
                    BundleComponentLine.Indentation := BundleComponentLine2.Indentation;
                end;
                UpdateIndentation(BundleComponentLine);
            until BundleComponentLine.Next() = 0;
    end;

    [Obsolete('This is a temporary limitation. Will be removed when we fully support vouchers and memberships as attraction wallet components.', '2026-04-08')]
    internal procedure EnsureNoUnsupportedAssetsInWallets(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        ParentEcomSalesLine: Record "NPR Ecom Sales Line";
    begin
        ParentEcomSalesLine.SetCurrentKey("Document Entry No.", "Is Attraction Wallet");
        ParentEcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        ParentEcomSalesLine.SetRange("Is Attraction Wallet", true);
        ParentEcomSalesLine.SetLoadFields("External Line ID", Subtype);
        if ParentEcomSalesLine.FindSet() then
            repeat
                EnsureNoUnsupportedAssetsInWalletComponentLines(ParentEcomSalesLine);
            until ParentEcomSalesLine.Next() = 0;
    end;

    local procedure EnsureNoUnsupportedAssetsInWalletComponentLines(ParentEcomSalesLine: Record "NPR Ecom Sales Line")
    var
        BundleComponentLine: Record "NPR Ecom Sales Line";
        MembershipsNotSupportedAsWalletComponentErr: Label 'Memberships are not supported as attraction wallet component lines. Ecom document line: %1', Comment = '%1 - ecom document line record Id', Locked = true;
        VoucherNotSupportedAsWalletComponentErr: Label 'Vouchers are not supported as attraction wallet component lines. Ecom document line: %1', Comment = '%1 - ecom document line record Id', Locked = true;
    begin
        if ParentEcomSalesLine.Subtype = ParentEcomSalesLine.Subtype::Voucher then
            Error(VoucherNotSupportedAsWalletComponentErr, ParentEcomSalesLine.RecordId());
        if ParentEcomSalesLine.Subtype = ParentEcomSalesLine.Subtype::Membership then
            Error(MembershipsNotSupportedAsWalletComponentErr, ParentEcomSalesLine.RecordId());

        if ParentEcomSalesLine."External Line ID" = '' then
            exit; // Lines without a Line ID cannot be the parent of a bundle, so skip processing

        BundleComponentLine.SetCurrentKey("Document Entry No.", "Parent Ext. Line ID", "External Line ID", "Is Attraction Wallet", Subtype);
        BundleComponentLine.SetRange("Document Entry No.", ParentEcomSalesLine."Document Entry No.");
        BundleComponentLine.SetRange("Parent Ext. Line ID", ParentEcomSalesLine."External Line ID");
        BundleComponentLine.SetFilter("External Line ID", '<>%1', ParentEcomSalesLine."External Line ID");
        BundleComponentLine.SetRange("Is Attraction Wallet", false);
        BundleComponentLine.SetLoadFields(Subtype);
        if BundleComponentLine.FindSet() then
            repeat
                if BundleComponentLine.Subtype = BundleComponentLine.Subtype::Voucher then
                    Error(VoucherNotSupportedAsWalletComponentErr, BundleComponentLine.RecordId());
                if BundleComponentLine.Subtype = BundleComponentLine.Subtype::Membership then
                    Error(MembershipsNotSupportedAsWalletComponentErr, BundleComponentLine.RecordId());

                EnsureNoUnsupportedAssetsInWalletComponentLines(BundleComponentLine);
            until BundleComponentLine.Next() = 0;
    end;

    internal procedure ValidateLanguageTag(LanguageTag: Text[80])
    var
        WindowsLanguage: Record "Windows Language";
        UnsupportedCultureCodeErr: Label 'Only IETF language tag (RFC 5646) are supported. Please provide a valid Language Tag.';
    begin
        if LanguageTag = '' then
            exit;
        if not TryGetWindowsLanguageFromLanguageTag(LanguageTag, WindowsLanguage) then
            Error(UnsupportedCultureCodeErr);
    end;

    internal procedure LanguageTagToLanguageCode(LanguageTag: Text[80]): Code[10]
    var
        Language: Record Language;
        WindowsLanguage: Record "Windows Language";
    begin
        if not TryGetWindowsLanguageFromLanguageTag(LanguageTag, WindowsLanguage) then
            exit('');

        if Language.Get(WindowsLanguage."Abbreviated Name") then
            exit(Language.Code);

        Language.SetRange("Windows Language ID", WindowsLanguage."Language ID");
        if Language.FindFirst() then
            exit(Language.Code);

        exit(WindowsLanguage."Abbreviated Name");// Fallback to Windows abbreviated name if no BC language code is defined.
    end;

    local procedure TryGetWindowsLanguageFromLanguageTag(LanguageTag: Text[80]; var WindowsLanguage: Record "Windows Language"): Boolean
    var
        Language: Codeunit Language;
        LanguageId: Integer;
    begin
        if LanguageTag = '' then
            exit(false);

        LanguageId := Language.GetLanguageIdFromCultureName(LanguageTag);
        if LanguageId = 0 then
            exit(false);

        exit(WindowsLanguage.Get(LanguageId));
    end;

    internal procedure IsLCY(CurrencyCode: Code[10]): Boolean
    begin
        if CurrencyCode = '' then
            exit(true);
        GetGLSetup();
        exit(CurrencyCode = _GLSetup."LCY Code");
    end;

    internal procedure AdjustCurrencyCode(CurrencyCode: Code[10]): Code[10]
    begin
        if CurrencyCode <> '' then
            exit(CurrencyCode);
        GetGLSetup();
        exit(_GLSetup."LCY Code");
    end;

    // Rounding precision for amounts already expressed in LCY (e.g. a VAT gross-up/split done after ConvertLineAmountToLCY).
    // Use this instead of a hardcoded 0.01 so the split matches the precision the conversion rounded to.
    internal procedure LCYAmountRoundingPrecision(): Decimal
    begin
        GetGLSetup();
        exit(_GLSetup."Amount Rounding Precision");
    end;

    internal procedure ConvertTransactionCurrencyAmtToLCY(AmountTCY: Decimal; CurrencyCode: Code[10]; CurrencyFactor: Decimal; PostingDate: Date; var Precalculated: Boolean): Decimal
    var
        CurrencyExchangeRate: Record "Currency Exchange Rate";
    begin
        Precalculated := true;
        if AmountTCY = 0 then
            exit(0);

        if IsLCY(CurrencyCode) then
            exit(AmountTCY);

        Precalculated := false;
        exit(
            Round(
                CurrencyExchangeRate.ExchangeAmtFCYToLCY(PostingDate, CurrencyCode, AmountTCY, CurrencyFactor),
                _GLSetup."Amount Rounding Precision"));
    end;

    internal procedure CheckSuppliedRateMatchesFixedBothRate(CurrencyCode: Code[10]; PostingDate: Date; SuppliedCurrencyFactor: Decimal)
    var
        CurrencyExchangeRate: Record "Currency Exchange Rate";
        ConfiguredFactor: Decimal;
        RateMismatchErr: Label 'The supplied exchange rate %1 for %2 %3 does not match the fixed exchange rate %4 configured in %5. Update the document rate or the exchange rate setup.', Comment = '%1 = supplied currency factor, %2 = Currency Code field caption, %3 = currency code, %4 = configured currency factor, %5 = Currency Exchange Rate table caption';
    begin
        if SuppliedCurrencyFactor <= 0 then
            exit;
        if PostingDate = 0D then
            exit;

        CurrencyExchangeRate.SetRange("Currency Code", CurrencyCode);
        CurrencyExchangeRate.SetRange("Starting Date", 0D, PostingDate);
        if not CurrencyExchangeRate.FindLast() then
            exit;
        if CurrencyExchangeRate."Fix Exchange Rate Amount" <> CurrencyExchangeRate."Fix Exchange Rate Amount"::Both then
            exit;

        ConfiguredFactor := CurrencyExchangeRate.ExchangeRate(PostingDate, CurrencyCode);
        if Abs(ConfiguredFactor - SuppliedCurrencyFactor) <= 0.000001 then
            exit;

        Error(RateMismatchErr, SuppliedCurrencyFactor, CurrencyExchangeRate.FieldCaption("Currency Code"), CurrencyCode, ConfiguredFactor, CurrencyExchangeRate.TableCaption());
    end;

    internal procedure ConvertLCYAmtToTransactionCurrency(AmountLCY: Decimal; CurrencyCode: Code[10]; CurrencyFactor: Decimal): Decimal
    var
        Currency: Record Currency;
        CurrencyExchangeRate: Record "Currency Exchange Rate";
    begin
        if AmountLCY = 0 then
            exit(0);

        if IsLCY(CurrencyCode) then
            exit(AmountLCY);

        // Round to the transaction (foreign) currency's own precision, not LCY's.
        Currency.Get(CurrencyCode);
        if Currency."Amount Rounding Precision" = 0 then
            Currency.InitRoundingPrecision();
        exit(
            Round(
                CurrencyExchangeRate.ExchangeAmtLCYToFCYOnlyFactor(AmountLCY, CurrencyFactor),
                Currency."Amount Rounding Precision"));
    end;

    internal procedure NormalizeEmail(Value: Text): Text[80]
    begin
        exit(CopyStr(LowerCase(Value.Trim()), 1, 80));
    end;

    // Checked on the trimmed value, so a padded address passes and a whitespace-only one counts as blank.
    internal procedure ValidateEmailFormat(Email: Text; PropertyPath: Text; Required: Boolean)
    var
        MailManagement: Codeunit "Mail Management";
        InvalidEmailErr: Label 'Invalid value at %1. Expected an e-mail address.', Comment = '%1 = JSON path', Locked = true;
    begin
        if Email.Trim() = '' then begin
            if Required then
                Error(InvalidEmailErr, PropertyPath);
            exit;
        end;
        if not MailManagement.CheckValidEmailAddress(Email.Trim()) then
            Error(InvalidEmailErr, PropertyPath);
    end;

    internal procedure SetCustomerEmailFilter(var Customer: Record Customer; Email: Text)
    begin
        if Email = '' then begin
            Customer.SetRange("E-Mail", '');
            exit;
        end;

        // The placeholder protects the filter separators but not the two wildcards, so those match exactly instead.
        if HoldsWildcard(Email) then begin
            Customer.SetRange("E-Mail", CopyStr(Email, 1, MaxStrLen(Customer."E-Mail")));
            exit;
        end;

        // Customer cards are never normalised, so the leading '@' is what makes the match ignore casing.
        Customer.SetFilter("E-Mail", '%1', '@' + Email);
    end;

    internal procedure FindCustomerPreferNotBlocked(var Customer: Record Customer; DocumentType: Enum "NPR Ecom Sales Doc Type"): Boolean
    begin
        if not Customer.FindFirst() then
            exit(false);
        if PassesBlockedCheck(Customer, DocumentType) then
            exit(true);
        // The lowest match is blocked: look for a higher one that passes.
        if Customer.FindSet() then
            repeat
                if PassesBlockedCheck(Customer, DocumentType) then
                    exit(true);
            until Customer.Next() = 0;
        // Every match is blocked: return the lowest-No. match so the existing blocked error is raised for that card.
        exit(Customer.FindFirst());
    end;

    local procedure PassesBlockedCheck(Customer: Record Customer; DocumentType: Enum "NPR Ecom Sales Doc Type"): Boolean
    begin
        // Same rule as Customer.CheckBlockedCustOnDocs(.., false, false) and V2 CheckCustomerNotBlocked. Change them together.
        if Customer."Privacy Blocked" then
            exit(false);
        case Customer.Blocked of
            Customer.Blocked::All:
                exit(false);
            Customer.Blocked::Invoice,
            Customer.Blocked::Ship:
                exit(DocumentType <> DocumentType::Order);
        end;
        exit(true);
    end;

    local procedure HoldsWildcard(Email: Text): Boolean
    var
        WildcardsLbl: Label '*?', Locked = true;
    begin
        exit(DelChr(Email, '=', WildcardsLbl) <> Email);
    end;

    local procedure GetGLSetup()
    begin
        if _GLSetupRetrieved then
            exit;
        _GLSetup.Get();
        _GLSetup.TestField("LCY Code");
        if _GLSetup."Amount Rounding Precision" <= 0 then
            _GLSetup."Amount Rounding Precision" := 0.01;
        _GLSetupRetrieved := true;
    end;

    var
        _GLSetup: Record "General Ledger Setup";
        _EcomVirtualItemMgt: Codeunit "NPR Ecom Virtual Item Mgt";
        _EcomSalesDocApiAgentV2: Codeunit "NPR EcomSalesDocApiAgentV2";
        _GLSetupRetrieved: Boolean;
}
#endif