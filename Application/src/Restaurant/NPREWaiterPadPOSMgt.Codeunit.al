codeunit 6150660 "NPR NPRE Waiter Pad POS Mgt."
{
    Access = Internal;

    var
        ERRNoPadForSeating: Label 'No active waiter pad exists for seating %1.';
        WaiterPadMgt: Codeunit "NPR NPRE Waiter Pad Mgt.";
        WaiterPadUI: Page "NPR NPRE Waiter Pad";
        CFRM_Move_seating: Label 'Do you want to move waiter pad %1 %2 from seating %3 to %4?';
        ERRMergeToSelf: Label 'Waiter pad can not be merged into itself, choose another waiter pad.';
        TXTMerged: Label 'Waiter pad lines merged into waiter pad %1 - %2.';
        CFRM_Merge: Label 'Do you want to move lines from waiter pad %1 %2 into waiter pad %3 %4.';
        WPInAnotherSale: Label 'Waiter pad %1 (seating %2) is being processed in another sale at the moment. If you continue, you will get only lines, which were not copied to the other sale.\Are you sure you want to continue?';
        WPInParkedSale: Label 'Waiter pad %1 (seating %2) is currently held in a parked sale. If you continue, you will get only the lines that are not being held by the parked sale.\Are you sure you want to continue?';
        _InvalidSelectionErr: Label 'The selected items have changed. Open the order and select the quantities again.';
        _MovedWaiterPadLineMap: Dictionary of [Text, Integer];

    procedure SplitWaiterPadLine(var FromWaiterPad: Record "NPR NPRE Waiter Pad"; var FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; MoveQty: Decimal; ToWaiterPad: Record "NPR NPRE Waiter Pad")
    begin
        if FromWaiterPadLine."Attached to Line No." <> 0 then
            exit;
        MoveWaiterPadLineGroup(FromWaiterPad, FromWaiterPadLine, MoveQty, ToWaiterPad);
    end;

    local procedure MoveWaiterPadLineGroup(FromWaiterPad: Record "NPR NPRE Waiter Pad"; var FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; MoveQty: Decimal; ToWaiterPad: Record "NPR NPRE Waiter Pad")
    var
        CommentsLeaveSource: Boolean;
        MoveRatio: Decimal;
        ParentLineNo: Integer;
    begin
        if Abs(MoveQty) > Abs(FromWaiterPadLine.Quantity) then
            MoveQty := FromWaiterPadLine.Quantity;
        if MoveQty = 0 then
            exit;
        ParentLineNo := FromWaiterPadLine."Line No.";
        MoveRatio := MoveQty / FromWaiterPadLine.Quantity;

        CommentsLeaveSource := MoveWaiterPadLine(FromWaiterPad, FromWaiterPadLine, MoveQty, ToWaiterPad);
        MoveAttachedLines(FromWaiterPad, ParentLineNo, MoveRatio, ToWaiterPad);
        CarryAttachedComments(FromWaiterPad, ParentLineNo, ToWaiterPad, CommentsLeaveSource);
    end;

    internal procedure MergeWaiterPadLine(FromWaiterPad: Record "NPR NPRE Waiter Pad"; var FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; ToWaiterPad: Record "NPR NPRE Waiter Pad")
    var
        OrderNotesMgt: Codeunit "NPR NPRE Order Notes Mgt.";
    begin
        //An attached comment moves in its own turn, after its parent, so the target keeps the order of the source
        if IsAttachedComment(FromWaiterPadLine) then begin
            if _MovedWaiterPadLineMap.ContainsKey(
                MovedWaiterPadLineKey(FromWaiterPadLine."Waiter Pad No.", FromWaiterPadLine."Attached to Line No.", ToWaiterPad."No."))
            then
                MoveAttachedComment(FromWaiterPadLine, ToWaiterPad, true);
            exit;
        end;
        if OrderNotesMgt.IsOrderNote(FromWaiterPadLine) or (FromWaiterPadLine.Quantity = 0) then
            exit;

        MoveWaiterPadLine(FromWaiterPad, FromWaiterPadLine, FromWaiterPadLine.Quantity, ToWaiterPad);
    end;

    local procedure IsAttachedComment(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"): Boolean
    begin
        exit((WaiterPadLine."Line Type" = WaiterPadLine."Line Type"::Comment) and (WaiterPadLine."Attached to Line No." <> 0));
    end;

    local procedure MoveWaiterPadLine(FromWaiterPad: Record "NPR NPRE Waiter Pad"; var FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; MoveQty: Decimal; ToWaiterPad: Record "NPR NPRE Waiter Pad") CommentsLeaveSource: Boolean
    var
        FlowStatus: Record "NPR NPRE Flow Status";
        NewWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        KitchenOrderMgt: Codeunit "NPR NPRE Kitchen Order Mgt.";
        RestPrint: Codeunit "NPR NPRE Restaurant Print";
        FullLineTransfer: Boolean;
    begin
        FullLineTransfer := MoveQty = FromWaiterPadLine.Quantity;

        NewWaiterPadLine := FromWaiterPadLine;
        NewWaiterPadLine."Waiter Pad No." := ToWaiterPad."No.";
        NewWaiterPadLine."Line No." := 0;
        if not FullLineTransfer then begin
            NewWaiterPadLine.Validate(Quantity, MoveQty);

            NewWaiterPadLine."Billed Quantity" := FromWaiterPadLine."Billed Quantity" - FromWaiterPadLine.Quantity + MoveQty;
            if NewWaiterPadLine."Billed Quantity" * NewWaiterPadLine.Quantity < 0 then
                NewWaiterPadLine."Billed Quantity" := 0;
            if Abs(NewWaiterPadLine."Billed Quantity") > Abs(NewWaiterPadLine.Quantity) then
                NewWaiterPadLine."Billed Quantity" := NewWaiterPadLine.Quantity;
            NewWaiterPadLine.Validate("Billed Quantity");

            NewWaiterPadLine."Amount Incl. VAT" := 0;
            NewWaiterPadLine."Amount Excl. VAT" := 0;
            NewWaiterPadLine."Discount Amount" := 0;
        end;
        NewWaiterPadLine.Insert(true);
        RelinkMovedWaiterPadLine(FromWaiterPadLine, ToWaiterPad, NewWaiterPadLine);

        WaiterPadMgt.CopyAssignedPrintCategories(FromWaiterPadLine.RecordId, NewWaiterPadLine.RecordId);
        WaiterPadMgt.CopyAssignedFlowStatuses(FromWaiterPadLine.RecordId, NewWaiterPadLine.RecordId, FlowStatus."Status Object"::WaiterPadLineMealFlow);
        CopyPOSInfoWPad2WPad(FromWaiterPad, FromWaiterPadLine."Line No.", ToWaiterPad, NewWaiterPadLine."Line No.");

        RestPrint.SplitWaiterPadLinePrintLogEntries(FromWaiterPadLine, NewWaiterPadLine, FullLineTransfer);
        KitchenOrderMgt.SplitWaiterPadLineKitchenReqSourceLinks(FromWaiterPadLine, ToWaiterPad, NewWaiterPadLine, FullLineTransfer);

        FromWaiterPadLine.CalcFields("Sent to Kitchen");
        FromWaiterPadLine.Validate(Quantity, FromWaiterPadLine.Quantity - NewWaiterPadLine.Quantity);
        FromWaiterPadLine.Validate("Billed Quantity", FromWaiterPadLine."Billed Quantity" - NewWaiterPadLine."Billed Quantity");
        if not FromWaiterPadLine."Sent to Kitchen" and (FromWaiterPadLine.Quantity = 0) and (FromWaiterPadLine."Billed Quantity" = 0) then begin
            FromWaiterPadLine.Delete(true);
            CommentsLeaveSource := true;
        end else begin
            FromWaiterPadLine."Amount Incl. VAT" := 0;
            FromWaiterPadLine."Amount Excl. VAT" := 0;
            FromWaiterPadLine."Discount Amount" := 0;
            FromWaiterPadLine.Modify();
            CommentsLeaveSource := not HasQtyLeftToBill(FromWaiterPadLine);
        end;
    end;

    local procedure CarryAttachedComments(FromWaiterPad: Record "NPR NPRE Waiter Pad"; FromParentLineNo: Integer; ToWaiterPad: Record "NPR NPRE Waiter Pad"; RemoveFromSource: Boolean)
    var
        CommentWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        CommentWaiterPadLine.SetCurrentKey("Waiter Pad No.", "Attached to Line No.");
        CommentWaiterPadLine.SetRange("Waiter Pad No.", FromWaiterPad."No.");
        CommentWaiterPadLine.SetRange("Attached to Line No.", FromParentLineNo);
        CommentWaiterPadLine.SetRange("Line Type", CommentWaiterPadLine."Line Type"::Comment);
        if not CommentWaiterPadLine.FindSet(RemoveFromSource) then
            exit;
        repeat
            MoveAttachedComment(CommentWaiterPadLine, ToWaiterPad, RemoveFromSource);
        until CommentWaiterPadLine.Next() = 0;
    end;

    local procedure MoveAttachedComment(var CommentWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; ToWaiterPad: Record "NPR NPRE Waiter Pad"; RemoveFromSource: Boolean)
    var
        NewCommentWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        NewCommentWaiterPadLine := CommentWaiterPadLine;
        NewCommentWaiterPadLine."Waiter Pad No." := ToWaiterPad."No.";
        NewCommentWaiterPadLine."Line No." := 0;
        NewCommentWaiterPadLine.Insert(true);
        RelinkMovedWaiterPadLine(CommentWaiterPadLine, ToWaiterPad, NewCommentWaiterPadLine);
        if RemoveFromSource then
            CommentWaiterPadLine.Delete(true);
    end;

    internal procedure ClearMovedWaiterPadLineMap()
    begin
        //Line numbers are reused as lines are deleted and re-added, so an entry left over from an earlier split or merge could
        //re-attach a line to whatever reused that number. Whoever moves lines starts an operation by clearing the map.
        Clear(_MovedWaiterPadLineMap);
    end;

    local procedure RelinkMovedWaiterPadLine(FromWaiterPadLine: Record "NPR NPRE Waiter Pad Line"; ToWaiterPad: Record "NPR NPRE Waiter Pad"; var NewWaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    var
        ParentWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        NewParentLineNo: Integer;
    begin
        //The target waiter pad renumbers the line, so an add-on line moved along with its main item has to be re-pointed at
        //the main item's new line number. Whoever moves the lines keeps this codeunit instance for the whole operation, which
        //is what makes the main item's new line number available here.
        _MovedWaiterPadLineMap.Set(
            MovedWaiterPadLineKey(FromWaiterPadLine."Waiter Pad No.", FromWaiterPadLine."Line No.", ToWaiterPad."No."), NewWaiterPadLine."Line No.");

        if NewWaiterPadLine."Attached to Line No." = 0 then
            exit;

        if _MovedWaiterPadLineMap.Get(
            MovedWaiterPadLineKey(FromWaiterPadLine."Waiter Pad No.", FromWaiterPadLine."Attached to Line No.", ToWaiterPad."No."), NewParentLineNo)
        then
            if ParentWaiterPadLine.Get(ToWaiterPad."No.", NewParentLineNo) then begin
                NewWaiterPadLine."Attached to Line No." := NewParentLineNo;
                NewWaiterPadLine.Indentation := ParentWaiterPadLine.Indentation + 1;
                NewWaiterPadLine.Modify();
                exit;
            end;

        //The main item is not on the target waiter pad, so the line becomes a plain line there. Keeping the old line number would
        //silently point it at whatever line happens to carry that number. Callers move main items before their add-on lines, so
        //this is reached for an add-on genuinely moved on its own, not for one whose main item follows later.
        NewWaiterPadLine."Attached to Line No." := 0;
        NewWaiterPadLine."AddOn No." := '';
        NewWaiterPadLine."AddOn Line No." := 0;
        NewWaiterPadLine."Fixed Quantity" := false;
        NewWaiterPadLine."Per Unit" := false;
        NewWaiterPadLine.Mandatory := false;
        NewWaiterPadLine."Copy Serial No." := false;
        NewWaiterPadLine."Selected Option Line No." := 0;
        NewWaiterPadLine.Indentation := 0;
        NewWaiterPadLine.Modify();
    end;

    local procedure MovedWaiterPadLineKey(FromWaiterPadNo: Code[20]; FromLineNo: Integer; ToWaiterPadNo: Code[20]): Text
    begin
        exit(FromWaiterPadNo + '|' + Format(FromLineNo) + '|' + ToWaiterPadNo);
    end;

    local procedure MoveAttachedLines(FromWaiterPad: Record "NPR NPRE Waiter Pad"; ParentLineNo: Integer; MoveRatio: Decimal; ToWaiterPad: Record "NPR NPRE Waiter Pad")
    var
        AttachedLine: Record "NPR NPRE Waiter Pad Line";
    begin
        AttachedLine.SetRange("Waiter Pad No.", FromWaiterPad."No.");
        AttachedLine.SetRange("Attached to Line No.", ParentLineNo);
        if AttachedLine.FindSet(true) then
            repeat
                MoveWaiterPadLineGroup(FromWaiterPad, AttachedLine, Round(AttachedLine.Quantity * MoveRatio, 0.00001), ToWaiterPad);
            until AttachedLine.Next() = 0;
    end;

    procedure MoveSaleFromPOSToWaiterPad(var SalePOS: Record "NPR POS Sale"; var WaiterPad: Record "NPR NPRE Waiter Pad"; CleanupSale: Boolean): Boolean
    begin
        exit(MoveSaleFromPOSToWaiterPad(SalePOS, WaiterPad, CleanupSale, false));
    end;

    procedure MoveSaleFromPOSToWaiterPad(var SalePOS: Record "NPR POS Sale"; var WaiterPad: Record "NPR NPRE Waiter Pad"; CleanupSale: Boolean; SkipAutoSendKitchenOrder: Boolean) SaleCleanupSuccessful: Boolean
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        TempLineRelation: Record "Line Number Buffer" temporary;
        TempBufferedWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary;
        TempTouchedWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary;
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        KitchenOrderMgt: Codeunit "NPR NPRE Kitchen Order Mgt.";
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
        POSSession: Codeunit "NPR POS Session";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
        LinesSpan: Codeunit "NPR Sentry Span";
        HiddenLineNos: List of [Integer];
        SaleLinesExist: Boolean;
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.waiterpad.save-from-pos');

        FilterSupportedSaleLines(SalePOS, SaleLinePOS);
        GetHiddenLineNos(SalePOS, WaiterPad, HiddenLineNos);
        SaleLinesExist := not SaleLinePOS.IsEmpty() or WaiterPadHoldsLinesOfSale(SalePOS, WaiterPad);

        if SaleLinesExist then begin
            TempTouchedWaiterPadLine.DeleteAll();
            UpdateWPHdrFromSaleHdr(SalePOS, WaiterPad);
            CopySaleHdrPOSInfo(SalePOS."Register No.", SalePOS."Sales Ticket No.", WaiterPad."No.", true);
            Sentry.StartSpan(LinesSpan, 'bc.restaurant.waiterpad.save-from-pos.move-lines');
            if SaleLinePOS.FindSet(CleanupSale) then
                repeat
                    MoveSaleLineFromPOSToWaiterPad(SalePOS, SaleLinePOS, WaiterPad, WaiterPadLine, TempLineRelation, TempBufferedWaiterPadLine);
                    UpdateBufferedWaiterPadLine(TempBufferedWaiterPadLine, WaiterPadLine);
                    TempTouchedWaiterPadLine := WaiterPadLine;
                    TempTouchedWaiterPadLine.Insert();
                until SaleLinePOS.Next() = 0;
            LinesSpan.Finish();

            WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
            WaiterPadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
            WaiterPadLine.SetAutoCalcFields("Kitchen Order Sent", "Serving Requested");
            if WaiterPadLine.FindSet() then
                repeat
                    TempTouchedWaiterPadLine := WaiterPadLine;
                    if not TempTouchedWaiterPadLine.Find() then
                        if HiddenLineNos.Contains(WaiterPadLine."Line No.") then
                            ClearAmounts(WaiterPadLine)
                        else
                            CleanupWaiterPadLine(WaiterPadLine, true);
                until WaiterPadLine.Next() = 0;

            KitchenOrderMgt.RefreshWaiterPadKitchenRequestModifiers(WaiterPad);
        end;

        if CleanupSale then
            if not UnsupportedSaleLinesExist(SalePOS) then begin
                if SaleLinesExist then begin
                    POSSession.GetSaleLine(POSSaleLine);
                    POSSaleLine.DeleteAll();
                end;
                ClearSaleHdrNPREPresetFields(SalePOS, true);
                RemoveSaleHdrPOSInfo(SalePOS."Register No.", SalePOS."Sales Ticket No.");
                SaleCleanupSuccessful := true;
                OnAfterCleanupSaleMovedToWaiterPad(SalePOS);
            end;
        if not SaleLinesExist then begin
            Span.Finish();
            exit;
        end;

        WaiterPadLine.SetRange("Sale Retail ID");
        WaiterPadLine.MarkedOnly(true);
        if not WaiterPadLine.IsEmpty() then
            RestaurantPrint.SetWaiterPadPreReceiptPrinted(WaiterPad, false, true);
        OnAfterMoveSaleFromPosToWaiterPad(WaiterPad, WaiterPadLine);

        Commit();
        if not SkipAutoSendKitchenOrder then
            RestaurantPrint.LinesAddedToWaiterPad(WaiterPad);

        Span.Finish();
    end;

    internal procedure SyncSelectedSaleLines(SalePOS: Record "NPR POS Sale"; WaiterPad: Record "NPR NPRE Waiter Pad"; SelectedQuantities: Dictionary of [Guid, Decimal])
    var
        LockedPad: Record "NPR NPRE Waiter Pad";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
        HiddenLines: List of [Integer];
        TouchedLines: Dictionary of [Integer, Boolean];
        Changed: Boolean;
        BilledItemsErr: Label '%1 %2 already contains billed items. Save the selection on a new %1.', Comment = '%1 = waiter pad table caption, %2 = waiter pad number';
    begin
        WaiterPad.TestField("No.");
        SalePOS.TestField(SystemId);
        SalePOS.GetBySystemId(SalePOS.SystemId);
        SalePOS.TestField("NPRE Pre-Set Waiter Pad No.", WaiterPad."No.");
        LockedPad.ReadIsolation := IsolationLevel::UpdLock;
        LockedPad.Get(WaiterPad."No.");
        LockedPad.TestField(Closed, false);

        PadLine.SetRange("Waiter Pad No.", LockedPad."No.");
        PadLine.SetFilter("Billed Quantity", '<>%1', 0);
        if not PadLine.IsEmpty() then
            Error(BilledItemsErr, LockedPad.TableCaption(), LockedPad."No.");

        PrepareSelectionLinks(SalePOS, SelectedQuantities);
        GetHiddenLineNos(SalePOS, LockedPad, HiddenLines);
        Changed := TransferSelectedLines(SalePOS, LockedPad, SelectedQuantities, TouchedLines);
        if RemoveDeselectedLines(SalePOS, LockedPad, HiddenLines, TouchedLines) then
            Changed := true;
        if Changed then
            RestaurantPrint.SetWaiterPadPreReceiptPrinted(LockedPad, false, true);
    end;

    local procedure PrepareSelectionLinks(SalePOS: Record "NPR POS Sale"; SelectedQuantities: Dictionary of [Guid, Decimal])
    var
        PadLine: Record "NPR NPRE Waiter Pad Line";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        OtherPadErr: Label 'This sale already has items on %1 %2. Finish or cancel the sale before selecting another %1.', Comment = '%1 = waiter pad table caption, %2 = waiter pad number';
    begin
        PadLine.SetCurrentKey("Sale Retail ID");
        PadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        if PadLine.FindSet(true) then
            repeat
                if PadLine."Waiter Pad No." <> SalePOS."NPRE Pre-Set Waiter Pad No." then begin
                    if not IsNullGuid(PadLine."Selected POS Line ID") or SelectedQuantities.ContainsKey(PadLine."Sale Line Retail ID") then
                        Error(OtherPadErr, WaiterPad.TableCaption(), PadLine."Waiter Pad No.");
                    continue;
                end;
                if (PadLine.Quantity = 0) and IsNullGuid(PadLine."Sale Line Retail ID") and
                   SelectedQuantities.ContainsKey(PadLine."Selected POS Line ID")
                then begin
                    PadLine."Sale Line Retail ID" := PadLine."Selected POS Line ID";
                    PadLine.Modify();
                end;
            until PadLine.Next() = 0;
    end;

    local procedure TransferSelectedLines(SalePOS: Record "NPR POS Sale"; var WaiterPad: Record "NPR NPRE Waiter Pad"; SelectedQuantities: Dictionary of [Guid, Decimal]; var TouchedLines: Dictionary of [Integer, Boolean]) Changed: Boolean
    var
        SaleLine: Record "NPR POS Sale Line";
        ProjectedLine: Record "NPR POS Sale Line";
        PadLine: Record "NPR NPRE Waiter Pad Line";
        TempLineRelation: Record "Line Number Buffer" temporary;
        TempBufferedLine: Record "NPR NPRE Waiter Pad Line" temporary;
        Quantity: Decimal;
        Matched: Integer;
    begin
        FilterSupportedSaleLines(SalePOS, SaleLine);
        if SaleLine.FindSet() then begin
            UpdateWPHdrFromSaleHdr(SalePOS, WaiterPad);
            CopySaleHdrPOSInfo(SalePOS."Register No.", SalePOS."Sales Ticket No.", WaiterPad."No.", true);
            repeat
                if not SelectedQuantities.Get(SaleLine.SystemId, Quantity) then begin
                    AddLineRelation(TempLineRelation, SaleLine."Line No.", 0);
                    continue;
                end;
                Matched += 1;
                CheckSelectedQuantity(SaleLine, Quantity);
                if HasUnselectedParent(SaleLine, TempLineRelation) then begin
                    AddLineRelation(TempLineRelation, SaleLine."Line No.", 0);
                    continue;
                end;

                ProjectedLine := SaleLine;
                SetSelectedQuantity(ProjectedLine, Quantity);
                MoveSaleLineFromPOSToWaiterPad(SalePOS, ProjectedLine, WaiterPad, PadLine, TempLineRelation, TempBufferedLine);
                if (PadLine."Line Type" = PadLine."Line Type"::Item) and (PadLine."Selected POS Line ID" <> SaleLine.SystemId) then begin
                    PadLine."Selected POS Line ID" := SaleLine.SystemId;
                    PadLine.Modify();
                end;
                UpdateBufferedWaiterPadLine(TempBufferedLine, PadLine);
                TouchedLines.Add(PadLine."Line No.", true);
                if PadLine.Mark() then
                    Changed := true;
            until SaleLine.Next() = 0;
        end;
        if Matched <> SelectedQuantities.Count() then
            Error(_InvalidSelectionErr);
    end;

    local procedure CheckSelectedQuantity(SaleLine: Record "NPR POS Sale Line"; Quantity: Decimal)
    var
        ItemQtyErr: Label 'Invalid selected quantity %1 for POS line %2. Omit items with zero or negative quantities. This is a programming bug.', Locked = true;
        CommentQtyErr: Label 'Invalid selected quantity %1 for POS line %2. A comment must retain its quantity of %3. This is a programming bug.', Locked = true;
    begin
        if SaleLine."Line Type" = SaleLine."Line Type"::Comment then begin
            if Quantity <> SaleLine.Quantity then
                Error(CommentQtyErr, Quantity, SaleLine.SystemId, SaleLine.Quantity);
            exit;
        end;
        if Quantity <= 0 then
            Error(ItemQtyErr, Quantity, SaleLine.SystemId);
        if Quantity > SaleLine.Quantity then
            Error(_InvalidSelectionErr);
    end;

    local procedure HasUnselectedParent(SaleLine: Record "NPR POS Sale Line"; var TempLineRelation: Record "Line Number Buffer" temporary): Boolean
    var
        AddOn: Record "NPR NpIa SaleLinePOS AddOn";
    begin
        if not FindItemAddOnPOSLink(SaleLine, AddOn) then
            exit(false);
        exit(AttachToWaiterPadLineNo(AddOn, TempLineRelation) = 0);
    end;

    local procedure RemoveDeselectedLines(SalePOS: Record "NPR POS Sale"; WaiterPad: Record "NPR NPRE Waiter Pad"; HiddenLines: List of [Integer]; TouchedLines: Dictionary of [Integer, Boolean]) Removed: Boolean
    var
        PadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        PadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        PadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        PadLine.SetAutoCalcFields("Kitchen Order Sent", "Serving Requested");
        if PadLine.FindSet(true) then
            repeat
                if TouchedLines.ContainsKey(PadLine."Line No.") then
                    continue;
                if HiddenLines.Contains(PadLine."Line No.") then begin
                    ClearAmounts(PadLine);
                    continue;
                end;
                RemoveSelectedPadLine(PadLine);
                Removed := true;
            until PadLine.Next() = 0;
    end;

    local procedure RemoveSelectedPadLine(var PadLine: Record "NPR NPRE Waiter Pad Line")
    var
        RetainedLine: Record "NPR NPRE Waiter Pad Line";
    begin
        CleanupWaiterPadLine(PadLine, false);
        if RetainedLine.Get(PadLine."Waiter Pad No.", PadLine."Line No.") then begin
            Clear(RetainedLine."Sale Line Retail ID");
            RetainedLine.Modify();
        end;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Create Entry", 'OnAfterInsertPOSSalesLine', '', false, false)]
    local procedure BillSelectedQuantity(SalePOS: Record "NPR POS Sale"; SaleLinePOS: Record "NPR POS Sale Line"; var POSSalesLine: Record "NPR POS Entry Sales Line")
    var
        PadLine: Record "NPR NPRE Waiter Pad Line";
        FirstLine: Record "NPR NPRE Waiter Pad Line";
        QtyLeftBase: Decimal;
    begin
        if (SalePOS."NPRE Pre-Set Waiter Pad No." = '') or (SaleLinePOS."Line Type" <> SaleLinePOS."Line Type"::Item) then
            exit;

        PadLine.SetCurrentKey("Sale Line Retail ID");
        PadLine.SetRange("Sale Line Retail ID", POSSalesLine.SystemId);
        PadLine.SetRange("Selected POS Line ID", POSSalesLine.SystemId);
        PadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        PadLine.ReadIsolation := IsolationLevel::ReadCommitted;
        if not PadLine.FindSet() then
            exit;

        QtyLeftBase := POSSalesLine."Quantity (Base)";
        FirstLine := PadLine;
        if PadLine.Next() = 0 then begin
            if (QtyLeftBase > 0) and (QtyLeftBase <= FirstLine."Quantity (Base)" - FirstLine."Billed Qty. (Base)") then
                exit;
            ApplySelectedPayment(FirstLine, POSSalesLine, SalePOS."NPRE Pre-Set Waiter Pad No.", QtyLeftBase);
            exit;
        end;

        // A split retains the same POS line ID on each share. Pay the preset pad first.
        PadLine.ReadIsolation := IsolationLevel::UpdLock;
        PadLine.SetRange("Waiter Pad No.", SalePOS."NPRE Pre-Set Waiter Pad No.");
        ApplySplitPayment(PadLine, POSSalesLine, SalePOS."NPRE Pre-Set Waiter Pad No.", QtyLeftBase);
        PadLine.SetFilter("Waiter Pad No.", '<>%1', SalePOS."NPRE Pre-Set Waiter Pad No.");
        ApplySplitPayment(PadLine, POSSalesLine, SalePOS."NPRE Pre-Set Waiter Pad No.", QtyLeftBase);
    end;

    local procedure ApplySplitPayment(var PadLine: Record "NPR NPRE Waiter Pad Line"; POSSalesLine: Record "NPR POS Entry Sales Line"; PresetPadNo: Code[20]; var QtyLeftBase: Decimal)
    begin
        if PadLine.FindSet(true) then
            repeat
                ApplySelectedPayment(PadLine, POSSalesLine, PresetPadNo, QtyLeftBase);
            until PadLine.Next() = 0;
    end;

    local procedure ApplySelectedPayment(var PadLine: Record "NPR NPRE Waiter Pad Line"; POSSalesLine: Record "NPR POS Entry Sales Line"; PresetPadNo: Code[20]; var QtyLeftBase: Decimal)
    var
        Pad: Record "NPR NPRE Waiter Pad";
        VisitedLineNos: List of [Integer];
        UnbilledBase: Decimal;
    begin
        if (POSSalesLine."Quantity (Base)" <= 0) or (PadLine."Waiter Pad No." <> PresetPadNo) then
            Pad.Get(PadLine."Waiter Pad No.");

        if POSSalesLine."Quantity (Base)" <= 0 then
            CancelSelectedDish(PadLine, Pad.Closed, VisitedLineNos)
        else begin
            UnbilledBase := PadLine."Quantity (Base)" - PadLine."Billed Qty. (Base)";
            if (QtyLeftBase <= 0) and (UnbilledBase > 0) then begin
                ClearSelectionLinks(PadLine);
                exit;
            end;

            if UnbilledBase > 0 then begin
                if QtyLeftBase >= UnbilledBase then begin
                    PadLine.Validate("Billed Quantity", PadLine.Quantity);
                    QtyLeftBase -= UnbilledBase;
                end else begin
                    PadLine.Validate("Billed Qty. (Base)", PadLine."Billed Qty. (Base)" + QtyLeftBase);
                    QtyLeftBase := 0;
                end;
                AddPosEntrySalesLineWaiterPadLineLink(POSSalesLine, PadLine);
            end;
            ClearSelectionLinks(PadLine);
        end;

        if PadLine."Waiter Pad No." <> PresetPadNo then
            WaiterPadMgt.TryCloseWaiterPad(Pad, false, "NPR NPRE W/Pad Closing Reason"::"Finished Sale");
    end;

    local procedure CancelSelectedDish(var PadLine: Record "NPR NPRE Waiter Pad Line"; PadClosed: Boolean; var VisitedLineNos: List of [Integer])
    var
        AttachedLine: Record "NPR NPRE Waiter Pad Line";
        KitchenOrderMgt: Codeunit "NPR NPRE Kitchen Order Mgt.";
    begin
        if VisitedLineNos.Contains(PadLine."Line No.") then
            exit;
        VisitedLineNos.Add(PadLine."Line No.");
        PadLine.CalcFields("Kitchen Order Sent", "Serving Requested");
        if (PadLine."Kitchen Order Sent" or PadLine."Serving Requested") and (PadLine."Billed Quantity" = 0) then
            KitchenOrderMgt.CancelSelectedLineKitchenRequests(PadLine);
        if PadClosed then begin
            ClearSelectionLinks(PadLine);
            exit;
        end;

        AttachedLine.SetCurrentKey("Waiter Pad No.", "Attached to Line No.");
        AttachedLine.SetRange("Waiter Pad No.", PadLine."Waiter Pad No.");
        AttachedLine.SetRange("Attached to Line No.", PadLine."Line No.");
        AttachedLine.SetRange("Sale Retail ID", PadLine."Sale Retail ID");
        if AttachedLine.FindSet(true) then
            repeat
                if AttachedLine."Line Type" = AttachedLine."Line Type"::Item then
                    CancelSelectedDish(AttachedLine, false, VisitedLineNos)
                else
                    AttachedLine.Delete(true);
            until AttachedLine.Next() = 0;

        Clear(PadLine."Selected POS Line ID");
        RemoveSelectedPadLine(PadLine);
    end;

    local procedure ClearSelectionLinks(var PadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        Clear(PadLine."Sale Line Retail ID");
        Clear(PadLine."Selected POS Line ID");
        PadLine.Modify();
    end;

    local procedure SetSelectedQuantity(var SaleLine: Record "NPR POS Sale Line"; Quantity: Decimal)
    var
        Ratio: Decimal;
    begin
        if Quantity = SaleLine.Quantity then
            exit;
        Ratio := Quantity / SaleLine.Quantity;
        SaleLine.Quantity := Quantity;
        SaleLine."Quantity (Base)" := Round(Quantity * SaleLine."Qty. per Unit of Measure", 0.00001);
        SaleLine.Amount := Round(SaleLine.Amount * Ratio);
        SaleLine."Amount Including VAT" := Round(SaleLine."Amount Including VAT" * Ratio);
        SaleLine."Discount Amount" := Round(SaleLine."Discount Amount" * Ratio);
    end;

    procedure CleanupWaiterPadOnSaleCancel(SalePOS: Record "NPR POS Sale"; WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        PrintTemplate: Record "NPR NPRE Print Templ.";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
    begin
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        if WaiterPadLine.IsEmpty() then begin
            WaiterPadMgt.TryCloseWaiterPad(WaiterPad, false, "NPR NPRE W/Pad Closing Reason"::"Cancelled Sale");
            exit;
        end;

        WaiterPadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        if WaiterPadLine.IsEmpty() then
            exit;
        WaiterPadLine.SetAutoCalcFields("Kitchen Order Sent", "Serving Requested");
        WaiterPadLine.FindSet(true);
        repeat
            CleanupWaiterPadLine(WaiterPadLine, false);
        until WaiterPadLine.Next() = 0;
        Commit();
        RestaurantPrint.SetIsCancelledSale(true);
        RestaurantPrint.PrintWaiterPadLinesToKitchen(WaiterPad, WaiterPadLine, PrintTemplate."Print Type"::"Kitchen Order", '', false, false);  //Includes commit
        WaiterPadMgt.TryCloseWaiterPad(WaiterPad, false, "NPR NPRE W/Pad Closing Reason"::"Cancelled Sale");
    end;

    local procedure CleanupWaiterPadLine(var WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; MarkTouched: Boolean)
    begin
        if (WaiterPadLine."Kitchen Order Sent" or WaiterPadLine."Serving Requested" or (WaiterPadLine."Billed Quantity" <> 0)) and
           (WaiterPadLine."Line Type" = WaiterPadLine."Line Type"::Item)
        then begin
            if WaiterPadLine.Quantity > WaiterPadLine."Billed Quantity" then begin
                WaiterPadLine.Validate(Quantity, WaiterPadLine."Billed Quantity");
                WaiterPadLine."Amount Excl. VAT" := 0;
                WaiterPadLine."Amount Incl. VAT" := 0;
                WaiterPadLine."Discount Amount" := 0;
                WaiterPadLine.Modify();
                if MarkTouched then
                    WaiterPadLine.Mark := true;
            end;
        end else
            WaiterPadLine.Delete(true);
    end;

    procedure FilterSupportedSaleLines(SalePOS: Record "NPR POS Sale"; var SaleLinePOS: Record "NPR POS Sale Line")
    begin
        SaleLinePOS.Reset();
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetFilter("Line Type", '%1|%2', SaleLinePOS."Line Type"::Item, SaleLinePOS."Line Type"::Comment);
    end;

    procedure UnsupportedSaleLinesExist(SalePOS: Record "NPR POS Sale"): Boolean
    var
        SaleLinePOS: Record "NPR POS Sale Line";
    begin
        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetFilter("Line Type", '<>%1&<>%2', SaleLinePOS."Line Type"::Item, SaleLinePOS."Line Type"::Comment);
        exit(not SaleLinePOS.IsEmpty());
    end;

    procedure UnableToCleanupSaleMsgText(ConfirmRemoval: Boolean): Text
    var
        Result: TextBuilder;
        ConfirmRemovalTxt: Label 'Those will be lost forever. Are you sure you want to continue?';
        ManualRemovalTxt: Label 'No lines have been removed from the POS sale to respect the warning. You will need to manually remove all unsupported lines and/or void payments from the sale first, or finish the sale.';
        MsgTxt1: Label 'All supported POS sale lines (lines of type "item" and "comment") have been successfully saved to selected waiter pad and processed according to restaurant module configuration.';
        MsgTxt2: Label 'However, other types of lines, like customer deposit, retail voucher or payment, cannot be saved to waiter pads.';
    begin
        Result.AppendLine(MsgTxt1);
        Result.AppendLine(MsgTxt2);
        if ConfirmRemoval then
            Result.AppendLine(ConfirmRemovalTxt)
        else
            Result.AppendLine(ManualRemovalTxt);
        exit(Result.ToText());
    end;

    local procedure UpdateWPHdrFromSaleHdr(SalePOS: Record "NPR POS Sale"; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        xWaiterPad: Record "NPR NPRE Waiter Pad";
    begin
        xWaiterPad := WaiterPad;
        WaiterPad."Customer No." := SalePOS."Customer No.";
        if WaiterPad.Description = '' then
            WaiterPad.Description := SalePOS."Customer Name";
        if Format(xWaiterPad) = Format(WaiterPad) then
            exit;
        WaiterPad.Modify();
    end;

    local procedure MoveSaleLineFromPOSToWaiterPad(SalePOS: Record "NPR POS Sale"; SaleLinePOS: Record "NPR POS Sale Line"; WaiterPad: Record "NPR NPRE Waiter Pad"; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; var LineRelation: Record "Line Number Buffer"; var TempBufferedWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary)
    var
        SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn";
        WaiterPadLine2: Record "NPR NPRE Waiter Pad Line";
        OrderNotesMgt: Codeunit "NPR NPRE Order Notes Mgt.";
        HasItemAddOnLink: Boolean;
        NewLine: Boolean;
        AttachToLineNo: Integer;
    begin
        // The main line of an item add-on line is resolved once, up front: a new line has to be positioned
        // relative to it before it is inserted, and the add-on link has to be stored on it afterwards.
        HasItemAddOnLink := FindItemAddOnPOSLink(SaleLinePOS, SaleLinePOSAddOn);
        if HasItemAddOnLink then
            AttachToLineNo := AttachToWaiterPadLineNo(SaleLinePOSAddOn, LineRelation);

        WaiterPadLine2.SetRange("Waiter Pad No.", WaiterPad."No.");
        WaiterPadLine2.SetRange("Sale Line Retail ID", SaleLinePOS.SystemID);
        NewLine := not WaiterPadLine2.FindFirst() or IsNullGuid(SaleLinePOS.SystemID);
        if not NewLine then begin
            WaiterPadLine := WaiterPadLine2;
            WaiterPadLine.TestField(WaiterPadLine."Line Type", SaleLinePOS."Line Type");
            WaiterPadLine.TestField(WaiterPadLine."No.", SaleLinePOS."No.");
            WaiterPadLine.TestField(WaiterPadLine."Variant Code", SaleLinePOS."Variant Code");
            WaiterPadLine.TestField(WaiterPadLine."Unit of Measure Code", SaleLinePOS."Unit of Measure Code");
            WaiterPadLine.TestField(WaiterPadLine."Qty. per Unit of Measure", SaleLinePOS."Qty. per Unit of Measure");
        end else begin
            WaiterPadLine2.Init();

            WaiterPadLine.Init();
            WaiterPadLine."Waiter Pad No." := WaiterPad."No.";
            WaiterPadLine."Register No." := SaleLinePOS."Register No.";
            WaiterPadLine."Line Type" := SaleLinePOS."Line Type";
            WaiterPadLine."No." := SaleLinePOS."No.";
            WaiterPadLine."Variant Code" := SaleLinePOS."Variant Code";
            WaiterPadLine.Description := SaleLinePOS.Description;
            WaiterPadLine."Description 2" := SaleLinePOS."Description 2";
            WaiterPadLine.Indentation := SaleLinePOS.Indentation;
            WaiterPadLine."Unit of Measure Code" := SaleLinePOS."Unit of Measure Code";
            WaiterPadLine."Qty. per Unit of Measure" := SaleLinePOS."Qty. per Unit of Measure";
            WaiterPadLine."Sale Retail ID" := SalePOS.SystemId;
            WaiterPadLine."Sale Line Retail ID" := SaleLinePOS.SystemId;
            WaiterPadLine."Line No." := NewWaiterPadLineNo(WaiterPad."No.", AttachToLineNo, TempBufferedWaiterPadLine);
            WaiterPadLine.Insert(true);

            WaiterPadMgt.AssignWPadLinePrintCategories(WaiterPadLine, true);
        end;
        AddLineRelation(LineRelation, SaleLinePOS."Line No.", WaiterPadLine."Line No.");

        WaiterPadLine.Quantity := SaleLinePOS.Quantity;
        WaiterPadLine."Quantity (Base)" := SaleLinePOS."Quantity (Base)";
        WaiterPadLine."Unit Price" := SaleLinePOS."Unit Price";
        WaiterPadLine."Discount Type" := SaleLinePOS."Discount Type";
        WaiterPadLine."Discount Code" := SaleLinePOS."Discount Code";
        WaiterPadLine."Allow Line Discount" := SaleLinePOS."Allow Line Discount";
        WaiterPadLine."Discount %" := SaleLinePOS."Discount %";
        WaiterPadLine."Discount Amount" := SaleLinePOS."Discount Amount";
        WaiterPadLine."Amount Excl. VAT" := SaleLinePOS.Amount;
        WaiterPadLine."Amount Incl. VAT" := SaleLinePOS."Amount Including VAT";
        WaiterPadLine."Price Includes VAT" := SaleLinePOS."Price Includes VAT";
        WaiterPadLine."VAT Bus. Posting Group" := SaleLinePOS."VAT Bus. Posting Group";
        WaiterPadLine."VAT Prod. Posting Group" := SaleLinePOS."VAT Prod. Posting Group";
        WaiterPadLine."Order No. from Web" := SaleLinePOS."Order No. from Web";
        WaiterPadLine."Order Line No. from Web" := SaleLinePOS."Order Line No. from Web";
        if HasItemAddOnLink then begin
            CopyItemAddOnLinkInfoToWPLine(WaiterPadLine, SaleLinePOSAddOn, AttachToLineNo);
            if WaiterPadLine."Line Type" = WaiterPadLine."Line Type"::Comment then begin
                WaiterPadLine.Description := SaleLinePOS.Description;
                WaiterPadLine."Description 2" := SaleLinePOS."Description 2";
            end;
        end else begin
            if (WaiterPadLine."Line Type" = WaiterPadLine."Line Type"::Comment) and (WaiterPadLine."Attached to Line No." <> 0) then begin
                WaiterPadLine."Attached to Line No." := 0;
                WaiterPadLine.Indentation := 0;
            end;
            if OrderNotesMgt.IsOrderNote(WaiterPadLine) then begin
                WaiterPadLine.Description := SaleLinePOS.Description;
                WaiterPadLine."Description 2" := SaleLinePOS."Description 2";
            end;
        end;
        WaiterPadLine.Modify();

        WaiterPadLine.Mark := NewLine or (WaiterPadLine."Quantity (Base)" <> WaiterPadLine2."Quantity (Base)");

        CopyPOSInfo(SaleLinePOS, WaiterPadLine."Waiter Pad No.", WaiterPadLine."Line No.", true);
    end;

    procedure GetSaleFromWaiterPadToPOS(WaiterPad: Record "NPR NPRE Waiter Pad"; POSSession: Codeunit "NPR POS Session")
    var
        TempLineRelation: Record "Line Number Buffer" temporary;
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        Sentry: Codeunit "NPR Sentry";
        LoadSpan: Codeunit "NPR Sentry Span";
        CopyLinesSpan: Codeunit "NPR Sentry Span";
        ConfirmMsg: Text;
    begin
        Sentry.StartSpan(LoadSpan, 'bc.restaurant.waiterpad.load-to-pos');

        WaiterPad.CalcFields("Current Seating FF");

        POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SalePOS.TestField("NPRE Pre-Set Waiter Pad No.", '');

        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        WaiterPadLine.SetFilter("Sale Retail ID", '<>%1&<>%2', GetNullGuid(), SalePOS.SystemId);
        if WaiterPadLine.FindFirst() then begin
            if IsParkedSale(WaiterPadLine."Sale Retail ID") then
                ConfirmMsg := WPInParkedSale
            else
                ConfirmMsg := WPInAnotherSale;
            if not Sentry.Confirm(StrSubstNo(ConfirmMsg, WaiterPad."No.", WaiterPad."Current Seating FF"), false) then begin
                LoadSpan.Finish();
                Error('');
            end;
        end;

        SalePOS."NPRE Pre-Set Waiter Pad No." := WaiterPad."No.";
        SalePOS."NPRE Pre-Set Seating Code" := WaiterPad."Current Seating FF";
        SalePOS."NPRE Number of Guests" := WaiterPad."Number of Guests";
        SalePOS.Validate("Customer No.", WaiterPad."Customer No.");
        POSSale.Refresh(SalePOS);
        POSSale.Modify(true, false);

        POSSession.GetSaleLine(POSSaleLine);

        WaiterPadLine.SetRange("Sale Retail ID", GetNullGuid());
        if WaiterPadLine.FindSet(true) then begin
            Sentry.StartSpan(CopyLinesSpan, 'bc.restaurant.waiterpad.load-to-pos.copy-lines');
            repeat
                if HideOnPOSSale(WaiterPadLine) then
                    HideLineInSale(SalePOS, WaiterPadLine)
                else begin
                    POSSaleLine.GetNewSaleLine(SaleLinePOS);
                    GetSaleLineFromWaiterPadToPOS(SalePOS, SaleLinePOS, WaiterPad, WaiterPadLine, POSSaleLine, TempLineRelation);
                end;
            until (0 = WaiterPadLine.Next());
            CopyLinesSpan.Finish();
        end;

        CopySaleHdrPOSInfo(SalePOS."Register No.", SalePOS."Sales Ticket No.", WaiterPad."No.", false);

        LoadSpan.Finish();
    end;

    local procedure GetSaleLineFromWaiterPadToPOS(SalePOS: Record "NPR POS Sale"; var SaleLinePOS: Record "NPR POS Sale Line"; WaiterPad: Record "NPR NPRE Waiter Pad"; WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; var POSSaleLine: Codeunit "NPR POS Sale Line"; var LineRelation: Record "Line Number Buffer")
    begin
        SaleLinePOS.SetSkipUpdateDependantQuantity(true);

        SaleLinePOS."Line Type" := WaiterPadLine."Line Type";
        SaleLinePOS."No." := WaiterPadLine."No.";
        SaleLinePOS."Variant Code" := WaiterPadLine."Variant Code";

        SaleLinePOS.Description := WaiterPadLine.Description;
        SaleLinePOS."Description 2" := WaiterPadLine."Description 2";
        SaleLinePOS.Indentation := WaiterPadLine.Indentation;
        if IsAttachedCommentWithoutParent(WaiterPadLine, LineRelation) then
            SaleLinePOS.Indentation := 0;
        SaleLinePOS."Order No. from Web" := WaiterPadLine."Order No. from Web";
        SaleLinePOS."Order Line No. from Web" := WaiterPadLine."Order Line No. from Web";
        if SaleLinePOS."Line Type" = SaleLinePOS."Line Type"::Item then
            SaleLinePOS.Validate("Unit of Measure Code", WaiterPadLine."Unit of Measure Code");

        SaleLinePOS.SetSkipUpdateDependantQuantity(false);

        SaleLinePOS.Validate(Quantity, WaiterPadLine.Quantity - WaiterPadLine."Billed Quantity");
        SaleLinePOS."Unit Price" := WaiterPadLine."Unit Price";
        SaleLinePOS."Price Includes VAT" := WaiterPadLine."Price Includes VAT";
        SaleLinePOS."VAT Bus. Posting Group" := WaiterPadLine."VAT Bus. Posting Group";
        SaleLinePOS."VAT Prod. Posting Group" := WaiterPadLine."VAT Prod. Posting Group";

        SaleLinePOS."Discount Type" := WaiterPadLine."Discount Type";
        SaleLinePOS."Discount Code" := WaiterPadLine."Discount Code";

        SaleLinePOS."Allow Line Discount" := WaiterPadLine."Allow Line Discount";

        SaleLinePOS."Discount %" := WaiterPadLine."Discount %";

        if SaleLinePOS."Line Type" <> SaleLinePOS."Line Type"::Comment then begin
            WaiterPad.CalcFields("Current Seating FF");
            SaleLinePOS."NPRE Seating Code" := WaiterPad."Current Seating FF";
        end;

        if WaiterPadLine."Attached to Line No." <> 0 then begin
            SaleLinePOS.SetSkipCalcDiscount(true);
            SaleLinePOS."Manual Item Sales Price" := true;
        end;
        POSSaleLine.SetUseLinePriceVATParams(true);
        POSSaleLine.SetSkipPOSInfo(true);
        POSSaleLine.InsertLine(SaleLinePOS);
        POSSaleLine.SetSkipPOSInfo(false);
        POSSaleLine.SetUseLinePriceVATParams(false);
        SaleLinePOS.SetSkipCalcDiscount(false);
        AddLineRelation(LineRelation, WaiterPadLine."Line No.", SaleLinePOS."Line No.");
        CopyPOSInfo(SaleLinePOS, WaiterPadLine."Waiter Pad No.", WaiterPadLine."Line No.", false);
        CopyItemAddOnLinkInfoFromWPLine(WaiterPadLine, SaleLinePOS, LineRelation);

        WaiterPadLine."Sale Retail ID" := SalePOS.SystemId;
        WaiterPadLine."Sale Line Retail ID" := SaleLinePOS.SystemId;
        WaiterPadLine.Modify();
    end;

    local procedure IsAttachedCommentWithoutParent(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; var LineRelation: Record "Line Number Buffer"): Boolean
    begin
        if (WaiterPadLine."Line Type" <> WaiterPadLine."Line Type"::Comment) or (WaiterPadLine."Attached to Line No." = 0) then
            exit(false);
        exit(not LineRelation.Get(WaiterPadLine."Attached to Line No."));
    end;

    local procedure HideOnPOSSale(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"): Boolean
    var
        ParentWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if WaiterPadLine."Line Type" = WaiterPadLine."Line Type"::Item then
            exit(NothingLeftToBill(WaiterPadLine));
        if WaiterPadLine."Attached to Line No." = 0 then
            exit(false);
        if not ParentWaiterPadLine.Get(WaiterPadLine."Waiter Pad No.", WaiterPadLine."Attached to Line No.") then
            exit(false);
        if ParentWaiterPadLine."Line Type" <> ParentWaiterPadLine."Line Type"::Item then
            exit(false);
        exit(NothingLeftToBill(ParentWaiterPadLine));
    end;

    local procedure NothingLeftToBill(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"): Boolean
    begin
        if HasQtyLeftToBill(WaiterPadLine) then
            exit(false);
        exit(not HasAttachedLineToBill(WaiterPadLine));
    end;

    local procedure HasQtyLeftToBill(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"): Boolean
    begin
        if WaiterPadLine.Quantity > 0 then
            exit(WaiterPadLine.RemainingQtyToBill() > 0);
        if WaiterPadLine.Quantity < 0 then
            exit(WaiterPadLine.RemainingQtyToBill() < 0);
        exit(false);
    end;

    procedure HasLinesLeftToBill(WaiterPadNo: Code[20]): Boolean
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        WaiterPadLine.SetRange("Line Type", WaiterPadLine."Line Type"::Item);
        if WaiterPadLine.FindSet() then
            repeat
                if HasQtyLeftToBill(WaiterPadLine) then
                    exit(true);
            until WaiterPadLine.Next() = 0;
    end;

    local procedure HasAttachedLineToBill(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"): Boolean
    var
        AttachedWaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        AttachedWaiterPadLine.SetCurrentKey("Waiter Pad No.", "Attached to Line No.");
        AttachedWaiterPadLine.SetRange("Waiter Pad No.", WaiterPadLine."Waiter Pad No.");
        AttachedWaiterPadLine.SetRange("Attached to Line No.", WaiterPadLine."Line No.");
        AttachedWaiterPadLine.SetFilter("Line No.", '>%1', WaiterPadLine."Line No.");
        AttachedWaiterPadLine.SetRange("Line Type", AttachedWaiterPadLine."Line Type"::Item);
        if AttachedWaiterPadLine.FindSet() then
            repeat
                if HasQtyLeftToBill(AttachedWaiterPadLine) then
                    exit(true);
                if HasAttachedLineToBill(AttachedWaiterPadLine) then
                    exit(true);
            until AttachedWaiterPadLine.Next() = 0;
        exit(false);
    end;

    local procedure HideLineInSale(SalePOS: Record "NPR POS Sale"; WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        WaiterPadLine."Sale Retail ID" := SalePOS.SystemId;
        WaiterPadLine.Modify();
    end;

    local procedure ClearAmounts(var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        if (WaiterPadLine."Amount Excl. VAT" = 0) and (WaiterPadLine."Amount Incl. VAT" = 0) and (WaiterPadLine."Discount Amount" = 0) then
            exit;
        WaiterPadLine."Amount Excl. VAT" := 0;
        WaiterPadLine."Amount Incl. VAT" := 0;
        WaiterPadLine."Discount Amount" := 0;
        WaiterPadLine.Modify();
    end;

    local procedure GetHiddenLineNos(SalePOS: Record "NPR POS Sale"; WaiterPad: Record "NPR NPRE Waiter Pad"; var HiddenLineNos: List of [Integer])
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if IsNullGuid(SalePOS.SystemId) then
            exit;
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        WaiterPadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        WaiterPadLine.SetRange("Sale Line Retail ID", GetNullGuid());
        if WaiterPadLine.FindSet() then
            repeat
                if HideOnPOSSale(WaiterPadLine) then
                    HiddenLineNos.Add(WaiterPadLine."Line No.");
            until WaiterPadLine.Next() = 0;
    end;

    local procedure WaiterPadHoldsLinesOfSale(SalePOS: Record "NPR POS Sale"; WaiterPad: Record "NPR NPRE Waiter Pad"): Boolean
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if WaiterPad.Closed or IsNullGuid(SalePOS.SystemId) then
            exit(false);
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPad."No.");
        WaiterPadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        exit(not WaiterPadLine.IsEmpty());
    end;

    local procedure WaiterPadExistsForSeating(SeatingCode: Code[20]; OpenOnly: Boolean; ExcludeWaiterPadNo: Code[20]): Boolean
    var
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        Seating: Record "NPR NPRE Seating";
    begin
        Seating.Get(SeatingCode);

        SeatingWaiterPadLink.Reset();
        SeatingWaiterPadLink.SetRange("Seating Code", Seating.Code);
        if OpenOnly then begin
            SeatingWaiterPadLink.SetCurrentKey(Closed);
            SeatingWaiterPadLink.SetRange(Closed, false);
        end;
        if ExcludeWaiterPadNo <> '' then
            SeatingWaiterPadLink.SetFilter("Waiter Pad No.", '<>%1', ExcludeWaiterPadNo);

        exit(not SeatingWaiterPadLink.IsEmpty());
    end;

    local procedure GetWaiterPadForSeating(SeatingCode: Code[20]; OpenOnly: Boolean; ExcludeWaiterPadNo: Code[20]; var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        SeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        Seating: Record "NPR NPRE Seating";
    begin
        Seating.Get(SeatingCode);

        SeatingWaiterPadLink.Reset();
        SeatingWaiterPadLink.SetRange("Seating Code", Seating.Code);
        if OpenOnly then begin
            SeatingWaiterPadLink.SetCurrentKey(Closed);
            SeatingWaiterPadLink.SetRange(Closed, false);
        end;
        if ExcludeWaiterPadNo <> '' then
            SeatingWaiterPadLink.SetFilter("Waiter Pad No.", '<>%1', ExcludeWaiterPadNo);

        if SeatingWaiterPadLink.IsEmpty then
            WaiterPadMgt.AddNewWaiterPadForSeating(Seating.Code, WaiterPad, SeatingWaiterPadLink);

        if SeatingWaiterPadLink.Count() > 1 then begin
            SeatingWaiterPadLink.FindSet();
            WaiterPad.Reset();
            repeat
                WaiterPad.Get(SeatingWaiterPadLink."Waiter Pad No.");
                WaiterPad.Mark(true);
            until SeatingWaiterPadLink.Next() = 0;
            WaiterPad.MarkedOnly(true);
        end else begin
            SeatingWaiterPadLink.FindFirst();
            WaiterPad.Reset();
            WaiterPad.SetRange("No.", SeatingWaiterPadLink."Waiter Pad No.");
            WaiterPad.FindFirst();
        end;
    end;

    local procedure UILookUpWaiterPad(var WaiterPad: Record "NPR NPRE Waiter Pad") LookUpOK: Boolean
    var
        WaiterPadList: Page "NPR NPRE Waiter Pad List";
    begin
        WaiterPadList.SetTableView(WaiterPad);
        WaiterPadList.LookupMode := true;
        if WaiterPadList.RunModal() = ACTION::LookupOK then begin
            WaiterPadList.GetRecord(WaiterPad);
            WaiterPad.SetRange("No.", WaiterPad."No.");
            WaiterPad.FindFirst();
            LookUpOK := true;
        end else begin
            LookUpOK := false;
        end;

        exit(LookUpOK);
    end;

    procedure UIShowWaiterPad(WaiterPad: Record "NPR NPRE Waiter Pad")
    begin
        WaiterPadUI.SetRecord(WaiterPad);
        WaiterPadUI.RunModal();
    end;

    procedure MoveWaiterPadToNewSeatingUI(var WaiterPad: Record "NPR NPRE Waiter Pad")
    var
        CurrentSeating: Record "NPR NPRE Seating";
        NewSeating: Record "NPR NPRE Seating";
        SeatingManagement: Codeunit "NPR NPRE Seating Mgt.";
        WaiterPadManagement: Codeunit "NPR NPRE Waiter Pad Mgt.";
    begin
        NewSeating.Get(SeatingManagement.UILookUpSeating('', ''));

        WaiterPad.CalcFields("Current Seating FF");
        WaiterPad.GetCurrentSeating(CurrentSeating);

        if not Confirm(StrSubstNo(CFRM_Move_seating, WaiterPad."No.", WaiterPad.Description, CurrentSeating.Description, NewSeating.Description), true) then
            exit;
        WaiterPadManagement.ChangeSeating(WaiterPad, WaiterPad."Current Seating FF", NewSeating.Code);
    end;

    procedure MergeWaiterPadUI(var WaiterPad: Record "NPR NPRE Waiter Pad"): Boolean
    var
        MergeToWaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadManagement: Codeunit "NPR NPRE Waiter Pad Mgt.";
    begin
        if SelectWaiterPadToMergeTo(WaiterPad, MergeToWaiterPad) then
            if WaiterPadManagement.MergeWaiterPad(WaiterPad, MergeToWaiterPad) then begin
                WaiterPad.Get(MergeToWaiterPad."No.");
                Message(TXTMerged, MergeToWaiterPad."No.", MergeToWaiterPad.Description);
                exit(true);
            end;
        exit(false);

    end;

    procedure SelectWaiterPadToMergeTo(WaiterPad: Record "NPR NPRE Waiter Pad"; var MergeToWaiterPad: Record "NPR NPRE Waiter Pad"): Boolean
    var
        Seating: Record "NPR NPRE Seating";
        SeatingManagement: Codeunit "NPR NPRE Seating Mgt.";
        ChosenSeatingCode: Code[20];
    begin
        ChosenSeatingCode := SeatingManagement.UILookUpSeating('', '');
        if ChosenSeatingCode = '' then
            exit(false);
        Seating.Get(ChosenSeatingCode);

        if not WaiterPadExistsForSeating(Seating.Code, true, WaiterPad."No.") then
            Error(ERRNoPadForSeating, Seating.Description);

        GetWaiterPadForSeating(Seating.Code, true, WaiterPad."No.", MergeToWaiterPad);

        if MergeToWaiterPad.Count() = 0 then
            exit(false);
        if MergeToWaiterPad.Count() > 1 then begin
            if not UILookUpWaiterPad(MergeToWaiterPad) then
                exit(false);
        end;
        if WaiterPad."No." = MergeToWaiterPad."No." then
            Error(ERRMergeToSelf);

        if not Confirm(CFRM_Merge, true, WaiterPad."No.", WaiterPad.Description, MergeToWaiterPad."No.", MergeToWaiterPad.Description) then
            exit(false);

        exit(true);
    end;

    procedure FindSeating(JSON: Codeunit "NPR POS JSON Helper"; var NPRESeating: Record "NPR NPRE Seating")
    var
        RestaurantCode: Code[20];
        SeatingCode: Code[20];
        OutText: text;
        LocationFilter: Text;
        SeatingFilter: Text;
    begin
        if JSON.GetString('restaurantCode', OutText) then
            RestaurantCode := CopyStr(OutText, 1, MaxStrLen(RestaurantCode));
        SeatingCode := GetSeatingCode(JSON, RestaurantCode);
        NPRESeating.Get(SeatingCode);

        if JSON.GetStringParameter('SeatingFilter', SeatingFilter) then;
        LocationFilter := ResolveLocationFilter(JSON, RestaurantCode);
        if (SeatingFilter <> '') or (LocationFilter <> '') then begin
            NPRESeating.SetRecFilter();
            NPRESeating.FilterGroup(2);
            NPRESeating.SetFilter(Code, SeatingFilter);
            NPRESeating.SetFilter("Seating Location", LocationFilter);
            NPRESeating.FindFirst();
        end;
    end;

    internal procedure FindSeatingByNo(JSON: Codeunit "NPR POS JSON Helper"; var NPRESeating: Record "NPR NPRE Seating")
    var
        SeatingManagement: Codeunit "NPR NPRE Seating Mgt.";
        RestaurantCode: Code[20];
        SeatingNo: Text[20];
        LocationFilter: Text;
        OutText: Text;
        NoSeatingFoundErr: Label 'No %1 found with %2 ''%3''.', Comment = '%1 = Seating table caption, %2 = Seating No. field caption, %3 = entered value';
    begin
        if JSON.GetString('restaurantCode', OutText) then
            RestaurantCode := CopyStr(OutText, 1, MaxStrLen(RestaurantCode));
        if JSON.GetString('seatingCode', OutText) then
            SeatingNo := CopyStr(OutText, 1, MaxStrLen(SeatingNo));
        LocationFilter := ResolveLocationFilter(JSON, RestaurantCode);

        NPRESeating.Reset();
        if LocationFilter <> '' then
            NPRESeating.SetFilter("Seating Location", LocationFilter);
        NPRESeating.SetFilter("Seating No.", SeatingNo);

        case NPRESeating.Count() of
            0:
                Error(NoSeatingFoundErr, NPRESeating.TableCaption(), NPRESeating.FieldCaption("Seating No."), SeatingNo);
            1:
                begin
                    NPRESeating.FindFirst();
                    exit;
                end;
        end;

        SeatingManagement.SetAddSeatingFilters(NPRESeating);
        NPRESeating.Get(SeatingManagement.UILookUpSeating('', LocationFilter));
    end;

    local procedure ResolveLocationFilter(JSON: Codeunit "NPR POS JSON Helper"; RestaurantCode: Code[20]) LocationFilter: Text
    var
        SeatingManagement: Codeunit "NPR NPRE Seating Mgt.";
    begin
        if JSON.GetStringParameter('LocationFilter', LocationFilter) then;
        if LocationFilter = '' then
            LocationFilter := SeatingManagement.RestaurantSeatingLocationFilter(RestaurantCode);
    end;

    local procedure GetSeatingCode(JSON: Codeunit "NPR POS JSON Helper"; RestaurantCode: Code[20]) SeatingCode: Code[20]
    var
        NPRESeating: Record "NPR NPRE Seating";
        SeatingManagement: Codeunit "NPR NPRE Seating Mgt.";
        ShowOnlyActiveWaiPad: Boolean;
        OutText: text;
        SeatingFilter: Text;
    begin
        if JSON.GetString('seatingCode', OutText) then
            SeatingCode := CopyStr(OutText, 1, MaxStrLen(SeatingCode));
        if SeatingCode <> '' then
            exit(SeatingCode);

        if JSON.GetIntegerParameter('InputType') <> 2 then
            exit('');

        if JSON.GetBoolean('ShowOnlyActiveWaiPad', ShowOnlyActiveWaiPad) and ShowOnlyActiveWaiPad then begin
            NPRESeating.SetAutoCalcFields("Current Waiter Pad FF");
            NPRESeating.SetFilter("Current Waiter Pad FF", '<>%1', '');
            SeatingManagement.SetAddSeatingFilters(NPRESeating);
        end;
        SeatingFilter := JSON.GetStringParameter('SeatingFilter');
        SeatingCode := SeatingManagement.UILookUpSeating(SeatingFilter, ResolveLocationFilter(JSON, RestaurantCode));
        exit(SeatingCode);
    end;

    procedure SelectWaiterPad(NPRESeating: Record "NPR NPRE Seating"; var NPREWaiterPad: Record "NPR NPRE Waiter Pad"): Boolean
    var
        NPRESeatingWaiterPadLink: Record "NPR NPRE Seat.: WaiterPadLink";
        TempNPREWaiterPad: Record "NPR NPRE Waiter Pad" temporary;
    begin
        NPRESeatingWaiterPadLink.SetCurrentKey(Closed);
        NPRESeatingWaiterPadLink.SetRange("Seating Code", NPRESeating.Code);
        NPRESeatingWaiterPadLink.SetRange(Closed, false);
        if NPRESeatingWaiterPadLink.IsEmpty then
            Error(ERRNoPadForSeating, NPRESeating.Code);

        NPRESeatingWaiterPadLink.FindSet();
        repeat
            if NPREWaiterPad.Get(NPRESeatingWaiterPadLink."Waiter Pad No.") and not NPREWaiterPad.Closed then begin
                TempNPREWaiterPad.Init();
                TempNPREWaiterPad := NPREWaiterPad;
                TempNPREWaiterPad.Insert();
            end;
        until NPRESeatingWaiterPadLink.Next() = 0;

        TempNPREWaiterPad.FindLast();
        NPREWaiterPad."No." := TempNPREWaiterPad."No.";

        TempNPREWaiterPad.FindFirst();
        if NPREWaiterPad."No." <> TempNPREWaiterPad."No." then begin
            if PAGE.RunModal(0, TempNPREWaiterPad) <> ACTION::LookupOK then begin
                Clear(NPREWaiterPad);
                exit(false);
            end;
        end;

        NPREWaiterPad.Get(TempNPREWaiterPad."No.");
        exit(true);
    end;

    local procedure CopyPOSInfo(SaleLinePOS: Record "NPR POS Sale Line"; WaiterPadNo: Code[20]; WaiterPadLineNo: Integer; ToWaiterPad: Boolean)
    var
        POSInfoWaiterPadLink: Record "NPR POS Info NPRE Waiter Pad";
        POSInfoTransaction: Record "NPR POS Info Transaction";
    begin
        POSInfoTransaction.SetCurrentKey("Register No.", "Sales Ticket No.", "Sales Line No.");
        POSInfoTransaction.SetRange("Register No.", SaleLinePOS."Register No.");
        POSInfoTransaction.SetRange("Sales Ticket No.", SaleLinePOS."Sales Ticket No.");
        POSInfoTransaction.SetRange("Sales Line No.", SaleLinePOS."Line No.");
        if ToWaiterPad then begin
            if POSInfoTransaction.FindSet() then
                repeat
                    POSInfoWaiterPadLink.Init();
                    POSInfoWaiterPadLink."Waiter Pad No." := WaiterPadNo;
                    POSInfoWaiterPadLink."Waiter Pad Line No." := WaiterPadLineNo;
                    POSInfoWaiterPadLink."POS Info Code" := POSInfoTransaction."POS Info Code";
                    if not POSInfoWaiterPadLink.Find() then
                        POSInfoWaiterPadLink.Insert();
                    POSInfoWaiterPadLink."POS Info" := POSInfoTransaction."POS Info";
                    POSInfoWaiterPadLink.Modify();
                until POSInfoTransaction.Next() = 0;

        end else begin
            if not POSInfoTransaction.IsEmpty then
                POSInfoTransaction.DeleteAll();

            POSInfoWaiterPadLink.SetRange("Waiter Pad No.", WaiterPadNo);
            POSInfoWaiterPadLink.SetRange("Waiter Pad Line No.", WaiterPadLineNo);
            if POSInfoWaiterPadLink.FindSet() then
                repeat
                    POSInfoTransaction.SetRange("POS Info Code", POSInfoWaiterPadLink."POS Info Code");
                    if POSInfoTransaction.FindFirst() then begin
                        POSInfoTransaction."POS Info" := POSInfoWaiterPadLink."POS Info";
                        POSInfoTransaction.Modify();
                    end else begin
                        POSInfoTransaction.Init();
                        POSInfoTransaction."Register No." := SaleLinePOS."Register No.";
                        POSInfoTransaction."Sales Ticket No." := SaleLinePOS."Sales Ticket No.";
                        POSInfoTransaction."Sales Line No." := SaleLinePOS."Line No.";
                        POSInfoTransaction."Sale Date" := SaleLinePOS.Date;
                        POSInfoTransaction."Line Type" := SaleLinePOS."Line Type";
                        POSInfoTransaction."Entry No." := 0;
                        POSInfoTransaction.Validate("POS Info Code", POSInfoWaiterPadLink."POS Info Code");
                        POSInfoTransaction."POS Info" := POSInfoWaiterPadLink."POS Info";
                        POSInfoTransaction.Insert(true);
                    end;
                until POSInfoWaiterPadLink.Next() = 0;
        end;
    end;

    local procedure CopySaleHdrPOSInfo(RegisterNo: Code[10]; SalesTicketNo: Code[20]; WaiterPadNo: Code[20]; ToWaiterPad: Boolean)
    var
        SaleLinePOS: Record "NPR POS Sale Line";
    begin
        SaleLinePOS."Register No." := RegisterNo;
        SaleLinePOS."Sales Ticket No." := SalesTicketNo;
        SaleLinePOS."Line No." := 0;
        CopyPOSInfo(SaleLinePOS, WaiterPadNo, 0, ToWaiterPad);
    end;

    local procedure RemoveSaleHdrPOSInfo(RegisterNo: Code[10]; SalesTicketNo: Code[20])
    var
        POSInfoTransaction: Record "NPR POS Info Transaction";
    begin
        POSInfoTransaction.SetRange("Register No.", RegisterNo);
        POSInfoTransaction.SetRange("Sales Ticket No.", SalesTicketNo);
        POSInfoTransaction.SetRange("Sales Line No.", 0);
        if not POSInfoTransaction.IsEmpty() then
            POSInfoTransaction.DeleteAll();
    end;

    procedure CopyPOSInfoWPad2WPad(FromWaiterPad: Record "NPR NPRE Waiter Pad"; FromWaiterPadLineNo: Integer; ToWaiterPad: Record "NPR NPRE Waiter Pad"; ToWaiterPadLineNo: Integer)
    var
        POSInfoWaiterPadLink: Record "NPR POS Info NPRE Waiter Pad";
        POSInfoWaiterPadLink2: Record "NPR POS Info NPRE Waiter Pad";
    begin
        POSInfoWaiterPadLink.SetRange("Waiter Pad No.", FromWaiterPad."No.");
        POSInfoWaiterPadLink.SetRange("Waiter Pad Line No.", FromWaiterPadLineNo);
        if POSInfoWaiterPadLink.FindSet() then
            repeat
                POSInfoWaiterPadLink2 := POSInfoWaiterPadLink;
                if not POSInfoWaiterPadLink2.Find() then
                    POSInfoWaiterPadLink2.Insert();
                POSInfoWaiterPadLink2."POS Info" := POSInfoWaiterPadLink."POS Info";
                POSInfoWaiterPadLink2.Modify();
            until POSInfoWaiterPadLink.Next() = 0;
    end;

    procedure ClearSaleHdrNPREPresetFields(var SalePOS: Record "NPR POS Sale"; ModifyRec: Boolean)
    begin
        SalePOS."NPRE Number of Guests" := 0;
        SalePOS."NPRE Pre-Set Seating Code" := '';
        SalePOS."NPRE Pre-Set Waiter Pad No." := '';

        if SalePOS."Customer No." <> '' then
            SalePOS.Validate("Customer No.", '');
        if ModifyRec then
            SalePOS.Modify();

        ClearWPLineSaleHdrLinks(SalePOS, true);
    end;

    procedure GetNullGuid(): Guid
    var
        NullGuid: Guid;
    begin
        Clear(NullGuid);
        exit(NullGuid);
    end;

    local procedure ClearWPLineSaleHdrLinks(SalePOS: Record "NPR POS Sale"; IgnoreParkedSale: Boolean)
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if IsNullGuid(SalePOS.SystemId) then
            exit;
        WaiterPadLine.SetCurrentKey("Sale Retail ID");
        WaiterPadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
        if WaiterPadLine.IsEmpty() then
            exit;
        if not IgnoreParkedSale then
            if IsParkedSale(SalePOS.SystemId) then
                exit;
        WaiterPadLine.ModifyAll("Sale Retail ID", GetNullGuid());
    end;

    local procedure ClearWPLineSaleLineLinks(SaleLinePOS: Record "NPR POS Sale Line"; IgnoreParkedSale: Boolean)
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if IsNullGuid(SaleLinePOS.SystemId) then
            exit;
        WaiterPadLine.SetCurrentKey("Sale Line Retail ID");
        WaiterPadLine.SetRange("Sale Line Retail ID", SaleLinePOS.SystemId);
        if WaiterPadLine.IsEmpty() then
            exit;
        if not IgnoreParkedSale then
            if IsParkedSaleLine(SaleLinePOS.SystemId) then
                exit;
        // Only clear the line-level link. The header-level "Sale Retail ID" must stay, otherwise
        // MoveSaleFromPOSToWaiterPad can no longer detect this line as deleted and clean it up
        // (zero out / cancel the kitchen request). The header link is cleared on sale-header /
        // parked-entry delete instead - see ClearWPLineSaleHdrLinks / ClearWPadLinksOnParkedSaleEntryDelete.
        WaiterPadLine.ModifyAll("Sale Line Retail ID", GetNullGuid());
    end;

    internal procedure AddPosEntrySalesLineWaiterPadLineLink(POSEntrySalesLine: Record "NPR POS Entry Sales Line"; WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    var
        POSEntryWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
    begin
        POSEntryWaiterPadLink.Init();
        POSEntryWaiterPadLink."POS Entry No." := POSEntrySalesLine."POS Entry No.";
        POSEntryWaiterPadLink."POS Entry Sales Line No." := POSEntrySalesLine."Line No.";
        POSEntryWaiterPadLink."Waiter Pad No." := WaiterPadLine."Waiter Pad No.";
        POSEntryWaiterPadLink."Waiter Pad Line No." := WaiterPadLine."Line No.";
        if POSEntryWaiterPadLink.Insert() then;
    end;

    local procedure CopyItemAddOnLinkInfoToWPLine(var WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn"; AttachToLineNo: Integer)
    begin
        WaiterPadLine."Attached to Line No." := AttachToLineNo;
        WaiterPadLine."AddOn No." := SaleLinePOSAddOn."AddOn No.";
        WaiterPadLine."AddOn Line No." := SaleLinePOSAddOn."AddOn Line No.";
        WaiterPadLine."Fixed Quantity" := SaleLinePOSAddOn."Fixed Quantity";
        WaiterPadLine."Per Unit" := SaleLinePOSAddOn."Per Unit";
        WaiterPadLine.Mandatory := SaleLinePOSAddOn.Mandatory;
        WaiterPadLine."Copy Serial No." := SaleLinePOSAddOn."Copy Serial No.";
        WaiterPadLine."Selected Option Line No." := SaleLinePOSAddOn."Selected Option Line No.";
    end;

    local procedure FindItemAddOnPOSLink(SaleLinePOS: Record "NPR POS Sale Line"; var SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn"): Boolean
    var
        ItemAddOnMgt: Codeunit "NPR NpIa Item AddOn Mgt.";
    begin
        ItemAddOnMgt.FilterSaleLinePOS2ItemAddOnPOSLine(SaleLinePOS, SaleLinePOSAddOn);
        SaleLinePOSAddOn.SetFilter("Applies-to Line No.", '<>%1', 0);
        exit(SaleLinePOSAddOn.FindFirst());
    end;

    local procedure AttachToWaiterPadLineNo(SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn"; var LineRelation: Record "Line Number Buffer"): Integer
    var
        NoLineRelationErr: Label 'No waiter pad line relation registered for POS sale line no. %1, which item add-on line no. %2 applies to. The main line of an add-on line always precedes it, so its relation must already exist at this point. This is a programming bug.', Locked = true, Comment = 'Raised if the POS sale lines are ever processed in an order where an item add-on line is moved to the waiter pad before its main line.';
    begin
        if not LineRelation.Get(SaleLinePOSAddOn."Applies-to Line No.") then
            Error(NoLineRelationErr, SaleLinePOSAddOn."Applies-to Line No.", SaleLinePOSAddOn."Sale Line No.");
        exit(LineRelation."New Line Number");
    end;

    local procedure NewWaiterPadLineNo(WaiterPadNo: Code[20]; AttachToLineNo: Integer; var TempBufferedWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary): Integer
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        Sentry: Codeunit "NPR Sentry";
        VisitedLineNos: List of [Integer];
        NewLineNo: Integer;
        PrecedingLineNo: Integer;
        GapExhaustedTxt: Label 'Waiter pad %1: no free line number left between %2 and %3, so an item add-on line of main line %4 had to be appended at the end of the waiter pad. It will be shown below the wrong main line, and the misplacement is permanent.', Locked = true, Comment = 'Logged to Sentry, not shown to the user. Reached only after the 10000 gap between two waiter pad lines has been subdivided about thirteen times.';
    begin
        if AttachToLineNo = 0 then
            exit(0);

        if TempBufferedWaiterPadLine.IsEmpty() then
            BufferWaiterPadLines(WaiterPadNo, TempBufferedWaiterPadLine);
        PrecedingLineNo := LastLineNoOfGroup(TempBufferedWaiterPadLine, AttachToLineNo, VisitedLineNos);

        WaiterPadLine.Reset();
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        WaiterPadLine.SetFilter("Line No.", '>%1', PrecedingLineNo);
        if not WaiterPadLine.FindFirst() then
            exit(0);

        NewLineNo := PrecedingLineNo + (WaiterPadLine."Line No." - PrecedingLineNo) div 2;
        if NewLineNo <= PrecedingLineNo then begin
            Sentry.AddError(StrSubstNo(GapExhaustedTxt, WaiterPadNo, PrecedingLineNo, WaiterPadLine."Line No.", AttachToLineNo));
            exit(0);
        end;
        exit(NewLineNo);
    end;

    local procedure LastLineNoOfGroup(var TempBufferedWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary; LineNo: Integer; var VisitedLineNos: List of [Integer]) LastLineNo: Integer
    var
        TempChildWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary;
        ChildLastLineNo: Integer;
    begin
        LastLineNo := LineNo;
        //Each line is walked once, so a cycle in corrupt link data cannot recurse without end
        if VisitedLineNos.Contains(LineNo) then
            exit;
        VisitedLineNos.Add(LineNo);
        TempChildWaiterPadLine.Copy(TempBufferedWaiterPadLine, true);
        TempChildWaiterPadLine.SetCurrentKey("Waiter Pad No.", "Attached to Line No.");
        TempChildWaiterPadLine.SetRange("Attached to Line No.", LineNo);
        if TempChildWaiterPadLine.FindSet() then
            repeat
                ChildLastLineNo := LastLineNoOfGroup(TempBufferedWaiterPadLine, TempChildWaiterPadLine."Line No.", VisitedLineNos);
                if ChildLastLineNo > LastLineNo then
                    LastLineNo := ChildLastLineNo;
            until TempChildWaiterPadLine.Next() = 0;
    end;

    local procedure BufferWaiterPadLines(WaiterPadNo: Code[20]; var TempBufferedWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary)
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        WaiterPadLine.SetRange("Waiter Pad No.", WaiterPadNo);
        if WaiterPadLine.FindSet() then
            repeat
                TempBufferedWaiterPadLine := WaiterPadLine;
                TempBufferedWaiterPadLine.Insert();
            until WaiterPadLine.Next() = 0;
    end;

    local procedure UpdateBufferedWaiterPadLine(var TempBufferedWaiterPadLine: Record "NPR NPRE Waiter Pad Line" temporary; WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
        //The buffer is filled from the pad the first time a new attached line needs a position; until then there is nothing to keep current
        if TempBufferedWaiterPadLine.IsEmpty() then
            exit;
        TempBufferedWaiterPadLine := WaiterPadLine;
        if not TempBufferedWaiterPadLine.Insert() then
            TempBufferedWaiterPadLine.Modify();
    end;

    local procedure CopyItemAddOnLinkInfoFromWPLine(WaiterPadLine: Record "NPR NPRE Waiter Pad Line"; SaleLinePOS: Record "NPR POS Sale Line"; var LineRelation: Record "Line Number Buffer")
    var
        SaleLinePOSAddOn: Record "NPR NpIa SaleLinePOS AddOn";
    begin
        if WaiterPadLine."Attached to Line No." = 0 then
            exit;
        if WaiterPadLine."AddOn No." = '' then begin
            if WaiterPadLine."Line Type" <> WaiterPadLine."Line Type"::Comment then
                exit;
            if not LineRelation.Get(WaiterPadLine."Attached to Line No.") then
                exit;
        end else
            LineRelation.Get(WaiterPadLine."Attached to Line No.");

        SaleLinePOSAddOn.Init();
        SaleLinePOSAddOn."Register No." := SaleLinePOS."Register No.";
        SaleLinePOSAddOn."Sales Ticket No." := SaleLinePOS."Sales Ticket No.";
        SaleLinePOSAddOn."Sale Date" := SaleLinePOS.Date;
        SaleLinePOSAddOn."Sale Line No." := SaleLinePOS."Line No.";
        SaleLinePOSAddOn."Line No." := 10000;
        SaleLinePOSAddOn."Applies-to Line No." := LineRelation."New Line Number";
        SaleLinePOSAddOn."AddOn No." := WaiterPadLine."AddOn No.";
        SaleLinePOSAddOn."AddOn Line No." := WaiterPadLine."AddOn Line No.";
        SaleLinePOSAddOn."Fixed Quantity" := WaiterPadLine."Fixed Quantity";
        SaleLinePOSAddOn."Per Unit" := WaiterPadLine."Per Unit";
        SaleLinePOSAddOn.Mandatory := WaiterPadLine.Mandatory;
        SaleLinePOSAddOn."Copy Serial No." := WaiterPadLine."Copy Serial No.";
        SaleLinePOSAddOn."Selected Option Line No." := WaiterPadLine."Selected Option Line No.";
        SaleLinePOSAddOn.Insert(true);

        //The row the front end was sent when the line was inserted was built before this link existed, so it still says the
        //line is not an add-on and it is drawn without the shifted alignment. Re-serialize just this row, now that it is.
        SaleLinePOS.Modify();
    end;

    local procedure AddLineRelation(var LineRelation: Record "Line Number Buffer"; FromLineNumber: Integer; ToLineNumber: Integer)
    begin
        LineRelation."Old Line Number" := FromLineNumber;
        LineRelation."New Line Number" := ToLineNumber;
        LineRelation.Insert();
    end;

    procedure RunWaiterPadAction(WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Open Waiter Pad"; SendAllLines: Boolean; ServingStepToRequest: Code[10]; SuppressError: Boolean; WaiterPad: Record "NPR NPRE Waiter Pad"; var ResultMessageText: Text)
    var
        WaiterPad2: Record "NPR NPRE Waiter Pad";
    begin
        Clear(WaiterPad2);
        RunWaiterPadAction(WPadAction, SendAllLines, ServingStepToRequest, SuppressError, WaiterPad, WaiterPad2, ResultMessageText);
    end;

    procedure RunWaiterPadAction(WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Open Waiter Pad"; SendAllLines: Boolean; ServingStepToRequest: Code[10]; SuppressError: Boolean; WaiterPad: Record "NPR NPRE Waiter Pad"; var MergeToWaiterPad: Record "NPR NPRE Waiter Pad"; var ResultMessageText: Text)
    var
        RestaurantPrint: Codeunit "NPR NPRE Restaurant Print";
    begin
        case WPadAction of
            WPadAction::"Print Pre-Receipt":
                begin
                    RestaurantPrint.PrintWaiterPadPreReceiptPressed(WaiterPad);
                end;

            WPadAction::"Send Kitchen Order":
                begin
                    RestaurantPrint.PrintWaiterPadPreOrderToKitchenPressed(WaiterPad, SendAllLines);
                end;

            WPadAction::"Request Next Serving":
                begin
                    ResultMessageText := RestaurantPrint.RequestRunServingStepToKitchen(WaiterPad, true, '', SuppressError);
                end;

            WPadAction::"Request Specific Serving":
                begin
                    if ServingStepToRequest = '' then
                        if not LookupServingStep(ServingStepToRequest) then
                            Error('');
                    ResultMessageText := RestaurantPrint.RequestRunServingStepToKitchen(WaiterPad, false, ServingStepToRequest, SuppressError);
                end;

            WPadAction::"Merge Waiter Pad":
                begin
                    if MergeToWaiterPad."No." = '' then
                        if not SelectWaiterPadToMergeTo(WaiterPad, MergeToWaiterPad) then
                            Error('');
                    WaiterPadMgt.MergeWaiterPad(WaiterPad, MergeToWaiterPad);
                end;

            WPadAction::"Open Waiter Pad":
                begin
                    Page.Run(Page::"NPR NPRE Waiter Pad", WaiterPad);
                end;
        end;
    end;

    procedure LookupServingStep(var SelectedServingStep: Code[10]): Boolean
    var
        FlowStatus: Record "NPR NPRE Flow Status";
    begin
        FlowStatus.FilterGroup(2);
        FlowStatus.SetRange("Status Object", FlowStatus."Status Object"::WaiterPadLineMealFlow);
        FlowStatus.FilterGroup(0);
        if SelectedServingStep <> '' then begin
            FlowStatus."Status Object" := FlowStatus."Status Object"::WaiterPadLineMealFlow;
            FlowStatus.Code := SelectedServingStep;
            if FlowStatus.Find('=><') then;
        end;
        if Page.RunModal(0, FlowStatus) = Action::LookupOK then begin
            SelectedServingStep := FlowStatus.Code;
            exit(true);
        end;
        exit(false);
    end;

    /// <summary>
    /// Builds the new waiter pad popup. The guest default is resolved for SeatingCode, the seating the pad is created for.
    /// NumberOfGuestsRequired implies asking for the number of guests.
    /// </summary>
    procedure GenerateNewWaiterPadConfig(SeatingCode: Code[20]; RequestNumberOfGuests: Boolean; NumberOfGuestsRequired: Boolean; RequestCustomerName: Boolean; RequestCustomerPhone: Boolean; RequestCustomerEmail: Boolean; HideCancel: Boolean; var WaiterpadInfoConfig: JsonObject): Boolean
    var
        WaiterpadInfoConfigOption: JsonObject;
        WaiterpadInfoConfigOptions: JsonArray;
        DefaultNumberOfGuests: Integer;
        MinNumberOfGuests: Integer;
        EmailLbl: Label 'Email address';
        NameLbl: Label 'Name';
        NewWaiterpadLbl: Label 'New Waiterpad';
        NumberOfGuestsLbl: Label 'Number of guests';
        PhoneNoLbl: Label 'Phone No.';
        WelcomeLbl: Label 'Please specify parameters for the new waiter pad';
    begin
        Clear(WaiterpadInfoConfig);
        if not NewWaiterPadInfoRequested(RequestNumberOfGuests, NumberOfGuestsRequired, RequestCustomerName, RequestCustomerPhone, RequestCustomerEmail) then
            exit(false);
        if NumberOfGuestsRequired then
            RequestNumberOfGuests := true;

        if RequestNumberOfGuests then begin
            if SeatingCode <> '' then
                DefaultNumberOfGuests := GetDefaultNumberOfGuests(SeatingCode);
            // Minimum 1 only for a prefilled count: the POS starts a 0 value at minValue, which would hide a Zero default.
            if NumberOfGuestsRequired and (DefaultNumberOfGuests > 0) then
                MinNumberOfGuests := 1;
            Clear(WaiterpadInfoConfigOption);
            WaiterpadInfoConfigOption.Add('type', 'plusminus');
            WaiterpadInfoConfigOption.Add('id', 'guests');
            WaiterpadInfoConfigOption.Add('caption', NumberOfGuestsLbl);
            WaiterpadInfoConfigOption.Add('minValue', MinNumberOfGuests);
            WaiterpadInfoConfigOption.Add('maxValue', 1000);
            WaiterpadInfoConfigOption.Add('value', DefaultNumberOfGuests);
            WaiterpadInfoConfigOptions.Add(WaiterpadInfoConfigOption);
        end;
        if RequestCustomerName then begin
            Clear(WaiterpadInfoConfigOption);
            WaiterpadInfoConfigOption.Add('type', 'text');
            WaiterpadInfoConfigOption.Add('id', 'tablename');
            WaiterpadInfoConfigOption.Add('caption', NameLbl);
            WaiterpadInfoConfigOptions.Add(WaiterpadInfoConfigOption);
        end;
        if RequestCustomerPhone then begin
            Clear(WaiterpadInfoConfigOption);
            WaiterpadInfoConfigOption.Add('type', 'phoneNumber');
            WaiterpadInfoConfigOption.Add('id', 'phoneNo');
            WaiterpadInfoConfigOption.Add('caption', PhoneNoLbl);
            WaiterpadInfoConfigOptions.Add(WaiterpadInfoConfigOption);
        end;
        if RequestCustomerEmail then begin
            Clear(WaiterpadInfoConfigOption);
            WaiterpadInfoConfigOption.Add('type', 'text');
            WaiterpadInfoConfigOption.Add('id', 'email');
            WaiterpadInfoConfigOption.Add('caption', EmailLbl);
            WaiterpadInfoConfigOptions.Add(WaiterpadInfoConfigOption);
        end;
        WaiterpadInfoConfig.Add('caption', WelcomeLbl);
        WaiterpadInfoConfig.Add('title', NewWaiterpadLbl);
        WaiterpadInfoConfig.Add('hideCancel', HideCancel);
        WaiterpadInfoConfig.Add('settings', WaiterpadInfoConfigOptions);
        exit(true);
    end;

    /// <summary>
    /// Whether the new waiter pad popup has anything to ask; GenerateNewWaiterPadConfig builds no popup otherwise.
    /// </summary>
    procedure NewWaiterPadInfoRequested(RequestNumberOfGuests: Boolean; NumberOfGuestsRequired: Boolean; RequestCustomerName: Boolean; RequestCustomerPhone: Boolean; RequestCustomerEmail: Boolean): Boolean
    begin
        exit(RequestNumberOfGuests or NumberOfGuestsRequired or RequestCustomerName or RequestCustomerPhone or RequestCustomerEmail);
    end;

    /// <summary>
    /// Turns the guest count entered in the new waiter pad popup into a party size.
    /// With the requirement, a missing or non-positive count raises an error; without it, a missing entry gives one guest.
    /// </summary>
    procedure ParseNumberOfGuests(GuestsInput: Text; NumberOfGuestsRequired: Boolean) NumberOfGuests: Integer
    begin
        if not Evaluate(NumberOfGuests, GuestsInput) then begin
            if not NumberOfGuestsRequired then
                exit(1);
            NumberOfGuests := 0;
        end;
        if NumberOfGuestsRequired and (NumberOfGuests < 1) then
            Error(NumberOfGuestsRequiredMsg());
    end;

    procedure NumberOfGuestsRequiredMsg(): Text
    var
        NumberOfGuestsRequiredLbl: Label 'Enter the number of guests to create a new waiter pad.';
    begin
        exit(NumberOfGuestsRequiredLbl);
    end;

    procedure GetDefaultNumberOfGuests(SeatingCode: Code[20]): Integer
    var
        Seating: Record "NPR NPRE Seating";
        SetupProxy: Codeunit "NPR NPRE Restaur. Setup Proxy";
    begin
        SetupProxy.SetSeating(SeatingCode);
        case SetupProxy.DefaultNumberOfGuests() of
            Enum::"NPR NPRE Default No. of Guests"::Zero:
                exit(0);
            Enum::"NPR NPRE Default No. of Guests"::"Min Party Size":
                begin
                    Seating.Get(SeatingCode);
                    exit(Seating."Min Party Size");
                end;
        end;
        exit(1);
    end;

    procedure AddSaveToWPadAndRequestNextServingWorkflow(Sale: Codeunit "NPR POS Sale"; Setup: Codeunit "NPR POS Setup"; var PreWorkflows: JsonObject; var Context: Codeunit "NPR POS JSON Helper")
    var
        Item: Record Item;
        RestaurantSetup: Record "NPR NPRE Restaurant Setup";
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        SetupProxy: Codeunit "NPR NPRE Restaur. Setup Proxy";
        ActionParameters: JsonObject;
        CustomParameters: JsonObject;
        MainParameters: JsonObject;
        ProducibleItemFound: Boolean;
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSession: Codeunit "NPR POS Session";
        POSPaymentMethod: Record "NPR POS Payment Method";
        WPadAction: Option "Print Pre-Receipt","Send Kitchen Order","Request Next Serving","Request Specific Serving","Merge Waiter Pad","Close w/out Saving";
        WPadLinesToSend: Option "New/Updated",All;
    begin
        if RestaurantSetup.IsEmpty() then
            exit;
        Sale.GetCurrentSale(SalePOS);
        if SalePOS."NPRE Pre-Set Seating Code" <> '' then
            SetupProxy.SetSeating(SalePOS."NPRE Pre-Set Seating Code")
        else
            SetupProxy.SetRestaurant(Setup.RestaurantCode());
        SetupProxy.GetServiceFlowProfile(ServiceFlowProfile);
        If not ServiceFlowProfile."AutoSave to W/Pad on Sale End" then
            exit;

        if SetupProxy.ServingStepDiscoveryMethod() = "NPR NPRE Serv.Step Discovery"::"Item Routing Profiles" then begin
            ProducibleItemFound := false;
            SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
            SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
            SaleLinePOS.SetRange("Line Type", SaleLinePOS."Line Type"::Item);
            SaleLinePOS.SetFilter(Quantity, '>%1', 0);
            SaleLinePOS.SetFilter("No.", '<>%1', '');
            SaleLinePOS.SetLoadFields("No.");
            Item.SetLoadFields("NPR NPRE Item Routing Profile");
            if SaleLinePOS.Find('-') then
                repeat
                    ProducibleItemFound := Item.Get(SaleLinePOS."No.") and (Item."NPR NPRE Item Routing Profile" <> '');
                until ProducibleItemFound or (SaleLinePOS.Next() = 0);
            if not ProducibleItemFound then
                exit;

            POSSession.GetPaymentLine(POSPaymentLine);
            POSPaymentMethod.Get(Context.GetStringParameter('paymentNo'));
            if POSPaymentline.CalculateRemainingPaymentSuggestionInCurrentSale(POSPaymentMethod) <> 0 then
                exit;

        end;

        MainParameters.Add('LinesToSend', WPadLinesToSend::"New/Updated");
        MainParameters.Add('WaiterPadAction', WPadAction::"Request Next Serving");
        MainParameters.Add('MoveSaleToWPadOnFinish', false);
        MainParameters.Add('ReturnToDefaultView', false);
        MainParameters.Add('Silent', true);
        ActionParameters.Add('mainParameters', MainParameters);
        ActionParameters.Add('customParameters', CustomParameters);
        PreWorkflows.Add('RUN_W/PAD_ACTION', ActionParameters);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR End Sale Events", 'OnAddPostWorkflowsToRun', '', false, false)]
    local procedure AddShowKitchenOrderNoWorkflowOnEndSale(Step: Text; Context: Codeunit "NPR POS JSON Helper"; FrontEnd: Codeunit "NPR POS Front End Management"; Sale: Codeunit "NPR POS Sale"; SaleLine: Codeunit "NPR POS Sale Line"; PaymentLine: Codeunit "NPR POS Payment Line"; Setup: Codeunit "NPR POS Setup"; EndSaleSuccess: Boolean; var PostWorkflows: JsonObject)
    var
        POSEntry: Record "NPR POS Entry";
    begin
        if not EndSaleSuccess then
            exit;
        Sale.GetLastSalePOSEntry(POSEntry);
        AddShowKitchenOrderNoWorkflow(Setup.RestaurantCode(), POSEntry."Entry No.", PostWorkflows);
    end;

    internal procedure AddShowKitchenOrderNoWorkflow(RestaurantCode: Code[20]; POSEntryNo: Integer; var PostWorkflows: JsonObject)
    var
        POSEntryWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        KitchenPrintMgt: Codeunit "NPR NPRE Kitchen Print Mgt";
        SetupProxy: Codeunit "NPR NPRE Restaur. Setup Proxy";
        ActionParameters: JsonObject;
        CustomParameters: JsonObject;
        KitchenOrderSystemId: Guid;
        KitchenOrderNo: BigInteger;
        KitchenOrderDisplayNo: Integer;
        KitchenOrderNoLbl: Label 'Kitchen order no.';
    begin
        POSEntryWaiterPadLink.SetRange("POS Entry No.", POSEntryNo);
        if not POSEntryWaiterPadLink.FindFirst() then
            exit;
        WaiterPad.Get(POSEntryWaiterPadLink."Waiter Pad No.");
        WaiterPad.CalcFields("Current Seating FF");
        if WaiterPad."Current Seating FF" <> '' then
            SetupProxy.SetSeating(WaiterPad."Current Seating FF")
        else
            SetupProxy.SetRestaurant(RestaurantCode);
        SetupProxy.GetServiceFlowProfile(ServiceFlowProfile);
        if not ServiceFlowProfile."AutoSave to W/Pad on Sale End" then
            exit;
        KitchenOrderNo := KitchenPrintMgt.GetKitchenOrderId(POSEntryNo, KitchenOrderSystemId, KitchenOrderDisplayNo);
        if KitchenOrderNo = 0 then
            exit;
        CustomParameters.Add('title', KitchenOrderNoLbl);
        if KitchenOrderDisplayNo <> 0 then
            CustomParameters.Add('message', Format(KitchenOrderDisplayNo))
        else
            CustomParameters.Add('message', Format(KitchenOrderNo));
        ActionParameters.Add('customParameters', CustomParameters);
        PostWorkflows.Add(Format(Enum::"NPR POS Workflow"::SHOW_MESSAGE), ActionParameters);
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Sale", 'OnAfterDeleteEvent', '', true, false)]
    local procedure ClearWPadLinksOnSaleHdrDelete(var Rec: Record "NPR POS Sale"; RunTrigger: Boolean)
    begin
        if Rec.IsTemporary() then
            exit;
        ClearWPLineSaleHdrLinks(Rec, false);
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Sale Line", 'OnAfterDeleteEvent', '', true, false)]
    local procedure ClearWPadLinksOnSaleLineDelete(var Rec: Record "NPR POS Sale Line"; RunTrigger: Boolean)
    begin
        if Rec.IsTemporary() then
            exit;
        ClearWPLineSaleLineLinks(Rec, false);
    end;

    internal procedure IsParkedSale(SaleSystemId: Guid): Boolean
    var
        POSSavedSaleEntry: Record "NPR POS Saved Sale Entry";
    begin
        if IsNullGuid(SaleSystemId) then
            exit(false);
        POSSavedSaleEntry.SetRange(SystemId, SaleSystemId);
        exit(not POSSavedSaleEntry.IsEmpty());
    end;

    local procedure IsParkedSaleLine(SaleLineSystemId: Guid): Boolean
    var
        POSSavedSaleLine: Record "NPR POS Saved Sale Line";
    begin
        if IsNullGuid(SaleLineSystemId) then
            exit(false);
        POSSavedSaleLine.SetRange(SystemId, SaleLineSystemId);
        exit(not POSSavedSaleLine.IsEmpty());
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR NPRE Waiter Pad Line", 'OnAfterDeleteEvent', '', true, false)]
    local procedure DeleteWPadPOSInfoLink(var Rec: Record "NPR NPRE Waiter Pad Line"; RunTrigger: Boolean)
    var
        POSInfoWaiterPadLink: Record "NPR POS Info NPRE Waiter Pad";
    begin
        POSInfoWaiterPadLink.SetRange("Waiter Pad No.", Rec."Waiter Pad No.");
        POSInfoWaiterPadLink.SetRange("Waiter Pad Line No.", Rec."Line No.");
        if not POSInfoWaiterPadLink.IsEmpty then
            POSInfoWaiterPadLink.DeleteAll();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Create Entry", 'OnAfterInsertPOSEntry', '', true, false)]
    local procedure UpdateWaiterPadOnAfterPOSEntryCreate(var POSEntry: Record "NPR POS Entry"; var SalePOS: Record "NPR POS Sale")
    var
        POSUnit: Record "NPR POS Unit";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        POSUnit.SetLoadFields("POS Restaurant Profile", "POS Store Code");
        POSUnit.Get(SalePOS."Register No.");
        if not POSUnit.HasRestaurantProfileAssigned() then begin
            WaiterPadLine.SetCurrentKey("Sale Retail ID");
            WaiterPadLine.SetRange("Sale Retail ID", SalePOS.SystemId);
            if WaiterPadLine.IsEmpty() then
                exit;
        end;

        UpdateWaiterPadBilledQty(POSEntry);
        AttemptToCloseWaiterPadOnSaleFinish(SalePOS);
    end;

    local procedure UpdateWaiterPadBilledQty(POSEntry: Record "NPR POS Entry")
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        TempPOSEntrySalesLine: Record "NPR POS Entry Sales Line" temporary;
        FilterString: Text;
    begin
        Sentry.StartSpan(Span, 'bc.restaurant.endsale.update-billed-qty');
        POSEntrySalesLine.SetRange("POS Entry No.", POSEntry."Entry No.");
        if POSEntrySalesLine.FindSet() then
            repeat
                TempPOSEntrySalesLine := POSEntrySalesLine;
                TempPOSEntrySalesLine.Insert(false, true);
                if FilterString <> '' then
                    FilterString += '|';
                FilterString += Format(POSEntrySalesLine.SystemId);
            until POSEntrySalesLine.Next() = 0;

        if FilterString <> '' then begin
            // Only the session that owns this POS sale can post its linked billed quantities.
            WaiterPadLine.ReadIsolation := IsolationLevel::ReadUncommitted;
            WaiterPadLine.SetCurrentKey("Sale Line Retail ID");
            WaiterPadLine.SetFilter("Sale Line Retail ID", FilterString);
            if WaiterPadLine.FindSet() then
                repeat
                    if TempPOSEntrySalesLine.GetBySystemId(WaiterPadLine."Sale Line Retail ID") then begin
                        if TempPOSEntrySalesLine."Quantity (Base)" <> 0 then begin
                            if WaiterPadLine."Qty. per Unit of Measure" = TempPOSEntrySalesLine."Qty. per Unit of Measure" then
                                WaiterPadLine.Validate("Billed Quantity", WaiterPadLine."Billed Quantity" + TempPOSEntrySalesLine.Quantity)
                            else
                                WaiterPadLine.Validate("Billed Qty. (Base)", WaiterPadLine."Billed Qty. (Base)" + TempPOSEntrySalesLine."Quantity (Base)");
                            WaiterPadLine.Modify();
                        end;

                        AddPosEntrySalesLineWaiterPadLineLink(TempPOSEntrySalesLine, WaiterPadLine);
                        if WaiterPad.Get(WaiterPadLine."Waiter Pad No.") then
                            WaiterPadMgt.TryCloseWaiterPad(WaiterPad, false, "NPR NPRE W/Pad Closing Reason"::"Finished Sale");

                        TempPOSEntrySalesLine.Delete(); //only process the first waiter pad line for each sale line
                    end
                until WaiterPadLine.Next() = 0;
        end;
        Span.Finish();
    end;

    local procedure AttemptToCloseWaiterPadOnSaleFinish(SalePOS: Record "NPR POS Sale")
    var
        WaiterPad: Record "NPR NPRE Waiter Pad";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        if SalePOS."NPRE Pre-Set Waiter Pad No." = '' then
            exit;

        Sentry.StartSpan(Span, 'bc.restaurant.endsale.close-waiterpad-on-finish');
        if WaiterPad.Get(SalePOS."NPRE Pre-Set Waiter Pad No.") then
            WaiterPadMgt.TryCloseWaiterPad(WaiterPad, false, "NPR NPRE W/Pad Closing Reason"::"Finished Sale");
        Span.Finish();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Action: LoadPOSSvSl B", 'OnBeforeLoadFromPOSQuote', '', true, false)]
    local procedure OnBeforeLoadPOSQuote(var SalePOS: Record "NPR POS Sale"; var POSQuoteEntry: Record "NPR POS Saved Sale Entry"; var XmlDoc: XmlDocument)
    begin
        ClearSaleHdrNPREPresetFields(SalePOS, true);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Action: LoadPOSSvSl B", 'OnAfterLoadFromQuote', '', true, false)]
    local procedure OnAfterLoadPOSQuoteAssertSystemId(POSQuoteEntry: Record "NPR POS Saved Sale Entry"; var SalePOS: Record "NPR POS Sale")
    var
        SysIDPreservBrokenErr: Label 'Park-Unpark SystemId preservation broken at NPR POS Action: LoadPOSSvSl B.OnAfterLoadFromQuote. This is a programming bug.', Locked = true,
                               Comment = 'This is to detect any future code changes that could cause the SystemId to be lost when switching between park and unpark, which is essential for maintaining the link between the POS sale and the waiter pad lines. It is untranslatable because it needs to be caught by Sentry.';
    begin
        if not WPHasLinkToQuote(POSQuoteEntry.SystemId) then
            exit;
        if SalePOS.SystemId = POSQuoteEntry.SystemId then
            exit;
        Error(SysIDPreservBrokenErr);
    end;

    local procedure WPHasLinkToQuote(QuoteSystemId: Guid): Boolean
    var
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if IsNullGuid(QuoteSystemId) then
            exit(false);
        WaiterPadLine.SetCurrentKey("Sale Retail ID");
        WaiterPadLine.SetRange("Sale Retail ID", QuoteSystemId);
        exit(not WaiterPadLine.IsEmpty());
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Saved Sale Entry", 'OnAfterDeleteEvent', '', true, false)]
    local procedure ClearWPadLinksOnParkedSaleEntryDelete(var Rec: Record "NPR POS Saved Sale Entry"; RunTrigger: Boolean)
    var
        SalePOS: Record "NPR POS Sale";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if Rec.IsTemporary() then
            exit;
        if IsNullGuid(Rec.SystemId) then
            exit;
        WaiterPadLine.SetCurrentKey("Sale Retail ID");
        WaiterPadLine.SetRange("Sale Retail ID", Rec.SystemId);
        if WaiterPadLine.IsEmpty() then
            exit;
        SalePOS.SetRange(SystemId, Rec.SystemId);
        if not SalePOS.IsEmpty() then
            exit;
        WaiterPadLine.ModifyAll("Sale Retail ID", GetNullGuid());
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Saved Sale Line", 'OnAfterDeleteEvent', '', true, false)]
    local procedure ClearWPadLinksOnParkedSaleLineDelete(var Rec: Record "NPR POS Saved Sale Line"; RunTrigger: Boolean)
    var
        SaleLinePOS: Record "NPR POS Sale Line";
        WaiterPadLine: Record "NPR NPRE Waiter Pad Line";
    begin
        if Rec.IsTemporary() then
            exit;
        if IsNullGuid(Rec.SystemId) then
            exit;
        WaiterPadLine.SetCurrentKey("Sale Line Retail ID");
        WaiterPadLine.SetRange("Sale Line Retail ID", Rec.SystemId);
        if WaiterPadLine.IsEmpty() then
            exit;
        SaleLinePOS.SetRange(SystemId, Rec.SystemId);
        if not SaleLinePOS.IsEmpty() then
            exit;
        WaiterPadLine.ModifyAll("Sale Retail ID", GetNullGuid());
        WaiterPadLine.ModifyAll("Sale Line Retail ID", GetNullGuid());
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Entry", 'OnAfterDeleteEvent', '', true, false)]
    local procedure RemovePOSEntryWaiterPadLinks(var Rec: Record "NPR POS Entry"; RunTrigger: Boolean)
    var
        POSEntryWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
    begin
        if Rec.IsTemporary() then
            exit;

        POSEntryWaiterPadLink.SetRange("POS Entry No.", Rec."Entry No.");
        if not POSEntryWaiterPadLink.IsEmpty() then
            POSEntryWaiterPadLink.DeleteAll();
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Entry Sales Line", 'OnAfterDeleteEvent', '', true, false)]
    local procedure RemovePOSEntrySalesLineWaiterPadLinks(var Rec: Record "NPR POS Entry Sales Line"; RunTrigger: Boolean)
    var
        POSEntryWaiterPadLink: Record "NPR POS Entry Waiter Pad Link";
    begin
        if Rec.IsTemporary() then
            exit;

        POSEntryWaiterPadLink.SetRange("POS Entry No.", Rec."POS Entry No.");
        POSEntryWaiterPadLink.SetRange("POS Entry Sales Line No.", Rec."Line No.");
        if not POSEntryWaiterPadLink.IsEmpty() then
            POSEntryWaiterPadLink.DeleteAll();
    end;

    [IntegrationEvent(true, false)]
    internal procedure OnAfterMoveSaleFromPosToWaiterPad(var WaiterPad: Record "NPR NPRE Waiter Pad"; var WaiterPadLine: Record "NPR NPRE Waiter Pad Line")
    begin
    end;

    [IntegrationEvent(false, false)]
    internal procedure OnAfterCleanupSaleMovedToWaiterPad(var SalePOS: Record "NPR POS Sale")
    begin
    end;
}
