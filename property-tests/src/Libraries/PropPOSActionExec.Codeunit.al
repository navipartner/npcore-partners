codeunit 87014 "NPR Prop POS Action Exec"
{
    Access = Internal;

    // Transactional POS action dispatcher invoked via `if ActionExec.Run() then`.
    // In AL, [TryFunction] forbids database writes; using Codeunit.Run() executes each
    // fuzzed POS action inside a real BC transaction boundary so business validation errors
    // roll back cleanly without corrupting the active POS sale.

    var
        _ActionKind: Option AddItem,ChangeQty,ManualDiscount,ChangeLineAmount,ToggleBlockDiscount,DeleteSaleLine,MergeSimilarLines,ChangeUOM,AttachCustomer,RemoveCustomer,PayAndEndSale,EndZeroBalanceSale;
        _POSSession: Codeunit "NPR POS Session";
        _ItemNo: Code[20];
        _CustomerNo: Code[20];
        _UOMCode: Code[10];
        _PaymentMethodCode: Code[10];
        _LineNo: Integer;
        _DiscountType: Option TotalAmount,TotalDiscountAmount,DiscountPercentABS,DiscountPercentREL,LineAmount,LineDiscountAmount,LineDiscountPercentABS,LineDiscountPercentREL,LineUnitPrice,ClearLineDiscount,ClearTotalDiscount,DiscountPercentExtra,LineDiscountPercentExtra;
        _TargetOption: Integer;
        _InputIncludesTaxOpt: Integer;
        _Qty: Decimal;
        _Amount: Decimal;
        _CreatedPOSEntryNo: Integer;
        _SaleEnded: Boolean;

    trigger OnRun()
    begin
        case _ActionKind of
            _ActionKind::AddItem:
                RunAddItem();
            _ActionKind::ChangeQty:
                RunChangeQty();
            _ActionKind::ManualDiscount:
                RunManualDiscount();
            _ActionKind::ChangeLineAmount:
                RunChangeLineAmount();
            _ActionKind::ToggleBlockDiscount:
                RunToggleBlockDiscount();
            _ActionKind::DeleteSaleLine:
                RunDeleteSaleLine();
            _ActionKind::MergeSimilarLines:
                RunMergeSimilarLines();
            _ActionKind::ChangeUOM:
                RunChangeUOM();
            _ActionKind::AttachCustomer:
                RunAttachCustomer();
            _ActionKind::RemoveCustomer:
                RunRemoveCustomer();
            _ActionKind::PayAndEndSale:
                RunPayAndEndSale();
            _ActionKind::EndZeroBalanceSale:
                RunEndZeroBalanceSale();
        end;
    end;

    procedure SetAddItem(POSSessionParam: Codeunit "NPR POS Session"; ItemNoParam: Code[20]; QtyParam: Decimal; UOMCodeParam: Code[10]; UnitPriceOverrideParam: Decimal)
    begin
        _ActionKind := _ActionKind::AddItem;
        _POSSession := POSSessionParam;
        _ItemNo := ItemNoParam;
        _Qty := QtyParam;
        _UOMCode := UOMCodeParam;
        _Amount := UnitPriceOverrideParam;
    end;

    procedure SetChangeQty(POSSessionParam: Codeunit "NPR POS Session"; LineNoParam: Integer; NewQtyParam: Decimal)
    begin
        _ActionKind := _ActionKind::ChangeQty;
        _POSSession := POSSessionParam;
        _LineNo := LineNoParam;
        _Qty := NewQtyParam;
    end;

    procedure SetManualDiscount(POSSessionParam: Codeunit "NPR POS Session"; LineNoParam: Integer; DiscountTypeParam: Integer; InputValueParam: Decimal; TargetOptionParam: Integer; InputIncludesTaxOptParam: Integer)
    begin
        _ActionKind := _ActionKind::ManualDiscount;
        _POSSession := POSSessionParam;
        _LineNo := LineNoParam;
        _DiscountType := DiscountTypeParam;
        _Amount := InputValueParam;
        _TargetOption := TargetOptionParam;
        _InputIncludesTaxOpt := InputIncludesTaxOptParam;
    end;

    procedure SetChangeLineAmount(POSSessionParam: Codeunit "NPR POS Session"; LineNoParam: Integer; NewAmountParam: Decimal)
    begin
        _ActionKind := _ActionKind::ChangeLineAmount;
        _POSSession := POSSessionParam;
        _LineNo := LineNoParam;
        _Amount := NewAmountParam;
    end;

    procedure SetToggleBlockDiscount(POSSessionParam: Codeunit "NPR POS Session"; LineNoParam: Integer)
    begin
        _ActionKind := _ActionKind::ToggleBlockDiscount;
        _POSSession := POSSessionParam;
        _LineNo := LineNoParam;
    end;

    procedure SetDeleteSaleLine(POSSessionParam: Codeunit "NPR POS Session"; LineNoParam: Integer)
    begin
        _ActionKind := _ActionKind::DeleteSaleLine;
        _POSSession := POSSessionParam;
        _LineNo := LineNoParam;
    end;

    procedure SetMergeSimilarLines(POSSessionParam: Codeunit "NPR POS Session")
    begin
        _ActionKind := _ActionKind::MergeSimilarLines;
        _POSSession := POSSessionParam;
    end;

    procedure SetChangeUOM(POSSessionParam: Codeunit "NPR POS Session"; LineNoParam: Integer; NewUOMParam: Code[10])
    begin
        _ActionKind := _ActionKind::ChangeUOM;
        _POSSession := POSSessionParam;
        _LineNo := LineNoParam;
        _UOMCode := NewUOMParam;
    end;

    procedure SetAttachOrRemoveCustomer(POSSessionParam: Codeunit "NPR POS Session"; CustomerNoParam: Code[20])
    begin
        _POSSession := POSSessionParam;
        _CustomerNo := CustomerNoParam;
        if CustomerNoParam <> '' then
            _ActionKind := _ActionKind::AttachCustomer
        else
            _ActionKind := _ActionKind::RemoveCustomer;
    end;

    procedure SetPayAndEndSale(POSSessionParam: Codeunit "NPR POS Session"; PaymentMethodCodeParam: Code[10]; PayAmountParam: Decimal)
    begin
        _ActionKind := _ActionKind::PayAndEndSale;
        _POSSession := POSSessionParam;
        _PaymentMethodCode := PaymentMethodCodeParam;
        _Amount := PayAmountParam;
        _SaleEnded := false;
        _CreatedPOSEntryNo := 0;
    end;

    procedure SetEndZeroBalanceSale(POSSessionParam: Codeunit "NPR POS Session")
    begin
        _ActionKind := _ActionKind::EndZeroBalanceSale;
        _POSSession := POSSessionParam;
        _SaleEnded := false;
        _CreatedPOSEntryNo := 0;
    end;

    procedure GetSaleEndResult(var CreatedPOSEntryNo: Integer; var SaleEnded: Boolean)
    begin
        CreatedPOSEntryNo := _CreatedPOSEntryNo;
        SaleEnded := _SaleEnded;
    end;

    local procedure RunAddItem()
    var
        Item: Record Item;
        ItemReference: Record "Item Reference";
        POSActionInsertItem: Codeunit "NPR POS Action: Insert Item B";
        FrontEnd: Codeunit "NPR POS Front End Management";
    begin
        _POSSession.GetFrontEnd(FrontEnd, true);
        Item.Get(_ItemNo);
        POSActionInsertItem.AddItemLine(
            Item, ItemReference, 0, _Qty, _UOMCode, _Amount, '', '', '',
            _POSSession, FrontEnd, false, '', 0, '', '', false, '', 0);
    end;

    local procedure RunChangeQty()
    var
        POSActionQuantityB: Codeunit "NPR POS Action: Quantity B";
        POSSaleLine: Codeunit "NPR POS Sale Line";
    begin
        SelectSaleLine(_LineNo, POSSaleLine);
        POSActionQuantityB.ChangeQuantity('', _Qty, 0, 0, false, true, POSSaleLine);
    end;

    local procedure RunManualDiscount()
    var
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSActionDiscountB: Codeunit "NPR POS Action - Discount B";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        SelectSaleLine(_LineNo, POSSaleLine);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        POSSaleLine.RefreshxRec();

        POSActionDiscountB.StoreAdditionalParams('', '', '', '', '', _InputIncludesTaxOpt);
        POSActionDiscountB.CheckNegativeAmount(_DiscountType, _Amount);
        POSActionDiscountB.ProcessRequest(_DiscountType, _Amount, SalePOS, SaleLinePOS, _TargetOption);

        POSSaleLine.RefreshCurrent();
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
        POSSaleLine.OnAfterSetQuantity(SaleLinePOS);
    end;

    local procedure RunChangeLineAmount()
    var
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSActionChangeLineAmB: Codeunit "NPR POS Action:Change LineAm B";
    begin
        SelectSaleLine(_LineNo, POSSaleLine);
        POSActionChangeLineAmB.ChangeAmount(_Amount, POSSaleLine);
    end;

    local procedure RunToggleBlockDiscount()
    var
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSActionBlockDiscountB: Codeunit "NPR POS Action:Block DiscountB";
    begin
        SelectSaleLine(_LineNo, POSSaleLine);
        POSActionBlockDiscountB.ToggleBlockState(POSSaleLine);
    end;

    local procedure RunDeleteSaleLine()
    var
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSActDeletePOSLineB: Codeunit "NPR POSAct:Delete POS Line-B";
    begin
        SelectSaleLine(_LineNo, POSSaleLine);
        POSActDeletePOSLineB.DeleteSaleLine(POSSaleLine);
    end;

    local procedure RunMergeSimilarLines()
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
        POSActionMergSmlLinesB: Codeunit "NPR POSAction: Merg.Sml.LinesB";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        POSActionMergSmlLinesB.ColapseSaleLines(_POSSession, SalePOS);
    end;

    local procedure RunChangeUOM()
    var
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSActionChangeUOMB: Codeunit "NPR POS Action: Change UOM-B";
    begin
        SelectSaleLine(_LineNo, POSSaleLine);
        POSActionChangeUOMB.SetUoM(_UOMCode, POSSaleLine);
    end;

    local procedure RunAttachCustomer()
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
        POSActionCustSelectB: Codeunit "NPR POS Action: Cust. Select-B";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        POSActionCustSelectB.AttachCustomer(SalePOS, '', 0, _CustomerNo, false);
        POSSale.Refresh(SalePOS);
    end;

    local procedure RunRemoveCustomer()
    var
        SalePOS: Record "NPR POS Sale";
        POSSale: Codeunit "NPR POS Sale";
        POSActionCustSelectB: Codeunit "NPR POS Action: Cust. Select-B";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        POSActionCustSelectB.RemoveCustomer(SalePOS);
        POSSale.Refresh(SalePOS);
    end;

    local procedure RunPayAndEndSale()
    var
        POSPaymentMethod: Record "NPR POS Payment Method";
        EFTSetup: Record "NPR EFT Setup";
        SalePOS: Record "NPR POS Sale";
        NewSalePOS: Record "NPR POS Sale";
        POSEntry: Record "NPR POS Entry";
        POSActionPayment: Codeunit "NPR POS Action: Payment";
        POSActionEndSale: Codeunit "NPR POS Action End Sale B";
        EFTTransactionMgt: Codeunit "NPR EFT Transaction Mgt.";
        POSSale: Codeunit "NPR POS Sale";
        FrontEnd: Codeunit "NPR POS Front End Management";
        Handled: Boolean;
    begin
        _POSSession.GetFrontEnd(FrontEnd, true);
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        POSPaymentMethod.Get(_PaymentMethodCode);

        _POSSession.ClearActionState();
        _POSSession.StoreActionState('ContextId', _POSSession.BeginAction(POSActionPayment.ActionCode()));
        if POSPaymentMethod."Processing Type" = POSPaymentMethod."Processing Type"::EFT then begin
            EFTSetup.FindSetup(SalePOS."Register No.", POSPaymentMethod.Code);
            EFTTransactionMgt.StartPayment(EFTSetup, _Amount, POSPaymentMethod."Currency Code", SalePOS);
        end else
            POSActionPayment.CapturePayment(POSPaymentMethod, _POSSession, FrontEnd, _Amount, _Amount, '', Handled);
        POSActionEndSale.EndSale(POSSale, _POSSession, true, POSPaymentMethod.Code, true, true);

        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(NewSalePOS);
        if NewSalePOS.SystemId = SalePOS.SystemId then
            exit;

        _SaleEnded := true;
        POSEntry.Reset();
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        _CreatedPOSEntryNo := POSEntry."Entry No.";

        if IsNullGuid(NewSalePOS.SystemId) then
            _POSSession.StartTransaction();
    end;

    local procedure RunEndZeroBalanceSale()
    var
        SalePOS: Record "NPR POS Sale";
        NewSalePOS: Record "NPR POS Sale";
        POSEntry: Record "NPR POS Entry";
        POSActionEndSale: Codeunit "NPR POS Action End Sale B";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        if not POSActionEndSale.EndSale(POSSale, _POSSession, false, '', false, true) then
            exit;

        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(NewSalePOS);
        if NewSalePOS.SystemId = SalePOS.SystemId then
            exit;

        _SaleEnded := true;
        POSEntry.Reset();
        POSEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        POSEntry.FindFirst();
        _CreatedPOSEntryNo := POSEntry."Entry No.";

        if IsNullGuid(NewSalePOS.SystemId) then
            _POSSession.StartTransaction();
    end;

    local procedure SelectSaleLine(LineNo: Integer; var POSSaleLine: Codeunit "NPR POS Sale Line")
    var
        SalePOS: Record "NPR POS Sale";
        SaleLinePOS: Record "NPR POS Sale Line";
        POSSale: Codeunit "NPR POS Sale";
    begin
        _POSSession.GetSale(POSSale);
        POSSale.GetCurrentSale(SalePOS);
        _POSSession.GetSaleLine(POSSaleLine);

        SaleLinePOS.SetRange("Register No.", SalePOS."Register No.");
        SaleLinePOS.SetRange("Sales Ticket No.", SalePOS."Sales Ticket No.");
        SaleLinePOS.SetRange("Line No.", LineNo);
        SaleLinePOS.FindFirst();
        POSSaleLine.SetBySystemId(SaleLinePOS.SystemId);
    end;
}
