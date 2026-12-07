#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6151118 "NPR EcomCreateCouponImpl"
{
    Access = Internal;

    internal procedure Process(var EcomSalesLine: Record "NPR Ecom Sales Line") StatusSaveRequired: Boolean
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        CouponTypes: List of [Code[20]];
        CouponLinkCount: Integer;
        UnableToIdentifyCouponTypeErr: Label 'Unable to identify the coupon type for ecommerce sales document line %1.', Comment = '%1 - ecommerce sales document line record Id.', Locked = true;
    begin
        EcomSalesLine.ReadIsolation := EcomSalesLine.ReadIsolation::UpdLock;
        EcomSalesLine.Get(EcomSalesLine.RecordId());
        if EcomSalesLine."Virtual Item Process Status" = EcomSalesLine."Virtual Item Process Status"::Processed then
            exit(false);
        EcomSalesHeader.Get(EcomSalesLine."Document Entry No.");
        CheckIfLineCanBeProcessed(EcomSalesHeader, EcomSalesLine);
        CouponLinkCount := CountCouponLinks(EcomSalesHeader, EcomSalesLine);
        if CouponLinkCount > 0 then begin
            LogCouponLinkCountMismatch(EcomSalesLine, CouponLinkCount);
            exit(true);
        end;
        if not IsCouponItem(EcomSalesLine, true, CouponTypes, true) then
            Error(UnableToIdentifyCouponTypeErr, EcomSalesLine.RecordId());
        IssueCoupons(EcomSalesHeader, EcomSalesLine, CouponTypes);
        exit(true);
    end;

    local procedure CheckIfLineCanBeProcessed(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line")
    begin
        if EcomSalesHeader."Creation Status" = EcomSalesHeader."Creation Status"::Created then
            EcomSalesHeader.FieldError("Creation Status");

        if EcomSalesLine.Subtype <> EcomSalesLine.Subtype::Coupon then
            EcomSalesLine.FieldError(Subtype);

        if not EcomSalesLine.Captured then
            EcomSalesLine.FieldError(Captured);

        if EcomSalesLine."Document Type" = EcomSalesLine."Document Type"::"Return Order" then
            EcomSalesLine.FieldError("Document Type");
    end;

    local procedure IssueCoupons(EcomSalesHeader: Record "NPR Ecom Sales Header"; var EcomSalesLine: Record "NPR Ecom Sales Line"; var CouponTypes: List of [Code[20]])
    var
        Coupon: Record "NPR NpDc Coupon";
        CouponType: Record "NPR NpDc Coupon Type";
        EcomSalesCouponLine: Record "NPR Ecom Sales Coupon Link";
        CouponMgt: Codeunit "NPR NpDc Coupon Mgt.";
        CouponTypeCode: Code[20];
        i: Integer;
        QtyTotalInt: Integer;
        ProcessCouponType: Boolean;
    begin
        QtyTotalInt := GetQtyPerCouponType(EcomSalesLine);

        foreach CouponTypeCode in CouponTypes do begin
            CouponType.Get(CouponTypeCode);
            CouponType.TestField("Reference No. Pattern");
            ProcessCouponType := CouponTypeIsIssuedForLine(CouponType, EcomSalesLine);
            if ProcessCouponType then
                for i := 1 to QtyTotalInt do begin
                    Clear(Coupon);
                    Coupon.Init();
                    Coupon.Validate("Coupon Type", CouponType.Code);
                    Coupon.Description := CopyStr(EcomSalesLine.Description, 1, MaxStrLen(Coupon.Description));
                    Coupon."No." := '';
                    Coupon.Insert(true);

                    CouponMgt.PostIssueCoupon(Coupon, EcomSalesHeader."External No.");

                    EcomSalesCouponLine.Init();
                    EcomSalesCouponLine."Source" := EcomSalesCouponLine."Source"::"Ecom Sales Document";
                    EcomSalesCouponLine."Source System Id" := EcomSalesHeader.SystemId;
                    EcomSalesCouponLine."Source Line System Id" := EcomSalesLine.SystemId;
                    EcomSalesCouponLine."Coupon System Id" := Coupon.SystemId;
                    EcomSalesCouponLine."Entry No." := 0;
                    EcomSalesCouponLine.Insert(true);
                end;
        end;
    end;

    local procedure CountCouponLinks(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"): Integer
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
    begin
        EcomSalesCouponLink.SetRange("Source", EcomSalesCouponLink."Source"::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        EcomSalesCouponLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        exit(EcomSalesCouponLink.Count());
    end;

    local procedure LogCouponLinkCountMismatch(EcomSalesLine: Record "NPR Ecom Sales Line"; CouponLinkCount: Integer)
    var
        EcomSentry: Codeunit "NPR Ecom Sentry";
        ExpectedCount: Integer;
    begin
        if not GetExpectedCouponCount(EcomSalesLine, ExpectedCount) then
            exit;
        if CouponLinkCount = ExpectedCount then
            exit;
        EcomSentry.LogLinkCountMismatch(EcomSentry.CouponProcessStage(), EcomSalesLine, CouponLinkCount, ExpectedCount);
    end;

    local procedure GetExpectedCouponCount(EcomSalesLine: Record "NPR Ecom Sales Line"; var ExpectedCount: Integer): Boolean
    var
        CouponType: Record "NPR NpDc Coupon Type";
        CouponTypes: List of [Code[20]];
        CouponTypeCode: Code[20];
        QtyPerCouponType: Integer;
    begin
        ExpectedCount := 0;
        if not IsCouponItem(EcomSalesLine, true, CouponTypes, false) then
            exit(false);
        if FindUnsupportedCouponType(CouponTypes, CouponType) then
            exit(false);
        QtyPerCouponType := GetQtyPerCouponType(EcomSalesLine);
        foreach CouponTypeCode in CouponTypes do begin
            if not CouponType.Get(CouponTypeCode) then
                exit(false);
            if CouponTypeIsIssuedForLine(CouponType, EcomSalesLine) then
                ExpectedCount += QtyPerCouponType;
        end;
        exit(true);
    end;

    local procedure FindUnsupportedCouponType(var CouponTypes: List of [Code[20]]; var CouponType: Record "NPR NpDc Coupon Type"): Boolean
    var
        CouponTypeCode: Code[20];
        SupportedModuleList: List of [Code[20]];
    begin
        SupportedModuleList := SupportedModules();
        foreach CouponTypeCode in CouponTypes do
            if CouponType.Get(CouponTypeCode) then
                if not SupportedModuleList.Contains(CouponType."Issue Coupon Module") then
                    exit(true);
        exit(false);
    end;

    local procedure GetQtyPerCouponType(EcomSalesLine: Record "NPR Ecom Sales Line") QtyPerCouponType: Integer
    begin
        QtyPerCouponType := Round(EcomSalesLine.Quantity, 1, '>');
        if QtyPerCouponType <= 0 then
            QtyPerCouponType := 1;
    end;

    local procedure CouponTypeIsIssuedForLine(CouponType: Record "NPR NpDc Coupon Type"; EcomSalesLine: Record "NPR Ecom Sales Line"): Boolean
    var
        EcomCreateWalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        if IsCouponIssueModuleOnAttractionWallet(CouponType) then
            exit(EcomCreateWalletMgt.IsPartOfAttractionWalletBundle(EcomSalesLine));
        exit(true);
    end;

    internal procedure ShowRelatedCouponsAction(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        TempCoupon: Record "NPR NpDc Coupon" temporary;
    begin
        BuildCouponTempBufferForDoc(EcomSalesHeader, TempCoupon);
        if not TempCoupon.IsEmpty() then
            Page.RunModal(Page::"NPR Ecom Coupon Lookup", TempCoupon);
    end;

    internal procedure ShowRelatedCouponsAction(EcomSalesLine: Record "NPR Ecom Sales Line")
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        TempCoupon: Record "NPR NpDc Coupon" temporary;
        NoCouponFoundMsg: Label 'No coupons are linked to this line.';
    begin
        if not EcomSalesHeader.Get(EcomSalesLine."Document Entry No.") then
            exit;
        BuildCouponTempBufferForLine(EcomSalesHeader, EcomSalesLine, TempCoupon);
        case TempCoupon.Count() of
            0:
                Message(NoCouponFoundMsg);
            1:
                begin
                    TempCoupon.FindFirst();
                    OpenCouponCardForSystemId(TempCoupon.SystemId);
                end;
            else
                Page.RunModal(Page::"NPR Ecom Coupon Lookup", TempCoupon);
        end;
    end;

    internal procedure BuildCouponTempBufferForDoc(EcomSalesHeader: Record "NPR Ecom Sales Header"; var TempCoupon: Record "NPR NpDc Coupon" temporary)
    var
        EmptyGuid: Guid;
    begin
        BuildCouponTempBuffer(EcomSalesHeader, EmptyGuid, TempCoupon);
    end;

    internal procedure BuildCouponTempBufferForLine(EcomSalesHeader: Record "NPR Ecom Sales Header"; EcomSalesLine: Record "NPR Ecom Sales Line"; var TempCoupon: Record "NPR NpDc Coupon" temporary)
    begin
        BuildCouponTempBuffer(EcomSalesHeader, EcomSalesLine.SystemId, TempCoupon);
    end;

    internal procedure LoadDocCouponLinks(EcomSalesHeader: Record "NPR Ecom Sales Header"; var TempEcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link" temporary)
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
    begin
        TempEcomSalesCouponLink.Reset();
        if not TempEcomSalesCouponLink.IsEmpty() then
            TempEcomSalesCouponLink.DeleteAll();

        EcomSalesCouponLink.SetRange("Source", EcomSalesCouponLink.Source::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        if EcomSalesCouponLink.FindSet() then
            repeat
                TempEcomSalesCouponLink := EcomSalesCouponLink;
                if TempEcomSalesCouponLink.Insert() then;
            until EcomSalesCouponLink.Next() = 0;
    end;

    internal procedure BuildCouponTempBufferForLine(EcomSalesLine: Record "NPR Ecom Sales Line"; var TempEcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link" temporary; var TempCoupon: Record "NPR NpDc Coupon" temporary)
    begin
        TempEcomSalesCouponLink.Reset();
        TempEcomSalesCouponLink.SetRange("Source Line System Id", EcomSalesLine.SystemId);
        if TempEcomSalesCouponLink.FindSet() then
            repeat
                ResolveCouponLink(TempEcomSalesCouponLink, TempCoupon);
            until TempEcomSalesCouponLink.Next() = 0;
        TempEcomSalesCouponLink.Reset();
    end;

    local procedure BuildCouponTempBuffer(EcomSalesHeader: Record "NPR Ecom Sales Header"; SourceLineSystemIdFilter: Guid; var TempCoupon: Record "NPR NpDc Coupon" temporary)
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
    begin
        EcomSalesCouponLink.SetRange("Source", EcomSalesCouponLink.Source::"Ecom Sales Document");
        EcomSalesCouponLink.SetRange("Source System Id", EcomSalesHeader.SystemId);
        if not IsNullGuid(SourceLineSystemIdFilter) then
            EcomSalesCouponLink.SetRange("Source Line System Id", SourceLineSystemIdFilter);
        if EcomSalesCouponLink.FindSet() then
            repeat
                ResolveCouponLink(EcomSalesCouponLink, TempCoupon);
            until EcomSalesCouponLink.Next() = 0;
    end;

    local procedure ResolveCouponLink(var EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link"; var TempCoupon: Record "NPR NpDc Coupon" temporary)
    var
        NpDcCoupon: Record "NPR NpDc Coupon";
        NpDcArchCoupon: Record "NPR NpDc Arch. Coupon";
    begin
        if NpDcCoupon.GetBySystemId(EcomSalesCouponLink."Coupon System Id") then begin
            TempCoupon := NpDcCoupon;
            TempCoupon.SystemId := NpDcCoupon.SystemId;
            if TempCoupon.Insert(false, true) then;
            exit;
        end;
        if NpDcArchCoupon.GetBySystemId(EcomSalesCouponLink."Coupon System Id") then
            InsertArchivedAsTempCoupon(NpDcArchCoupon, TempCoupon);
    end;

    local procedure InsertArchivedAsTempCoupon(NpDcArchCoupon: Record "NPR NpDc Arch. Coupon"; var TempCoupon: Record "NPR NpDc Coupon" temporary)
    var
        EcomCreateVchrImpl: Codeunit "NPR EcomCreateVchrImpl";
    begin
        TempCoupon.Init();
        TempCoupon."No." := NpDcArchCoupon."No.";
        TempCoupon."Coupon Type" := NpDcArchCoupon."Coupon Type";
        TempCoupon."Reference No." := NpDcArchCoupon."Reference No.";
        TempCoupon.Description := CopyStr(EcomCreateVchrImpl.BuildArchivedDescription(NpDcArchCoupon.Description), 1, MaxStrLen(TempCoupon.Description));
        TempCoupon."Starting Date" := NpDcArchCoupon."Starting Date";
        TempCoupon."Ending Date" := NpDcArchCoupon."Ending Date";
        TempCoupon.SystemId := NpDcArchCoupon.SystemId;
        if TempCoupon.Insert(false, true) then;
    end;

    internal procedure OpenCouponCardForSystemId(SystemIdParam: Guid)
    var
        NpDcCoupon: Record "NPR NpDc Coupon";
        NpDcArchCoupon: Record "NPR NpDc Arch. Coupon";
        NotAvailableMsg: Label 'This coupon is no longer available in the system.';
    begin
        if NpDcCoupon.GetBySystemId(SystemIdParam) then begin
            NpDcCoupon.SetRecFilter();
            Page.Run(Page::"NPR NpDc Coupon Card", NpDcCoupon);
            exit;
        end;
        if NpDcArchCoupon.GetBySystemId(SystemIdParam) then begin
            NpDcArchCoupon.SetRecFilter();
            Page.Run(Page::"NPR NpDc Arch. Coupon Card", NpDcArchCoupon);
            exit;
        end;
        Message(NotAvailableMsg);
    end;

    [EventSubscriber(ObjectType::Page, Page::Navigate, 'OnAfterNavigateFindRecords', '', true, true)]
    local procedure AddPostedInvoiceCouponsToFindEntries(var DocumentEntry: Record "Document Entry"; DocNoFilter: Text; PostingDateFilter: Text)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        TempCoupon: Record "NPR NpDc Coupon" temporary;
    begin
        if not GetEcomDocumentOfPostedInvoice(DocNoFilter, EcomSalesHeader) then
            exit;

        BuildCouponTempBufferForDoc(EcomSalesHeader, TempCoupon);
        DocumentEntry.InsertIntoDocEntry(Database::"NPR NpDc Coupon", TempCoupon.TableCaption(), TempCoupon.Count());
    end;

    [EventSubscriber(ObjectType::Page, Page::Navigate, OnAfterShowRecords, '', true, true)]
    local procedure ShowPostedInvoiceCouponsFromFindEntries(var DocumentEntry: Record "Document Entry"; DocNoFilter: Text; PostingDateFilter: Text)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        TempCoupon: Record "NPR NpDc Coupon" temporary;
    begin
        if DocumentEntry."Table ID" <> Database::"NPR NpDc Coupon" then
            exit;
        if not GetEcomDocumentOfPostedInvoice(DocNoFilter, EcomSalesHeader) then
            exit;

        BuildCouponTempBufferForDoc(EcomSalesHeader, TempCoupon);
        case TempCoupon.Count() of
            0:
                exit;
            1:
                begin
                    TempCoupon.FindFirst();
                    OpenCouponCardForSystemId(TempCoupon.SystemId);
                end;
            else
                Page.RunModal(Page::"NPR Ecom Coupon Lookup", TempCoupon);
        end;
    end;

    local procedure GetEcomDocumentOfPostedInvoice(DocNoFilter: Text; var EcomSalesHeader: Record "NPR Ecom Sales Header"): Boolean
    var
        EcomSalesCouponLink: Record "NPR Ecom Sales Coupon Link";
        NpDcCoupon: Record "NPR NpDc Coupon";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        if not (SalesInvHeader.ReadPermission() and EcomSalesHeader.ReadPermission() and EcomSalesCouponLink.ReadPermission() and NpDcCoupon.ReadPermission()) then
            exit(false);
        if StrLen(DocNoFilter) > MaxStrLen(SalesInvHeader."No.") then
            exit(false);

        SalesInvHeader.SetLoadFields("NPR Inc Ecom Sale Id");
        if not SalesInvHeader.Get(DocNoFilter) then
            exit(false);
        if IsNullGuid(SalesInvHeader."NPR Inc Ecom Sale Id") then
            exit(false);

        exit(EcomSalesHeader.GetBySystemId(SalesInvHeader."NPR Inc Ecom Sale Id"));
    end;

    internal procedure IsCouponItem(EcomSalesLine: Record "NPR Ecom Sales Line"; CheckCouponTypes: Boolean): Boolean
    var
        DummyCouponTypeList: List of [Code[20]];
    begin
        exit(IsCouponItem(EcomSalesLine, false, DummyCouponTypeList, CheckCouponTypes));
    end;

    internal procedure IsCouponItem(EcomSalesLine: Record "NPR Ecom Sales Line"; GetCouponTypes: Boolean; var CouponTypes: List of [Code[20]]; CheckCouponTypes: Boolean): Boolean
    var
        EcomSalesCouponSetupLine: Record "NPR NpDc Iss.OnEcomSale S.Line";
        WalletCouponSetup: Record "NPR WalletCouponSetup";
        EcomSalesDocUtils: Codeunit "NPR Ecom Sales Doc Utils";
        ItemNo: Code[20];
        VariantCode: Code[10];
    begin
        Clear(CouponTypes);
        if not (EcomSalesDocUtils.GetItemNoAndVariantNoFromEcomSalesLine(EcomSalesLine, ItemNo, VariantCode) and (ItemNo <> '')) then
            exit(false);
        if not GetCouponTypes then
            GetCouponTypes := CheckCouponTypes;

        WalletCouponSetup.SetCurrentKey(TriggerOnItemNo);
        WalletCouponSetup.SetRange(TriggerOnItemNo, ItemNo);
        WalletCouponSetup.SetFilter("Coupon Type", '<>%1', '');
        if WalletCouponSetup.FindSet() then
            repeat
                if GetCouponTypes then begin
                    if not CouponTypes.Contains(WalletCouponSetup."Coupon Type") then
                        if CouponTypeIsEnabled(WalletCouponSetup."Coupon Type") then
                            CouponTypes.Add(WalletCouponSetup."Coupon Type");
                end else
                    if CouponTypeIsEnabled(WalletCouponSetup."Coupon Type") then
                        exit(true);
            until WalletCouponSetup.Next() = 0;

        EcomSalesCouponSetupLine.SetCurrentKey(Type, "No.", "Variant Code");
        EcomSalesCouponSetupLine.SetRange("No.", ItemNo);
        SetEcomSaleCouponLineFilter(EcomSalesCouponSetupLine, VariantCode);
        if EcomSalesCouponSetupLine.FindSet() then
            repeat
                if GetCouponTypes then begin
                    if not CouponTypes.Contains(EcomSalesCouponSetupLine."Coupon Type") then
                        if CouponTypeIsEnabled(EcomSalesCouponSetupLine."Coupon Type") then
                            CouponTypes.Add(EcomSalesCouponSetupLine."Coupon Type");
                end else
                    if CouponTypeIsEnabled(EcomSalesCouponSetupLine."Coupon Type") then
                        exit(true);
            until EcomSalesCouponSetupLine.Next() = 0;

        if CouponTypes.Count() = 0 then
            exit(false);
        if CheckCouponTypes then
            CheckCouponTypesEligible(EcomSalesLine, CouponTypes);
        exit(true);
    end;

    internal procedure CollectCouponItemNos(var ItemNos: List of [Code[20]])
    var
        EcomSalesCouponSetupLine: Record "NPR NpDc Iss.OnEcomSale S.Line";
        WalletCouponSetup: Record "NPR WalletCouponSetup";
        EnabledCouponTypes: Dictionary of [Code[20], Boolean];
    begin
        LoadEnabledCouponTypes(EnabledCouponTypes);

        WalletCouponSetup.ReadIsolation := IsolationLevel::ReadCommitted;
        SetWalletCouponSetupFilter(WalletCouponSetup);
        WalletCouponSetup.SetLoadFields(TriggerOnItemNo, "Coupon Type");
        if WalletCouponSetup.FindSet() then
            repeat
                if EnabledCouponTypes.ContainsKey(WalletCouponSetup."Coupon Type") then
                    ItemNos.Add(WalletCouponSetup.TriggerOnItemNo);
            until WalletCouponSetup.Next() = 0;

        EcomSalesCouponSetupLine.ReadIsolation := IsolationLevel::ReadCommitted;
        SetEcomSaleCouponLineFilter(EcomSalesCouponSetupLine, '');
        EcomSalesCouponSetupLine.SetLoadFields("No.", "Coupon Type");
        if EcomSalesCouponSetupLine.FindSet() then
            repeat
                if EnabledCouponTypes.ContainsKey(EcomSalesCouponSetupLine."Coupon Type") then
                    ItemNos.Add(EcomSalesCouponSetupLine."No.");
            until EcomSalesCouponSetupLine.Next() = 0;
    end;

    internal procedure SetEcomSaleCouponLineFilter(var EcomSalesCouponSetupLine: Record "NPR NpDc Iss.OnEcomSale S.Line"; VariantCode: Code[10])
    begin
        EcomSalesCouponSetupLine.SetRange(Type, EcomSalesCouponSetupLine.Type::Item);
        if VariantCode <> '' then
            EcomSalesCouponSetupLine.SetFilter("Variant Code", '%1|%2', '', VariantCode)
        else
            EcomSalesCouponSetupLine.SetRange("Variant Code", VariantCode);
        EcomSalesCouponSetupLine.SetFilter("Coupon Type", '<>%1', '');
    end;

    internal procedure SetWalletCouponSetupFilter(var WalletCouponSetup: Record "NPR WalletCouponSetup")
    begin
        WalletCouponSetup.SetFilter("Coupon Type", '<>%1', '');
    end;

    internal procedure SetEnabledCouponTypeFilter(var CouponType: Record "NPR NpDc Coupon Type")
    begin
        CouponType.SetRange(Enabled, true);
    end;

    local procedure CouponTypeIsEnabled(CouponTypeCode: Code[20]): Boolean
    var
        CouponType: Record "NPR NpDc Coupon Type";
    begin
        if not CouponType.Get(CouponTypeCode) then
            exit(false);
        exit(CouponType.Enabled);
    end;

    local procedure LoadEnabledCouponTypes(var EnabledCouponTypes: Dictionary of [Code[20], Boolean])
    var
        CouponType: Record "NPR NpDc Coupon Type";
    begin
        CouponType.ReadIsolation := IsolationLevel::ReadCommitted;
        SetEnabledCouponTypeFilter(CouponType);
        CouponType.SetLoadFields(Code);
        if CouponType.FindSet() then
            repeat
                EnabledCouponTypes.Add(CouponType.Code, true);
            until CouponType.Next() = 0;
    end;

    local procedure CheckCouponTypesEligible(EcomSalesLine: Record "NPR Ecom Sales Line"; var CouponTypes: List of [Code[20]])
    var
        CouponType: Record "NPR NpDc Coupon Type";
        SupportedModuleList: List of [Code[20]];
        UnsupportedModuleErr: Label 'Coupon type %1 has Issue Coupon Module %2 which is not supported for ecommerce sales documents. Supported modules: %3. Ecommerce sales document line: %4', Comment = '%1 - coupon type, %2 - module code, %3 - supported module codes, %4 - ecommerce sales document line record Id.', Locked = true;
    begin
        if not FindUnsupportedCouponType(CouponTypes, CouponType) then
            exit;
        SupportedModuleList := SupportedModules();
        Error(UnsupportedModuleErr, CouponType.Code, CouponType."Issue Coupon Module", SupportedModuleListStr(SupportedModuleList), EcomSalesLine.RecordId());
    end;

    local procedure SupportedModules(): List of [Code[20]]
    var
        AttractionWalletCoupon: Codeunit "NPR AttractionWalletCoupon";
        OnEcomSaleCouponModule: Codeunit "NPR OnEcomSaleCouponModule";
        ModuleList: List of [Code[20]];
    begin
        ModuleList.Add(AttractionWalletCoupon.ModuleCode());
        ModuleList.Add(OnEcomSaleCouponModule.ModuleCode());
        exit(ModuleList);
    end;

    local procedure SupportedModuleListStr(var ModuleList: List of [Code[20]]): Text
    var
        ModuleCode: Code[20];
        Result: Text;
    begin
        foreach ModuleCode in ModuleList do begin
            if Result <> '' then
                Result += ', ';
            Result += ModuleCode;
        end;
        exit(Result);
    end;

    internal procedure EnsureNoAttractionCouponsOutsideWallets(EcomSalesHeader: Record "NPR Ecom Sales Header")
    var
        EcomSalesLine: Record "NPR Ecom Sales Line";
        AttractionWalletCoupon: Codeunit "NPR AttractionWalletCoupon";
        EcomCreateWalletMgt: Codeunit "NPR EcomCreateWalletMgt";
        AttrCouponOutsideWalletErr: Label 'Ecommerce sales document line %1 represents a coupon line with coupon type that has "Issue Coupon Module" set to "%2", but this line is not part of an attraction wallet bundle. Please ensure that all such coupon lines are part of an attraction wallet bundle before submitting the ecommerce sales document.', Comment = '%1 - ecommerce sales document line record Id, %2 - issue coupon module On-Attraction-Wallet', Locked = true;
    begin
        EcomSalesLine.SetCurrentKey("Document Entry No.", Subtype);
        EcomSalesLine.SetRange("Document Entry No.", EcomSalesHeader."Entry No.");
        EcomSalesLine.SetRange(Subtype, EcomSalesLine.Subtype::Coupon);
        if EcomSalesLine.FindSet() then
            repeat
                if HasCouponIssueModuleOnAttractionWallet(EcomSalesLine) then
                    if not EcomCreateWalletMgt.IsPartOfAttractionWalletBundle(EcomSalesLine) then
                        Error(AttrCouponOutsideWalletErr, EcomSalesLine.RecordId(), AttractionWalletCoupon.ModuleCode());
            until EcomSalesLine.Next() = 0;
    end;

    local procedure HasCouponIssueModuleOnAttractionWallet(EcomSalesLine: Record "NPR Ecom Sales Line"): Boolean
    var
        CouponTypes: List of [Code[20]];
        CouponTypeCode: Code[20];
    begin
        if IsCouponItem(EcomSalesLine, true, CouponTypes, false) then
            foreach CouponTypeCode in CouponTypes do
                if IsCouponIssueModuleOnAttractionWallet(CouponTypeCode) then
                    exit(true);
        exit(false);
    end;

    local procedure IsCouponIssueModuleOnAttractionWallet(CouponTypeCode: Code[20]): Boolean
    var
        CouponType: Record "NPR NpDc Coupon Type";
    begin
        if not CouponType.Get(CouponTypeCode) then
            exit(false);
        exit(IsCouponIssueModuleOnAttractionWallet(CouponType));
    end;

    local procedure IsCouponIssueModuleOnAttractionWallet(CouponType: Record "NPR NpDc Coupon Type"): Boolean
    var
        AttractionWalletCoupon: Codeunit "NPR AttractionWalletCoupon";
    begin
        exit(CouponType."Issue Coupon Module" = AttractionWalletCoupon.ModuleCode());
    end;
}
#endif
