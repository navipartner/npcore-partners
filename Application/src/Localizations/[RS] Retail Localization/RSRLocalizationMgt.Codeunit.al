codeunit 6151490 "NPR RS R Localization Mgt."
{
    Access = Internal;
    Permissions = tabledata "G/L Register" = rimd,
                  tabledata "Item Application Entry" = r;

    var
        _RSRetLocalizationSetup: Record "NPR RS R Localization Setup";
        _HasRSLocalizationSetup: Boolean;
        _CountAccountMissingErr: Label 'No %1 is set up on %2, so the counted difference for %3 %4 at location %5 cannot be posted. Fill it in, or set %6 on %7 for that location.', Comment = '%1 = Surplus or Shortage account field caption, %2 = RS Retail Localization Setup table caption, %3 = Item table caption, %4 = Item No., %5 = Location Code, %6 = per-location account field caption, %7 = Inventory Posting Setup table caption';
        _InFilterLbl: Label '%1|%2', Locked = true;
        _NotInFilterLbl: Label '<>%1&<>%2', Locked = true;

    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR RS R Localization Setup", 'R')]
    internal procedure IsRSLocalizationActive(): Boolean
    begin
        if not _HasRSLocalizationSetup then begin
            if not _RSRetLocalizationSetup.Get() then
                exit(false);
            _HasRSLocalizationSetup := true;
        end;

        exit(_RSRetLocalizationSetup."Enable RS Retail Localization");
    end;

    #region RS Retail Lcl. Mgt. - Posted Purch. Invoice Action Mgt.
    internal procedure CheckForRetailLocationLines(PostedPurchInvHdr: Record "Purch. Inv. Header") RetailLocationCodeExists: Boolean
    var
        PurchInvLines: Record "Purch. Inv. Line";
    begin
        if not IsRSLocalizationActive() then
            exit;
        PurchInvLines.SetLoadFields("Document No.", "Location Code");
        PurchInvLines.SetRange("Document No.", PostedPurchInvHdr."No.");
        PurchInvLines.SetFilter("Location Code", '<>%1', '');
        if PurchInvLines.IsEmpty() then
            exit;

        PurchInvLines.FindSet();
        repeat
            if IsRetailLocation(PurchInvLines."Location Code") then begin
                RetailLocationCodeExists := true;
                exit;
            end
        until PurchInvLines.Next() = 0;
    end;
    #endregion

    #region RS Retail Lcl. Mgt. - Sales Price List Lines Mgt.
    internal procedure RetailCheckForModifyActiveLine(PrevPriceListLine: Record "Price List Line")
    var
        ActivePriceListLineModifyNotAllowedErr: Label 'You cannot edit a verified Price List Line.';
    begin
        if not IsRSLocalizationActive() then
            exit;
        if PrevPriceListLine.Status = "Price Status"::Active then
            Error(ActivePriceListLineModifyNotAllowedErr);
    end;

    internal procedure RetailCheckForDeleteActiveLine(PrevPriceListLine: Record "Price List Line")
    var
        ActivePriceListLineDeleteNotAllowedErr: Label 'You cannot remove a verified Price List Line.';
    begin
        if not IsRSLocalizationActive() then
            exit;
        if PrevPriceListLine."Unit Price" = 0 then
            exit;
        if PrevPriceListLine.Status = "Price Status"::Active then
            Error(ActivePriceListLineDeleteNotAllowedErr);
    end;
    #endregion

    #region RS Retail Lcl. Mgt. - Sales Line Retail Price Mgt.
    internal procedure GetPriceFromSalesPriceList(var SalesLine: Record "Sales Line"): Boolean
    var
        SalesHeader: Record "Sales Header";
        PriceListLine: Record "Price List Line";
    begin
        if not IsRSLocalizationActive() then
            exit(false);

        if not IsRetailLocation(SalesLine."Location Code") then
            exit(false);

        if SalesLine.Type = SalesLine.Type::Item then
            if IsServiceItem(SalesLine."No.") then
                exit(false);

        if not SalesHeader.Get(SalesLine."Document Type", SalesLine."Document No.") then
            exit(false);

        GetPriceListLine(PriceListLine, SalesLine."No.", SalesLine."Location Code", SalesHeader."Posting Date");

        SalesLine.Validate("Unit Price", ConvertRetailPriceToSalesLinePrice(PriceListLine, SalesLine, SalesHeader));

        if SalesLine.Quantity = 0 then
            exit(true);
        SalesLine.Validate("Line Amount");
        exit(true)
    end;

    local procedure ConvertRetailPriceToSalesLinePrice(PriceListLine: Record "Price List Line"; SalesLine: Record "Sales Line"; SalesHeader: Record "Sales Header"): Decimal
    var
        Currency: Record Currency;
        UnitPrice: Decimal;
    begin
        UnitPrice := PriceListLine."Unit Price";
        if PriceListLine."Price Includes VAT" then
            UnitPrice := UnitPrice / (1 + GetRetailVATPct(PriceListLine, SalesLine."No.") / 100);
        if SalesHeader."Prices Including VAT" then
            UnitPrice := UnitPrice * (1 + SalesLine."VAT %" / 100);
        if SalesHeader."Currency Factor" <> 0 then
            UnitPrice := UnitPrice * SalesHeader."Currency Factor";

        Currency.Initialize(SalesHeader."Currency Code");
        exit(Round(UnitPrice, Currency."Unit-Amount Rounding Precision"));
    end;
    #endregion

    #region RS Retail Lcl. Mgt. - Retail Value Mgt.
    internal procedure CalculateRetailValue(PriceListLine: Record "Price List Line"; ItemNo: Code[20]; Quantity: Decimal; LineAmount: Decimal; LineAmountInclVAT: Boolean; LineVATPct: Decimal; Discounted: Boolean; CurrencyCode: Code[10]; CurrencyFactor: Decimal): Decimal
    var
        Currency: Record Currency;
        LCYCurrency: Record Currency;
        ListValue: Decimal;
        RetailValue: Decimal;
        RetailVATPct: Decimal;
        RoundingTolerance: Decimal;
    begin
        if PriceListLine."Price Includes VAT" then
            RetailVATPct := GetRetailVATPct(PriceListLine, ItemNo);

        RetailValue := LineAmount;
        if not (LineAmountInclVAT and (LineVATPct = RetailVATPct)) then begin
            if LineAmountInclVAT then
                RetailValue := RetailValue / (1 + LineVATPct / 100);
            RetailValue := RetailValue * (1 + RetailVATPct / 100);
        end;
        if CurrencyFactor <> 0 then
            RetailValue := RetailValue / CurrencyFactor;
        LCYCurrency.InitRoundingPrecision();
        RetailValue := Round(RetailValue, LCYCurrency."Amount Rounding Precision");
        if Discounted then
            exit(RetailValue);

        RoundingTolerance := LCYCurrency."Amount Rounding Precision" / 2;
        if CurrencyFactor <> 0 then begin
            Currency.Initialize(CurrencyCode);
            RoundingTolerance += (Currency."Amount Rounding Precision" + Currency."Unit-Amount Rounding Precision" * Abs(Quantity) / 2 * (1 + RetailVATPct / 100)) / CurrencyFactor;
        end else
            if not (LineAmountInclVAT and (LineVATPct = RetailVATPct)) then
                RoundingTolerance += LCYCurrency."Amount Rounding Precision" * (1 + Abs(Quantity) * (1 + RetailVATPct / 100)) / 2;

        ListValue := PriceListLine."Unit Price" * Quantity;
        if Abs(RetailValue - ListValue) <= RoundingTolerance then
            exit(ListValue);
        exit(RetailValue);
    end;

    internal procedure CalculateRetailVATAmount(PriceListLine: Record "Price List Line"; ItemNo: Code[20]; RetailValue: Decimal): Decimal
    var
        Item: Record Item;
    begin
        Item.SetLoadFields("VAT Prod. Posting Group");
        Item.Get(ItemNo);
        exit(Round(RetailValue * CalculateVATBreakDown(PriceListLine."VAT Bus. Posting Gr. (Price)", Item."VAT Prod. Posting Group")));
    end;

    local procedure GetRetailVATPct(PriceListLine: Record "Price List Line"; ItemNo: Code[20]): Decimal
    var
        Item: Record Item;
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        Item.SetLoadFields("VAT Prod. Posting Group");
        Item.Get(ItemNo);
        GetVATPostingSetup(VATPostingSetup, PriceListLine."VAT Bus. Posting Gr. (Price)", Item."VAT Prod. Posting Group");
        if VATPostingSetup."VAT Calculation Type" = VATPostingSetup."VAT Calculation Type"::"Reverse Charge VAT" then
            exit(0);
        exit(VATPostingSetup."VAT %");
    end;
    #endregion

    #region RS Retail Value Entry Mapping Mgt.

    internal procedure InsertRetailCalculationValueEntryMappingEntry(ValueEntry: Record "Value Entry")
    var
        RSRetValueEntryMapp: Record "NPR RS Ret. Value Entry Mapp.";
    begin
        RSRetValueEntryMapp.Init();
        RSRetValueEntryMapp."Entry Type" := ValueEntry."Entry Type";
        RSRetValueEntryMapp."Entry No." := ValueEntry."Entry No.";
        RSRetValueEntryMapp."Item No." := ValueEntry."Item No.";
        RSRetValueEntryMapp."Document Type" := ValueEntry."Document Type";
        RSRetValueEntryMapp."Document No." := ValueEntry."Document No.";
        RSRetValueEntryMapp."Item Ledger Entry Type" := ValueEntry."Item Ledger Entry Type";
        RSRetValueEntryMapp."Item Ledger Entry No." := ValueEntry."Item Ledger Entry No.";
        RSRetValueEntryMapp."Location Code" := ValueEntry."Location Code";
        RSRetValueEntryMapp."Retail Calculation" := true;
        RSRetValueEntryMapp.Insert();
    end;

    internal procedure InsertNivelationValueEntryMappingEntry(ValueEntry: Record "Value Entry")
    var
        RSRetValueEntryMapp: Record "NPR RS Ret. Value Entry Mapp.";
    begin
        RSRetValueEntryMapp.Init();
        RSRetValueEntryMapp."Entry Type" := ValueEntry."Entry Type";
        RSRetValueEntryMapp."Entry No." := ValueEntry."Entry No.";
        RSRetValueEntryMapp."Item No." := ValueEntry."Item No.";
        RSRetValueEntryMapp."Document Type" := ValueEntry."Document Type";
        RSRetValueEntryMapp."Document No." := ValueEntry."Document No.";
        RSRetValueEntryMapp."Item Ledger Entry Type" := ValueEntry."Item Ledger Entry Type";
        RSRetValueEntryMapp."Item Ledger Entry No." := ValueEntry."Item Ledger Entry No.";
        RSRetValueEntryMapp."Location Code" := ValueEntry."Location Code";
        RSRetValueEntryMapp.Nivelation := true;
        RSRetValueEntryMapp.Insert();
    end;

    internal procedure InsertCOGSCorrectionValueEntryMappingEntry(ValueEntry: Record "Value Entry")
    var
        RSRetValueEntryMapp: Record "NPR RS Ret. Value Entry Mapp.";
    begin
        RSRetValueEntryMapp.Init();
        RSRetValueEntryMapp."Entry Type" := ValueEntry."Entry Type";
        RSRetValueEntryMapp."Entry No." := ValueEntry."Entry No.";
        RSRetValueEntryMapp."Item No." := ValueEntry."Item No.";
        RSRetValueEntryMapp."Document Type" := ValueEntry."Document Type";
        RSRetValueEntryMapp."Document No." := ValueEntry."Document No.";
        RSRetValueEntryMapp."Item Ledger Entry Type" := ValueEntry."Item Ledger Entry Type";
        RSRetValueEntryMapp."Item Ledger Entry No." := ValueEntry."Item Ledger Entry No.";
        RSRetValueEntryMapp."Location Code" := ValueEntry."Location Code";
        RSRetValueEntryMapp."COGS Correction" := true;
        RSRetValueEntryMapp.Open := true;
        RSRetValueEntryMapp."Remaining Quantity" := Abs(ValueEntry."Invoiced Quantity");
        RSRetValueEntryMapp.Insert();
    end;

    internal procedure InsertStdCorrectionValueEntryMappingEntry(ValueEntry: Record "Value Entry")
    var
        RSRetValueEntryMapp: Record "NPR RS Ret. Value Entry Mapp.";
    begin
        RSRetValueEntryMapp.Init();
        RSRetValueEntryMapp."Entry Type" := ValueEntry."Entry Type";
        RSRetValueEntryMapp."Entry No." := ValueEntry."Entry No.";
        RSRetValueEntryMapp."Document Type" := ValueEntry."Document Type";
        RSRetValueEntryMapp."Document No." := ValueEntry."Document No.";
        RSRetValueEntryMapp."Item Ledger Entry Type" := ValueEntry."Item Ledger Entry Type";
        RSRetValueEntryMapp."Item Ledger Entry No." := ValueEntry."Item Ledger Entry No.";
        RSRetValueEntryMapp."Location Code" := ValueEntry."Location Code";
        RSRetValueEntryMapp."Standard Correction" := true;
        RSRetValueEntryMapp.Insert();
    end;

    internal procedure SubRetValueEntryMappingRemainingQty(var RSRetValueEntryMapp: Record "NPR RS Ret. Value Entry Mapp."; QuantityToSubtract: Decimal)
    begin
        RSRetValueEntryMapp."Remaining Quantity" -= QuantityToSubtract;
        RSRetValueEntryMapp.Open := RSRetValueEntryMapp."Remaining Quantity" > 0;
        RSRetValueEntryMapp.Modify();
    end;

    internal procedure AddRetValueEntryMappingRemainingQty(var RSRetValueEntryMapp: Record "NPR RS Ret. Value Entry Mapp."; QuantityToAdd: Decimal)
    begin
        RSRetValueEntryMapp."Remaining Quantity" += QuantityToAdd;
        RSRetValueEntryMapp.Open := RSRetValueEntryMapp."Remaining Quantity" > 0;
        RSRetValueEntryMapp.Modify();
    end;

    #endregion RS Retail Value Entry Mapping Mgt.

    #region RS Retail Synthesised Value Entries

    internal procedure SetSynthesisedEntryTypeFilter(var ValueEntry: Record "Value Entry"; Synthesised: Boolean)
    begin
        if Synthesised then
            ValueEntry.SetFilter("Entry Type", _InFilterLbl, "Cost Entry Type"::"NPR RS Retail Calculation", "Cost Entry Type"::"NPR Nivelation")
        else
            ValueEntry.SetFilter("Entry Type", _NotInFilterLbl, "Cost Entry Type"::"NPR RS Retail Calculation", "Cost Entry Type"::"NPR Nivelation");
    end;

    internal procedure SetRetailCorrectionEntryFilter(var ValueEntry: Record "Value Entry")
    begin
        ValueEntry.SetRange("Entry Type", "Cost Entry Type"::"NPR RS Retail Calculation");
        ValueEntry.SetFilter("Invoiced Quantity", '<>0');
    end;

    #endregion RS Retail Synthesised Value Entries

    #region RS Retail Localization Helper Procedures

    internal procedure GetInventoryAccountFromInvPostingSetup(ItemNo: Code[20]; LocationCode: Code[10]): Code[20]
    var
        InventoryPostingSetup: Record "Inventory Posting Setup";
        Item: Record Item;
        InvPostingSetupNotFoundErr: Label '%1 for %2 : %3 and %4 : %5 not found.', Comment = '%1 = Inventory Posting Setup Table Caption, %2 = Location Code Field Caption %3 = Location Code, %4 = Invt. Posting Group Code Field Caption, %5 = Inventory Posting Group';
    begin
        Item.SetLoadFields("Inventory Posting Group");
        Item.Get(ItemNo);
        if not InventoryPostingSetup.Get(LocationCode, Item."Inventory Posting Group") then
            Error(InvPostingSetupNotFoundErr, InventoryPostingSetup.TableCaption(), InventoryPostingSetup.FieldCaption("Location Code"), LocationCode,
                    InventoryPostingSetup.FieldCaption("Invt. Posting Group Code"), Item."Inventory Posting Group");
        InventoryPostingSetup.TestField("Inventory Account");
        exit(InventoryPostingSetup."Inventory Account");
    end;

    internal procedure GetCalcVATAccount(ItemNo: Code[20]; LocationCode: Code[10]): Code[20]
    var
        Item: Record Item;
        LocalizationSetup: Record "NPR RS R Localization Setup";
        InventoryPostingSetup: Record "Inventory Posting Setup";
    begin
        Item.SetLoadFields("Inventory Posting Group");
        Item.Get(ItemNo);
        if InventoryPostingSetup.Get(LocationCode, Item."Inventory Posting Group") then
            if InventoryPostingSetup."NPR RS Calc. VAT Account" <> '' then
                exit(InventoryPostingSetup."NPR RS Calc. VAT Account");
        LocalizationSetup.Get();
        LocalizationSetup.TestField("RS Calc. VAT GL Account");
        exit(LocalizationSetup."RS Calc. VAT GL Account");
    end;

    internal procedure GetCalcMarginAccount(ItemNo: Code[20]; LocationCode: Code[10]): Code[20]
    var
        Item: Record Item;
        LocalizationSetup: Record "NPR RS R Localization Setup";
        InventoryPostingSetup: Record "Inventory Posting Setup";
    begin
        Item.SetLoadFields("Inventory Posting Group");
        Item.Get(ItemNo);
        if InventoryPostingSetup.Get(LocationCode, Item."Inventory Posting Group") then
            if InventoryPostingSetup."NPR RS Calc. Margin Account" <> '' then
                exit(InventoryPostingSetup."NPR RS Calc. Margin Account");
        LocalizationSetup.Get();
        LocalizationSetup.TestField("RS Calc. Margin GL Account");
        exit(LocalizationSetup."RS Calc. Margin GL Account");
    end;

    internal procedure GetSurplusAccount(ItemNo: Code[20]; LocationCode: Code[10]; ReasonType: Enum "NPR RS Count Reason Type"; ReasonCode: Code[10]): Code[20]
    var
        Item: Record Item;
        LocalizationSetup: Record "NPR RS R Localization Setup";
        InventoryPostingSetup: Record "Inventory Posting Setup";
        RSReasonCodeAccMapp: Record "NPR RS Reason Code Acc. Mapp.";
    begin
        if ReasonCode <> '' then
            if RSReasonCodeAccMapp.Get(ReasonType, ReasonCode) then
                if RSReasonCodeAccMapp."Surplus Account" <> '' then
                    exit(RSReasonCodeAccMapp."Surplus Account");

        Item.SetLoadFields("Inventory Posting Group");
        Item.Get(ItemNo);

        if InventoryPostingSetup.Get(LocationCode, Item."Inventory Posting Group") then
            if InventoryPostingSetup."NPR RS Surplus Account" <> '' then
                exit(InventoryPostingSetup."NPR RS Surplus Account");

        if not LocalizationSetup.Get() or (LocalizationSetup."RS Surplus GL Account" = '') then
            Error(CountAccountMissingError(
                StrSubstNo(_CountAccountMissingErr,
                    LocalizationSetup.FieldCaption("RS Surplus GL Account"), LocalizationSetup.TableCaption(),
                    Item.TableCaption(), ItemNo, LocationCode,
                    InventoryPostingSetup.FieldCaption("NPR RS Surplus Account"), InventoryPostingSetup.TableCaption())));
        exit(LocalizationSetup."RS Surplus GL Account");
    end;

    internal procedure GetShortageAccount(ItemNo: Code[20]; LocationCode: Code[10]; ReasonType: Enum "NPR RS Count Reason Type"; ReasonCode: Code[10]): Code[20]
    var
        Item: Record Item;
        LocalizationSetup: Record "NPR RS R Localization Setup";
        InventoryPostingSetup: Record "Inventory Posting Setup";
        RSReasonCodeAccMapp: Record "NPR RS Reason Code Acc. Mapp.";
    begin
        if ReasonCode <> '' then
            if RSReasonCodeAccMapp.Get(ReasonType, ReasonCode) then
                if RSReasonCodeAccMapp."Shortage Account" <> '' then
                    exit(RSReasonCodeAccMapp."Shortage Account");

        Item.SetLoadFields("Inventory Posting Group");
        Item.Get(ItemNo);

        if InventoryPostingSetup.Get(LocationCode, Item."Inventory Posting Group") then
            if InventoryPostingSetup."NPR RS Shortage Account" <> '' then
                exit(InventoryPostingSetup."NPR RS Shortage Account");

        if not LocalizationSetup.Get() or (LocalizationSetup."RS Shortage GL Account" = '') then
            Error(CountAccountMissingError(
                StrSubstNo(_CountAccountMissingErr,
                    LocalizationSetup.FieldCaption("RS Shortage GL Account"), LocalizationSetup.TableCaption(),
                    Item.TableCaption(), ItemNo, LocationCode,
                    InventoryPostingSetup.FieldCaption("NPR RS Shortage Account"), InventoryPostingSetup.TableCaption())));
        exit(LocalizationSetup."RS Shortage GL Account");
    end;

    local procedure CountAccountMissingError(ErrorMessage: Text) CountAccountMissing: ErrorInfo
    var
        LocalizationSetup: Record "NPR RS R Localization Setup";
        ShowRSRetailSetupLbl: Label 'Open RS Retail Localization Setup';
    begin
        CountAccountMissing.Message := ErrorMessage;
        CountAccountMissing.PageNo := Page::"NPR RS R Localization Setup";
        if LocalizationSetup.Get() then
            CountAccountMissing.RecordId := LocalizationSetup.RecordId();
        CountAccountMissing.AddNavigationAction(ShowRSRetailSetupLbl);
    end;

    internal procedure InsertGLItemLedgerRelation(GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line"; GLEntryNo: Integer; ValueEntryNo: Integer)
    var
        GLRegister: Record "G/L Register";
        GLItemLedgerRelation: Record "G/L - Item Ledger Relation";
    begin
        GenJnlPostLine.GetGLReg(GLRegister);
        if not GLItemLedgerRelation.Get(GLEntryNo, ValueEntryNo) then begin
            GLItemLedgerRelation.Init();
            GLItemLedgerRelation."Value Entry No." := ValueEntryNo;
            GLItemLedgerRelation."G/L Register No." := GLRegister."No.";
            GLItemLedgerRelation."G/L Entry No." := GLEntryNo;
            GLItemLedgerRelation.Insert(true);
        end;
    end;

    internal procedure ResetValueEntryAmounts(var ValueEntry: Record "Value Entry")
    begin
        ValueEntry."Cost Amount (Actual)" := 0;
        ValueEntry."Cost Amount (Expected)" := 0;
        ValueEntry."Cost Amount (Non-Invtbl.)" := 0;
        ValueEntry."Cost Amount (Actual) (ACY)" := 0;
        ValueEntry."Cost Amount (Expected) (ACY)" := 0;
        ValueEntry."Cost Amount (Non-Invtbl.)(ACY)" := 0;
        ValueEntry."Sales Amount (Actual)" := 0;
        ValueEntry."Sales Amount (Expected)" := 0;
        ValueEntry."Valued Quantity" := 0;
        ValueEntry."Invoiced Quantity" := 0;
        ValueEntry."Item Ledger Entry Quantity" := 0;
        ValueEntry."Cost per Unit" := 0;
    end;

    internal procedure CopyValueEntryAmounts(FromValueEntry: Record "Value Entry"; var ToValueEntry: Record "Value Entry")
    begin
        ToValueEntry."Cost Amount (Actual)" := FromValueEntry."Cost Amount (Actual)";
        ToValueEntry."Cost Amount (Expected)" := FromValueEntry."Cost Amount (Expected)";
        ToValueEntry."Cost Amount (Non-Invtbl.)" := FromValueEntry."Cost Amount (Non-Invtbl.)";
        ToValueEntry."Cost Amount (Actual) (ACY)" := FromValueEntry."Cost Amount (Actual) (ACY)";
        ToValueEntry."Cost Amount (Expected) (ACY)" := FromValueEntry."Cost Amount (Expected) (ACY)";
        ToValueEntry."Cost Amount (Non-Invtbl.)(ACY)" := FromValueEntry."Cost Amount (Non-Invtbl.)(ACY)";
        ToValueEntry."Sales Amount (Actual)" := FromValueEntry."Sales Amount (Actual)";
        ToValueEntry."Sales Amount (Expected)" := FromValueEntry."Sales Amount (Expected)";
        ToValueEntry."Valued Quantity" := FromValueEntry."Valued Quantity";
        ToValueEntry."Invoiced Quantity" := FromValueEntry."Invoiced Quantity";
        ToValueEntry."Item Ledger Entry Quantity" := FromValueEntry."Item Ledger Entry Quantity";
        ToValueEntry."Cost Posted to G/L" := FromValueEntry."Cost Amount (Actual)";
        ToValueEntry."Cost per Unit" := FromValueEntry."Cost per Unit";
    end;

    internal procedure ReverseSignOnValueEntry(var ValueEntry: Record "Value Entry")
    begin
        ValueEntry."Sales Amount (Actual)" := -ValueEntry."Sales Amount (Actual)";
        ValueEntry."Sales Amount (Expected)" := -ValueEntry."Sales Amount (Expected)";
        ValueEntry."Cost Amount (Actual)" := -ValueEntry."Cost Amount (Actual)";
        ValueEntry."Cost Amount (Expected)" := -ValueEntry."Cost Amount (Expected)";
        ValueEntry."Cost Amount (Actual) (ACY)" := -ValueEntry."Cost Amount (Actual) (ACY)";
        ValueEntry."Cost Amount (Expected) (ACY)" := -ValueEntry."Cost Amount (Expected) (ACY)";
        ValueEntry."Cost Amount (Non-Invtbl.)" := -ValueEntry."Cost Amount (Non-Invtbl.)";
        ValueEntry."Cost Amount (Non-Invtbl.)(ACY)" := -ValueEntry."Cost Amount (Non-Invtbl.)(ACY)";
        ValueEntry."Valued Quantity" := -ValueEntry."Valued Quantity";
        ValueEntry."Invoiced Quantity" := -ValueEntry."Invoiced Quantity";
        ValueEntry."Item Ledger Entry Quantity" := -ValueEntry."Item Ledger Entry Quantity";
        ValueEntry."Cost Posted to G/L" := -ValueEntry."Cost Posted to G/L";
    end;

    internal procedure RoundAmountToCurrencyRounding(Amount: Decimal; CurrencyCode: Code[10]): Decimal
    var
        Currency: Record Currency;
    begin
        if (CurrencyCode = '') then
            Currency.InitRoundingPrecision()
        else begin
            Currency.Get(CurrencyCode);
            Currency.TestField("Amount Rounding Precision");
        end;

        exit(Round(Amount, Currency."Amount Rounding Precision"));
    end;

    internal procedure CalculateVATBreakDown(VATBusPostingGroup: Code[20]; VATProdPostingGroup: Code[20]): Decimal
    var
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        GetVATPostingSetup(VATPostingSetup, VATBusPostingGroup, VATProdPostingGroup);
        exit((100 * VATPostingSetup."VAT %") / (100 + VATPostingSetup."VAT %") / 100);
    end;

    local procedure GetVATPostingSetup(var VATPostingSetup: Record "VAT Posting Setup"; VATBusPostingGroup: Code[20]; VATProdPostingGroup: Code[20])
    var
        VATPostingSetupNotFoundErr: Label '%1 has not been found for %2:%3, %4:%5', Comment = '%1 = VAT Posting Setup, %2 = VAT Bus. Post. Gr. Caption , %3 = VAT Bus. Post. Gr., %4 = VAT Prod. Post. Gr. Caption, %5 = VAT Prod. Post. Gr.';
    begin
        if not VATPostingSetup.Get(VATBusPostingGroup, VATProdPostingGroup) then
            Error(VATPostingSetupNotFoundErr, VATPostingSetup.TableCaption, VATPostingSetup.FieldCaption("VAT Bus. Posting Group"), VATBusPostingGroup, VATPostingSetup.FieldCaption("VAT Prod. Posting Group"), VATProdPostingGroup);
    end;

    internal procedure AddGLEntriesToGLRegister(DocumentNo: Code[20]; SourceCode: Code[10])
    var
        GLEntry: Record "G/L Entry";
        GLRegister: Record "G/L Register";
        FromEntryNo: Integer;
        ToEntryNo: Integer;
    begin
        GLEntry.SetRange("Document No.", DocumentNo);
        if not GLEntry.FindFirst() then
            exit;
        FromEntryNo := GLEntry."Entry No.";
        GLEntry.FindLast();
        ToEntryNo := GLEntry."Entry No.";

        GLRegister.Init();
        GLRegister."No." := GLRegister.GetLastEntryNo() + 1;
#if not (BC23 or BC24)
        GLRegister."Creation Date" := Today();
        GLRegister."Creation Time" := Time();
#endif
        GLRegister."Source Code" := SourceCode;
        GLRegister."From Entry No." := FromEntryNo;
        GLRegister."To Entry No." := ToEntryNo;
        GLRegister."User ID" := CopyStr(UserId(), 1, MaxStrLen(GLRegister."User ID"));
        GLRegister.Insert();
    end;

    internal procedure IsServiceItem(ItemNo: Code[20]): Boolean
    var
        Item: Record Item;
    begin
        Item.Get(ItemNo);
        exit(Item.Type = Item.Type::Service);
    end;

    internal procedure IsRetailLocation(LocationCode: Code[20]): Boolean
    var
        Location: Record Location;
    begin
        if not Location.Get(LocationCode) then
            exit(false);
        exit(Location."NPR Retail Location");
    end;

    internal procedure ValidateGLEntriesBalanced(DocumentNo: Code[20])
    var
        GLEntry: Record "G/L Entry";
        GenLedgerNotBalancedErr: Label 'You cannot post document %1 right now. If you proceed, the General Ledger will become imbalanced. Current sum of amounts in General Ledger is %2. This is an issue with RS Retail Localization, please contact your administrator for further guidance.', Comment = '%1 = Document No., %2 = Amount';
    begin
        GLEntry.SetRange("Document No.", DocumentNo);
        GLEntry.CalcSums(Amount);
        if GLEntry.Amount <> 0 then
            Error(GenLedgerNotBalancedErr, DocumentNo, GLEntry.Amount);
    end;

    internal procedure GetPriceListLine(var PriceListLine: Record "Price List Line"; ItemNo: Code[20]; LocationCode: Code[10]; PostingDate: Date)
    var
        PriceListHeader: Record "Price List Header";
        StartingDateFilter: Label '<=%1', Comment = '%1 = Starting Date', Locked = true;
        EndingDateFilter: Label '>=%1|''''', Comment = '%1 = Ending Date', Locked = true;
        PriceListNotFoundErr: Label 'Price List has not been found for the Location %1.', Comment = '%1 - Location Code';
        PriceNotFoundErr: Label 'Price for the Item %1 has not been found in any Price Lists for Location %2', Comment = '%1 - Item No, %2 - Location Code';
    begin
        PriceListHeader.SetLoadFields(Code);
        PriceListHeader.SetRange(Status, "Price Status"::Active);
        PriceListHeader.SetFilter("Starting Date", StrSubstNo(StartingDateFilter, PostingDate));
        PriceListHeader.SetFilter("Ending Date", StrSubstNo(EndingDateFilter, PostingDate));
        PriceListHeader.SetRange("NPR Location Code", LocationCode);
        if not PriceListHeader.FindSet() then
            Error(PriceListNotFoundErr, LocationCode);

        PriceListLine.SetLoadFields("Unit Price", "Price Includes VAT", "VAT Bus. Posting Gr. (Price)", "VAT Prod. Posting Group");
        PriceListLine.SetRange("Asset No.", ItemNo);
        repeat
            PriceListLine.SetRange("Price List Code", PriceListHeader.Code);
            if PriceListLine.FindFirst() then
                exit;
        until PriceListHeader.Next() = 0;

        Error(PriceNotFoundErr, ItemNo, LocationCode);
    end;

    internal procedure AccumulateUnmappedAppliedEntryCost(ApplValueEntry: Record "Value Entry"; var SumOfCOGSCostPerUnit: Decimal; var SumOfCOGSCostAmtAct: Decimal; var QtyNeeded: Decimal)
    var
        AppliedCostPerUnit: Decimal;
        QtyToTake: Decimal;
    begin
        if ApplValueEntry."Item Charge No." <> '' then
            exit;
        if ApplValueEntry."Entry Type" <> ApplValueEntry."Entry Type"::"Direct Cost" then
            exit;

        QtyToTake := Abs(ApplValueEntry."Invoiced Quantity");
        if QtyToTake = 0 then
            exit;
        if QtyToTake > QtyNeeded then
            QtyToTake := QtyNeeded;

        AppliedCostPerUnit := CalculateAppliedCostPerUnit(ApplValueEntry);

        SumOfCOGSCostPerUnit += AppliedCostPerUnit;
        SumOfCOGSCostAmtAct += Abs(AppliedCostPerUnit * QtyToTake);
        QtyNeeded -= QtyToTake;
    end;

    internal procedure CalculateAppliedCostPerUnit(ApplValueEntry: Record "Value Entry") AppliedCostPerUnit: Decimal
    var
        ItemChargeValueEntries: Record "Value Entry";
    begin
        ItemChargeValueEntries.SetLoadFields("Cost per Unit");
        ItemChargeValueEntries.SetRange("Item Ledger Entry No.", ApplValueEntry."Item Ledger Entry No.");
        ItemChargeValueEntries.SetFilter("Item Charge No.", '<>%1', '');
        if ItemChargeValueEntries.IsEmpty() then
            AppliedCostPerUnit := ApplValueEntry."Cost per Unit"
        else begin
            ItemChargeValueEntries.CalcSums("Cost per Unit");
            AppliedCostPerUnit := ApplValueEntry."Cost per Unit" + ItemChargeValueEntries."Cost per Unit";
        end;
    end;

    internal procedure FindAppliedEntries(ItemLedgerEntry: Record "Item Ledger Entry"; var TempAppliedItemLedgerEntry: Record "Item Ledger Entry" temporary)
    var
        ItemApplicationEntry: Record "Item Application Entry";
        AppliedItemLedgerEntry: Record "Item Ledger Entry";
        AppliedQuantity: Decimal;
        AppliedEntryNo: Integer;
    begin
        if ItemLedgerEntry.Positive then begin
            ItemApplicationEntry.SetCurrentKey("Inbound Item Entry No.", "Outbound Item Entry No.", "Cost Application");
            ItemApplicationEntry.SetRange("Inbound Item Entry No.", ItemLedgerEntry."Entry No.");
            ItemApplicationEntry.SetFilter("Outbound Item Entry No.", '<>%1', 0);
        end else begin
            ItemApplicationEntry.SetCurrentKey("Outbound Item Entry No.", "Item Ledger Entry No.", "Cost Application");
            ItemApplicationEntry.SetRange("Outbound Item Entry No.", ItemLedgerEntry."Entry No.");
            ItemApplicationEntry.SetRange("Item Ledger Entry No.", ItemLedgerEntry."Entry No.");
            ItemApplicationEntry.SetFilter("Inbound Item Entry No.", '<>%1', 0);
        end;
        ItemApplicationEntry.SetLoadFields("Inbound Item Entry No.", "Outbound Item Entry No.", Quantity);
        if not ItemApplicationEntry.FindSet() then
            exit;
        repeat
            if ItemLedgerEntry.Positive then
                AppliedEntryNo := ItemApplicationEntry."Outbound Item Entry No."
            else
                AppliedEntryNo := ItemApplicationEntry."Inbound Item Entry No.";
            if AppliedItemLedgerEntry.Get(AppliedEntryNo) then begin
                AppliedQuantity := -ItemApplicationEntry.Quantity;
                if AppliedQuantity * AppliedItemLedgerEntry.Quantity >= 0 then
                    if not TempAppliedItemLedgerEntry.Get(AppliedItemLedgerEntry."Entry No.") then begin
                        TempAppliedItemLedgerEntry := AppliedItemLedgerEntry;
                        TempAppliedItemLedgerEntry.Quantity := AppliedQuantity;
                        TempAppliedItemLedgerEntry.Insert();
                    end else begin
                        TempAppliedItemLedgerEntry.Quantity += AppliedQuantity;
                        TempAppliedItemLedgerEntry.Modify();
                    end;
            end;
        until ItemApplicationEntry.Next() = 0;
    end;

    #endregion RS Retail Localization Helper Procedures

    #region RS Retail Localization Report Run
    internal procedure RunPostedTransferReceiptCalcReport(TransRcptNo: Code[20]; TransRcptPostingDate: Date)
    var
        RSRLocalizationSetup: Record "NPR RS R Localization Setup";
        RSTransRecPurchPriceCalc: Report "NPR RS Ret. Trans. Rec. Calc.";
        CROTransRecPurchPriceCalc: Report "NPR CRO Ret. Trans. Rec. Calc";
    begin
        if not RSRLocalizationSetup.Get() then
            exit;

        case RSRLocalizationSetup."RS Ret. Localization Country" of
            RSRLocalizationSetup."RS Ret. Localization Country"::Serbia:
                begin
                    RSTransRecPurchPriceCalc.SetFilters(TransRcptNo, TransRcptPostingDate);
                    RSTransRecPurchPriceCalc.RunModal();
                end;
            RSRLocalizationSetup."RS Ret. Localization Country"::Croatia:
                begin
                    CROTransRecPurchPriceCalc.SetFilters(TransRcptNo, TransRcptPostingDate);
                    CROTransRecPurchPriceCalc.RunModal();
                end;
        end
    end;

    internal procedure RunPostedPurchaseInvoiceCalcReport(PurchInvNo: Code[20]; PurchInvPostingDate: Date)
    var
        RSRLocalizationSetup: Record "NPR RS R Localization Setup";
        RSRetailPurchPriceCalc: Report "NPR RS Ret. Purch. Price Calc.";
        CRORetailPurchPriceCalc: Report "NPR CRO Ret. Purch. Price Calc";
    begin
        if not RSRLocalizationSetup.Get() then
            exit;

        case RSRLocalizationSetup."RS Ret. Localization Country" of
            RSRLocalizationSetup."RS Ret. Localization Country"::Serbia:
                begin
                    RSRetailPurchPriceCalc.SetFilters(PurchInvNo, PurchInvPostingDate);
                    RSRetailPurchPriceCalc.RunModal();
                end;
            RSRLocalizationSetup."RS Ret. Localization Country"::Croatia:
                begin
                    CRORetailPurchPriceCalc.SetFilters(PurchInvNo, PurchInvPostingDate);
                    CRORetailPurchPriceCalc.RunModal();
                end;
        end
    end;

    internal procedure RunPostedNivelationReport(PostedNivHdrNo: Code[20]; PostedNivPostingDate: Date)
    var
        RSRLocalizationSetup: Record "NPR RS R Localization Setup";
        RSNivelationDocument: Report "NPR RS Nivelation Document";
        CRONivelationDocument: Report "NPR CRO Nivelation Document";
    begin
        if not RSRLocalizationSetup.Get() then
            exit;

        case RSRLocalizationSetup."RS Ret. Localization Country" of
            RSRLocalizationSetup."RS Ret. Localization Country"::Serbia:
                begin
                    RSNivelationDocument.SetFilters(PostedNivHdrNo, PostedNivPostingDate);
                    RSNivelationDocument.RunModal();
                end;
            RSRLocalizationSetup."RS Ret. Localization Country"::Croatia:
                begin
                    CRONivelationDocument.SetFilters(PostedNivHdrNo, PostedNivPostingDate);
                    CRONivelationDocument.RunModal();
                end;
        end
    end;
    #endregion RS Retail Localization Report Run
}