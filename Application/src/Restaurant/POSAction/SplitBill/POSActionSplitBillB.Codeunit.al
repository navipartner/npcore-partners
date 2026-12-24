codeunit 6151362 "NPR POSAction Split Bill-B"
{
    Access = Internal;

    var
        _WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        _NotOnAPadErr: Label 'Save this sale to a waiter pad first.';

    procedure GetPresetValues(Sale: Codeunit "NPR POS Sale"; Setup: Codeunit "NPR POS Setup"; var RestaurantCode: Code[20]; var SeatingCode: Code[20]; var WaiterPadNo: Code[20])
    var
        SalePOS: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        if SeatingCode <> '' then
            if Seating.Get(SeatingCode) then
                SeatingWaiterPadLink.SetRange("Seating Code", Seating.Code)
            else
                SeatingCode := '';

        if WaiterPadNo <> '' then
            if WaiterPad.Get(WaiterPadNo) then begin
                SeatingWaiterPadLink.SetRange("Waiter Pad No.", WaiterPad."No.");
                if not SeatingWaiterPadLink.IsEmpty() then begin
                    RestaurantCode := FindRestaurantCode(SeatingWaiterPadLink, Setup.RestaurantCode());
                    if RestaurantCode = '' then
                        RestaurantCode := FindRestaurantCode(SeatingWaiterPadLink, '');
                    if (RestaurantCode <> '') and (SeatingCode = '') then begin
                        SeatingCode := SeatingWaiterPadLink."Seating Code";
                        Seating.Get(SeatingCode);
                    end;
                end;
            end else
                WaiterPadNo := '';

        if RestaurantCode = '' then
            RestaurantCode := Setup.RestaurantCode();

        if (SeatingCode = '') or (WaiterPadNo = '') then begin
            Sale.GetCurrentSale(SalePOS);
            if SalePOS."NPRE Pre-Set Seating Code" <> '' then begin
                Seating.Get(SalePOS."NPRE Pre-Set Seating Code");
                SeatingCode := SalePOS."NPRE Pre-Set Seating Code";
            end;

            if SalePOS."NPRE Pre-Set Waiter Pad No." <> '' then begin
                WaiterPad.Get(SalePOS."NPRE Pre-Set Waiter Pad No.");
                WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, false);
                WaiterPadNo := SalePOS."NPRE Pre-Set Waiter Pad No.";
            end;
        end;

        if (Seating.Code <> '') and (WaiterPad."No." <> '') then
            if not SeatingWaiterPadLink.Get(Seating.Code, WaiterPad."No.") then
                WaiterPadMgt.AddNewWaiterPadForSeating(Seating.Code, WaiterPad, SeatingWaiterPadLink);
    end;

    local procedure FindRestaurantCode(var SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink"; POSRestaurantCode: Code[20]) RestaurantCode: Code[20]
    begin
        RestaurantCode := FindRestaurantCode(SeatingWaiterPadLink, true, POSRestaurantCode);
        if RestaurantCode = '' then
            RestaurantCode := FindRestaurantCode(SeatingWaiterPadLink, false, POSRestaurantCode);
    end;

    local procedure FindRestaurantCode(var SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink"; PrimaryOnly: Boolean; POSRestaurantCode: Code[20]): Code[20]
    var
        Seating: Record "NPR NPRE Seating";
        SeatingLocation: Record "NPR NPRE Seating Location";
    begin
        if PrimaryOnly then
            SeatingWaiterPadLink.SetRange(Primary, true)
        else
            SeatingWaiterPadLink.SetRange(Primary);

        if SeatingWaiterPadLink.Find('-') then
            repeat
                if Seating.Get(SeatingWaiterPadLink."Seating Code") and (Seating."Seating Location" <> '') then
                    if SeatingLocation.Get(Seating."Seating Location") and (SeatingLocation."Restaurant Code" <> '') and
                       ((SeatingLocation."Restaurant Code" = POSRestaurantCode) or (POSRestaurantCode = ''))
                    then
                        exit(SeatingLocation."Restaurant Code");
            until SeatingWaiterPadLink.Next() = 0;
        exit('');
    end;

    procedure GenerateSplitBillContext(WaiterPadNo: Code[20]; SeatingCode: Code[20]; var IncludeAllWPads: Option No,Yes,Ask; var WPadLineCollection: JsonArray; var BillCollection: JsonArray)
    var
        SeatingWPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        IncludeAllWPadsQ: Label 'There are multiple waiter pads assigned to the seating %1. Do you want them all to be included in the scope?';
    begin
        Clear(WPadLineCollection);
        Clear(BillCollection);

        if IncludeAllWPads IN [IncludeAllWPads::Yes, IncludeAllWPads::Ask] then begin
            if SeatingCode = '' then
                IncludeAllWPads := IncludeAllWPads::No
            else begin
                SeatingWPadLink.SetCurrentKey(Closed);
                SeatingWPadLink.SetRange("Seating Code", SeatingCode);
                SeatingWPadLink.SetFilter("Waiter Pad No.", '<>%1', WaiterPadNo);
                SeatingWPadLink.SetRange(Closed, false);
                if SeatingWPadLink.IsEmpty then
                    IncludeAllWPads := IncludeAllWPads::No;
            end;
            if IncludeAllWPads = IncludeAllWPads::Ask then
                if Confirm(IncludeAllWPadsQ, true, SeatingCode) then
                    IncludeAllWPads := IncludeAllWPads::Yes
                else
                    IncludeAllWPads := IncludeAllWPads::No;
        end;

        GetWaiterPadLines(WPadLineCollection, WaiterPadNo);

        if IncludeAllWPads = IncludeAllWPads::Yes then
            GetOtherWaiterPads(BillCollection, SeatingWPadLink);
    end;

    local procedure GetWaiterPadLines(var WPadLineCollection: JsonArray; WaiterPadCode: Code[20])
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        WPadLineContent: JsonObject;
    begin
        Clear(WPadLineCollection);
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadCode);
        WaiterPadLine.SetRange("Line Type", WaiterPadLine."Line Type"::Item);
        WaiterPadLine.SetRange("Attached to Line No.", 0);
        if WaiterPadLine.FindSet() then
            repeat
                if WaiterPadLine.Quantity - WaiterPadLine."Billed Quantity" > 0 then begin
                    Clear(WPadLineContent);
                    WPadLineContent.Add('key', WaiterPadLine.GetPosition(false));
                    WPadLineContent.Add('no', WaiterPadLine."No.");
                    WPadLineContent.Add('caption', WaiterPadLine.Description + WaiterPadLine."Description 2" + CommentCaptions(WaiterPadLine) + AddOnCaptions(WaiterPadLine));
                    WPadLineContent.Add('qty', WaiterPadLine.Quantity - WaiterPadLine."Billed Quantity");
                    WPadLineCollection.Add(WPadLineContent);
                end;
            until WaiterPadLine.Next() = 0;
    end;

    local procedure AddOnCaptions(WaiterPadLine: Record "NPR NPRE Waiter Pad Line") Captions: Text
    var
        AddOnLine: Record "NPR NPRE Waiter Pad Line";
        QtyPerDish: Decimal;
    begin
        AddOnLine.SetRange("Waiter Pad No.", WaiterPadLine."Waiter Pad No.");
        AddOnLine.SetRange("Attached to Line No.", WaiterPadLine."Line No.");
        AddOnLine.SetFilter(Quantity, '<>0');
        if AddOnLine.FindSet() then
            repeat
                QtyPerDish := Round(AddOnLine.Quantity / WaiterPadLine.Quantity, 0.01);
                Captions += ' + ';
                if QtyPerDish <> 1 then
                    Captions += Format(QtyPerDish) + 'x ';
                Captions += AddOnLine.Description + CommentCaptions(AddOnLine);
            until AddOnLine.Next() = 0;
    end;

    local procedure CommentCaptions(WaiterPadLine: Record "NPR NPRE Waiter Pad Line") Captions: Text
    var
        CommentLine: Record "NPR NPRE Waiter Pad Line";
    begin
        CommentLine.SetRange("Waiter Pad No.", WaiterPadLine."Waiter Pad No.");
        CommentLine.SetRange("Attached to Line No.", WaiterPadLine."Line No.");
        CommentLine.SetRange("Line Type", CommentLine."Line Type"::Comment);
        if CommentLine.FindSet() then
            repeat
                Captions += ' (' + CommentLine.Description + ')';
            until CommentLine.Next() = 0;
    end;

    local procedure GetOtherWaiterPads(var BillCollection: JsonArray; var SeatingWPadLink: Record "NPR NPRE Seat.: WaiterPadLink")
    var
        BillContent: JsonObject;
        WPadLineCollection: JsonArray;
    begin
        if SeatingWPadLink.FindSet() then
            repeat
                GetWaiterPadLines(WPadLineCollection, SeatingWPadLink."Waiter Pad No.");
                if WPadLineCollection.Count() > 0 then begin
                    Clear(BillContent);
                    BillContent.Add('id', SeatingWPadLink."Waiter Pad No.");
                    BillContent.Add('items', WPadLineCollection);
                    BillCollection.Add(BillContent);
                end;
            until SeatingWPadLink.Next() = 0;
    end;

    procedure GetBillCards(SeatingCode: Code[20]; var BillCards: JsonArray)
    var
        SeatingWPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        SplitGroupIDs: List of [Guid];
        SplitGroupID: Guid;
    begin
        Clear(BillCards);
        SeatingWPadLink.SetCurrentKey(Closed);
        SeatingWPadLink.SetRange("Seating Code", SeatingCode);
        SeatingWPadLink.SetRange(Closed, false);
        if SeatingWPadLink.FindSet() then
            repeat
                AddBillCard(BillCards, SeatingWPadLink."Waiter Pad No.", false);
                WaiterPad.Get(SeatingWPadLink."Waiter Pad No.");
                if (not IsNullGuid(WaiterPad."Split Group ID")) and (not SplitGroupIDs.Contains(WaiterPad."Split Group ID")) then
                    SplitGroupIDs.Add(WaiterPad."Split Group ID");
            until SeatingWPadLink.Next() = 0;

        WaiterPad.SetCurrentKey("Split Group ID");
        foreach SplitGroupID in SplitGroupIDs do begin
            WaiterPad.SetRange("Split Group ID", SplitGroupID);
            if WaiterPad.FindSet() then
                repeat
                    AddBillCard(BillCards, WaiterPad."No.", true);
                until WaiterPad.Next() = 0;
        end;
    end;

    local procedure AddBillCard(var BillCards: JsonArray; WaiterPadNo: Code[20]; Paid: Boolean)
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        BillCard: JsonObject;
        CardRow: JsonObject;
        CardRows: JsonArray;
        Approximate: Boolean;
        BillTotal: Decimal;
        RowAmount: Decimal;
    begin
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        WaiterPadLine.SetRange("Line Type", WaiterPadLine."Line Type"::Item);
        WaiterPadLine.SetRange("Attached to Line No.", 0);
        if WaiterPadLine.FindSet() then
            repeat
                if Paid and (WaiterPadLine.RemainingQtyToBill() > 0) then
                    exit;
                if CardQuantity(WaiterPadLine, Paid) > 0 then begin
                    RowAmount := CardAmount(WaiterPadLine, Paid, Approximate);
                    Clear(CardRow);
                    CardRow.Add('key', WaiterPadLine.GetPosition(false));
                    CardRow.Add('no', WaiterPadLine."No.");
                    CardRow.Add('caption', WaiterPadLine.Description + WaiterPadLine."Description 2" + CommentCaptions(WaiterPadLine) + AddOnCaptions(WaiterPadLine));
                    CardRow.Add('qty', CardQuantity(WaiterPadLine, Paid));
                    CardRow.Add('amount', RowAmount);
                    CardRows.Add(CardRow);
                    BillTotal += RowAmount;
                end;
            until WaiterPadLine.Next() = 0;
        if CardRows.Count() = 0 then
            exit;
        BillCard.Add('id', WaiterPadNo);
        BillCard.Add('items', CardRows);
        BillCard.Add('total', BillTotal);
        BillCard.Add('approximate', Approximate);
        BillCard.Add('paid', Paid);
        BillCards.Add(BillCard);
    end;

    local procedure CardQuantity(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; Paid: Boolean): Decimal
    begin
        if Paid then
            exit(WaiterPadLine."Billed Quantity");
        exit(WaiterPadLine.RemainingQtyToBill());
    end;

    local procedure CardAmount(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; Paid: Boolean; var Approximate: Boolean) Amount: Decimal
    var
        AddOnLine: Record "NPR NPRE Waiter Pad Line";
    begin
        Amount := Round(CardQuantity(WaiterPadLine, Paid) * UnitPriceInclVAT(WaiterPadLine, Approximate) * (1 - WaiterPadLine."Discount %" / 100), 0.01);
        if (WaiterPadLine."Discount Type" <> WaiterPadLine."Discount Type"::" ") or (WaiterPadLine."Discount %" <> 0) then
            Approximate := true;
        AddOnLine.SetRange("Waiter Pad No.", WaiterPadLine."Waiter Pad No.");
        AddOnLine.SetRange("Attached to Line No.", WaiterPadLine."Line No.");
        AddOnLine.SetRange("Line Type", AddOnLine."Line Type"::Item);
        if AddOnLine.FindSet() then
            repeat
                Amount += CardAmount(AddOnLine, Paid, Approximate);
            until AddOnLine.Next() = 0;
    end;

    local procedure UnitPriceInclVAT(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; var Approximate: Boolean): Decimal
    var
        VATPostingSetup: Record "VAT Posting Setup";
    begin
        if WaiterPadLine."Price Includes VAT" then
            exit(WaiterPadLine."Unit Price");
        VATPostingSetup.Get(WaiterPadLine."VAT Bus. Posting Group", WaiterPadLine."VAT Prod. Posting Group");
        case VATPostingSetup."VAT Calculation Type" of
            VATPostingSetup."VAT Calculation Type"::"Normal VAT":
                exit(WaiterPadLine."Unit Price" * (1 + VATPostingSetup."VAT %" / 100));
            VATPostingSetup."VAT Calculation Type"::"Reverse Charge VAT":
                exit(WaiterPadLine."Unit Price");
        end;
        Approximate := true;
        exit(WaiterPadLine."Unit Price");
    end;

    procedure SaveChangesToWaiterPad(Sale: Codeunit "NPR POS Sale")
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        Sale.GetCurrentSale(SalePOS);
        if SalePOS."NPRE Pre-Set Waiter Pad No." <> '' then begin
            WaiterPad.Get(SalePOS."NPRE Pre-Set Waiter Pad No.");
            WaiterPadPOSMgt.MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, false);
            Commit();
        end;
    end;

    procedure CleanupSale(SaleLine: Codeunit "NPR POS Sale Line")
    begin
        SaleLine.DeleteWPadSupportedLinesOnly();
    end;

    procedure SwitchBill(Sale: Codeunit "NPR POS Sale"; SaleLine: Codeunit "NPR POS Sale Line"; WaiterPadNo: Code[20])
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
        SalePOS: Record "NPR POS Sale";
        ReturnToDefaultView: Boolean;
        CleanupMessageText: Text;
    begin
        WaiterPad.Get(WaiterPadNo);
        if WaiterPad.Closed then
            exit;
        Sale.GetCurrentSale(SalePOS);
        if SalePOS."NPRE Pre-Set Waiter Pad No." = WaiterPadNo then
            exit;
        PutLoadedBillAway(Sale, SaleLine);
        UpdateSaleAfterSplit(Sale, WaiterPadNo, ReturnToDefaultView, CleanupMessageText, 0);
        CheckLoadedBill(Sale);
    end;

    procedure MoveLines(Sale: Codeunit "NPR POS Sale"; SaleLine: Codeunit "NPR POS Sale Line"; Bills: JsonToken)
    var
        WaiterPadNo: Code[20];
        ReturnToDefaultView: Boolean;
        CleanupMessageText: Text;
    begin
        WaiterPadNo := PutLoadedBillAway(Sale, SaleLine);
        ProcessWaiterPadSplit(WaiterPadNo, Bills, 0);
        UpdateSaleAfterSplit(Sale, WaiterPadNo, ReturnToDefaultView, CleanupMessageText, 0);
        CheckLoadedBill(Sale);
    end;

    procedure OpenScreen(Sale: Codeunit "NPR POS Sale")
    var
        SalePOS: Record "NPR POS Sale";
        POSSession: Codeunit "NPR POS Session";
        POSTestItemInventory: Codeunit "NPR POS Test Item Inventory";
    begin
        Sale.GetCurrentSale(SalePOS);
        if SalePOS."NPRE Pre-Set Waiter Pad No." = '' then
            Error(_NotOnAPadErr);
        POSTestItemInventory.Run(SalePOS);
        POSSession.ChangeViewSplitBill();
    end;

    local procedure CheckLoadedBill(Sale: Codeunit "NPR POS Sale")
    var
        SalePOS: Record "NPR POS Sale";
        ESAuditMgt: Codeunit "NPR ES Audit Mgt.";
        POSSession: Codeunit "NPR POS Session";
    begin
        Sale.GetCurrentSale(SalePOS);
        Commit();
        if Codeunit.Run(Codeunit::"NPR POS Test Item Inventory", SalePOS) then
            ESAuditMgt.WarnIfCustomerInformationRequired(POSSession)
        else
            POSSession.ChangeViewSale();
    end;

    procedure AddNextBillWorkflows(Context: Codeunit "NPR POS JSON Helper"; var PostWorkflows: JsonObject)
    var
        NextPOSSale: Codeunit "NPR POS Sale";
        POSActionPublishers: Codeunit "NPR POS Action Publishers";
        POSSession: Codeunit "NPR POS Session";
        CurrentView: Codeunit "NPR POS View";
        ActionParameters: JsonObject;
        CustomParameters: JsonObject;
    begin
        POSSession.GetCurrentView(CurrentView);
        if CurrentView.GetType() <> Enum::"NPR View Type"::SplitBill then
            exit;
        POSSession.GetSale(NextPOSSale);
        if ChangeGiven(NextPOSSale) = 0 then begin
            POSActionPublishers.OnAddPostWorkflowsToRunOnChangeView(Context, NextPOSSale, PostWorkflows);
            exit;
        end;
        CustomParameters.Add('request', 'NextBill');
        ActionParameters.Add('customParameters', CustomParameters);
        PostWorkflows.Add(Format(Enum::"NPR POS Workflow"::SPLIT_BILL_2), ActionParameters);
    end;

    procedure ChangeGiven(POSSale: Codeunit "NPR POS Sale"): Decimal
    var
        ChangeAmount: Decimal;
        PaidAmount: Decimal;
        SalesAmount: Decimal;
        ReceiptNo: Text;
        SaleDate: Text;
    begin
        POSSale.GetLastSaleInfo(SalesAmount, PaidAmount, SaleDate, ChangeAmount, ReceiptNo);
        exit(-ChangeAmount);
    end;

    local procedure PutLoadedBillAway(Sale: Codeunit "NPR POS Sale"; SaleLine: Codeunit "NPR POS Sale Line"): Code[20]
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
        UnsupportedLinesErr: Label 'This sale has payments or other lines that cannot be stored on a waiter pad. Remove them or finish the sale first.';
    begin
        Sale.GetCurrentSale(SalePOS);
        if SalePOS."NPRE Pre-Set Waiter Pad No." = '' then
            Error(_NotOnAPadErr);
        if WaiterPadPOSMgt.UnsupportedSaleLinesExist(SalePOS) then
            Error(UnsupportedLinesErr);

        SaveChangesToWaiterPad(Sale);
        CleanupSale(SaleLine);
        exit(SalePOS."NPRE Pre-Set Waiter Pad No.");
    end;

    procedure ProcessWaiterPadSplit(var WaiterPadNo: Code[20]; Bills: JsonToken; ChooseBill: Option Active,FirstNew,Ask) ChangesFound: Boolean
    var
        CurrWaiterPad: Record "NPR NPRE Waiter Pad";
        FromWaiterPad: Record "NPR NPRE Waiter Pad";
        FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        TempSourceNote: Record "NPR NPRE Waiter Pad Line" temporary;
        ToWaiterPad: Record "NPR NPRE Waiter Pad";
        JsonHelper: Codeunit "NPR Json Helper";
        OrderNotesMgt: Codeunit "NPR NPRE Order Notes Mgt.";
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
        WaiterPadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
        Bill: JsonToken;
        BillLine: JsonToken;
        BillLines: JsonToken;
        MoveQty: Decimal;
        TargetSources: Dictionary of [Code[20], List of [Code[20]]];
        SnapshotPads: List of [Code[20]];
        Sources: List of [Code[20]];
        TouchedFromWaiterPadList: List of [Code[20]];
        TouchedToWaiterPadList: List of [Code[20]];
        SourceWaiterPadNo: Code[20];
        TouchedWaiterPadNo: Code[20];
    begin
        if not Bills.IsArray() then
            exit;
        CurrWaiterPad.Get(WaiterPadNo);
        _WaiterPadPOSMgt.ClearMovedWaiterPadLineMap();

        //Every source pad is snapshotted before any line moves, so order notes copied during the split are not passed on
        foreach Bill in Bills.AsArray() do
            if Bill.SelectToken('items', BillLines) and BillLines.IsArray() then
                if BillLines.AsArray().Count > 0 then begin
                    ToWaiterPad."No." := CopyStr(JsonHelper.GetJCode(Bill, 'id', true), 1, MaxStrLen(ToWaiterPad."No."));
                    foreach BillLine in BillLines.AsArray() do
                        if ResolveBillLine(BillLine, ToWaiterPad, FromWaiterPadLine, MoveQty) then
                            if not SnapshotPads.Contains(FromWaiterPadLine."Waiter Pad No.") then begin
                                SnapshotPads.Add(FromWaiterPadLine."Waiter Pad No.");
                                OrderNotesMgt.SnapshotOrderNotes(FromWaiterPadLine."Waiter Pad No.", TempSourceNote);
                            end;
                end;

        foreach Bill in Bills.AsArray() do
            if Bill.SelectToken('items', BillLines) and BillLines.IsArray() then
                if BillLines.AsArray().Count > 0 then begin
                    ToWaiterPad."No." := CopyStr(JsonHelper.GetJCode(Bill, 'id', true), 1, MaxStrLen(ToWaiterPad."No."));
                    FindWaiterPad(CurrWaiterPad, ToWaiterPad);
                    foreach BillLine in BillLines.AsArray() do
                        if MoveBillLineToWaiterPad(BillLine, ToWaiterPad, TouchedFromWaiterPadList, TouchedToWaiterPadList, TargetSources) then
                            ChangesFound := true;
                end;

        foreach TouchedWaiterPadNo in TouchedToWaiterPadList do begin
            TargetSources.Get(TouchedWaiterPadNo, Sources);
            foreach SourceWaiterPadNo in Sources do
                OrderNotesMgt.CopyOrderNotes(TempSourceNote, SourceWaiterPadNo, TouchedWaiterPadNo);
        end;

        foreach TouchedWaiterPadNo in TouchedFromWaiterPadList do begin
            FromWaiterPad.Get(TouchedWaiterPadNo);
            if FromWaiterPad."Pre-receipt Printed" then
                RestaurantPrint.SetWaiterPadPreReceiptPrinted(FromWaiterPad, false, true);
            WaiterPadMgt.TryCloseWaiterPad(FromWaiterPad, false, "NPR NPRE W/Pad Closing Reason"::"Split/Merge Waiter Pad");
        end;

        CurrWaiterPad.Find();

        case true of
            ChooseBill = ChooseBill::Active,
            ChooseBill = ChooseBill::Ask:
                WaiterPadNo := ActiveWaiterPad(CurrWaiterPad, TouchedToWaiterPadList);
            ChooseBill = ChooseBill::FirstNew:
                WaiterPadNo := FirstNewWaiterPad(CurrWaiterPad, TouchedToWaiterPadList);
        end;
    end;

    local procedure MoveBillLineToWaiterPad(BillLine: JsonToken; ToWaiterPad: Record "NPR NPRE Waiter Pad"; var TouchedFromWaiterPadList: List of [Code[20]]; var TouchedToWaiterPadList: List of [Code[20]]; var TargetSources: Dictionary of [Code[20], List of [Code[20]]]): Boolean
    var
        FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        MoveQty: Decimal;
    begin
        if not ResolveBillLine(BillLine, ToWaiterPad, FromWaiterPadLine, MoveQty) then
            exit(false);
        FromWaiterPadLine.Find();
        if FromWaiterPadLine."Attached to Line No." <> 0 then
            exit(false);

        exit(MoveWaiterPadLineToBill(FromWaiterPadLine, MoveQty, ToWaiterPad, TouchedFromWaiterPadList, TouchedToWaiterPadList, TargetSources));
    end;

    local procedure ResolveBillLine(BillLine: JsonToken; ToWaiterPad: Record "NPR NPRE Waiter Pad"; var FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; var MoveQty: Decimal): Boolean
    var
        JsonHelper: Codeunit "NPR Json Helper";
    begin
        MoveQty := JsonHelper.GetJDecimal(BillLine, 'qty', true);
        if MoveQty <= 0 then
            exit(false);

        FromWaiterPadLine.SetPosition(JsonHelper.GetJText(BillLine, 'key', true));
        exit(FromWaiterPadLine."Waiter Pad No." <> ToWaiterPad."No.");
    end;

    local procedure MoveWaiterPadLineToBill(var FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; MoveQty: Decimal; ToWaiterPad: Record "NPR NPRE Waiter Pad"; var TouchedFromWaiterPadList: List of [Code[20]]; var TouchedToWaiterPadList: List of [Code[20]]; var TargetSources: Dictionary of [Code[20], List of [Code[20]]]): Boolean
    var
        FromWaiterPad: Record "NPR NPRE Waiter Pad";
        Sources: List of [Code[20]];
        LineHadQuantity: Boolean;
    begin
        FromWaiterPad.Get(FromWaiterPadLine."Waiter Pad No.");
        LineHadQuantity := FromWaiterPadLine.Quantity > 0;
        _WaiterPadPOSMgt.SplitWaiterPadLine(FromWaiterPad, FromWaiterPadLine, MoveQty, ToWaiterPad);
        if not TargetSources.ContainsKey(ToWaiterPad."No.") then
            TargetSources.Add(ToWaiterPad."No.", Sources);
        TargetSources.Get(ToWaiterPad."No.", Sources);
        if LineHadQuantity and not Sources.Contains(FromWaiterPad."No.") then
            Sources.Add(FromWaiterPad."No.");
        if not TouchedFromWaiterPadList.Contains(FromWaiterPad."No.") then
            TouchedFromWaiterPadList.Add(FromWaiterPad."No.");
        if not TouchedToWaiterPadList.Contains(ToWaiterPad."No.") then
            TouchedToWaiterPadList.Add(ToWaiterPad."No.");
        exit(true);
    end;

    local procedure FindWaiterPad(var CurrentWaiterPad: Record "NPR NPRE Waiter Pad"; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        WaiterPadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
    begin
        WaiterPad.TestField("No.");
        if WaiterPad.Find() then
            exit;

        Clear(WaiterPad);
        if IsNullGuid(CurrentWaiterPad."Split Group ID") then
            CurrentWaiterPad."Split Group ID" := CreateGuid();
        WaiterPadMgt.DuplicateWaiterPadHdr(CurrentWaiterPad, WaiterPad);
        WaiterPadMgt.MoveNumberOfGuests(CurrentWaiterPad, WaiterPad, 1);
    end;

    procedure UpdateSaleAfterSplit(Sale: Codeunit "NPR POS Sale"; WaiterPadNo: Code[20]; var ReturnToDefaultView: Boolean; var CleanupMessageText: Text; ChooseBill: Option Active,FirstNew,Ask)
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        CurrentWaiterPad: Record "NPR NPRE Waiter Pad";
        Seating: Record "NPR NPRE Seating";
        POSSession: Codeunit "NPR POS Session";
        WaiterPadPOSMgt: Codeunit "NPR NPRE Waiter Pad POS Mgt.";
    begin
        Sale.GetCurrentSale(SalePOS);
        WaiterPadPOSMgt.ClearSaleHdrNPREPresetFields(SalePOS, false);
        Sale.Refresh(SalePOS);
        Sale.Modify(true, false);

        if ReturnToDefaultView then
            if WaiterPadPOSMgt.UnsupportedSaleLinesExist(SalePOS) then begin
                CleanupMessageText := WaiterPadPOSMgt.UnableToCleanupSaleMsgText(false);
                ReturnToDefaultView := false;
            end;

        if not ReturnToDefaultView and (WaiterPadNo <> '') then begin
            If ChooseBill = ChooseBill::Ask then begin
                Commit();
                CurrentWaiterPad.Get(WaiterPadNo);
                CurrentWaiterPad.CalcFields("Current Seating FF");
                Seating.Get(CurrentWaiterPad."Current Seating FF");
                if WaiterPadPOSMgt.SelectWaiterPad(Seating, CurrentWaiterPad) then
                    WaiterPadNo := CurrentWaiterPad."No.";
            end;
            WaiterPad.Get(WaiterPadNo);
            if not WaiterPad.Closed then
                WaiterPadPOSMgt.GetSaleFromWaiterPadToPOS(WaiterPad, POSSession);
        end;
    end;

    local procedure ActiveWaiterPad(var CurrWaiterPad: Record "NPR NPRE Waiter Pad"; TouchedToWaiterPadList: List of [Code[20]]): Code[20]
    var
        TouchedWaiterPadNo: Code[20];
    begin
        if not CurrWaiterPad.Closed then
            exit(CurrWaiterPad."No.");

        foreach TouchedWaiterPadNo in TouchedToWaiterPadList do begin
            CurrWaiterPad.Get(TouchedWaiterPadNo);
            if not CurrWaiterPad.Closed then
                exit(CurrWaiterPad."No.")
        end;
    end;

    local procedure FirstNewWaiterPad(var CurrWaiterPad: Record "NPR NPRE Waiter Pad"; TouchedToWaiterPadList: List of [Code[20]]): Code[20]
    var
        TouchedWaiterPadNo: Code[20];
        WaiterPadNo: Code[20];
    begin
        WaiterPadNo := CurrWaiterPad."No.";
        foreach TouchedWaiterPadNo in TouchedToWaiterPadList do begin
            if WaiterPadNo <> TouchedWaiterPadNo then begin
                CurrWaiterPad.Get(TouchedWaiterPadNo);
                if not CurrWaiterPad.Closed then
                    exit(CurrWaiterPad."No.")
            end;
        end;
        CurrWaiterPad.Get(WaiterPadNo);
        if not CurrWaiterPad.Closed then
            exit(CurrWaiterPad."No.");
    end;

}