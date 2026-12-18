codeunit 6184922 "NPR Spfy Direct Gift Card Mgt."
{
    Access = Internal;

    var
        _JsonHelper: Codeunit "NPR Json Helper";
        _IntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        _PaymentGateway: Codeunit "NPR Spfy Payment Gateway Hdlr";
        _DirectGiftCards: Dictionary of [Text, Text];
        _GiftParents: Dictionary of [Text, Text];
        _OtherCaptures: Dictionary of [Text, Decimal];
        _OpenParents: List of [Text];
        _SettledParents: List of [Text];
        _AccountNo: Code[20];
        _PaymentTypeTok: Label 'Shopify Direct Gift Card', Locked = true;

    internal procedure FillGiftCardSalesLine(ShopifyStoreCode: Code[20]; OrderLine: JsonToken; FulfilledQty: Decimal; ForPosting: Boolean; SalesHeader: Record "Sales Header"; var SalesLine: Record "Sales Line"; GLAccountNo: Code[20])
    var
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
    begin
        if SalesLine."No." <> '' then begin
            SalesLine.TestField(Type, SalesLine.Type::"G/L Account");
            if SalesLine."No." <> GLAccountNo then begin
                SalesLine.TestField("Quantity Shipped", 0);
                SalesLine.TestField("Quantity Invoiced", 0);
            end;
        end;
        if SalesLine.Type <> SalesLine.Type::"G/L Account" then
            SalesLine.Validate(Type, SalesLine.Type::"G/L Account");
        if SalesLine."No." <> GLAccountNo then
            SalesLine.Validate("No.", GLAccountNo);
        SalesLine.Description := CopyStr(_JsonHelper.GetJText(OrderLine, 'name', false), 1, MaxStrLen(SalesLine.Description));
        OrderMgt.SetOrderLineAmounts(ShopifyStoreCode, OrderLine, SalesHeader, SalesLine, FulfilledQty, ForPosting, false, _JsonHelper.GetJDecimal(OrderLine, 'price_set.presentment_money.amount', true));
        OrderMgt.DeleteUnpostedVoucherLines(SalesLine);
    end;

    internal procedure InitOrderTask(ShopifyStoreCode: Code[20]; SalesHeader: Record "Sales Header"; var SpfyTask: Record "NPR Spfy Task")
    var
        AssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        WrongStoreErr: Label 'Order %1 is linked to Shopify store %2. Payments cannot be imported from store %3.', Comment = '%1 = order number, %2 = assigned store, %3 = requested store';
    begin
        SalesHeader.TestField("Document Type", SalesHeader."Document Type"::Order);
        SpfyTask."Record ID" := SalesHeader.RecordId();
        SpfyTask."Store Code" := CopyStr(AssignedIDMgt.GetAssignedShopifyID(SpfyTask."Record ID", "NPR Spfy ID Type"::"Store Code"), 1, MaxStrLen(SpfyTask."Store Code"));
        SpfyTask.TestField("Store Code");
        if SpfyTask."Store Code" <> ShopifyStoreCode then
            Error(WrongStoreErr, SalesHeader."No.", SpfyTask."Store Code", ShopifyStoreCode);
        SpfyTask."Record Value" := AssignedIDMgt.GetAssignedShopifyID(SpfyTask."Record ID", "NPR Spfy ID Type"::"Entry ID");
        SpfyTask.TestField("Record Value");
    end;

    internal procedure GetTransactions(Response: JsonToken; OrderNo: Code[20]): JsonArray
    var
        Transactions: JsonToken;
        MissingTransactionsErr: Label 'Shopify did not return transactions for order %1.', Comment = '%1 = sales order number';
    begin
        if not Response.SelectToken('data.order.transactions', Transactions) or not Transactions.IsArray() then
            Error(MissingTransactionsErr, OrderNo);
        exit(Transactions.AsArray());
    end;

    internal procedure PreparePayments(Transactions: JsonArray; OrderNo: Code[20]; AccountNo: Code[20]) Payments: JsonArray
    var
        GLAccount: Record "G/L Account";
        GiftAuthorizations: Dictionary of [Text, Boolean];
        Transaction: JsonToken;
        TransactionID: Text;
        Index: Integer;
        MissingAccountErr: Label 'Specify a gift card redemption account before importing Shopify gift card payments.';
    begin
        foreach Transaction in Transactions do
            Payments.Add(PreparePayment(Transaction, GiftAuthorizations));

        if _DirectGiftCards.Count() > 0 then begin
            if AccountNo = '' then
                Error(MissingAccountErr);
            GLAccount.SetLoadFields("Account Type", Blocked, "Direct Posting");
            GLAccount.Get(AccountNo);
            GLAccount.TestField("Account Type", GLAccount."Account Type"::Posting);
            GLAccount.TestField(Blocked, false);
            GLAccount.TestField("Direct Posting");
            CheckOrderRedemptionAccount(OrderNo, AccountNo);
            _AccountNo := AccountNo;
        end;

        if GiftAuthorizations.Count() = 0 then
            exit(Payments);
        for Index := Payments.Count() - 1 downto 0 do begin
            Payments.Get(Index, Transaction);
            TransactionID := _IntegrationMgt.RemoveUntil(_JsonHelper.GetJText(Transaction, 'id', false), '/');
            if GiftAuthorizations.ContainsKey(TransactionID) then
                if not IsSettledAuthorization(Transaction) then
                    _OpenParents.Add(TransactionID)
                else
                    if not _OtherCaptures.ContainsKey(TransactionID) then begin
                        _SettledParents.Add(TransactionID);
                        Payments.RemoveAt(Index);
                    end;
        end;
    end;

    local procedure CheckOrderRedemptionAccount(OrderNo: Code[20]; AccountNo: Code[20])
    var
        PaymentLine: Record "NPR Magento Payment Line";
        AccountMismatchErr: Label 'Order %1 already uses gift card redemption account %2. Use that account instead of %3 to import payments for this order.', Comment = '%1 = order number, %2 = existing redemption account, %3 = configured redemption account';
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
        PaymentLine.SetRange("Document No.", OrderNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.SetRange("External Payment Type", _PaymentTypeTok);
        PaymentLine.SetRange("Source Table No.", Database::"G/L Account");
        PaymentLine.SetRange("Payment Gateway Code", '');
        PaymentLine.SetRange(Posted, false);
        PaymentLine.SetRange("Skip Posting", false);
        PaymentLine.SetFilter(Amount, '>0');
        PaymentLine.SetFilter("Account No.", '<>%1', AccountNo);
        PaymentLine.SetLoadFields("Account No.");
        if PaymentLine.FindFirst() then
            Error(AccountMismatchErr, OrderNo, PaymentLine."Account No.", AccountNo);
    end;

    local procedure PreparePayment(Transaction: JsonToken; var GiftAuthorizations: Dictionary of [Text, Boolean]): JsonToken
    var
        AssignedID: Record "NPR Spfy Assigned ID";
        AssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        Payment: JsonObject;
        Receipt: JsonToken;
        ParentID: Text;
        TransactionID: Text;
        GiftCardID: Text;
        Kind: Text;
        Amount: Decimal;
        OtherAmount: Decimal;
    begin
        Kind := _JsonHelper.GetJText(Transaction, 'kind', false).ToUpper();
        if not (Kind in ['CAPTURE', 'SALE']) or (_JsonHelper.GetJText(Transaction, 'status', false).ToUpper() <> 'SUCCESS') then
            exit(Transaction);

        ParentID := _IntegrationMgt.RemoveUntil(_JsonHelper.GetJText(Transaction, 'parentTransaction.id', false), '/');
        Amount := _JsonHelper.GetJDecimal(Transaction, 'amountSet.presentmentMoney.amount', false);
        if Receipt.ReadFrom(_JsonHelper.GetJText(Transaction, 'receiptJson', false)) then
            GiftCardID := _IntegrationMgt.RemoveUntil(_JsonHelper.GetJText(Receipt, 'gift_card_id', false), '/');
        if (GiftCardID = '') or (Amount <= 0) then begin
            if (Kind = 'CAPTURE') and (ParentID <> '') then begin
                if not _OtherCaptures.Get(ParentID, OtherAmount) then
                    OtherAmount := 0;
                _OtherCaptures.Set(ParentID, OtherAmount + Amount);
            end;
            exit(Transaction);
        end;

        TransactionID := _IntegrationMgt.RemoveUntil(_JsonHelper.GetJText(Transaction, 'id', true), '/');
        AssignedIDMgt.FilterWhereUsedInTable(Database::"NPR NpRv Voucher", "NPR Spfy ID Type"::"Entry ID", CopyStr(GiftCardID, 1, 30), AssignedID);
        if AssignedID.IsEmpty() then
            _DirectGiftCards.Add(TransactionID, GiftCardID);
        if (Kind = 'CAPTURE') and (ParentID <> '') then begin
            _GiftParents.Add(TransactionID, ParentID);
            GiftAuthorizations.Set(ParentID, true);
        end;
        if (Kind = 'SALE') and (ParentID = '') then
            exit(Transaction);

        Payment := Transaction.Clone().AsObject();
        Payment.Replace('kind', 'SALE');
        if ParentID <> '' then
            Payment.Remove('parentTransaction');
        exit(Payment.AsToken());
    end;

    local procedure IsSettledAuthorization(Transaction: JsonToken): Boolean
    var
        Unsettled: JsonToken;
    begin
        if _JsonHelper.GetJText(Transaction, 'kind', false).ToUpper() <> 'AUTHORIZATION' then
            exit(false);
        if not Transaction.SelectToken('totalUnsettledSet.presentmentMoney.amount', Unsettled) then
            exit(false);
        if Unsettled.AsValue().IsNull() then
            exit(false);
        exit(Unsettled.AsValue().AsDecimal() = 0);
    end;

    internal procedure DeductRecordedCaptures(var TempBuffer: Record "NPR Spfy Transaction Buffer" temporary; OrderNo: Code[20]; Transactions: JsonArray; var DocPaymentLine: Record "NPR Magento Payment Line"; DocumentTotal: Decimal)
    var
        UnmatchedByParent: Dictionary of [Text, Decimal];
        OrderCharges: List of [Guid];
        CaptureID: Text;
        ParentID: Text;
        Unmatched: Decimal;
        Available: Decimal;
    begin
        if _GiftParents.Count() = 0 then
            exit;

        foreach CaptureID in _GiftParents.Keys() do begin
            ParentID := _GiftParents.Get(CaptureID);
            if not UnmatchedByParent.Get(ParentID, Unmatched) then
                Unmatched := ApplyRecordedCharges(TempBuffer, OrderNo, ParentID, OrderCharges);
            if Unmatched > 0 then begin
                TempBuffer.Get(CaptureID);
                Available := _PaymentGateway.AmountLeftAfterOtherInvoices(TempBuffer, Transactions, Database::"Sales Header", OrderNo);
                if Available > Unmatched then
                    Available := Unmatched;
                Unmatched -= DeductCapture(TempBuffer, CaptureID, Available);
            end;
            UnmatchedByParent.Set(ParentID, Unmatched);
        end;
        if OrderCharges.Count() > 0 then begin
            DocPaymentLine.CalcSums(Amount);
            ReconcileOrderCharges(TempBuffer, OrderCharges, OrderNo, Transactions, DocPaymentLine.Amount - DocumentTotal);
        end;
    end;

    local procedure ReconcileOrderCharges(var TempBuffer: Record "NPR Spfy Transaction Buffer" temporary; OrderCharges: List of [Guid]; OrderNo: Code[20]; Transactions: JsonArray; Excess: Decimal)
    var
        PaymentLine: Record "NPR Magento Payment Line";
        Charge: Guid;
        Available: Decimal;
        Cut: Decimal;
    begin
        foreach Charge in OrderCharges do begin
            PaymentLine.GetBySystemId(Charge);
            TempBuffer.Get(PaymentLine."Charge ID");
            Available := _PaymentGateway.AmountLeftAfterOtherInvoices(TempBuffer, Transactions, Database::"Sales Header", OrderNo);
            if Available < 0 then
                Available := 0;
            if (Excess > 0) and (PaymentLine.Amount > Available) then begin
                Cut := PaymentLine.Amount - Available;
                if Cut > Excess then
                    Cut := Excess;
                _PaymentGateway.CutSettledLine(PaymentLine, Cut);
                Excess -= Cut;
            end;
            DeductCapture(TempBuffer, PaymentLine."Charge ID", PaymentLine.Amount);
        end;
    end;

    local procedure ApplyRecordedCharges(var TempBuffer: Record "NPR Spfy Transaction Buffer" temporary; OrderNo: Code[20]; ParentID: Text; OrderCharges: List of [Guid]): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
        AssignedID: Record "NPR Spfy Assigned ID";
        AssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        CaptureParentID: Text;
        Unmatched: Decimal;
        OtherAmount: Decimal;
    begin
        if not _OtherCaptures.Get(ParentID, OtherAmount) then
            OtherAmount := 0;
        AssignedIDMgt.FilterWhereUsedInTable(Database::"NPR Magento Payment Line", "NPR Spfy ID Type"::"Entry ID", CopyStr(ParentID, 1, 30), AssignedID);
        AssignedID.SetLoadFields("BC Record ID");
        PaymentLine.SetLoadFields("Charge ID", "Date Captured", "Capture Requested", Amount, Posted);
        if AssignedID.FindSet() then
            repeat
                if PaymentLine.Get(AssignedID."BC Record ID") and CountsAgainstCapture(PaymentLine, OrderNo, ParentID) then
                    case true of
                        PaymentLine."Charge ID" = '':
                            Unmatched += PaymentLine.Amount;
                        _GiftParents.Get(PaymentLine."Charge ID", CaptureParentID) and (CaptureParentID = ParentID):
                            if (PaymentLine."Document Table No." = Database::"Sales Header") and not PaymentLine.Posted and
                               _DirectGiftCards.ContainsKey(PaymentLine."Charge ID") then
                                OrderCharges.Add(PaymentLine.SystemId)
                            else
                                DeductCapture(TempBuffer, PaymentLine."Charge ID", PaymentLine.Amount);
                        else
                            OtherAmount -= PaymentLine.Amount;
                    end;
            until AssignedID.Next() = 0;

        if OtherAmount > 0 then
            Unmatched -= OtherAmount;
        exit(Unmatched);
    end;

    local procedure CountsAgainstCapture(PaymentLine: Record "NPR Magento Payment Line"; OrderNo: Code[20]; ParentID: Text): Boolean
    var
        ChargeParentID: Text;
        Captured: Boolean;
    begin
        Captured := (PaymentLine."Date Captured" <> 0D) or
            (PaymentLine."Capture Requested" and _GiftParents.Get(PaymentLine."Charge ID", ChargeParentID) and (ChargeParentID = ParentID));
        case PaymentLine."Document Table No." of
            Database::"Sales Invoice Header":
                exit(Captured or not _OpenParents.Contains(ParentID));
            Database::"Sales Header":
                exit((PaymentLine."Document Type" = PaymentLine."Document Type"::Order) and (PaymentLine."Document No." = OrderNo) and
                     Captured and (PaymentLine."Charge ID" <> ''));
        end;
    end;

    local procedure DeductCapture(var TempBuffer: Record "NPR Spfy Transaction Buffer" temporary; CaptureID: Text; Amount: Decimal): Decimal
    begin
        TempBuffer.Get(CaptureID);
        if (Amount <= 0) or (TempBuffer."Amount (PCY)" <= 0) then
            exit(0);
        if Amount > TempBuffer."Amount (PCY)" then
            Amount := TempBuffer."Amount (PCY)";
        TempBuffer."Amount (SCY)" -= TempBuffer."Amount (SCY)" * Amount / TempBuffer."Amount (PCY)";
        TempBuffer."Amount (PCY)" -= Amount;
        TempBuffer.Modify();
        exit(Amount);
    end;

    internal procedure ReconcileAuthorizations(DocPaymentLine: Record "NPR Magento Payment Line"; CapturedAuthorizations: Dictionary of [Text, Decimal])
    var
        PaymentLine: Record "NPR Magento Payment Line";
        AssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
    begin
        if (_DirectGiftCards.Count() = 0) and (_GiftParents.Count() = 0) then
            exit;
        if CapturedAuthorizations.Count() > 0 then
            _PaymentGateway.CapUncapturedLinesToAuthorizations(DocPaymentLine, CapturedAuthorizations);
        if _SettledParents.Count() = 0 then
            exit;
        PaymentLine.CopyFilters(DocPaymentLine);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.SetRange(Posted, false);
        PaymentLine.SetRange("Date Captured", 0D);
        PaymentLine.SetRange("Capture Requested", false);
        PaymentLine.SetFilter("Payment Gateway Code", '<>%1', '');
        if PaymentLine.FindSet(true) then
            repeat
                if _SettledParents.Contains(AssignedIDMgt.GetAssignedShopifyID(PaymentLine.RecordId(), "NPR Spfy ID Type"::"Entry ID")) then
                    PaymentLine.Delete(true);
            until PaymentLine.Next() = 0;
    end;

    internal procedure InitPaymentLine(TransactionID: Text[30]; PaymentLineParam: Record "NPR Magento Payment Line"; var PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        GiftCardID: Text;
        DescriptionLbl: Label 'Shopify Gift Card Redemption: %1', Comment = '%1 = Shopify gift card ID';
    begin
        if not _DirectGiftCards.Get(TransactionID, GiftCardID) then
            exit(false);

        PaymentLineParam."Line No." := PaymentLine."Line No." + 10000;
        PaymentLine := PaymentLineParam;
        PaymentLine."Payment Type" := PaymentLine."Payment Type"::"Payment Method";
        PaymentLine.Description := CopyStr(StrSubstNo(DescriptionLbl, GiftCardID), 1, MaxStrLen(PaymentLine.Description));
        PaymentLine."Account Type" := PaymentLine."Account Type"::"G/L Account";
        PaymentLine."Account No." := _AccountNo;
        PaymentLine."Source Table No." := Database::"G/L Account";
        PaymentLine."Source No." := _AccountNo;
        PaymentLine."External Payment Type" := _PaymentTypeTok;
        PaymentLine."Transaction ID" := TransactionID;
        PaymentLine."No." := CopyStr(GiftCardID, 1, MaxStrLen(PaymentLine."No."));
        exit(true);
    end;

    internal procedure PreferNonGiftRefund(var BalanceLine: Record "NPR Magento Payment Line"; PaymentLine: Record "NPR Magento Payment Line")
    begin
        if not IsDirectGiftPayment(BalanceLine) then
            exit;
        if (PaymentLine."Payment Type" <> PaymentLine."Payment Type"::"Payment Method") or
           (PaymentLine."External Payment Type" = _PaymentTypeTok) or PaymentLine."Skip Posting" or
           (PaymentLine."Account No." = '') or (PaymentLine.Amount <= 0) then
            exit;
        BalanceLine := PaymentLine;
    end;

    internal procedure ExcludeSkippedPaymentFromRefund(SalesHeader: Record "Sales Header"; PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        GiftPayment: Record "NPR Magento Payment Line";
    begin
        if IsDirectGiftPayment(PaymentLine) then
            exit(true);
        if not IsCardPayment(PaymentLine) then
            exit(false);

        if not IsDirectRefundDocument(SalesHeader) then
            exit(false);
        exit(FindSourceGiftPayment(SalesHeader, PaymentLine, GiftPayment));
    end;

    local procedure FindSourceGiftPayment(SalesHeader: Record "Sales Header"; RefundPayment: Record "NPR Magento Payment Line"; var GiftPayment: Record "NPR Magento Payment Line"): Boolean
    begin
        FilterDirectGiftRefunds(GiftPayment, Database::"Sales Header", SalesHeader."No.");
        GiftPayment.SetRange("Document Type", SalesHeader."Document Type");
        GiftPayment.SetRange("Skip Posting");
        GiftPayment.SetRange(Posted);
        GiftPayment.SetRange(Amount);
        GiftPayment.SetLoadFields("Payment ID", "Account Type", "Account No.", Posted, Amount, "Last Amount");
        if GiftPayment.FindSet() then
            repeat
                if (GiftPayment.Amount > 0) or (GiftPayment.Posted and (GiftPayment."Last Amount" > 0)) then
                    exit(true);
            until GiftPayment.Next() = 0;

        if IsCardPayment(RefundPayment) then
            exit(FindInvoiceGift(RefundPayment, GiftPayment));
    end;

    local procedure IsDirectGiftPayment(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    begin
        exit((PaymentLine."External Payment Type" = _PaymentTypeTok) and
             (PaymentLine."Payment Type" = PaymentLine."Payment Type"::"Payment Method") and
             (PaymentLine."Source Table No." = Database::"G/L Account") and (PaymentLine."Payment Gateway Code" = ''));
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Magento Pmt. Mgt.", 'OnBeforePostPaymentLine', '', false, false)]
    local procedure IdentifyInvoicePayment(var PaymentLine: Record "NPR Magento Payment Line")
    var
        GiftPayment: Record "NPR Magento Payment Line";
        ShopifyGateway: Record "NPR Spfy Payment Gateway";
    begin
        if (PaymentLine."Document Table No." <> Database::"Sales Invoice Header") or (PaymentLine."Payment ID" <> '') then
            exit;
        if not IsDirectGiftPayment(PaymentLine) then begin
            if not (IsCardPayment(PaymentLine) or IsRetailVoucher(PaymentLine)) then
                exit;
            FilterDirectGiftRefunds(GiftPayment, Database::"Sales Invoice Header", PaymentLine."Document No.");
            GiftPayment.SetRange(Posted);
            if GiftPayment.IsEmpty() then
                exit;
            if IsCardPayment(PaymentLine) then
                if not ShopifyGateway.Get(PaymentLine."Payment Gateway Code") then
                    exit;
        end;

        PaymentLine."Payment ID" := CopyStr(Format(PaymentLine.SystemId, 0, 4), 1, MaxStrLen(PaymentLine."Payment ID"));
    end;

    local procedure IsCardPayment(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    begin
        exit((PaymentLine."Payment Type" = PaymentLine."Payment Type"::"Payment Method") and
             (PaymentLine."Source Table No." = Database::"Payment Method") and (PaymentLine."Payment Gateway Code" <> ''));
    end;

    local procedure IsRetailVoucher(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    begin
        exit((PaymentLine."Payment Type" = PaymentLine."Payment Type"::Voucher) and
             (PaymentLine."Source Table No." = Database::"NPR NpRv Voucher"));
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnBeforePostSalesLines', '', false, false)]
    local procedure LimitDirectRefunds(var SalesHeader: Record "Sales Header"; var TempVATAmountLine: Record "VAT Amount Line" temporary)
    var
        GiftPayment: Record "NPR Magento Payment Line";
        PaymentLine: Record "NPR Magento Payment Line";
        Remaining: Decimal;
    begin
        if not SalesHeader.IsCreditDocType() then
            exit;
        FilterDirectGiftRefunds(GiftPayment, Database::"Sales Header", SalesHeader."No.");
        GiftPayment.SetRange("Document Type", SalesHeader."Document Type");
        GiftPayment.SetRange("Skip Posting");
        FilterRefundPayments(PaymentLine, Database::"Sales Header", SalesHeader."No.");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        if GiftPayment.IsEmpty() then
            if not HasCardFromDirectGiftInvoice(PaymentLine) then
                exit;
        if not IsDirectRefundDocument(SalesHeader) then
            exit;

        if PaymentLine.FindSet(true) then
            repeat
                if IsDirectGiftPayment(PaymentLine) or (IsCardPayment(PaymentLine) and (PaymentLine."Payment ID" <> '')) then begin
                    Remaining := RemainingRefundAmount(PaymentLine);
                    if Remaining < PaymentLine.Amount then begin
                        PaymentLine.SetAmountKeepingStoreCurrency(Remaining);
                        PaymentLine.Modify();
                    end;
                end;
            until PaymentLine.Next() = 0;

        PaymentLine.SetRange("Payment Type");
        PaymentLine.SetRange(Amount);
        PaymentLine.CalcSums(Amount);
        CheckRefundCoverage(TempVATAmountLine.GetTotalAmountInclVAT(), PaymentLine.Amount);
    end;

    local procedure HasCardFromDirectGiftInvoice(var RefundPayments: Record "NPR Magento Payment Line"): Boolean
    var
        Card: Record "NPR Magento Payment Line";
        InvoiceGift: Record "NPR Magento Payment Line";
    begin
        Card.CopyFilters(RefundPayments);
        Card.SetRange("Skip Posting");
        Card.SetRange("Source Table No.", Database::"Payment Method");
        Card.SetFilter("Payment Gateway Code", '<>%1', '');
        Card.SetFilter("Payment ID", '<>%1', '');
        Card.SetLoadFields("Payment ID", "Payment Type");
        if Card.FindSet() then
            repeat
                if FindInvoiceGift(Card, InvoiceGift) then
                    exit(true);
            until Card.Next() = 0;
    end;

    local procedure FindInvoiceGift(RefundPayment: Record "NPR Magento Payment Line"; var InvoiceGift: Record "NPR Magento Payment Line"): Boolean
    var
        InvoicePayment: Record "NPR Magento Payment Line";
    begin
        if not FindInvoicePayment(RefundPayment."Payment ID", InvoicePayment) then
            exit(false);
        if (InvoicePayment."Payment Type" <> RefundPayment."Payment Type") or
           not (IsCardPayment(InvoicePayment) or IsRetailVoucher(InvoicePayment)) then
            exit(false);

        InvoiceGift.Reset();
        FilterDirectGiftRefunds(InvoiceGift, Database::"Sales Invoice Header", InvoicePayment."Document No.");
        InvoiceGift.SetRange(Posted, true);
        exit(InvoiceGift.FindFirst());
    end;

    local procedure FindInvoicePayment(PaymentId: Code[50]; var InvoicePayment: Record "NPR Magento Payment Line"): Boolean
    var
        PaymentSystemId: Guid;
    begin
        if not Evaluate(PaymentSystemId, PaymentId) then
            exit(false);
        if not InvoicePayment.GetBySystemId(PaymentSystemId) then
            exit(false);
        exit((InvoicePayment."Document Table No." = Database::"Sales Invoice Header") and
             InvoicePayment.Posted and (InvoicePayment."Payment ID" = PaymentId));
    end;

    local procedure RemainingRefundAmount(RefundLine: Record "NPR Magento Payment Line"): Decimal
    var
        PaymentLine: Record "NPR Magento Payment Line";
        Paid: Decimal;
    begin
        if IsDirectGiftPayment(RefundLine) then
            RefundLine.TestField("Transaction ID");
        PaymentLine.SetRange("Transaction ID", RefundLine."Transaction ID");
        PaymentLine.SetRange("Payment ID", RefundLine."Payment ID");
        PaymentLine.SetRange("External Payment Type", RefundLine."External Payment Type");
        PaymentLine.SetRange("Source Table No.", RefundLine."Source Table No.");
        PaymentLine.SetRange("Account No.", RefundLine."Account No.");
        PaymentLine.SetRange("No.", RefundLine."No.");
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange(Posted, true);
        PaymentLine.ReadIsolation := IsolationLevel::UpdLock;
        PaymentLine.CalcSums(Amount);
        Paid := PaymentLine.Amount;
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        if IsCardPayment(RefundLine) then
            PaymentLine.SetRange(Posted);
        PaymentLine.SetRange("Skip Posting", false);
        PaymentLine.CalcSums(Amount);
        if Paid > PaymentLine.Amount then
            exit(Paid - PaymentLine.Amount);
        exit(0);
    end;

    local procedure CheckRefundCoverage(Amount: Decimal; Covered: Decimal)
    var
        PaymentLine: Record "NPR Magento Payment Line";
        UncoveredErr: Label 'No active refund payment covers the remaining amount of %1. Check the %2 setting on the payment lines.', Comment = '%1 = uncovered refund amount, %2 = Skip Posting field caption';
    begin
        if Amount > Covered then
            Error(UncoveredErr, Amount - Covered, PaymentLine.FieldCaption("Skip Posting"));
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales Post Invoice Events", 'OnPostBalancingEntryOnBeforeGenJnlPostLine', '', false, false)]
    local procedure AllocateRefundBalance(var GenJnlLine: Record "Gen. Journal Line"; var SalesHeader: Record "Sales Header"; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line")
    var
        BalanceLine: Record "NPR Magento Payment Line";
        GiftPayment: Record "NPR Magento Payment Line";
        GiftAmount: Decimal;
        BalanceAmount: Decimal;
    begin
        if (GenJnlLine.Amount <= 0) or not IsDirectRefundDocument(SalesHeader) then
            exit;

        FilterDirectGiftRefunds(GiftPayment, Database::"Sales Cr.Memo Header", GenJnlLine."Document No.");
        GiftPayment.CalcSums(Amount);
        GiftAmount := GiftPayment.Amount;
        if GiftAmount > GenJnlLine.Amount then
            exit;
        if GiftAmount > 0 then
            GiftPayment.FindFirst();
        if GiftAmount = GenJnlLine.Amount then begin
            SetRefundAccount(GenJnlLine, GiftPayment);
            exit;
        end;

        if not FindRefundBalance(SalesHeader, GenJnlLine."Document No.", GiftAmount, BalanceLine) then begin
            if GiftAmount > 0 then
                CheckRefundCoverage(GenJnlLine.Amount, GiftAmount);
            exit;
        end;

        if BalanceLine."Payment Type" = BalanceLine."Payment Type"::Voucher then
            SetRefundAccount(GenJnlLine, BalanceLine)
        else begin
            if GiftAmount = 0 then begin
                GiftPayment.Reset();
                if not FindSourceGiftPayment(SalesHeader, BalanceLine, GiftPayment) then
                    exit;
            end;
            if UseAllocatedCard(SalesHeader, BalanceLine, GiftPayment) then
                SetRefundAccount(GenJnlLine, BalanceLine);
            if GiftAmount = 0 then
                exit;
        end;

        BalanceAmount := GenJnlLine.Amount - GiftAmount;
        BalanceAmount -= PostVoucherRefunds(GenJnlLine, BalanceLine, BalanceAmount, GenJnlPostLine);
        SetRefundBalanceAmount(GenJnlLine, BalanceAmount);
    end;

    local procedure FindRefundBalance(SalesHeader: Record "Sales Header"; CreditMemoNo: Code[20]; GiftAmount: Decimal; var BalanceLine: Record "NPR Magento Payment Line"): Boolean
    begin
        FilterRefundPayments(BalanceLine, Database::"Sales Cr.Memo Header", CreditMemoNo);
        if FindNonGiftRefund(BalanceLine) then
            exit(true);

        BalanceLine.Reset();
        FilterVoucherRefunds(BalanceLine, CreditMemoNo);
        if not BalanceLine.FindFirst() then
            exit(false);
        if GiftAmount = 0 then
            if not BalancedOnInvoiceGift(SalesHeader, BalanceLine) then
                exit(false);
        BalanceLine.TestField("Account Type", BalanceLine."Account Type"::"G/L Account");
        BalanceLine.TestField("Account No.");
        exit(true);
    end;

    local procedure SetRefundAccount(var GenJnlLine: Record "Gen. Journal Line"; PaymentLine: Record "NPR Magento Payment Line")
    begin
        if PaymentLine."Account Type" = PaymentLine."Account Type"::"Bank Account" then
            GenJnlLine."Bal. Account Type" := GenJnlLine."Bal. Account Type"::"Bank Account"
        else
            GenJnlLine."Bal. Account Type" := GenJnlLine."Bal. Account Type"::"G/L Account";
        GenJnlLine."Bal. Account No." := PaymentLine."Account No.";
    end;

    local procedure SetRefundBalanceAmount(var GenJnlLine: Record "Gen. Journal Line"; BalanceAmount: Decimal)
    var
        AppliesToDocNo: Code[20];
    begin
        AppliesToDocNo := GenJnlLine."Applies-to Doc. No.";
        GenJnlLine."Applies-to Doc. No." := '';
        GenJnlLine.Validate(Amount, BalanceAmount);
        GenJnlLine."Applies-to Doc. No." := AppliesToDocNo;
        GenJnlLine."Source Currency Amount" := GenJnlLine.Amount;
    end;

    local procedure BalancedOnInvoiceGift(SalesHeader: Record "Sales Header"; VoucherRefund: Record "NPR Magento Payment Line"): Boolean
    var
        SourceVoucher: Record "NPR Magento Payment Line";
        InvoiceGift: Record "NPR Magento Payment Line";
    begin
        if (SalesHeader."Bal. Account Type" <> SalesHeader."Bal. Account Type"::"G/L Account") or
           (SalesHeader."Bal. Account No." = '') or (SalesHeader."Applies-to Doc. No." <> '') or (SalesHeader."Applies-to ID" <> '') then
            exit(false);

        if SalesHeader.Correction then
            SourceVoucher := VoucherRefund
        else begin
            SourceVoucher.SetRange("Document Table No.", Database::"Sales Header");
            SourceVoucher.SetRange("Document Type", SalesHeader."Document Type");
            SourceVoucher.SetRange("Document No.", SalesHeader."No.");
            SourceVoucher.SetRange("Payment Type", SourceVoucher."Payment Type"::Voucher);
            SourceVoucher.SetRange("Source Table No.", Database::"NPR NpRv Voucher");
            SourceVoucher.SetRange(Posted, true);
            SourceVoucher.SetRange("Skip Posting", false);
            SourceVoucher.SetFilter(Amount, '>0');
            SourceVoucher.SetFilter("Payment ID", '<>%1', '');
            SourceVoucher.SetLoadFields("Payment ID", "Payment Type");
            if not SourceVoucher.FindFirst() then
                exit(false);
        end;

        if not FindInvoiceGift(SourceVoucher, InvoiceGift) then
            exit(false);
        exit(InvoiceGift."Account No." = SalesHeader."Bal. Account No.");
    end;

    local procedure FilterVoucherRefunds(var PaymentLine: Record "NPR Magento Payment Line"; CreditMemoNo: Code[20])
    begin
        FilterRefundPayments(PaymentLine, Database::"Sales Cr.Memo Header", CreditMemoNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::Voucher);
        PaymentLine.SetRange("Source Table No.", Database::"NPR NpRv Voucher");
    end;

    local procedure PostVoucherRefunds(GenJnlLine: Record "Gen. Journal Line"; BalanceLine: Record "NPR Magento Payment Line"; BalanceAmount: Decimal; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line") TotalAmount: Decimal
    var
        VoucherPayment: Record "NPR Magento Payment Line";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        RefundPosting: Codeunit "NPR Spfy Refund Posting";
        AmountLCY: Decimal;
    begin
        FilterVoucherRefunds(VoucherPayment, GenJnlLine."Document No.");
        if BalanceLine."Payment Type" = BalanceLine."Payment Type"::Voucher then begin
            VoucherPayment.SetFilter("Line No.", '<>%1', BalanceLine."Line No.");
            VoucherPayment.CalcSums(Amount);
            BalanceLine.TestField(Amount, BalanceAmount - VoucherPayment.Amount);
        end;
        if not VoucherPayment.FindSet() then
            exit(0);

        SalesCrMemoHeader.Get(GenJnlLine."Document No.");
        repeat
            VoucherPayment.TestField("Account Type", VoucherPayment."Account Type"::"G/L Account");
            VoucherPayment.TestField("Account No.");
            AmountLCY := VoucherPayment.AmountLCY(SalesCrMemoHeader."Currency Code", SalesCrMemoHeader."Currency Factor");
            RefundPosting.PostRefundJournalLine(SalesCrMemoHeader, GenJnlLine."Journal Template Name", VoucherPayment."Account No.", VoucherPayment.Amount, AmountLCY / VoucherPayment.Amount, VoucherPayment.Description, GenJnlPostLine);
            TotalAmount += VoucherPayment.Amount;
        until VoucherPayment.Next() = 0;
    end;

    local procedure UseAllocatedCard(SalesHeader: Record "Sales Header"; RefundPayment: Record "NPR Magento Payment Line"; GiftPayment: Record "NPR Magento Payment Line"): Boolean
    var
        Card: Record "NPR Magento Payment Line";
        InvoiceGift: Record "NPR Magento Payment Line";
    begin
        if (SalesHeader."Bal. Account Type" = RefundPayment."Account Type") and (SalesHeader."Bal. Account No." = RefundPayment."Account No.") then
            exit(false);
        if (SalesHeader."Bal. Account Type" = GiftPayment."Account Type") and (SalesHeader."Bal. Account No." = GiftPayment."Account No.") then
            exit((GiftPayment."Document Table No." = Database::"Sales Cr.Memo Header") or
                 (GiftPayment.Posted and (SalesHeader."Document Type" = SalesHeader."Document Type"::"Return Order")));
        if not IsCardPayment(RefundPayment) then
            exit(false);

        Card.SetRange("Document Table No.", Database::"Sales Header");
        Card.SetRange("Document Type", SalesHeader."Document Type");
        Card.SetRange("Document No.", SalesHeader."No.");
        Card.SetRange("Payment Type", Card."Payment Type"::"Payment Method");
        Card.SetRange("Source Table No.", Database::"Payment Method");
        Card.SetFilter("Payment Gateway Code", '<>%1', '');
        Card.SetRange("Account Type", SalesHeader."Bal. Account Type");
        Card.SetRange("Account No.", SalesHeader."Bal. Account No.");
        if not Card.IsEmpty() then begin
            FilterRefundPayments(Card, Database::"Sales Cr.Memo Header", RefundPayment."Document No.");
            exit(Card.IsEmpty());
        end;

        if GiftPayment."Document Table No." = Database::"Sales Invoice Header" then
            InvoiceGift := GiftPayment
        else
            if not FindInvoicePayment(GiftPayment."Payment ID", InvoiceGift) then
                exit(false);
        if not IsDirectGiftPayment(InvoiceGift) then
            exit(false);
        Card.SetRange("Document Table No.", Database::"Sales Invoice Header");
        Card.SetRange("Document Type", 0);
        Card.SetRange("Document No.", InvoiceGift."Document No.");
        exit(not Card.IsEmpty());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterFinalizePostingOnBeforeCommit', '', false, false)]
    local procedure PostGiftCardReversal(var SalesHeader: Record "Sales Header"; var SalesCrMemoHeader: Record "Sales Cr.Memo Header"; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        CustLedgerEntry: Record "Cust. Ledger Entry";
        RefundPosting: Codeunit "NPR Spfy Refund Posting";
        ExceedsBalanceErr: Label 'The Shopify gift card refund exceeds the remaining balance of credit memo %1.', Comment = '%1 = credit memo number';
    begin
        if (SalesCrMemoHeader."No." = '') or not IsDirectRefundDocument(SalesHeader) then
            exit;
        FilterDirectGiftRefunds(PaymentLine, Database::"Sales Cr.Memo Header", SalesCrMemoHeader."No.");
        if not PaymentLine.FindSet() then
            exit;

        CustLedgerEntry.SetRange("Customer No.", SalesCrMemoHeader."Bill-to Customer No.");
        CustLedgerEntry.SetRange("Document Type", CustLedgerEntry."Document Type"::"Credit Memo");
        CustLedgerEntry.SetRange("Document No.", SalesCrMemoHeader."No.");
        CustLedgerEntry.FindFirst();
        repeat
            PaymentLine.TestField("Account Type", PaymentLine."Account Type"::"G/L Account");
            PaymentLine.TestField("Account No.");
            PaymentLine.TestField("Source No.", PaymentLine."Account No.");
            CustLedgerEntry.CalcFields("Remaining Amount");
            if not SettledBySalesPosting(SalesHeader, CustLedgerEntry, PaymentLine) then begin
                if PaymentLine.Amount > Abs(CustLedgerEntry."Remaining Amount") then
                    Error(ExceedsBalanceErr, SalesCrMemoHeader."No.");
                RefundPosting.PostRefundJournalLine(SalesCrMemoHeader, CustLedgerEntry."Journal Templ. Name", PaymentLine."Account No.", PaymentLine.Amount, 0, PaymentLine.Description, GenJnlPostLine);
            end;
            PaymentLine.Posted := true;
            PaymentLine."Date Refunded" := SalesCrMemoHeader."Posting Date";
            PaymentLine.Modify();
        until PaymentLine.Next() = 0;
    end;

    local procedure IsDirectRefundDocument(SalesHeader: Record "Sales Header"): Boolean
    var
        Settlement: Record "NPR Spfy Refund Settlement";
    begin
        if not SalesHeader.IsCreditDocType() then
            exit(false);
        if SalesHeader."Document Type" = SalesHeader."Document Type"::"Return Order" then begin
            if not SalesHeader.Invoice then
                exit(false);
            exit(not Settlement.FindForSalesHeader(SalesHeader));
        end;
        exit(true);
    end;

    local procedure FindNonGiftRefund(var PaymentLine: Record "NPR Magento Payment Line"): Boolean
    begin
        PaymentLine.SetFilter("External Payment Type", '<>%1', _PaymentTypeTok);
        PaymentLine.SetFilter("Account No.", '<>%1', '');
        exit(PaymentLine.FindFirst());
    end;

    local procedure FilterDirectGiftRefunds(var PaymentLine: Record "NPR Magento Payment Line"; DocumentTableNo: Integer; DocumentNo: Code[20])
    begin
        FilterRefundPayments(PaymentLine, DocumentTableNo, DocumentNo);
        PaymentLine.SetRange("External Payment Type", _PaymentTypeTok);
        PaymentLine.SetRange("Source Table No.", Database::"G/L Account");
        PaymentLine.SetRange("Payment Gateway Code", '');
    end;

    local procedure FilterRefundPayments(var PaymentLine: Record "NPR Magento Payment Line"; DocumentTableNo: Integer; DocumentNo: Code[20])
    begin
        PaymentLine.SetRange("Document Table No.", DocumentTableNo);
        if DocumentTableNo in [Database::"Sales Invoice Header", Database::"Sales Cr.Memo Header"] then
            PaymentLine.SetRange("Document Type", 0);
        PaymentLine.SetRange("Document No.", DocumentNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::"Payment Method");
        PaymentLine.SetRange(Posted, false);
        PaymentLine.SetRange("Skip Posting", false);
        PaymentLine.SetRange("Date Refunded", 0D);
        PaymentLine.SetFilter(Amount, '>0');
    end;

    local procedure SettledBySalesPosting(SalesHeader: Record "Sales Header"; CustLedgerEntry: Record "Cust. Ledger Entry"; PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        Refund: Record "Cust. Ledger Entry";
    begin
        if CustLedgerEntry."Remaining Amount" <> 0 then
            exit(false);
        if (SalesHeader."Bal. Account Type" = SalesHeader."Bal. Account Type"::"G/L Account") and
           (SalesHeader."Bal. Account No." = PaymentLine."Account No.") then
            exit(true);
        Refund.SetRange("Customer No.", CustLedgerEntry."Customer No.");
        Refund.SetRange("Document Type", Refund."Document Type"::Refund);
        Refund.SetRange("Document No.", CustLedgerEntry."Document No.");
        Refund.SetRange("Bal. Account Type", Refund."Bal. Account Type"::"G/L Account");
        Refund.SetRange("Bal. Account No.", PaymentLine."Account No.");
        exit(not Refund.IsEmpty());
    end;
}
