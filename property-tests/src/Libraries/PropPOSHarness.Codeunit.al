codeunit 87012 "NPR Prop POS Harness"
{
    Access = Internal;

    // Self-contained POS environment setup, randomized action driver, discount setup builders,
    // and invariant oracles for NP Retail property tests.

    var
        _LibraryERM: Codeunit "Library - ERM";
        _LibraryInventory: Codeunit "Library - Inventory";
        _LibrarySales: Codeunit "Library - Sales";
        _LibraryUtility: Codeunit "Library - Utility";
        _LibraryWarehouse: Codeunit "Library - Warehouse";
        _Assert: Codeunit Assert;
        _NoSeriesSeq: Integer;

    #region Environment Setup

    procedure CreatePOSEnvironment(var POSUnit: Record "NPR POS Unit"; var POSStore: Record "NPR POS Store"; var POSPostingProfile: Record "NPR POS Posting Profile"; var CashPaymentMethod: Record "NPR POS Payment Method"; VatPct: Decimal; RoundingPrecision: Decimal)
    var
        POSSetup: Record "NPR POS Setup";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSViewProfile: Record "NPR POS View Profile";
        POSPaymentBin: Record "NPR POS Payment Bin";
        Location: Record Location;
        POSManagePOSUnit: Codeunit "NPR POS Manage POS Unit";
    begin
        EnsurePOSSetup(POSSetup);
        CreatePostingProfile(POSPostingProfile, VatPct, RoundingPrecision);

        _LibraryWarehouse.CreateLocationWithInventoryPostingSetup(Location);

        POSStore.Init();
        POSStore.Validate(
            Code,
            CopyStr(
                _LibraryUtility.GenerateRandomCode(POSStore.FieldNo(Code), Database::"NPR POS Store"),
                1, MaxStrLen(POSStore.Code)));
        POSStore.Validate("Location Code", Location.Code);
        POSStore.Validate("POS Posting Profile", POSPostingProfile.Code);
        POSStore.Insert(true);

        CreatePOSAuditProfile(POSAuditProfile);
        CreatePOSViewProfile(POSViewProfile);
        CreatePOSPaymentBin(POSPaymentBin, false);

        POSUnit.Init();
        POSUnit.Validate(
            "No.",
            CopyStr(
                _LibraryUtility.GenerateRandomCode(POSUnit.FieldNo("No."), Database::"NPR POS Unit"),
                1, MaxStrLen(POSUnit."No.")));
        POSUnit.Validate("POS Store Code", POSStore.Code);
        POSUnit.Validate("POS Audit Profile", POSAuditProfile.Code);
        POSUnit.Validate("POS View Profile", POSViewProfile.Code);
        POSUnit.Validate("Default POS Payment Bin", POSPaymentBin."No.");
        POSUnit.Insert(true);

        POSUnit.Validate(Status, POSUnit.Status::CLOSED);
        POSUnit.Modify(true);
        POSManagePOSUnit.OpenPosUnit(POSUnit);

        CreatePaymentMethod(CashPaymentMethod, POSStore, POSPostingProfile, CashPaymentMethod."Processing Type"::CASH, RoundingPrecision);
    end;

    procedure SetViewShowPricesInclVAT(POSUnit: Record "NPR POS Unit"; ShowPricesInclVAT: Boolean)
    var
        POSViewProfile: Record "NPR POS View Profile";
    begin
        if POSViewProfile.Get(POSUnit."POS View Profile") then begin
            POSViewProfile.Validate("Show Prices Including VAT", ShowPricesInclVAT);
            POSViewProfile.Modify(true);
        end;
    end;

    procedure CreatePaymentMethod(var POSPaymentMethod: Record "NPR POS Payment Method"; POSStore: Record "NPR POS Store"; POSPostingProfile: Record "NPR POS Posting Profile"; ProcessingType: Enum "NPR Payment Processing Type"; RoundingPrecision: Decimal)
    var
        ReturnPaymentMethod: Record "NPR POS Payment Method";
        POSPaymentBin: Record "NPR POS Payment Bin";
        POSPostingSetup: Record "NPR POS Posting Setup";
        GLAccount: Record "G/L Account";
    begin
        POSPaymentMethod.Init();
        POSPaymentMethod.Validate(
            Code,
            CopyStr(
                _LibraryUtility.GenerateRandomCode(POSPaymentMethod.FieldNo(Code), Database::"NPR POS Payment Method"),
                1, MaxStrLen(POSPaymentMethod.Code)));
        POSPaymentMethod.Validate("Processing Type", ProcessingType);
        POSPaymentMethod.Validate("Currency Code", '');
        POSPaymentMethod.Validate("Post Condensed", false);
        POSPaymentMethod.Validate("Rounding Gains Account", _LibraryERM.CreateGLAccountNo());
        POSPaymentMethod.Validate("Rounding Losses Account", _LibraryERM.CreateGLAccountNo());
        POSPaymentMethod.Validate("Rounding Precision", RoundingPrecision);
        POSPaymentMethod.Insert(true);

        if ProcessingType = ProcessingType::CASH then
            POSPaymentMethod.Validate("Return Payment Method Code", POSPaymentMethod.Code)
        else begin
            CreatePaymentMethod(ReturnPaymentMethod, POSStore, POSPostingProfile, ReturnPaymentMethod."Processing Type"::CASH, RoundingPrecision);
            POSPaymentMethod.Validate("Return Payment Method Code", ReturnPaymentMethod.Code);
        end;

        CreatePOSPaymentBin(POSPaymentBin, true);
        POSPaymentMethod.Validate("Bin for Virtual-Count", POSPaymentBin."No.");
        POSPaymentMethod.Validate("Include In Counting", POSPaymentMethod."Include In Counting"::VIRTUAL);
        POSPaymentMethod.Modify(true);

        POSPostingSetup.Init();
        POSPostingSetup.Validate("POS Store Code", POSStore.Code);
        POSPostingSetup.Validate("POS Payment Method Code", POSPaymentMethod.Code);
        POSPostingSetup.Validate("POS Payment Bin Code", '');
        if ProcessingType = ProcessingType::CASH then begin
            GLAccount.Get(_LibraryERM.CreateGLAccountNo());
            POSPostingSetup.Validate("Account Type", POSPostingSetup."Account Type"::"Bank Account");
            POSPostingSetup.Validate("Account No.", _LibraryERM.CreateBankAccountNoWithNewPostingGroup(GLAccount));
        end else begin
            POSPostingSetup.Validate("Account Type", POSPostingSetup."Account Type"::"G/L Account");
            POSPostingSetup.Validate("Account No.", _LibraryERM.CreateGLAccountNo());
        end;
        POSPostingSetup.Validate("Difference Account Type", POSPostingSetup."Difference Account Type"::"G/L Account");
        POSPostingSetup.Validate("Difference Acc. No.", POSPostingProfile."POS Posting Diff. Account");
        POSPostingSetup.Validate("Difference Acc. No. (Neg)", POSPostingProfile."POS Posting Diff. Account");
        if not POSPostingSetup.Insert(true) then
            POSPostingSetup.Modify(true);
    end;

    procedure CreateMockEFTSetup(POSUnitNo: Code[10]; PaymentMethodCode: Code[10])
    var
        EFTSetup: Record "NPR EFT Setup";
        EFTTestMockIntegration: Codeunit "NPR EFT Test Mock Integrat.";
    begin
        if not EFTSetup.Get(PaymentMethodCode, POSUnitNo) then begin
            EFTSetup.Init();
            EFTSetup."POS Unit No." := POSUnitNo;
            EFTSetup."Payment Type POS" := PaymentMethodCode;
            EFTSetup."EFT Integration Type" := EFTTestMockIntegration.IntegrationType();
            EFTSetup.Insert();
        end else begin
            EFTSetup."EFT Integration Type" := EFTTestMockIntegration.IntegrationType();
            EFTSetup.Modify();
        end;
    end;

    procedure CreateSellableItem(var Item: Record Item; POSStore: Record "NPR POS Store"; POSPostingProfile: Record "NPR POS Posting Profile"; UnitPrice: Decimal; PriceIncludesVAT: Boolean; VatPct: Decimal; ItemType: Enum "Item Type"; AllowLineDisc: Boolean; BlockCustomDisc: Boolean)
    var
        NewItem: Record Item;
        VATProdPostingGroup: Record "VAT Product Posting Group";
        ItemUnitOfMeasure: Record "Item Unit of Measure";
    begin
        // Use a fresh local Record Item so Library - Inventory.CreateItem never runs Clear() on a
        // previously fetched caller record (avoids al-runner's unpinned AreFieldsLoaded refusal on BC29).
        _LibraryInventory.CreateItem(NewItem);
        NewItem.Validate(Type, ItemType);

        _LibraryERM.CreateVATProductPostingGroup(VATProdPostingGroup);
        EnsureVATPostingSetup(POSPostingProfile."VAT Bus. Posting Group", VATProdPostingGroup.Code, VatPct);
        NewItem.Validate("VAT Prod. Posting Group", VATProdPostingGroup.Code);
        NewItem.Validate("Price Includes VAT", PriceIncludesVAT);
        NewItem.Validate("VAT Bus. Posting Gr. (Price)", POSPostingProfile."VAT Bus. Posting Group");
        NewItem.Validate("Unit Price", UnitPrice);
        if UnitPrice > 0.02 then
            NewItem.Validate("Unit Cost", Round(UnitPrice * 0.4, 0.01))
        else
            NewItem.Validate("Unit Cost", 0.01);
        NewItem.Validate("Allow Invoice Disc.", AllowLineDisc);
        NewItem.Validate("NPR Custom Discount Blocked", BlockCustomDisc);
        NewItem.Modify(true);

        if NewItem."Base Unit of Measure" <> '' then
            if not ItemUnitOfMeasure.Get(NewItem."No.", NewItem."Base Unit of Measure") then
                _LibraryInventory.CreateItemUnitOfMeasure(ItemUnitOfMeasure, NewItem."No.", NewItem."Base Unit of Measure", 1);

        EnsureCompleteItemPostingSetup(NewItem, POSStore, POSPostingProfile, VatPct);
        Item := NewItem;
    end;

    procedure AddAlternateUOM(Item: Record Item; QtyPerUOM: Decimal): Code[10]
    var
        UnitOfMeasure: Record "Unit of Measure";
        ItemUnitOfMeasure: Record "Item Unit of Measure";
    begin
        _LibraryInventory.CreateUnitOfMeasureCode(UnitOfMeasure);
        _LibraryInventory.CreateItemUnitOfMeasure(ItemUnitOfMeasure, Item."No.", UnitOfMeasure.Code, QtyPerUOM);
        exit(ItemUnitOfMeasure.Code);
    end;

    procedure CreatePOSCustomer(var Customer: Record Customer; POSPostingProfile: Record "NPR POS Posting Profile"; PricesIncludingVAT: Boolean; AllowLineDisc: Boolean; CustDiscGroupCode: Code[20])
    begin
        _LibrarySales.CreateCustomer(Customer);
        Customer.Validate("Gen. Bus. Posting Group", POSPostingProfile."Gen. Bus. Posting Group");
        Customer.Validate("VAT Bus. Posting Group", POSPostingProfile."VAT Bus. Posting Group");
        Customer.Validate("Prices Including VAT", PricesIncludingVAT);
        Customer.Validate("Allow Line Disc.", AllowLineDisc);
        Customer.Validate("Customer Disc. Group", CustDiscGroupCode);
        Customer.Modify(true);
    end;

    procedure EnsureCompleteItemPostingSetup(Item: Record Item; POSStore: Record "NPR POS Store"; POSPostingProfile: Record "NPR POS Posting Profile"; VatPct: Decimal)
    var
        VATPostingSetup: Record "VAT Posting Setup";
        GeneralPostingSetup: Record "General Posting Setup";
        InventoryPostingSetup: Record "Inventory Posting Setup";
    begin
        EnsureVATPostingSetup(POSPostingProfile."VAT Bus. Posting Group", Item."VAT Prod. Posting Group", VatPct, VATPostingSetup);

        if not GeneralPostingSetup.Get(POSPostingProfile."Gen. Bus. Posting Group", Item."Gen. Prod. Posting Group") then
            _LibraryERM.CreateGeneralPostingSetup(GeneralPostingSetup, POSPostingProfile."Gen. Bus. Posting Group", Item."Gen. Prod. Posting Group");
        if GeneralPostingSetup."Sales Account" = '' then
            GeneralPostingSetup.Validate("Sales Account", _LibraryERM.CreateGLAccountNo());
        if GeneralPostingSetup."Sales Credit Memo Account" = '' then
            GeneralPostingSetup.Validate("Sales Credit Memo Account", _LibraryERM.CreateGLAccountNo());
        if GeneralPostingSetup."Sales Line Disc. Account" = '' then
            GeneralPostingSetup.Validate("Sales Line Disc. Account", _LibraryERM.CreateGLAccountNo());
        if GeneralPostingSetup."Sales Inv. Disc. Account" = '' then
            GeneralPostingSetup.Validate("Sales Inv. Disc. Account", _LibraryERM.CreateGLAccountNo());
        if GeneralPostingSetup."COGS Account" = '' then
            GeneralPostingSetup.Validate("COGS Account", _LibraryERM.CreateGLAccountNo());
        if GeneralPostingSetup."Inventory Adjmt. Account" = '' then
            GeneralPostingSetup.Validate("Inventory Adjmt. Account", _LibraryERM.CreateGLAccountNo());
        if GeneralPostingSetup."Direct Cost Applied Account" = '' then
            GeneralPostingSetup.Validate("Direct Cost Applied Account", _LibraryERM.CreateGLAccountNo());
        GeneralPostingSetup.Modify(true);

        if (Item.Type = Item.Type::Inventory) and (Item."Inventory Posting Group" <> '') then
            if not InventoryPostingSetup.Get(POSStore."Location Code", Item."Inventory Posting Group") then begin
                _LibraryInventory.CreateInventoryPostingSetup(InventoryPostingSetup, POSStore."Location Code", Item."Inventory Posting Group");
                InventoryPostingSetup.Validate("Inventory Account", _LibraryERM.CreateGLAccountNo());
                InventoryPostingSetup.Modify(true);
            end else
                if InventoryPostingSetup."Inventory Account" = '' then begin
                    InventoryPostingSetup.Validate("Inventory Account", _LibraryERM.CreateGLAccountNo());
                    InventoryPostingSetup.Modify(true);
                end;
    end;

    procedure EnsureVATPostingSetup(VATBusPostingGroup: Code[20]; VATProdPostingGroup: Code[20]; VatPct: Decimal)
    var
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        EnsureVATPostingSetup(VATBusPostingGroup, VATProdPostingGroup, VatPct, VATPostingSetup);
    end;

    procedure EnsureVATPostingSetup(VATBusPostingGroup: Code[20]; VATProdPostingGroup: Code[20]; VatPct: Decimal; var VATPostingSetup: Record "VAT Posting Setup")
    begin
        if not VATPostingSetup.Get(VATBusPostingGroup, VATProdPostingGroup) then
            _LibraryERM.CreateVATPostingSetup(VATPostingSetup, VATBusPostingGroup, VATProdPostingGroup);
        VATPostingSetup.Validate("VAT Calculation Type", VATPostingSetup."VAT Calculation Type"::"Normal VAT");
        VATPostingSetup.Validate("VAT %", VatPct);
        if VATPostingSetup."VAT Identifier" = '' then
            VATPostingSetup.Validate("VAT Identifier", CopyStr(VATProdPostingGroup, 1, MaxStrLen(VATPostingSetup."VAT Identifier")));
        if VATPostingSetup."Sales VAT Account" = '' then
            VATPostingSetup.Validate("Sales VAT Account", _LibraryERM.CreateGLAccountNo());
        if VATPostingSetup."Purchase VAT Account" = '' then
            VATPostingSetup.Validate("Purchase VAT Account", _LibraryERM.CreateGLAccountNo());
        VATPostingSetup.Modify(true);
    end;

    procedure EnableOnlyDiscountTable(SourceTableId: Integer)
    var
        DiscountPriority: Record "NPR Discount Priority";
        DiscountPriorityList: TestPage "NPR Discount Priority List";
    begin
        DiscountPriority.DeleteAll();
        DiscountPriorityList.OpenView();
        DiscountPriorityList.Close();

        DiscountPriority.Reset();
        if DiscountPriority.FindSet(true) then
            repeat
                DiscountPriority.Validate(Disabled, DiscountPriority."Table ID" <> SourceTableId);
                EnsureDiscountPriorityNoSeries(DiscountPriority);
                DiscountPriority.Modify(true);
            until DiscountPriority.Next() = 0;
    end;

    procedure EnableAllDiscountTables()
    var
        DiscountPriority: Record "NPR Discount Priority";
        DiscountPriorityList: TestPage "NPR Discount Priority List";
    begin
        DiscountPriority.DeleteAll();
        DiscountPriorityList.OpenView();
        DiscountPriorityList.Close();

        DiscountPriority.Reset();
        if DiscountPriority.FindSet(true) then
            repeat
                DiscountPriority.Validate(Disabled, false);
                EnsureDiscountPriorityNoSeries(DiscountPriority);
                DiscountPriority.Modify(true);
            until DiscountPriority.Next() = 0;
    end;

    procedure CleanAllDiscountSetups()
    var
        MixedDiscount: Record "NPR Mixed Discount";
        MixedDiscountLine: Record "NPR Mixed Discount Line";
        MixedDiscountLevel: Record "NPR Mixed Discount Level";
        QtyDiscountHeader: Record "NPR Quantity Discount Header";
        QtyDiscountLine: Record "NPR Quantity Discount Line";
        PeriodDiscount: Record "NPR Period Discount";
        PeriodDiscountLine: Record "NPR Period Discount Line";
        PriceListHeader: Record "Price List Header";
        PriceListLine: Record "Price List Line";
    begin
        MixedDiscountLevel.DeleteAll();
        MixedDiscountLine.DeleteAll();
        MixedDiscount.DeleteAll();
        QtyDiscountLine.DeleteAll();
        QtyDiscountHeader.DeleteAll();
        PeriodDiscountLine.DeleteAll();
        PeriodDiscount.DeleteAll();
        PriceListLine.SetRange("Price Type", PriceListLine."Price Type"::Sale);
        PriceListLine.SetRange("Amount Type", PriceListLine."Amount Type"::Discount);
        PriceListLine.DeleteAll();
        PriceListHeader.SetRange("Price Type", PriceListHeader."Price Type"::Sale);
        PriceListHeader.SetRange("Amount Type", PriceListHeader."Amount Type"::Discount);
        PriceListHeader.DeleteAll();
    end;

    /// <summary>
    /// Creates a standard BC Sales Price List discount rule via validated Price List Header + Price List Line
    /// (matching the Sales Price List card page lifecycle: Draft -> validated lines -> Active).
    /// </summary>
    procedure CreateValidatedPriceListDiscount(SourceType: Enum "Price Source Type"; SourceNo: Code[20]; AssetType: Enum "Price Asset Type"; AssetNo: Code[20]; UOMCode: Code[10]; MinQty: Decimal; LineDiscPct: Decimal; var CreatedPriceListCode: Code[20])
    var
        PriceListHeader: Record "Price List Header";
        PriceListLine: Record "Price List Line";
        ExistingLine: Record "Price List Line";
        LibraryPriceCalculation: Codeunit "Library - Price Calculation";
        StartDate: Date;
    begin
        // Pick an effective Starting Date (<= Today) not yet used by any active Sale Price List Line
        // for this asset (regardless of defaulted UOM/source) so activating the Price List Header does
        // not trigger Modal Page 7003 ("Duplicate Price Lines").
        StartDate := Today() - 7;
        ExistingLine.SetRange("Price Type", ExistingLine."Price Type"::Sale);
        ExistingLine.SetRange(Status, ExistingLine.Status::Active);
        ExistingLine.SetRange("Asset Type", AssetType);
        ExistingLine.SetRange("Asset No.", AssetNo);
        ExistingLine.SetRange("Starting Date", StartDate);
        while not ExistingLine.IsEmpty() do begin
            StartDate -= 1;
            ExistingLine.SetRange("Starting Date", StartDate);
        end;

        LibraryPriceCalculation.CreatePriceHeader(PriceListHeader, Enum::"Price Type"::Sale, SourceType, SourceNo);
        PriceListHeader.Validate("Amount Type", PriceListHeader."Amount Type"::Discount);
        PriceListHeader.Validate("Starting Date", StartDate);
        PriceListHeader.Validate("Ending Date", Today() + 7);
        PriceListHeader.Modify(true);

        LibraryPriceCalculation.CreatePriceListLine(PriceListLine, PriceListHeader, Enum::"Price Amount Type"::Discount, AssetType, AssetNo);
        if (AssetType = AssetType::Item) and (UOMCode <> '') then
            PriceListLine.Validate("Unit of Measure Code", UOMCode);
        PriceListLine.Validate("Minimum Quantity", MinQty);
        PriceListLine.Validate("Line Discount %", LineDiscPct);
        PriceListLine.Validate("Starting Date", StartDate);
        PriceListLine.Validate("Ending Date", Today() + 7);
        PriceListLine.Modify(true);

        if SourceType = SourceType::"All Customers" then
            PriceListHeader.Validate("Allow Updating Defaults", true);
        PriceListHeader.Validate(Status, PriceListHeader.Status::Active);
        PriceListHeader.Modify(true);
        CreatedPriceListCode := PriceListHeader.Code;
    end;

    #endregion

    #region POS Session & Action Drivers

    procedure StartCleanSessionAndSale(var POSSession: Codeunit "NPR POS Session"; POSUnit: Record "NPR POS Unit"; var POSSale: Codeunit "NPR POS Sale")
    var
        POSBackgroundTaskAPI: Codeunit "NPR POS Background Task API";
        POSBackgroundTaskManager: Codeunit "NPR POS Backgr. Task Manager";
        POSPageStack: Codeunit "NPR Prop POS Page Stack";
        UserSetup: Record "User Setup";
    begin
        POSSession.ClearAll();
        Clear(POSSession);

        if not UserSetup.Get(UserId()) then begin
            UserSetup.Init();
            UserSetup."User ID" := CopyStr(UserId(), 1, MaxStrLen(UserSetup."User ID"));
            UserSetup.Insert();
        end;
        UserSetup."NPR POS Unit No." := POSUnit."No.";
        UserSetup.Modify();

        POSPageStack.SetIsPOSStack(true);
        POSBackgroundTaskAPI.Initialize(POSBackgroundTaskManager);
        POSSession.Constructor(POSBackgroundTaskAPI);
        POSSession.SetReportErrorMessage(true);
        POSSession.StartPOSSession();
        POSSession.StartTransaction();
        POSSession.GetSale(POSSale);
    end;

    procedure TryAddItemLine(var POSSession: Codeunit "NPR POS Session"; ItemNo: Code[20]; Qty: Decimal; UnitOfMeasure: Code[10]; UnitPriceOverride: Decimal): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetAddItem(POSSession, ItemNo, Qty, UnitOfMeasure, UnitPriceOverride);
        exit(ActionExec.Run());
    end;

    procedure TryChangeQuantityOnLine(var POSSession: Codeunit "NPR POS Session"; LineNo: Integer; NewQty: Decimal): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetChangeQty(POSSession, LineNo, NewQty);
        exit(ActionExec.Run());
    end;

    procedure TryApplyManualDiscount(var POSSession: Codeunit "NPR POS Session"; LineNo: Integer; DiscountType: Option TotalAmount,TotalDiscountAmount,DiscountPercentABS,DiscountPercentREL,LineAmount,LineDiscountAmount,LineDiscountPercentABS,LineDiscountPercentREL,LineUnitPrice,ClearLineDiscount,ClearTotalDiscount,DiscountPercentExtra,LineDiscountPercentExtra; InputValue: Decimal; TargetOption: Integer; InputIncludesTaxOpt: Integer): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetManualDiscount(POSSession, LineNo, DiscountType, InputValue, TargetOption, InputIncludesTaxOpt);
        exit(ActionExec.Run());
    end;

    procedure TryChangeLineAmount(var POSSession: Codeunit "NPR POS Session"; LineNo: Integer; NewAmount: Decimal): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetChangeLineAmount(POSSession, LineNo, NewAmount);
        exit(ActionExec.Run());
    end;

    procedure TryToggleBlockDiscount(var POSSession: Codeunit "NPR POS Session"; LineNo: Integer): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetToggleBlockDiscount(POSSession, LineNo);
        exit(ActionExec.Run());
    end;

    procedure TryDeleteSaleLine(var POSSession: Codeunit "NPR POS Session"; LineNo: Integer): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetDeleteSaleLine(POSSession, LineNo);
        exit(ActionExec.Run());
    end;

    procedure TryMergeSimilarLines(var POSSession: Codeunit "NPR POS Session"): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetMergeSimilarLines(POSSession);
        exit(ActionExec.Run());
    end;

    procedure TryChangeLineUOM(var POSSession: Codeunit "NPR POS Session"; LineNo: Integer; NewUOM: Code[10]): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetChangeUOM(POSSession, LineNo, NewUOM);
        exit(ActionExec.Run());
    end;

    procedure TryAttachOrRemoveCustomer(var POSSession: Codeunit "NPR POS Session"; CustomerNo: Code[20]): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
    begin
        Commit();
        ClearLastError();
        ActionExec.SetAttachOrRemoveCustomer(POSSession, CustomerNo);
        exit(ActionExec.Run());
    end;

    procedure TryPayAndEndSale(var POSSession: Codeunit "NPR POS Session"; PaymentMethodCode: Code[10]; PayAmount: Decimal; var CreatedPOSEntry: Record "NPR POS Entry"; var SaleEnded: Boolean): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
        EntryNo: Integer;
        Ok: Boolean;
    begin
        Clear(CreatedPOSEntry);
        SaleEnded := false;
        Commit();
        ClearLastError();
        ActionExec.SetPayAndEndSale(POSSession, PaymentMethodCode, PayAmount);
        Ok := ActionExec.Run();
        if Ok then begin
            ActionExec.GetSaleEndResult(EntryNo, SaleEnded);
            if SaleEnded and (EntryNo <> 0) then
                CreatedPOSEntry.Get(EntryNo);
        end;
        exit(Ok);
    end;

    procedure TryEndZeroBalanceSale(var POSSession: Codeunit "NPR POS Session"; var CreatedPOSEntry: Record "NPR POS Entry"; var SaleEnded: Boolean): Boolean
    var
        ActionExec: Codeunit "NPR Prop POS Action Exec";
        EntryNo: Integer;
        Ok: Boolean;
    begin
        Clear(CreatedPOSEntry);
        SaleEnded := false;
        Commit();
        ClearLastError();
        ActionExec.SetEndZeroBalanceSale(POSSession);
        Ok := ActionExec.Run();
        if Ok then begin
            ActionExec.GetSaleEndResult(EntryNo, SaleEnded);
            if SaleEnded and (EntryNo <> 0) then
                CreatedPOSEntry.Get(EntryNo);
        end;
        exit(Ok);
    end;

    procedure PickRandomItemSaleLine(var POSSession: Codeunit "NPR POS Session"; var Rand: Codeunit "NPR Prop Random Generators"; var SelectedLine: Record "NPR POS Sale Line"): Boolean
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
        TargetIdx: Integer;
        CurrIdx: Integer;
    begin
        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        SelectedLine.Reset();
        SelectedLine.SetRange("Register No.", SalePOS."Register No.");
        SelectedLine.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SelectedLine.SetRange("Line Type", SelectedLine."Line Type"::Item);
        if SelectedLine.IsEmpty() then
            exit(false);

        TargetIdx := Rand.PickInt(1, SelectedLine.Count());
        SelectedLine.FindSet();
        for CurrIdx := 1 to TargetIdx - 1 do
            SelectedLine.Next();
        exit(true);
    end;

    /// <summary>
    /// Runs one randomized POS action against an active sale, logging the action and outcome to Rand's trace.
    /// Designed to be shared across Mix, Quantity, Period, and Standard BC Sales discount property suites.
    /// </summary>
    procedure ExecuteRandomPOSAction(var POSSession: Codeunit "NPR POS Session"; var Rand: Codeunit "NPR Prop Random Generators"; ItemNos: List of [Code[20]]; AltUOMByItem: Dictionary of [Code[20], Code[10]]; CustomerNos: List of [Code[20]])
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        ItemNo: Code[20];
        CustomerNo: Code[20];
        AltUOM: Code[10];
        Qty: Decimal;
        InputVal: Decimal;
        ActionRoll: Integer;
        DiscType: Integer;
        TargetOpt: Integer;
        TaxInputOpt: Integer;
        HasLine: Boolean;
        Ok: Boolean;
    begin
        HasLine := PickRandomItemSaleLine(POSSession, Rand, SaleLinePOS);

        // If basket is empty, bias heavily toward adding an item first.
        if not HasLine then
            ActionRoll := 1
        else
            ActionRoll := Rand.PickInt(1, 100);

        case true of
            ActionRoll <= 26:
                begin
                    ItemNo := ItemNos.Get(Rand.PickInt(1, ItemNos.Count()));
                    Qty := Rand.NextSignedQuantity(true, 18);
                    AltUOM := '';
                    if AltUOMByItem.ContainsKey(ItemNo) and Rand.ChancePct(25) then
                        AltUOM := AltUOMByItem.Get(ItemNo);
                    Ok := TryAddItemLine(POSSession, ItemNo, Qty, AltUOM, 0);
                    Rand.LogStep(StrSubstNo('AddItem(%1, qty=%2, uom=%3) -> ok=%4 err=%5', ItemNo, Qty, AltUOM, Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'AddItem', Rand);
                end;
            ActionRoll <= 42:
                begin
                    Qty := Rand.NextSignedQuantity(true, 22);
                    Ok := TryChangeQuantityOnLine(POSSession, SaleLinePOS."Line No.", Qty);
                    Rand.LogStep(StrSubstNo('ChangeQty(line=%1, item=%2, qty=%3) -> ok=%4 err=%5', SaleLinePOS."Line No.", SaleLinePOS."No.", Qty, Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'ChangeQty', Rand);
                end;
            ActionRoll <= 68:
                begin
                    // Exercise all 13 manual POS discount action types (line/total, abs/rel/extra/amount/clear/unit price).
                    DiscType := Rand.PickInt(0, 12);
                    TargetOpt := Rand.PickInt(0, 3); // Auto, Positive Only, Negative Only, All (skip Ask modal)
                    TaxInputOpt := Rand.PickInt(0, 2); // Always, IfPricesInclTax, Never
                    case DiscType of
                        2, 3, 6, 7, 11, 12:
                            InputVal := Rand.NextDiscountPct();
                        8:
                            InputVal := Rand.NextUnitPrice(true);
                        9, 10:
                            InputVal := 0;
                        else
                            InputVal := Rand.NextFuzzyAmount(Abs(SaleLinePOS."Unit Price" * SaleLinePOS.Quantity));
                    end;
                    Ok := TryApplyManualDiscount(POSSession, SaleLinePOS."Line No.", DiscType, InputVal, TargetOpt, TaxInputOpt);
                    Rand.LogStep(
                        StrSubstNo(
                            'ManualDiscount(line=%1, type=%2, val=%3, target=%4, taxOpt=%5) -> ok=%6 err=%7',
                            SaleLinePOS."Line No.", DiscType, InputVal, TargetOpt, TaxInputOpt, Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'ManualDiscount', Rand);
                end;
            ActionRoll <= 75:
                begin
                    InputVal := Rand.NextFuzzyAmount(SaleLinePOS."Amount Including VAT");
                    if (SaleLinePOS.Quantity < 0) and (InputVal > 0) then
                        InputVal := -InputVal;
                    Ok := TryChangeLineAmount(POSSession, SaleLinePOS."Line No.", InputVal);
                    Rand.LogStep(StrSubstNo('ChangeLineAmount(line=%1, amt=%2) -> ok=%3 err=%4', SaleLinePOS."Line No.", InputVal, Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'ChangeLineAmount', Rand);
                end;
            ActionRoll <= 81:
                begin
                    Ok := TryToggleBlockDiscount(POSSession, SaleLinePOS."Line No.");
                    Rand.LogStep(StrSubstNo('ToggleBlockDiscount(line=%1) -> ok=%2 err=%3', SaleLinePOS."Line No.", Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'ToggleBlockDiscount', Rand);
                end;
            ActionRoll <= 86:
                begin
                    Ok := TryDeleteSaleLine(POSSession, SaleLinePOS."Line No.");
                    Rand.LogStep(StrSubstNo('DeleteLine(line=%1, item=%2) -> ok=%3 err=%4', SaleLinePOS."Line No.", SaleLinePOS."No.", Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'DeleteLine', Rand);
                end;
            ActionRoll <= 91:
                begin
                    Ok := TryMergeSimilarLines(POSSession);
                    Rand.LogStep(StrSubstNo('MergeSimilarLines() -> ok=%1 err=%2', Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'MergeSimilarLines', Rand);
                end;
            ActionRoll <= 95:
                begin
                    if (CustomerNos.Count() > 0) and Rand.ChancePct(70) then
                        CustomerNo := CustomerNos.Get(Rand.PickInt(1, CustomerNos.Count()))
                    else
                        CustomerNo := '';
                    Ok := TryAttachOrRemoveCustomer(POSSession, CustomerNo);
                    Rand.LogStep(StrSubstNo('SetCustomer(%1) -> ok=%2 err=%3', CustomerNo, Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'SetCustomer', Rand);
                end;
            else begin
                if AltUOMByItem.ContainsKey(SaleLinePOS."No.") then begin
                    AltUOM := AltUOMByItem.Get(SaleLinePOS."No.");
                    Ok := TryChangeLineUOM(POSSession, SaleLinePOS."Line No.", AltUOM);
                    Rand.LogStep(StrSubstNo('ChangeUOM(line=%1, uom=%2) -> ok=%3 err=%4', SaleLinePOS."Line No.", AltUOM, Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'ChangeUOM', Rand);
                end else begin
                    Qty := Rand.NextSignedQuantity(true, 22);
                    Ok := TryChangeQuantityOnLine(POSSession, SaleLinePOS."Line No.", Qty);
                    Rand.LogStep(StrSubstNo('ChangeQty(line=%1, item=%2, qty=%3) -> ok=%4 err=%5', SaleLinePOS."Line No.", SaleLinePOS."No.", Qty, Ok, ShortErr(Ok)));
                    AssertNoUnexpectedActionError(Ok, 'ChangeQty', Rand);
                end;
            end;
        end;
    end;

    local procedure AssertNoUnexpectedActionError(Ok: Boolean; ActionName: Text; var Rand: Codeunit "NPR Prop Random Generators")
    var
        ErrText: Text;
        LowerErr: Text;
    begin
        if Ok then
            exit;
        ErrText := GetLastErrorText();
        LowerErr := LowerCase(ErrText);
        if (StrPos(LowerErr, 'this is a programming bug') > 0) or
           (StrPos(LowerErr, 'divide by zero') > 0) or
           (StrPos(LowerErr, 'division by zero') > 0) or
           (StrPos(LowerErr, 'overflow') > 0) or
           (StrPos(LowerErr, 'index was outside') > 0) or
           (StrPos(LowerErr, 'out of range') > 0) or
           (StrPos(LowerErr, 'object reference not set') > 0) or
           (StrPos(LowerErr, 'cannot be converted') > 0) or
           (StrPos(LowerErr, 'does not exist') > 0)
        then
            _Assert.Fail(
                StrSubstNo(
                    'UNEXPECTED RUNTIME ERROR during %1: %2\Action trace:\\%3',
                    ActionName, ErrText, Rand.FormatTrace()));
    end;

    procedure CountActiveSaleLinesWithDiscountType(var POSSession: Codeunit "NPR POS Session"; DiscountType: Option " ",Campaign,Mix,Quantity,Manual,"BOM List",,Rounding,Combination,Customer): Integer
    var
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        SaleLinePOS.SetRange("Discount Type", DiscountType);
        SaleLinePOS.SetFilter("Discount Amount", '<>0');
        exit(SaleLinePOS.Count());
    end;

    #endregion

    #region Invariant Oracles

    /// <summary>
    /// Core discount property oracle: every Item sale line in an active POS sale must satisfy
    /// 0 <= "Discount %" <= 100 regardless of discount setup or POS action sequence.
    /// </summary>
    procedure AssertAllSaleLineDiscountsInRange(var POSSession: Codeunit "NPR POS Session"; var Rand: Codeunit "NPR Prop Random Generators")
    var
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
        FailureMsg: Text;
    begin
        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);

        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
        if not SaleLinePOS.FindSet() then
            exit;

        repeat
            if (SaleLinePOS."Discount %" < 0) or (SaleLinePOS."Discount %" > 100) then begin
                FailureMsg :=
                    StrSubstNo(
                        'DISCOUNT % INVARIANT VIOLATED: Line %1 (Item %2) has Discount %% = %3 (must be within [0, 100]).\' +
                        'Line snapshot: Qty=%4, UnitPrice=%5, DiscType=%6, DiscCode=%7, DiscAmt=%8, Amt=%9, AmtInclVAT=%10, PriceInclVAT=%11, VAT%%=%12, CustomDiscBlocked=%13\' +
                        'Action trace:\\%14',
                        SaleLinePOS."Line No.",
                        SaleLinePOS."No.",
                        SaleLinePOS."Discount %",
                        SaleLinePOS.Quantity,
                        SaleLinePOS."Unit Price",
                        SaleLinePOS."Discount Type",
                        SaleLinePOS."Discount Code",
                        SaleLinePOS."Discount Amount",
                        SaleLinePOS.Amount,
                        SaleLinePOS."Amount Including VAT",
                        SaleLinePOS."Price Includes VAT",
                        SaleLinePOS."VAT %",
                        SaleLinePOS."Custom Disc Blocked",
                        Rand.FormatTrace());
                _Assert.Fail(FailureMsg);
            end;
            if (SaleLinePOS.Quantity > 0) and (SaleLinePOS."Unit Price" > 0) and
               ((SaleLinePOS."Discount Amount" < 0) or (SaleLinePOS.Amount < 0) or (SaleLinePOS."Amount Including VAT" < 0))
            then begin
                FailureMsg :=
                    StrSubstNo(
                        'DISCOUNT SIGN/AMOUNT INVARIANT VIOLATED: Positive Line %1 (Item %2) has negative DiscAmt/Amount/AmtInclVAT.\' +
                        'Line snapshot: Qty=%3, UnitPrice=%4, DiscType=%5, DiscCode=%6, Disc%%=%7, DiscAmt=%8, Amt=%9, AmtInclVAT=%10, PriceInclVAT=%11, VAT%%=%12\' +
                        'Action trace:\\%13',
                        SaleLinePOS."Line No.",
                        SaleLinePOS."No.",
                        SaleLinePOS.Quantity,
                        SaleLinePOS."Unit Price",
                        SaleLinePOS."Discount Type",
                        SaleLinePOS."Discount Code",
                        SaleLinePOS."Discount %",
                        SaleLinePOS."Discount Amount",
                        SaleLinePOS.Amount,
                        SaleLinePOS."Amount Including VAT",
                        SaleLinePOS."Price Includes VAT",
                        SaleLinePOS."VAT %",
                        Rand.FormatTrace());
                _Assert.Fail(FailureMsg);
            end;
            if (SaleLinePOS.Quantity < 0) and (SaleLinePOS."Unit Price" > 0) and
               ((SaleLinePOS."Discount Amount" > 0) or (SaleLinePOS.Amount > 0) or (SaleLinePOS."Amount Including VAT" > 0))
            then begin
                FailureMsg :=
                    StrSubstNo(
                        'DISCOUNT SIGN/AMOUNT INVARIANT VIOLATED: Negative/Return Line %1 (Item %2) has positive DiscAmt/Amount/AmtInclVAT.\' +
                        'Line snapshot: Qty=%3, UnitPrice=%4, DiscType=%5, DiscCode=%6, Disc%%=%7, DiscAmt=%8, Amt=%9, AmtInclVAT=%10, PriceInclVAT=%11, VAT%%=%12\' +
                        'Action trace:\\%13',
                        SaleLinePOS."Line No.",
                        SaleLinePOS."No.",
                        SaleLinePOS.Quantity,
                        SaleLinePOS."Unit Price",
                        SaleLinePOS."Discount Type",
                        SaleLinePOS."Discount Code",
                        SaleLinePOS."Discount %",
                        SaleLinePOS."Discount Amount",
                        SaleLinePOS.Amount,
                        SaleLinePOS."Amount Including VAT",
                        SaleLinePOS."Price Includes VAT",
                        SaleLinePOS."VAT %",
                        Rand.FormatTrace());
                _Assert.Fail(FailureMsg);
            end;
            if Abs(SaleLinePOS."Discount Amount") > Abs(Round(SaleLinePOS.Quantity * SaleLinePOS."Unit Price", 0.01)) + 0.01 then begin
                FailureMsg :=
                    StrSubstNo(
                        'DISCOUNT MAGNITUDE INVARIANT VIOLATED: Line %1 (Item %2) |DiscAmt|=%3 exceeds |Round(Qty*UnitPrice)|=%4.\' +
                        'Line snapshot: Qty=%5, UnitPrice=%6, DiscType=%7, DiscCode=%8, Disc%%=%9, Amt=%10, AmtInclVAT=%11\' +
                        'Action trace:\\%12',
                        SaleLinePOS."Line No.",
                        SaleLinePOS."No.",
                        Abs(SaleLinePOS."Discount Amount"),
                        Abs(Round(SaleLinePOS.Quantity * SaleLinePOS."Unit Price", 0.01)),
                        SaleLinePOS.Quantity,
                        SaleLinePOS."Unit Price",
                        SaleLinePOS."Discount Type",
                        SaleLinePOS."Discount Code",
                        SaleLinePOS."Discount %",
                        SaleLinePOS.Amount,
                        SaleLinePOS."Amount Including VAT",
                        Rand.FormatTrace());
                _Assert.Fail(FailureMsg);
            end;
        until SaleLinePOS.Next() = 0;
    end;

    /// <summary>
    /// Core Sale-to-Posting property oracle: if an active POS sale completed into an NPR POS Entry
    /// containing an Item sales line, that POS entry MUST post cleanly to both Item Ledger Entries
    /// and balanced G/L Entries in standard Business Central ERP.
    /// </summary>
    procedure AssertPOSEntryPostsToItemAndGL(var POSEntry: Record "NPR POS Entry"; var Rand: Codeunit "NPR Prop Random Generators")
    var
        POSEntryToPost: Record "NPR POS Entry";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        Item: Record Item;
        ItemLedgerEntry: Record "Item Ledger Entry";
        GLEntry: Record "G/L Entry";
        POSPostEntries: Codeunit "NPR POS Post Entries";
        ExpectedItemBaseQty: Decimal;
        HasInventoryItemLine: Boolean;
        HasNonZeroAmount: Boolean;
        PostingErr: Text;
    begin
        POSEntryToPost.Reset();
        POSEntryToPost.SetRange("Entry No.", POSEntry."Entry No.");

        Commit();
        ClearLastError();
        POSPostEntries.SetPostItemEntries(true);
        POSPostEntries.SetPostPOSEntries(true);
        POSPostEntries.SetStopOnError(true);
        if not POSPostEntries.Run(POSEntryToPost) then begin
            PostingErr := GetLastErrorText();
            _Assert.Fail(
                StrSubstNo(
                    'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) was created from a completed POS sale but failed to post to ERP: %3\' +
                    'Action trace:\\%4',
                    POSEntry."Entry No.", POSEntry."Document No.", PostingErr, Rand.FormatTrace()));
        end;

        POSEntry.Get(POSEntry."Entry No.");
        if POSEntry."Post Item Entry Status" <> POSEntry."Post Item Entry Status"::Posted then
            _Assert.Fail(
                StrSubstNo(
                    'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) Post Item Entry Status is %3 (expected Posted).\' +
                    'Action trace:\\%4',
                    POSEntry."Entry No.", POSEntry."Document No.", POSEntry."Post Item Entry Status", Rand.FormatTrace()));

        if POSEntry."Post Entry Status" <> POSEntry."Post Entry Status"::Posted then
            _Assert.Fail(
                StrSubstNo(
                    'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) Post Entry Status is %3 (expected Posted).\' +
                    'Action trace:\\%4',
                    POSEntry."Entry No.", POSEntry."Document No.", POSEntry."Post Entry Status", Rand.FormatTrace()));

        POSEntrySalesLine.Reset();
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        POSEntrySalesLine.SetRange(Type, POSEntrySalesLine.Type::Item);
        if POSEntrySalesLine.FindSet() then
            repeat
                if POSEntrySalesLine."Amount Incl. VAT (LCY)" <> 0 then
                    HasNonZeroAmount := true;
                if Item.Get(POSEntrySalesLine."No.") and (Item.Type in [Item.Type::Inventory, Item.Type::"Non-Inventory", Item.Type::Service]) and (POSEntrySalesLine.Quantity <> 0) then begin
                    HasInventoryItemLine := true;
                    ExpectedItemBaseQty += POSEntrySalesLine."Quantity (Base)";
                    if (POSEntrySalesLine."Item Entry No." = 0) or (not ItemLedgerEntry.Get(POSEntrySalesLine."Item Entry No.")) then
                        _Assert.Fail(
                            StrSubstNo(
                                'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) sales line %3 (Item %4, Type=%5, Qty=%6) has no posted Item Ledger Entry (Item Entry No.=%7).\' +
                                'Action trace:\\%8',
                                POSEntry."Entry No.", POSEntry."Document No.", POSEntrySalesLine."Line No.",
                                POSEntrySalesLine."No.", Item.Type, POSEntrySalesLine.Quantity, POSEntrySalesLine."Item Entry No.",
                                Rand.FormatTrace()));
                    if Abs(ItemLedgerEntry.Quantity + POSEntrySalesLine."Quantity (Base)") > 0.0001 then
                        _Assert.Fail(
                            StrSubstNo(
                                'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) line %3 Item Ledger Entry %4 qty=%5, expected -base qty=%6.\' +
                                'Action trace:\\%7',
                                POSEntry."Entry No.", POSEntry."Document No.", POSEntrySalesLine."Line No.",
                                ItemLedgerEntry."Entry No.", ItemLedgerEntry.Quantity, -POSEntrySalesLine."Quantity (Base)",
                                Rand.FormatTrace()));
                end;
            until POSEntrySalesLine.Next() = 0;

        if HasInventoryItemLine then begin
            ItemLedgerEntry.Reset();
            ItemLedgerEntry.SetRange("Document No.", POSEntry."Document No.");
            if not ItemLedgerEntry.IsEmpty() then begin
                ItemLedgerEntry.CalcSums(Quantity);
                if Abs(ItemLedgerEntry.Quantity + ExpectedItemBaseQty) > 0.0001 then
                    _Assert.Fail(
                        StrSubstNo(
                            'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) Item Ledger Entry Quantity sum = %3, expected %4.\' +
                            'Action trace:\\%5',
                            POSEntry."Entry No.", POSEntry."Document No.", ItemLedgerEntry.Quantity, -ExpectedItemBaseQty, Rand.FormatTrace()));
            end;
        end;

        GLEntry.Reset();
        GLEntry.SetRange("Document No.", POSEntry."Document No.");
        if HasNonZeroAmount and GLEntry.IsEmpty() then
            _Assert.Fail(
                StrSubstNo(
                    'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) had non-zero sales amount but posted 0 G/L Entries.\' +
                    'Action trace:\\%3',
                    POSEntry."Entry No.", POSEntry."Document No.", Rand.FormatTrace()));

        if not GLEntry.IsEmpty() then begin
            GLEntry.CalcSums(Amount);
            if GLEntry.Amount <> 0 then
                _Assert.Fail(
                    StrSubstNo(
                        'SALE-TO-POSTING INVARIANT VIOLATED: POS Entry %1 (Doc %2) G/L Entries are out of balance by %3.\' +
                        'Action trace:\\%4',
                        POSEntry."Entry No.", POSEntry."Document No.", GLEntry.Amount, Rand.FormatTrace()));
        end;
    end;

    procedure GetCurrentSaleTotal(var POSSession: Codeunit "NPR POS Session"): Decimal
    var
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        SaleAmount: Decimal;
        PaidAmount: Decimal;
        ReturnAmount: Decimal;
        Subtotal: Decimal;
    begin
        POSSession.GetPaymentLine(POSPaymentLine);
        POSPaymentLine.CalculateBalance(SaleAmount, PaidAmount, ReturnAmount, Subtotal);
        exit(SaleAmount);
    end;

    procedure GetCurrentSaleBalance(var POSSession: Codeunit "NPR POS Session"; var SaleAmount: Decimal; var PaidAmount: Decimal; var ReturnAmount: Decimal; var Subtotal: Decimal)
    var
        POSPaymentLine: Codeunit "NPR POS Payment Line";
    begin
        POSSession.GetPaymentLine(POSPaymentLine);
        POSPaymentLine.CalculateBalance(SaleAmount, PaidAmount, ReturnAmount, Subtotal);
    end;

    #endregion

    #region Private Helpers

    local procedure EnsurePOSSetup(var POSSetup: Record "NPR POS Setup")
    begin
        if POSSetup.FindFirst() then
            exit;
        POSSetup.Init();
        POSSetup.Insert();
    end;

    local procedure CreatePostingProfile(var POSPostingProfile: Record "NPR POS Posting Profile"; VatPct: Decimal; RoundingPrecision: Decimal)
    var
        SalesReceivablesSetup: Record "Sales & Receivables Setup";
        GeneralPostingSetup: Record "General Posting Setup";
        VATPostingSetup: Record "VAT Posting Setup";
        RoundingGLAcc: Record "G/L Account";
    begin
        POSPostingProfile.Init();
        POSPostingProfile.Validate(
            Code,
            CopyStr(
                _LibraryUtility.GenerateRandomCode20(POSPostingProfile.FieldNo(Code), Database::"NPR POS Posting Profile"),
                1, MaxStrLen(POSPostingProfile.Code)));
        POSPostingProfile.Insert(true);

        _LibraryERM.CreateGeneralPostingSetupInvt(GeneralPostingSetup);
        _LibraryERM.CreateVATPostingSetupWithAccounts(VATPostingSetup, VATPostingSetup."VAT Calculation Type"::"Normal VAT", VatPct);

        if SalesReceivablesSetup.Get() then begin
            SalesReceivablesSetup.Validate("VAT Bus. Posting Gr. (Price)", VATPostingSetup."VAT Bus. Posting Group");
            SalesReceivablesSetup.Modify(true);
        end;

        RoundingGLAcc.Get(_LibraryERM.CreateGLAccountWithSalesSetup());
        RoundingGLAcc.Validate("Gen. Bus. Posting Group", '');
        RoundingGLAcc.Validate("Gen. Prod. Posting Group", '');
        RoundingGLAcc.Validate("VAT Bus. Posting Group", '');
        RoundingGLAcc.Validate("VAT Prod. Posting Group", '');
        RoundingGLAcc.Validate("Gen. Posting Type", RoundingGLAcc."Gen. Posting Type"::" ");
        RoundingGLAcc.Modify(true);

        POSPostingProfile.Validate("POS Posting Diff. Account", _LibraryERM.CreateGLAccountNo());
        POSPostingProfile.Validate("Posting Diff. Account (Neg.)", POSPostingProfile."POS Posting Diff. Account");
        POSPostingProfile.Validate("Max. POS Posting Diff. (LCY)", 1.0);
        POSPostingProfile.Validate("POS Sales Rounding Account", RoundingGLAcc."No.");
        POSPostingProfile.Validate("POS Sales Amt. Rndng Precision", RoundingPrecision);
        POSPostingProfile.Validate("Gen. Bus. Posting Group", GeneralPostingSetup."Gen. Bus. Posting Group");
        POSPostingProfile.Validate("VAT Bus. Posting Group", VATPostingSetup."VAT Bus. Posting Group");
        POSPostingProfile.Validate("Posting Compression", POSPostingProfile."Posting Compression"::"Per POS Entry");
        POSPostingProfile.Validate("Item Ledger Document No.", POSPostingProfile."Item Ledger Document No."::"POS Entry");
        POSPostingProfile.Validate("POS Period Register No. Series", CreateUniqueNoSeries('PPR'));
        POSPostingProfile.Modify(true);
    end;

    local procedure CreatePOSAuditProfile(var POSAuditProfile: Record "NPR POS Audit Profile")
    begin
        POSAuditProfile.Init();
        POSAuditProfile.Validate(
            Code,
            CopyStr(
                _LibraryUtility.GenerateRandomCode(POSAuditProfile.FieldNo(Code), Database::"NPR POS Audit Profile"),
                1, MaxStrLen(POSAuditProfile.Code)));
        POSAuditProfile.Validate("Do Not Print Receipt on Sale", true);
        POSAuditProfile.Validate("Sales Ticket No. Series", CreateUniqueNoSeries('PTK'));
        POSAuditProfile.Insert(true);
    end;

    local procedure CreateUniqueNoSeries(Prefix: Code[5]): Code[20]
    var
        NoSeries: Record "No. Series";
        NoSeriesLine: Record "No. Series Line";
        SeriesCode: Code[20];
        GuidChunk: Text;
        UniqueTag: Code[10];
    begin
        _NoSeriesSeq += 1;
        GuidChunk := DelChr(Format(CreateGuid()), '=', '{}-');
        SeriesCode := CopyStr(Prefix + CopyStr(GuidChunk, 1, 8) + Format(_NoSeriesSeq), 1, MaxStrLen(SeriesCode));
        UniqueTag := CopyStr(Prefix + CopyStr(GuidChunk, 1, 5) + Format(_NoSeriesSeq mod 100), 1, 10);

        NoSeries.Init();
        NoSeries.Validate(Code, SeriesCode);
        NoSeries.Validate(Description, SeriesCode);
        NoSeries.Validate("Default Nos.", true);
        NoSeries.Validate("Manual Nos.", true);
        NoSeries.Insert(true);

        NoSeriesLine.Init();
        NoSeriesLine.Validate("Series Code", SeriesCode);
        NoSeriesLine.Validate("Line No.", 10000);
        NoSeriesLine.Validate("Starting No.", CopyStr(UniqueTag + '-000001', 1, MaxStrLen(NoSeriesLine."Starting No.")));
        NoSeriesLine.Validate("Ending No.", CopyStr(UniqueTag + '-999999', 1, MaxStrLen(NoSeriesLine."Ending No.")));
        NoSeriesLine.Validate("Increment-by No.", 1);
        NoSeriesLine.Insert(true);

        exit(SeriesCode);
    end;

    local procedure EnsureDiscountPriorityNoSeries(var DiscountPriority: Record "NPR Discount Priority")
    begin
        if DiscountPriority."Table ID" in [
            Database::"NPR Mixed Discount",
            Database::"NPR Quantity Discount Header",
            Database::"NPR Period Discount"]
        then
            DiscountPriority.Validate("Discount No. Series", CreateUniqueNoSeries('DSC'));
    end;

    local procedure CreatePOSViewProfile(var POSViewProfile: Record "NPR POS View Profile")
    begin
        POSViewProfile.Init();
        POSViewProfile.Validate(
            Code,
            CopyStr(
                _LibraryUtility.GenerateRandomCode(POSViewProfile.FieldNo(Code), Database::"NPR POS View Profile"),
                1, MaxStrLen(POSViewProfile.Code)));
        POSViewProfile.Validate("Show Prices Including VAT", true);
        POSViewProfile.Insert(true);
    end;

    local procedure CreatePOSPaymentBin(var POSPaymentBin: Record "NPR POS Payment Bin"; IsVirtual: Boolean)
    begin
        POSPaymentBin.Init();
        POSPaymentBin.Validate(
            "No.",
            CopyStr(
                _LibraryUtility.GenerateRandomCode(POSPaymentBin.FieldNo("No."), Database::"NPR POS Payment Bin"),
                1, MaxStrLen(POSPaymentBin."No.")));
        if IsVirtual then
            POSPaymentBin.Validate("Bin Type", POSPaymentBin."Bin Type"::VIRTUAL);
        POSPaymentBin.Insert(true);
    end;

    local procedure ShortErr(Ok: Boolean): Text
    var
        ErrTxt: Text;
    begin
        if Ok then
            exit('');
        ErrTxt := GetLastErrorText();
        if StrLen(ErrTxt) > 120 then
            exit(CopyStr(ErrTxt, 1, 120) + '...');
        exit(ErrTxt);
    end;

    #endregion
}
