codeunit 6151416 "NPR Magento Pmt. Mgt."
{
    TableNo = "NPR Magento Payment Line";

    trigger OnRun()
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PGInteractionLog: Record "NPR PG Interaction Log Entry";
        TempRequest: Record "NPR PG Payment Request" temporary;
        TempResponse: Record "NPR PG Payment Response" temporary;
        LogMgt: Codeunit "NPR PG Interactions Log Mgt.";
        TryCapturePayment: Codeunit "NPR PG Try Capture Payment";
        TryRefundPayment: Codeunit "NPR PG Try Refund Payment";
        TryCancelPayment: Codeunit "NPR PG Try Cancel Payment";
        Success: Boolean;
        NotInitialized: Label 'Codeunit 6151416 wasn''t initialized properly. This is a programming bug, not a user error. Please contact system vendor.';
    begin
        if (not (_PaymentEventType in [_PaymentEventType::Capture, _PaymentEventType::Refund, _PaymentEventType::Cancel])) then
            Error(NotInitialized);

        case _PaymentEventType of
            _PaymentEventType::Capture:
                LogMgt.LogCaptureStart(PGInteractionLog, Rec.SystemId);
            _PaymentEventType::Refund:
                LogMgt.LogRefundStart(PGInteractionLog, Rec.SystemId);
            _PaymentEventType::Cancel:
                LogMgt.LogCancelStart(PGInteractionLog, Rec.SystemId);
        end;

        Commit();

        PaymentLine := Rec;

        PaymentLine.ToRequest(TempRequest);

        ClearLastError();
        case _PaymentEventType of
            _PaymentEventType::Capture:
                begin
                    TryCapturePayment.SetParameters(TempRequest, TempResponse);
                    Success := TryCapturePayment.Run(PaymentLine);
                    TryCapturePayment.GetParameters(TempRequest, TempResponse);
                end;
            _PaymentEventType::Refund:
                begin
                    TryRefundPayment.SetParameters(TempRequest, TempResponse);
                    Success := TryRefundPayment.Run(PaymentLine);
                    TryRefundPayment.GetParameters(TempRequest, TempResponse);
                end;
            _PaymentEventType::Cancel:
                begin
                    TryCancelPayment.SetParameters(TempRequest, TempResponse);
                    Success := TryCancelPayment.Run(PaymentLine);
                    TryCancelPayment.GetParameters(TempRequest, TempResponse);
                end;
        end;

        LogMgt.LogOperationFinished(PGInteractionLog, TempRequest, TempResponse, Success, GetLastErrorText());

        Commit();

        PaymentLine.Find();
        UpdatePaymentLineWithEventResponse(PaymentLine, _PaymentEventType, TempResponse);
        Rec := PaymentLine;

        if (not Success) then
            Error(ErrorDuringOperationErr, GetLastErrorText());
    end;

    internal procedure UpdatePaymentLineWithEventResponse(var PaymentLine: Record "NPR Magento Payment Line"; PaymentEventType: Option; Response: Record "NPR PG Payment Response")
    var
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
#endif
        PrevRec: Text;
    begin
        PrevRec := Format(PaymentLine);

        if (Response."Response Success") then
            case PaymentEventType of
                _PaymentEventType::Capture:
                    begin
                        if (Response."Response Operation Id" <> '') then
#pragma warning disable AA0139
                            PaymentLine."Charge ID" := Response."Response Operation Id";
#pragma warning restore AA0139
                        case Response."Reported Operation Status" of
                            Response."Reported Operation Status"::Unknown,   //for backwards compatibility
                            Response."Reported Operation Status"::Success:
                                begin
                                    PaymentLine."Date Captured" := Today();
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
                                    EcomSalesDocProcess.UpdateSalesDocPaymentLineCaptureInformation(PaymentLine);
#endif
                                end;
                            Response."Reported Operation Status"::Pending:
                                PaymentLine."Capture Requested" := true;
                        end;
                    end;

                _PaymentEventType::Refund:
                    case Response."Reported Operation Status" of
                        Response."Reported Operation Status"::Unknown,   //for backwards compatibility
                        Response."Reported Operation Status"::Success:
                            PaymentLine."Date Refunded" := Today();
                        Response."Reported Operation Status"::Pending:
                            PaymentLine."Refund Requested" := true;
                    end;

                _PaymentEventType::Cancel:
                    begin
                        PaymentLine."Date Canceled" := Today();
                        if PaymentLine."Date Captured" = 0D then begin
                            PaymentLine.Amount := 0;
                            PaymentLine."Requested Amount" := PaymentLine.Amount;
                        end;
                    end;
            end;

        OnAfterProcessingPaymentLine(PaymentLine, PaymentEventType, Response);
        if (PrevRec <> Format(PaymentLine)) then
            PaymentLine.Modify(true);

        Commit();
    end;

    var
        _PaymentEventType: Option " ",Capture,Refund,Cancel;
        Text000: Label 'Error during Payment Capture:\%1', Comment = '%1 = error message';
        Text004: Label 'You may not invoice more than the paid amount %1.', Comment = '%1 = Paid Amount';
        Text005: Label 'Error during Payment Refund:\%1', Comment = '%1 = error message';
        Text006: Label 'Document not Found';
        ErrorDuringOperationErr: Label 'An error occurred during the payment operation. Error message:\\%1', Comment = '%1 = error message';

    procedure SetProcessingOptions(PaymentEventTypeIn: Option " ",Capture,Refund,Cancel)
    begin
        _PaymentEventType := PaymentEventTypeIn;
    end;

    #region Base app subscribers
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Copy Document Mgt.", 'OnAfterCopySalesDocument', '', true, true)]
    local procedure CopySalesDoc(FromDocumentType: Option; FromDocumentNo: Code[20]; IncludeHeader: Boolean; var ToSalesHeader: Record "Sales Header")
    begin
        if not IncludeHeader then
            exit;
        if not ToSalesHeader.IsCreditDocType() then
            exit;

        CopyRefundPaymentLines("Sales Document Type From".FromInteger(FromDocumentType), FromDocumentNo, ToSalesHeader);
    end;

    internal procedure CopyRefundPaymentLines(FromDocumentType: Enum "Sales Document Type From"; FromDocumentNo: Code[20]; var ToSalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentLine2: Record "NPR Magento Payment Line";
        PaymentLineBal: Record "NPR Magento Payment Line";
        DirectGiftCards: Codeunit "NPR Spfy Direct Gift Card Mgt.";
        BalanceLineFound: Boolean;
    begin
        case FromDocumentType of
            "Sales Document Type From"::Order:
                begin
                    PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
                    PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Order);
                    PaymentLine.SetRange("Document No.", FromDocumentNo);
                end;
            "Sales Document Type From"::Invoice:
                begin
                    PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
                    PaymentLine.SetRange("Document Type", PaymentLine."Document Type"::Invoice);
                    PaymentLine.SetRange("Document No.", FromDocumentNo);
                end;
            "Sales Document Type From"::"Posted Invoice":
                begin
                    PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
                    PaymentLine.SetRange("Document Type", 0);
                    PaymentLine.SetRange("Document No.", FromDocumentNo);
                end;
            else
                exit;
        end;
        if PaymentLine.IsEmpty() then
            exit;

        PaymentLine.FindSet();
        repeat
            if PaymentLine2.Get(Database::"Sales Header", ToSalesHeader."Document Type", ToSalesHeader."No.", PaymentLine."Line No.") then
                PaymentLine2.Delete();
            PaymentLine2.Init();
            PaymentLine2 := PaymentLine;
            PaymentLine2."Document Table No." := Database::"Sales Header";
            PaymentLine2."Document Type" := ToSalesHeader."Document Type";
            PaymentLine2."Document No." := ToSalesHeader."No.";
            PaymentLine2.Posted := false;
            PaymentLine2."Last Amount" := 0;
            PaymentLine2."Posting Date" := ToSalesHeader."Posting Date";
            // Capture webhooks and the reset action skip credit documents, so an inherited in-flight capture would never clear.
            if IsCaptureInFlight(PaymentLine) then begin
                PaymentLine2."Capture Requested" := false;
                PaymentLine2."Charge ID" := '';
            end;
            PaymentLine2.Insert(true);
            if not BalanceLineFound then
                case PaymentLine."Payment Type" of
                    PaymentLine."Payment Type"::"Payment Method":
                        if (PaymentLine."Account No." <> '') and (PaymentLine.Amount <> 0) then begin
                            PaymentLineBal := PaymentLine;
                            //We always prefere to make the refund agains a payment method insted of a voucher.
                            BalanceLineFound := true;
                        end;
                    PaymentLine."Payment Type"::Voucher:
                        if (PaymentLine."Account No." <> '') and (PaymentLine.Amount <> 0) then
                            PaymentLineBal := PaymentLine;
                end
            else
                DirectGiftCards.PreferNonGiftRefund(PaymentLineBal, PaymentLine);
        until PaymentLine.Next() = 0;

        if (ToSalesHeader."Applies-to Doc. No." <> '') or (ToSalesHeader."Applies-to ID" <> '') then
            exit;

        ToSalesHeader.Validate("Payment Method Code");
        if PaymentLineBal."Account No." <> '' then begin
            ToSalesHeader."Bal. Account Type" := PaymentLineBal."Account Type";
            ToSalesHeader."Bal. Account No." := PaymentLineBal."Account No.";
        end;
        ToSalesHeader.Modify(true);
    end;

    [EventSubscriber(ObjectType::Table, Database::"Sales Header", 'OnAfterDeleteEvent', '', true, true)]
    local procedure SalesHeaderOnDelete(var Rec: Record "Sales Header"; RunTrigger: Boolean)
    var
        PaymentLine: Record "NPR Magento Payment Line";
        MagentoPmtAdyenMgt: Codeunit "NPR Magento Pmt. Adyen Mgt.";
        NPLoyaltyDiscountHandler: Codeunit "NPR NPLoyalty Discount Handler";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
    begin
        if Rec.IsTemporary then
            exit;
        if not HasMagentoPayment(Database::"Sales Header", Rec."Document Type", Rec."No.", PaymentLine) then
            exit;

        // Posting deletes the order without RunTrigger; its invoice copies already carry the billing event ids.
        if RunTrigger then
            if not Rec.IsCreditDocType() then begin
                PaymentLine.FindSet();
                repeat
                    SpfyPaymentGatewayHdlr.KeepBillingEventIds(PaymentLine);
                    MagentoPmtAdyenMgt.CheckUnproccesedWebhook(PaymentLine);
                    if not NPLoyaltyDiscountHandler.IsLoyaltyPointsPaymentLine(PaymentLine."Payment Gateway Code") then
                        CancelPaymentLine(PaymentLine);
                    MagentoPmtAdyenMgt.SetShowCancelMsg(false);
                    MagentoPmtAdyenMgt.CancelPayByLink(PaymentLine);
                until PaymentLine.Next() = 0;
            end;

        PaymentLine.DeleteAll(true);
    end;
    #endregion

    #region Helper functions
    local procedure CheckPayment(var SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        HasPoints: Boolean;
        PaymentAmt: Decimal;
        PointsPaymentAmount: Decimal;
        TotalAmountInclVAT: Decimal;
    begin
        if HasAllowAdjustAmount(SalesHeader) then
            exit;

        HasPoints := HasMagentoPaymentPoints(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        if HasPoints then
            PointsPaymentAmount := GetPointsPaymentsAmount(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");

        TotalAmountInclVAT := GetTotalAmountInclVat(SalesHeader);
        if HasPoints then
            TotalAmountInclVAT += PointsPaymentAmount;
        SalesHeader.CalcFields("NPR Magento Payment Amount");
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetFilter(Amount, '<>%1', 0);
        PaymentLine.CalcSums(Amount);
        PaymentAmt := PaymentLine.Amount;

        PaymentLine.SetRange(Amount);
        PaymentLine.SetFilter("Last Amount", '<>%1', 0);
        if PaymentLine.FindSet() then
            repeat
                if not LastPostingDocExists(PaymentLine) then
                    PaymentAmt += PaymentLine."Last Amount";
            until PaymentLine.Next() = 0;
        if PaymentAmt < TotalAmountInclVAT then
            Error(Text004, PaymentAmt);

        CheckIfTotalPaymentWhenVoucherInUse(SalesHeader, PaymentAmt, TotalAmountInclVAT);
        CheckIfTotalPaymentWhenPointsInUse(SalesHeader, PaymentAmt, TotalAmountInclVAT);
        CheckIfTotalPaymentWhenMixedPaymentAndRefund(SalesHeader, PaymentAmt, TotalAmountInclVAT);
        OnCheckPayment(SalesHeader);
    end;

    internal procedure OpenMagentPaymentLinesFromSalesHeader(SalesHeade: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document No.", SalesHeade."No.");
        PaymentLine.SetRange("Document Type", SalesHeade."Document Type");
        Page.Run(0, PaymentLine);
    end;

    internal procedure OpenMagentPaymentLinesFromSalesCreditMemoHeader(SalesCrMemoHeader: Record "Sales Cr.Memo Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        PaymentLine.SetRange("Document No.", SalesCrMemoHeader."No.");
        Page.Run(0, PaymentLine);
    end;

    local procedure HasAllowAdjustAmount(SalesHeader: Record "Sales Header"): Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetRange("Allow Adjust Amount", true);
        exit(not PaymentLine.IsEmpty());
    end;

    local procedure HasMagentoPayment(DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20]): Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        exit(HasMagentoPayment(DocTableNo, DocType, DocNo, PaymentLine));
    end;

    internal procedure HasMagentoPayment(DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20]; var PaymentLine: Record "NPR Magento Payment Line"): Boolean
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", DocTableNo);
        PaymentLine.SetRange("Document Type", DocType);
        PaymentLine.SetRange("Document No.", DocNo);
        exit(not PaymentLine.IsEmpty());
    end;

    local procedure HasOpenEntry(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        if (PaymentLine."Document Table No." <> Database::"Sales Invoice Header") or (PaymentLine."Document No." = '') then
            exit(false);
        if not SalesInvHeader.Get(PaymentLine."Document No.") then
            exit(false);

        CustLedgerEntry.SetCurrentKey("Customer No.", Open, Positive, "Due Date", "Currency Code");
        CustLedgerEntry.SetRange("Customer No.", SalesInvHeader."Bill-to Customer No.");
        CustLedgerEntry.SetRange(Open, true);
        CustLedgerEntry.SetRange(Positive, PaymentLine.Amount >= 0);
        CustLedgerEntry.SetRange("Document No.", SalesInvHeader."No.");
        exit(not CustLedgerEntry.IsEmpty());
    end;

    local procedure LastPostingDocExists(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        SalesInvHeader: Record "Sales Invoice Header";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
    begin
        if PaymentLine."Last Posting No." = '' then
            exit(false);
        if PaymentLine."Document Table No." <> Database::"Sales Header" then
            exit(false);

        case PaymentLine."Document Type" of
            PaymentLine."Document Type"::Order, PaymentLine."Document Type"::Invoice:
                exit(SalesInvHeader.Get(PaymentLine."Last Posting No."));
            PaymentLine."Document Type"::"Return Order", PaymentLine."Document Type"::"Credit Memo":
                exit(SalesCrMemoHeader.Get(PaymentLine."Last Posting No."));
        end;

        exit(false);
    end;

    local procedure GetTotalAmountInclVat(var SalesHeader: Record "Sales Header") TotalAmountInclVAT: Decimal
    var
        GeneralLedgerSetup: Record "General Ledger Setup";
        TempSalesLine: Record "Sales Line" temporary;
        TempVATAmountLine: Record "VAT Amount Line" temporary;
        SalesPost: Codeunit "Sales-Post";
    begin
        Clear(TempSalesLine);
        Clear(SalesPost);
        TempVATAmountLine.DeleteAll();
        TempSalesLine.DeleteAll();
        SalesPost.GetSalesLines(SalesHeader, TempSalesLine, 1);
        TempSalesLine.CalcVATAmountLines(1, SalesHeader, TempSalesLine, TempVATAmountLine);
        TempSalesLine.UpdateVATOnLines(1, SalesHeader, TempSalesLine, TempVATAmountLine);
        TotalAmountInclVAT := TempVATAmountLine.GetTotalAmountInclVAT();
        GeneralLedgerSetup.Get();
        TotalAmountInclVAT := Round(TotalAmountInclVAT, GeneralLedgerSetup."Amount Rounding Precision");
        exit(TotalAmountInclVAT);
    end;

    internal procedure ShowDocumentCard(PaymentLine: Record "NPR Magento Payment Line")
    var
        PageMgt: Codeunit "Page Management";
        RecRef: RecordRef;
    begin
        if not SetDocumentRecRef(PaymentLine, RecRef) then begin
            Message(Text006);
            exit;
        end;

        PageMgt.PageRun(RecRef);
    end;

    local procedure SetDocumentRecRef(PaymentLine: Record "NPR Magento Payment Line"; var RecRef: RecordRef): Boolean
    var
        FieldRef: FieldRef;
        KeyRef: KeyRef;
    begin
        Clear(RecRef);
        RecRef.Open(PaymentLine."Document Table No.");
        KeyRef := RecRef.KeyIndex(1);
        case KeyRef.FieldCount of
            1:
                begin
                    FieldRef := KeyRef.FieldIndex(1);
                    FieldRef.SetRange(PaymentLine."Document No.");
                end;
            2:
                begin
                    FieldRef := KeyRef.FieldIndex(1);
                    FieldRef.SetRange(PaymentLine."Document Type");
                    FieldRef := KeyRef.FieldIndex(2);
                    FieldRef.SetRange(PaymentLine."Document No.");
                end;
            else
                exit(false);
        end;

        exit(RecRef.FindFirst());
    end;

    local procedure AdjustPaymentAmount(var SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        AdjustmentAmt: Decimal;
        TotalAmountInclVAT: Decimal;
    begin
        if not HasAllowAdjustAmount(SalesHeader) then
            exit;

        TotalAmountInclVAT := GetTotalAmountInclVat(SalesHeader);
        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document Type", SalesHeader."Document Type");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.CalcSums(Amount);
        if PaymentLine.Amount >= TotalAmountInclVAT then
            exit;

        AdjustmentAmt := TotalAmountInclVAT - PaymentLine.Amount;

        PaymentLine.SetRange("Allow Adjust Amount", true);
        PaymentLine.FindFirst();
        PaymentLine.SetAmountKeepingStoreCurrency(PaymentLine.Amount + AdjustmentAmt);
        PaymentLine.Modify();
    end;

    internal procedure GetMagentoPaymentLineLastLineNo(TableNo: Integer; SalesDocumentType: Enum "Sales Document Type"; SalesDocumentNo: Code[20]) LastLineNo: Integer;
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        MagentoPaymentLine.Reset();
        MagentoPaymentLine.SetRange("Document Table No.", TableNo);
        MagentoPaymentLine.SetRange("Document Type", SalesDocumentType);
        MagentoPaymentLine.SetRange("Document No.", SalesDocumentNo);
        MagentoPaymentLine.SetLoadFields("Document Table No.", "Document Type", "Document Table No.", "Line No.");
        if not MagentoPaymentLine.FindLast() then
            exit;

        LastLineNo := MagentoPaymentLine."Line No."
    end;
    #endregion

    #region Sales Doc posting
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterPostSalesLines', '', true, false)]
    local procedure InsertRefundPaymentLinesSalesCrMemo(var SalesHeader: Record "Sales Header")
    begin
        if not SalesHeader.IsCreditDocType() then
            exit;
        if (not SalesHeader.Invoice) and (SalesHeader."Document Type" = SalesHeader."Document Type"::"Return Order") then
            exit;

        InsertRefundPaymentLines(SalesHeader);
    end;

    local procedure InsertRefundPaymentLines(var SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentLine2: Record "NPR Magento Payment Line";
        DirectGiftCards: Codeunit "NPR Spfy Direct Gift Card Mgt.";
        NoSeriesLine: Record "No. Series Line";
#IF NOT (BC17 OR BC18 OR BC19 OR BC20 OR BC21 OR BC22 OR BC23)
        NoSeriesMgt: Codeunit "No. Series";
#ELSE
        NoSeriesMgt: Codeunit NoSeriesManagement;
#ENDIF
#IF NOT BC17
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
#ENDIF
        OutstandingAmt: Decimal;
        RefundAmt: Decimal;
        PointsPaymentAmount: Decimal;
        TotalAmountInclVAT: Decimal;
        HasPoints: Boolean;
        DocNo: Code[20];
    begin
        if not HasMagentoPayment(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.", PaymentLine) then
            exit;

        HasPoints := HasMagentoPaymentPoints(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        if HasPoints then
            PointsPaymentAmount := GetPointsPaymentsAmount(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");

        TotalAmountInclVAT := GetTotalAmountInclVat(SalesHeader);

        if HasPoints then
            TotalAmountInclVAT += PointsPaymentAmount;
        DocNo := SalesHeader."Posting No.";
        if DocNo = '' then begin
#IF NOT (BC17 OR BC18 OR BC19 OR BC20 OR BC21 OR BC22 OR BC23)
            NoSeriesMgt.GetNoSeriesLine(NoSeriesLine, SalesHeader."Posting No. Series", 0D, false);
#ELSE
            NoSeriesMgt.SetNoSeriesLineFilter(NoSeriesLine, SalesHeader."Posting No. Series", 0D);
            NoSeriesLine.FindLast();
#ENDIF
            DocNo := NoSeriesLine."Last No. Used";
        end;

        RefundAmt := 0;
        PaymentLine.SetRange(Posted, false);
        PaymentLine.SetFilter(Amount, '<>%1', 0);
        if PaymentLine.FindSet(true) then
            repeat
                if PaymentLine."Skip Posting" then
                    if DirectGiftCards.ExcludeSkippedPaymentFromRefund(SalesHeader, PaymentLine) then
                        continue;
                if not LastPostingDocExists(PaymentLine) then begin
                    PaymentLine.SetAmountKeepingStoreCurrency(PaymentLine.Amount + PaymentLine."Last Amount");
                    PaymentLine."Last Amount" := 0;
                    PaymentLine."Last Posting No." := '';
                end;
                if PaymentLine2.Get(Database::"Sales Cr.Memo Header", 0, DocNo, PaymentLine."Line No.") then
                    PaymentLine2.Delete();
                PaymentLine2.Init();
                PaymentLine2 := PaymentLine;
                PaymentLine2."Document Table No." := Database::"Sales Cr.Memo Header";
                PaymentLine2."Document Type" := Enum::"Sales Document Type".FromInteger(0);
                PaymentLine2."Document No." := DocNo;
                PaymentLine2."Posting Date" := SalesHeader."Posting Date";
                PaymentLine2.Insert();
#IF NOT BC17
                SpfyAssignedIDMgt.CopyAssignedShopifyID(PaymentLine.RecordId(), PaymentLine2.RecordId(), "NPR Spfy ID Type"::"Entry ID");
#ENDIF

                OutstandingAmt := TotalAmountInclVAT - RefundAmt;
                if (PaymentLine."Payment Type" = PaymentLine."Payment Type"::"Payment Method") and (PaymentLine.Amount > OutstandingAmt) then begin
                    PaymentLine2.Amount := OutstandingAmt;
                    MoveStoreCurrencyShare(PaymentLine, PaymentLine2);
                    PaymentLine2.Modify();
                    PaymentLine.Amount := PaymentLine.Amount - OutstandingAmt;
                end else begin
                    PaymentLine.Amount := 0;
                    PaymentLine."Amount (Store Currency)" := 0;
                end;
                PaymentLine."Last Amount" := PaymentLine2.Amount;
                PaymentLine."Last Posting No." := DocNo;
                PaymentLine.Posted := PaymentLine.Amount = 0;
                PaymentLine.Modify();

                RefundAmt += PaymentLine2.Amount;
            until (PaymentLine.Next() = 0) or (RefundAmt = TotalAmountInclVAT);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterPostSalesLines', '', true, false)]
    local procedure InsertPaymentLinesSalesInvoice(var SalesHeader: Record "Sales Header")
    begin
        if not (SalesHeader."Document Type" in [SalesHeader."Document Type"::Order, SalesHeader."Document Type"::Invoice]) then
            exit;
        if (not SalesHeader.Invoice) and (SalesHeader."Document Type" = SalesHeader."Document Type"::Order) then
            exit;
        AdjustPaymentAmount(SalesHeader);
        InsertPaymentLines(SalesHeader);
    end;

    local procedure InsertPaymentLines(var SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        NoSeriesLine: Record "No. Series Line";
#IF NOT (BC17 OR BC18 OR BC19 OR BC20 OR BC21 OR BC22 OR BC23)
        NoSeriesMgt: Codeunit "No. Series";
#ELSE
        NoSeriesMgt: Codeunit NoSeriesManagement;
#ENDIF
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        PaymentAmt: Decimal;
        PointsPaymentAmount: Decimal;
        TotalAmountInclVAT: Decimal;
        RefundPaymentsAmount: Decimal;
        DocNo: Code[20];
        HasVouchers: Boolean;
        HasPoints: Boolean;
        HasPaymentsAndRefunds: Boolean;
        SplitVouchers: Boolean;
        StopWhenCovered: Boolean;
    begin
        if not HasMagentoPayment(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.", PaymentLine) then
            exit;

        HasVouchers := HasMagentoPaymentVouchers(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        HasPaymentsAndRefunds := HasMagentoPaymentsAndRefunds(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        HasPoints := HasMagentoPaymentPoints(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");

        if HasPoints then
            PointsPaymentAmount := GetPointsPaymentsAmount(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");

        TotalAmountInclVAT := GetTotalAmountInclVat(SalesHeader);

        if HasPoints then
            TotalAmountInclVAT += PointsPaymentAmount;

        if HasPaymentsAndRefunds then
            RefundPaymentsAmount := GetRefundPaymentsAmount(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");

        DocNo := SalesHeader."Posting No.";
        if DocNo = '' then begin
#IF NOT (BC17 OR BC18 OR BC19 OR BC20 OR BC21 OR BC22 OR BC23)
            NoSeriesMgt.GetNoSeriesLine(NoSeriesLine, SalesHeader."Posting No. Series", 0D, false);
#ELSE
            NoSeriesMgt.SetNoSeriesLineFilter(NoSeriesLine, SalesHeader."Posting No. Series", 0D);
            NoSeriesLine.FindLast();
#ENDIF
            DocNo := NoSeriesLine."Last No. Used";
        end;

        // Vouchers that cannot keep a remainder are moved whole, so the document must be posted in full (see CheckIfTotalPaymentWhenVoucherInUse).
        if HasVouchers then
            SplitVouchers := VoucherPaymentsAllowPartialPosting(SalesHeader);
        StopWhenCovered := not HasPaymentsAndRefunds and (SplitVouchers or not HasVouchers);

        PaymentAmt := 0;
        PaymentLine.SetFilter(Amount, '<>%1', 0);
        if SplitVouchers then begin
            // Vouchers pay for the invoice first. Card and PSP payments cover the rest.
            PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::Voucher);
            MovePaymentLinesToInvoice(PaymentLine, SalesHeader, DocNo, TotalAmountInclVAT, RefundPaymentsAmount, true, StopWhenCovered, PaymentAmt);
            PaymentLine.SetFilter("Payment Type", '<>%1', PaymentLine."Payment Type"::Voucher);
        end;
        MovePaymentLinesToInvoice(PaymentLine, SalesHeader, DocNo, TotalAmountInclVAT, RefundPaymentsAmount, SplitVouchers, StopWhenCovered, PaymentAmt);

        // Each voucher is redeemed for its share of this invoice only, so this must run after the split.
        NpRvSalesDocMgt.PostInvoiceVoucherPayments(SalesHeader, DocNo);
    end;

    local procedure MovePaymentLinesToInvoice(var PaymentLine: Record "NPR Magento Payment Line"; SalesHeader: Record "Sales Header"; DocNo: Code[20]; TotalAmountInclVAT: Decimal; RefundPaymentsAmount: Decimal; SplitVouchers: Boolean; StopWhenCovered: Boolean; var PaymentAmt: Decimal)
    var
        PaymentLine2: Record "NPR Magento Payment Line";
#IF NOT BC17
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
#ENDIF
        LogMgt: Codeunit "NPR PG Interactions Log Mgt.";
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
        OutstandingAmt: Decimal;
        SplitLine: Boolean;
    begin
        if StopWhenCovered and (PaymentAmt = TotalAmountInclVAT) then
            exit;
        if PaymentLine.FindSet(true) then
            repeat
                if not LastPostingDocExists(PaymentLine) then begin
                    PaymentLine.SetAmountKeepingStoreCurrency(PaymentLine.Amount + PaymentLine."Last Amount");
                    PaymentLine."Last Amount" := 0;
                    PaymentLine."Last Posting No." := '';
                end;
                if PaymentLine2.Get(Database::"Sales Invoice Header", 0, DocNo, PaymentLine."Line No.") then
                    PaymentLine2.Delete();
                SpfyPaymentGatewayHdlr.TakeOverKeptBillingEventIds(PaymentLine);
                PaymentLine2.Init();
                PaymentLine2 := PaymentLine;
                PaymentLine2."Document Table No." := Database::"Sales Invoice Header";
                PaymentLine2."Document Type" := Enum::"Sales Document Type".FromInteger(0);
                PaymentLine2."Document No." := DocNo;
                PaymentLine2."Posting Date" := SalesHeader."Posting Date";
                PaymentLine2.Insert();
#if not BC17
                SpfyAssignedIDMgt.CopyAssignedShopifyID(PaymentLine.RecordId(), PaymentLine2.RecordId(), "NPR Spfy ID Type"::"Entry ID");
#endif
                // The open capture log follows the posted copy, so it survives a later delete of the order.
                if IsCaptureInFlight(PaymentLine) then
                    LogMgt.MoveOpenCaptureLog(PaymentLine.SystemId, PaymentLine2.SystemId);

                OutstandingAmt := TotalAmountInclVAT - PaymentAmt;
                SplitLine := PaymentLine."Payment Type" = PaymentLine."Payment Type"::"Payment Method";
                if SplitVouchers and (PaymentLine."Payment Type" = PaymentLine."Payment Type"::Voucher) then
                    SplitLine := true;
                if SplitLine and (PaymentLine.Amount > OutstandingAmt + RefundPaymentsAmount) then begin
                    PaymentLine2.Amount := OutstandingAmt + RefundPaymentsAmount;
                    PaymentLine2."Requested Amount" := PaymentLine2.Amount;
                    MoveStoreCurrencyShare(PaymentLine, PaymentLine2);
                    PaymentLine2."Requested Amt. (Store Curr.)" := PaymentLine2."Amount (Store Currency)";
                    PaymentLine2.Modify();

                    PaymentLine.Amount := PaymentLine.Amount - OutstandingAmt;
                end else begin
                    PaymentLine.Amount := 0;
#if not BC17
                    PaymentLine."Amount (Store Currency)" := 0;
#endif
                end;
                PaymentLine."Requested Amount" := PositiveOrZero(PaymentLine."Requested Amount" - PaymentLine2.Amount);
#if not BC17
                PaymentLine."Requested Amt. (Store Curr.)" := PositiveOrZero(PaymentLine."Requested Amt. (Store Curr.)" - PaymentLine2."Amount (Store Currency)");
#endif
                PaymentLine."Last Amount" := PaymentLine2.Amount;
                PaymentLine."Last Posting No." := DocNo;
                PaymentLine.Modify();

                PaymentAmt += PaymentLine2.Amount;
            until (PaymentLine.Next() = 0) or (StopWhenCovered and (PaymentAmt = TotalAmountInclVAT));
    end;

    /// <summary>
    /// Gives the posted copy the same share of the store currency amount as it has of the amount, and leaves the rest on the document's payment line. Call it before the document line's Amount is reduced.
    /// </summary>
    local procedure MoveStoreCurrencyShare(var PaymentLine: Record "NPR Magento Payment Line"; var PostedPaymentLine: Record "NPR Magento Payment Line")
    begin
        PostedPaymentLine."Amount (Store Currency)" := PaymentLine.RoundStoreCurrencyAmount(PaymentLine."Amount (Store Currency)" / PaymentLine.Amount * PostedPaymentLine.Amount);
        if PostedPaymentLine."Amount (Store Currency)" > PaymentLine."Amount (Store Currency)" then
            PostedPaymentLine."Amount (Store Currency)" := PaymentLine."Amount (Store Currency)";
        PaymentLine."Amount (Store Currency)" := PaymentLine."Amount (Store Currency)" - PostedPaymentLine."Amount (Store Currency)";
    end;

    local procedure PositiveOrZero(AmountIn: Decimal): Decimal
    begin
        if AmountIn > 0 then
            exit(AmountIn);
        exit(0);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnBeforePostSalesDoc', '', true, true)]
    local procedure Cu80OnBeforePostSalesInvoice(var SalesHeader: Record "Sales Header")
    begin
        if not HasMagentoPayment(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.") then
            exit;
        case SalesHeader."Document Type" of
            SalesHeader."Document Type"::Invoice:
                begin
                    SalesHeader."Bal. Account No." := '';
                    CheckPayment(SalesHeader);
                end;
            SalesHeader."Document Type"::Order:
                begin
                    if not SalesHeader.Invoice then
                        exit;
                    SalesHeader."Bal. Account No." := '';
                    CheckPayment(SalesHeader);
                end;
            SalesHeader."Document Type"::"Return Order":
                begin
                    if not SalesHeader.Invoice then
                        exit;
                    CheckPayment(SalesHeader);
                end;
            SalesHeader."Document Type"::"Credit Memo":
                CheckPayment(SalesHeader);
        end;
    end;
    #endregion

    #region Posting payment lines
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterPostSalesDoc', '', true, true)]
    local procedure Cu80OnAfterPostSalesInvoice(var SalesHeader: Record "Sales Header"; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line"; SalesInvHdrNo: Code[20])
    var
        PaymentLinesToCaptureFound: Boolean;
    begin
        if SalesInvHdrNo = '' then
            exit;

        if CaptureSalesInvoice(SalesInvHdrNo) then
            Commit();

#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
        RegisterEcomBillingAfterCapture(SalesInvHdrNo);
#endif

        OnAfterCaptureSalesInvoice(SalesInvHdrNo, PaymentLinesToCaptureFound);
        if PaymentLinesToCaptureFound then
            Commit();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterFinalizePostingOnBeforeCommit', '', true, true)]
    local procedure Cu80OnAfterFinalizePostingOnBeforeCommit(var SalesHeader: Record "Sales Header";
                                                             var SalesShipmentHeader: Record "Sales Shipment Header";
                                                             var SalesInvoiceHeader: Record "Sales Invoice Header";
                                                             var SalesCrMemoHeader: Record "Sales Cr.Memo Header";
                                                             var ReturnReceiptHeader: Record "Return Receipt Header";
                                                             var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line";
                                                             WhseReceive: Boolean;
                                                             WhseShip: Boolean)
    begin
        if SalesInvoiceHeader."No." = '' then
            exit;

        PostMagentoPaymentV2(SalesHeader, SalesInvoiceHeader);
    end;

    [Obsolete('Not used. Use function PostMagentoPaymentV2 instead', '2024-09-29')]
    local procedure PostMagentoPayment(var SalesHeader: Record "Sales Header"; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line"; SalesInvHdrNo: Code[20])
    var
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        if not HasMagentoPayment(Database::"Sales Invoice Header", Enum::"Sales Document Type".FromInteger(0), SalesInvHdrNo) then
            exit;

        SalesInvHeader.Get(SalesInvHdrNo);
        SalesInvHeader.CalcFields("Amount Including VAT");
        PostPaymentLines(SalesHeader, SalesInvHeader."No.", GenJnlPostLine);
        Commit();

        CaptureSalesInvoice(SalesInvHeader);
        Commit();

        OnAfterPostMagentoPayment(SalesInvHeader);
    end;

    local procedure PostMagentoPaymentV2(var SalesHeader: Record "Sales Header"; var SalesInvoiceHeader: Record "Sales Invoice Header")
    begin
        if not HasMagentoPayment(Database::"Sales Invoice Header", Enum::"Sales Document Type".FromInteger(0), SalesInvoiceHeader."No.") then
            exit;


        SalesInvoiceHeader.CalcFields("Amount Including VAT");
        PostPaymentLines(SalesHeader, SalesInvoiceHeader."No.");
        if IsNullGuid(SalesInvoiceHeader."NPR Inc Ecom Sale Id") then
            CreateMembershipPaymentMethods(SalesInvoiceHeader);

        OnAfterPostMagentoPayment(SalesInvoiceHeader);
    end;

    internal procedure PostPaymentLine(var PaymentLine: Record "NPR Magento Payment Line"; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line")
    var
        GenJnlLine: Record "Gen. Journal Line";
        SalesInvHeader: Record "Sales Invoice Header";
    begin
        if PaymentLine.Posted then
            exit;

        if PaymentLine."Points Payment" then begin
            SetPaymentLineAsPosted(PaymentLine);
            exit;
        end;

        if PaymentLine.Amount = 0 then begin
            SetPaymentLineAsPosted(PaymentLine);
            exit;
        end;

        PaymentLine.TestField("Account No.");
        if not HasOpenEntry(PaymentLine) then begin
            SetPaymentLineAsPosted(PaymentLine);
            exit;
        end;

        OnBeforePostPaymentLine(PaymentLine);

        case PaymentLine."Document Table No." of
            Database::"Sales Invoice Header":
                begin
                    SalesInvHeader.Get(PaymentLine."Document No.");
                    SetupGenJnlLineInvoice(SalesInvHeader, PaymentLine, GenJnlLine);
                end;
            else
                exit;
        end;

        OnAfterSetupGenJnlLine(PaymentLine, GenJnlLine);

        GenJnlPostLine.RunWithCheck(GenJnlLine);
        SetPaymentLineAsPosted(PaymentLine);

        InsertPostingLog(PaymentLine, true);
    end;

    local procedure SetPaymentLineAsPosted(var PaymentLine: Record "NPR Magento Payment Line")
    var
#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
        EcomSalesDocProcess: Codeunit "NPR EcomSalesDocProcess";
#endif
    begin
        PaymentLine.Posted := true;
#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
        RegisterBillingEvents(PaymentLine);
#endif
        PaymentLine.Modify();

#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
        EcomSalesDocProcess.UpdateSalesDocPaymentLinePostingInformation(PaymentLine);
#endif
#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22 or BC23 or BC24)
        EcomSalesDocProcess.UpdateSalesDocVoucherPaymentLineCaptureOnPosting(PaymentLine);
#endif
    end;

    procedure InsertPostingLog(var MagentoPaymentLine: Record "NPR Magento Payment Line"; Success: Boolean)
    var
        PGPostingLogEntry: Record "NPR PG Posting Log Entry";
    begin
        PGPostingLogEntry.Init();
        PGPostingLogEntry."Payment Line System Id" := MagentoPaymentLine.SystemId;
        PGPostingLogEntry.Success := Success;
        if not Success then
            PGPostingLogEntry."Error Description" := CopyStr(GetLastErrorText(), 1, MaxStrLen(PGPostingLogEntry."Error Description"));
        PGPostingLogEntry."Posting Timestamp" := CurrentDateTime();
        PGPostingLogEntry.Insert();
    end;

    local procedure PostPaymentLines(var SalesHeader: Record "Sales Header"; DocNo: Code[20]; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line")
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        case SalesHeader."Document Type" of
            SalesHeader."Document Type"::Order, SalesHeader."Document Type"::Invoice:
                begin
                    PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
                    PaymentLine.SetRange("Document Type", 0);
                    PaymentLine.SetRange("Document No.", DocNo);
                    PaymentLine.SetFilter("Account No.", '<>%1', '');
                    //We need this in order for the payments to be applied correctly
                    //when we have a normal payment method plus a voucher and a return voucher
                    PaymentLine.SetFilter(Amount, '>=0');
                    PaymentLine.SetCurrentKey(Amount);
                    PostPaymentLines(PaymentLine, GenJnlPostLine);

                    PaymentLine.SetFilter(Amount, '<0');
                    PostPaymentLines(PaymentLine, GenJnlPostLine);
                end;
        end;
    end;

    local procedure PostPaymentLines(var SalesHeader: Record "Sales Header"; DocNo: Code[20])
    var
        GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line";
    begin
        PostPaymentLines(SalesHeader, DocNo, GenJnlPostLine)
    end;

    local procedure SetupGenJnlLineInvoice(SalesInvHeader: Record "Sales Invoice Header"; PaymentLine: Record "NPR Magento Payment Line"; var GenJnlLine: Record "Gen. Journal Line")
    var
        SourceCodeSetup: Record "Source Code Setup";
        SourceCode: Code[10];
    begin
        PaymentLine.TestField("Document Table No.", Database::"Sales Invoice Header");
        SalesInvHeader.TestField("No.", PaymentLine."Document No.");

        SourceCodeSetup.Get();
        SourceCode := SourceCodeSetup.Sales;

        GenJnlLine.Init();
        GenJnlLine."Journal Template Name" := GetInvoiceJnlTemplateName(SalesInvHeader);
        GenJnlLine."Posting Date" := PaymentLine."Posting Date";
        GenJnlLine."Document Date" := PaymentLine."Posting Date";
        GenJnlLine.Description := PaymentLine.Description;
        GenJnlLine."Reason Code" := SalesInvHeader."Reason Code";
        GenJnlLine."Account Type" := GenJnlLine."Account Type"::Customer;
        GenJnlLine.Validate("Account No.", SalesInvHeader."Bill-to Customer No.");
        GenJnlLine."Document Type" := GenJnlLine."Document Type"::Payment;
        if PaymentLine.Amount < 0 then
            GenJnlLine."Document Type" := GenJnlLine."Document Type"::Refund;
        GenJnlLine."Document No." := SalesInvHeader."No.";
        GenJnlLine."External Document No." := SalesInvHeader."External Document No.";
        case PaymentLine."Account Type" of
            PaymentLine."Account Type"::"G/L Account":
                GenJnlLine."Bal. Account Type" := GenJnlLine."Bal. Account Type"::"G/L Account";
            PaymentLine."Account Type"::"Bank Account":
                GenJnlLine."Bal. Account Type" := GenJnlLine."Bal. Account Type"::"Bank Account";
        end;
        GenJnlLine.Validate("Bal. Account No.", PaymentLine."Account No.");
        GenJnlLine."Currency Code" := SalesInvHeader."Currency Code";
        GenJnlLine.Amount := -PaymentLine.Amount;
        GenJnlLine."Source Currency Code" := SalesInvHeader."Currency Code";
        GenJnlLine."Source Currency Amount" := GenJnlLine.Amount;
        GenJnlLine.Correction := SalesInvHeader.Correction;
        if SalesInvHeader."Currency Code" = '' then
            GenJnlLine."Currency Factor" := 1
        else
            GenJnlLine."Currency Factor" := SalesInvHeader."Currency Factor";
        GenJnlLine.Validate(Amount);
        GenJnlLine."Applies-to Doc. Type" := GenJnlLine."Applies-to Doc. Type"::Invoice;
        if PaymentLine.Amount < 0 then
            GenJnlLine."Applies-to Doc. Type" := GenJnlLine."Applies-to Doc. Type"::Payment;
        GenJnlLine."Applies-to Doc. No." := SalesInvHeader."No.";
        GenJnlLine."Source Type" := GenJnlLine."Source Type"::Customer;
        GenJnlLine."Source No." := SalesInvHeader."Bill-to Customer No.";
        GenJnlLine."Source Code" := SourceCode;
        GenJnlLine.Validate("Salespers./Purch. Code", SalesInvHeader."Salesperson Code");
        GenJnlLine."Allow Zero-Amount Posting" := true;
        GenJnlLine."Shortcut Dimension 1 Code" := SalesInvHeader."Shortcut Dimension 1 Code";
        GenJnlLine."Shortcut Dimension 2 Code" := SalesInvHeader."Shortcut Dimension 2 Code";
        GenJnlLine."Dimension Set ID" := SalesInvHeader."Dimension Set ID";
    end;

    local procedure GetInvoiceJnlTemplateName(SalesInvHeader: Record "Sales Invoice Header"): Code[10]
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        GLSetup: Record "General Ledger Setup";
        SalesSetup: Record "Sales & Receivables Setup";
    begin
        GLSetup.Get();
        if not GLSetup."Journal Templ. Name Mandatory" then
            exit('');

        CustLedgerEntry.SetLoadFields("Journal Templ. Name");
        if CustLedgerEntry.Get(SalesInvHeader."Cust. Ledger Entry No.") then
            if CustLedgerEntry."Journal Templ. Name" <> '' then
                exit(CustLedgerEntry."Journal Templ. Name");

        SalesSetup.Get();
        SalesSetup.TestField("S. Invoice Template Name");
        exit(SalesSetup."S. Invoice Template Name");
    end;


    #endregion

    #region Capture
    internal procedure CapturePaymentLine(var PaymentLine: Record "NPR Magento Payment Line")
    var
        PaymentGateway: Record "NPR Magento Payment Gateway";
        MagentPmtMgt: Codeunit "NPR Magento Pmt. Mgt.";
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
        EcomLineCaptureProc: Codeunit "NPR EcomLineCaptureProcess";
#endif
        EcomSentry: Codeunit "NPR Ecom Sentry";
        ErrorCode: Text;
        ErrorCallStack: Text;
        ErrorText: Text;
    begin
        if PaymentLine."Date Captured" <> 0D then
            exit;

        if IsCaptureInFlight(PaymentLine) then
            exit;

        if PaymentLine.Amount = 0 then begin
            PaymentLine."Date Captured" := Today();
            PaymentLine.Modify(true);
            exit;
        end;

        if not (PaymentLine."Document Table No." in [Database::"Sales Header", Database::"Sales Invoice Header", Database::"NPR Ecom Sales Header"]) then
            exit;

        if (not PaymentGateway.Get(PaymentLine."Payment Gateway Code")) then
            exit;

        if (not PaymentGateway."Enable Capture") then
            exit;

        PaymentGateway.EnsureIntegrationTypeSelected();

        Commit();
        case PaymentLine."Document Table No." of

            Database::"NPR Ecom Sales Header":
                begin
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
                    Clear(EcomLineCaptureProc);
                    EcomLineCaptureProc.SetShowError(true);
                    if (not EcomLineCaptureProc.Run(PaymentLine)) then begin
                        ErrorText := GetLastErrorText();
                        if ErrorText <> '' then
                            Message(Text000, CopyStr(ErrorText, 1, 900));
                    end;
#endif
                end;
            else begin
                Clear(MagentPmtMgt);
                MagentPmtMgt.SetProcessingOptions(_PaymentEventType::Capture);
                if (not MagentPmtMgt.Run(PaymentLine)) then begin
                    ErrorText := GetLastErrorText();
                    ErrorCode := GetLastErrorCode();
                    ErrorCallStack := GetLastErrorCallStack();
                    if ErrorText <> '' then
                        Message(Text000, CopyStr(ErrorText, 1, 900));
                    EcomSentry.LogPaymentCaptureFailed(PaymentLine, ErrorCode, ErrorCallStack);
                end;
            end;
        end;
    end;

    internal procedure CaptureSalesInvoice(SalesInvoiceNo: Code[20]) PaymentLinesToCaptureFound: Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document No.", SalesInvoiceNo);
        PaymentLine.SetFilter("Payment Gateway Code", '<>%1', '');
        PaymentLine.SetRange("Date Captured", 0D);
        PaymentLinesToCaptureFound := PaymentLine.FindSet();
        if PaymentLinesToCaptureFound then
            repeat
                CapturePaymentLine(PaymentLine);
            until PaymentLine.Next() = 0;
    end;

    internal procedure CaptureSalesInvoice(SalesInvoiceHeader: Record "Sales Invoice Header") PaymentLinesToCaptureFound: Boolean
    begin
        PaymentLinesToCaptureFound := CaptureSalesInvoice(SalesInvoiceHeader."No.")
    end;

    internal procedure CaptureSalesHeader(SalesHeader: Record "Sales Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentLine2: Record "NPR Magento Payment Line";
        SalesHeaderCannotBeCreditType: Label 'Only Sales Headers that are not of credit type can be captured.';
    begin
        if (SalesHeader.IsCreditDocType()) then
            Error(SalesHeaderCannotBeCreditType);

        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetFilter("Payment Gateway Code", '<>%1', '');
        PaymentLine.SetRange("Date Captured", 0D);
        if (PaymentLine.FindSet(true)) then
            repeat
                PaymentLine2 := PaymentLine;
                CapturePaymentLine(PaymentLine2);
            until PaymentLine.Next() = 0;
    end;

    /// <summary>
    /// True when an Adyen capture was requested and the provider has not confirmed or rejected it yet.
    /// Other gateways, such as Shopify, also use Capture Requested but re-check status by capturing again, so they never count as in flight.
    /// </summary>
    internal procedure IsCaptureInFlight(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        PaymentGateway: Record "NPR Magento Payment Gateway";
    begin
        if not PaymentLine."Capture Requested" then
            exit(false);
        if PaymentLine."Date Captured" <> 0D then
            exit(false);

        PaymentGateway.SetLoadFields("Integration Type");
        if not PaymentGateway.Get(PaymentLine."Payment Gateway Code") then
            exit(false);
        exit(PaymentGateway."Integration Type" = PaymentGateway."Integration Type"::Adyen);
    end;

    /// <summary>
    /// Marks the line captured after an asynchronous capture confirmation and saves it.
    /// </summary>
    internal procedure MarkPaymentLineCaptured(var PaymentLine: Record "NPR Magento Payment Line")
    begin
        PaymentLine."Date Captured" := Today();
        PaymentLine.Modify(true);
    end;
    #endregion

    #region Refund
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterPostSalesDoc', '', true, true)]
    local procedure Cu80OnAfterPostSalesCrMemo(var SalesHeader: Record "Sales Header"; SalesCrMemoHdrNo: Code[20])
    var
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
    begin
        if SalesCrMemoHdrNo = '' then
            exit;
        if not SalesCrMemoHeader.Get(SalesCrMemoHdrNo) then
            exit;
        if not HasMagentoPayment(Database::"Sales Cr.Memo Header", Enum::"Sales Document Type".FromInteger(0), SalesCrMemoHeader."No.") then
            exit;

        RefundSalesCreditMemo(SalesCrMemoHeader);
        Commit();

        OnAfterRefundSalesCreditMemo(SalesCrMemoHdrNo);
        Commit();
    end;

    internal procedure RefundSalesCreditMemo(SalesCrMemoHeader: Record "Sales Cr.Memo Header")
    begin
        if not HasMagentoPayment(Database::"Sales Cr.Memo Header", Enum::"Sales Document Type".FromInteger(0), SalesCrMemoHeader."No.") then
            exit;

        RefundPaymentLines(SalesCrMemoHeader);
    end;

    internal procedure RefundSalesHeader(SalesHeader: Record "Sales Header")
    var
        SalesHeaderMustBeCreditType: Label 'Only Sales Headers that are of the credit type can be refunded.';
        PaymentLine: Record "NPR Magento Payment Line";
        PaymentLine2: Record "NPR Magento Payment Line";
    begin
        if (not SalesHeader.IsCreditDocType()) then
            Error(SalesHeaderMustBeCreditType);

        PaymentLine.SetRange("Document Table No.", Database::"Sales Header");
        PaymentLine.SetRange("Document No.", SalesHeader."No.");
        PaymentLine.SetFilter("Payment Gateway Code", '<>%1', '');
        PaymentLine.SetRange("Date Refunded", 0D);
        if (PaymentLine.FindSet(true)) then
            repeat
                PaymentLine2 := PaymentLine;
                RefundPaymentLine(PaymentLine2);
            until PaymentLine.Next() = 0;
    end;

    internal procedure RefundPaymentLine(PaymentLine: Record "NPR Magento Payment Line")
    var
        PaymentGateway: Record "NPR Magento Payment Gateway";
        MagentPmtMgt: Codeunit "NPR Magento Pmt. Mgt.";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        ErrorCode: Text;
        ErrorCallStack: Text;
        ErrorText: Text;
    begin
        if PaymentLine."Date Refunded" <> 0D then
            exit;
        if PaymentLine.Amount = 0 then begin
            PaymentLine."Date Refunded" := Today();
            PaymentLine.Modify(true);
            exit;
        end;

        if PaymentLine."Payment Gateway Code" = '' then
            exit;

        if (not PaymentGateway.Get(PaymentLine."Payment Gateway Code")) then
            exit;

        if (not PaymentGateway."Enable Refund") then
            exit;

        PaymentGateway.EnsureIntegrationTypeSelected();

        Commit();
        Clear(MagentPmtMgt);
        MagentPmtMgt.SetProcessingOptions(_PaymentEventType::Refund);
        if (not MagentPmtMgt.Run(PaymentLine)) then begin
            ErrorText := GetLastErrorText();
            ErrorCode := GetLastErrorCode();
            ErrorCallStack := GetLastErrorCallStack();
            if ErrorText <> '' then
                Message(Text005, CopyStr(ErrorText, 1, 900));
            EcomSentry.LogPaymentRefundFailed(PaymentLine, ErrorCode, ErrorCallStack);
        end;
    end;

    internal procedure RefundPaymentLines(SalesCrMemoHeader: Record "Sales Cr.Memo Header")
    var
        PaymentLine: Record "NPR Magento Payment Line";
        PrevRec: Text;
    begin
        PaymentLine.SetRange("Document Table No.", Database::"Sales Cr.Memo Header");
        PaymentLine.SetRange("Document No.", SalesCrMemoHeader."No.");
        PaymentLine.SetFilter("Payment Gateway Code", '<>%1', '');
        PaymentLine.SetRange("Date Refunded", 0D);
        if PaymentLine.FindSet() then
            repeat
                PrevRec := Format(PaymentLine);
                RefundPaymentLine(PaymentLine);
                if PrevRec <> Format(PaymentLine) then
                    Commit();
            until PaymentLine.Next() = 0;
    end;
    #endregion

    #region Cancel
    procedure CancelPaymentLine(var PaymentLine: Record "NPR Magento Payment Line")
    var
        PaymentGateway: Record "NPR Magento Payment Gateway";
        MagentoPmtMgt: Codeunit "NPR Magento Pmt. Mgt.";
        EcomSentry: Codeunit "NPR Ecom Sentry";
        ErrorCode: Text;
        ErrorCallStack: Text;
        ErrorText: Text;
    begin
        if PaymentLine."Payment Gateway Code" = '' then
            exit;
        if not PaymentGateway.Get(PaymentLine."Payment Gateway Code") then
            exit;
        if IsCaptureInFlight(PaymentLine) then
            exit;

        if PaymentLine.Amount = 0 then begin
            exit;
        end;
        if (not PaymentGateway."Enable Cancel") then
            exit;

        PaymentGateway.EnsureIntegrationTypeSelected();

        Commit();
        Clear(MagentoPmtMgt);
        MagentoPmtMgt.SetProcessingOptions(_PaymentEventType::Cancel);
        if (not MagentoPmtMgt.Run(PaymentLine)) then begin
            ErrorText := GetLastErrorText();
            ErrorCode := GetLastErrorCode();
            ErrorCallStack := GetLastErrorCallStack();
            if (ErrorText <> '') then
                Message(Text000, CopyStr(ErrorText, 1, 900));
            EcomSentry.LogPaymentCancelFailed(PaymentLine, ErrorCode, ErrorCallStack);
        end;
    end;
    #endregion

    local procedure CheckIfTotalPaymentWhenVoucherInUse(var SalesHeader: Record "Sales Header"; MagentoPaymentAmount: Decimal; CurrPaymentAmount: Decimal)
    var
        NpRvSalesDocMgt: Codeunit "NPR NpRv Sales Doc. Mgt.";
        HasVouchers: Boolean;
        TotalAmountErrorLbl: Label 'Partial posting is not allowed when vouchers are in use. Current payment amount: %1, total payment amount: %2.', Comment = '%1 - the payment amount that is being posted. %2 - total payment amount in the magento lines.';
    begin
        HasVouchers := HasMagentoPaymentVouchers(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        if not HasVouchers then
            exit;

        if MagentoPaymentAmount <= CurrPaymentAmount then
            exit;

        // Partial posting only covers payments the rest of the order still needs; anything above that is an overpayment.
        if VoucherPaymentsAllowPartialPosting(SalesHeader) then begin
            NpRvSalesDocMgt.CheckPaymentsWithinAmountToInvoice(SalesHeader, MagentoPaymentAmount);
            exit;
        end;

        Error(TotalAmountErrorLbl, CurrPaymentAmount, MagentoPaymentAmount);
    end;

    /// <summary>
    /// True when every voucher the order still has to redeem supports partial payment, so each invoice can redeem its own share and keep the rest reserved.
    /// </summary>
    local procedure VoucherPaymentsAllowPartialPosting(SalesHeader: Record "Sales Header"): Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
        Voucher: Record "NPR NpRv Voucher";
        VoucherType: Record "NPR NpRv Voucher Type";
    begin
        if not (SalesHeader."Document Type" in [SalesHeader."Document Type"::Order, SalesHeader."Document Type"::Invoice]) then
            exit(false);

        SetVoucherPaymentLineFilters(PaymentLine, Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        PaymentLine.SetFilter(Amount, '<>%1', 0);
        PaymentLine.SetLoadFields(Amount, "Source Table No.", "Source No.");
        if PaymentLine.FindSet() then
            repeat
                if PaymentLine.Amount < 0 then
                    exit(false);
                // A voucher the capture already redeemed has nothing left to redeem, so its line is split like a captured card line.
                if not VoucherPaymentAlreadyRedeemed(PaymentLine) then begin
                    if PaymentLine."Source Table No." <> Database::"NPR NpRv Voucher" then
                        exit(false);
                    Voucher.SetLoadFields("Voucher Type");
                    if not Voucher.Get(PaymentLine."Source No.") then
                        exit(false);
                    VoucherType.SetLoadFields("Apply Payment Module");
                    if not VoucherType.Get(Voucher."Voucher Type") then
                        exit(false);
                    if not VoucherType.SupportsPartialPayment() then
                        exit(false);
                end;
            until PaymentLine.Next() = 0;
        exit(true);
    end;

    local procedure VoucherPaymentAlreadyRedeemed(PaymentLine: Record "NPR Magento Payment Line"): Boolean
    var
        NpRvSalesLine: Record "NPR NpRv Sales Line";
    begin
        NpRvSalesLine.SetCurrentKey("Document Source", "Document Type", "Document No.", "Document Line No.");
        NpRvSalesLine.SetRange("Document Source", NpRvSalesLine."Document Source"::"Payment Line");
        NpRvSalesLine.SetRange("Document Type", PaymentLine."Document Type");
        NpRvSalesLine.SetRange("Document No.", PaymentLine."Document No.");
        NpRvSalesLine.SetRange("Document Line No.", PaymentLine."Line No.");
        NpRvSalesLine.SetRange(Type, NpRvSalesLine.Type::Payment);
        if NpRvSalesLine.IsEmpty() then
            exit(false);
        NpRvSalesLine.SetRange(Posted, false);
        exit(NpRvSalesLine.IsEmpty());
    end;

    local procedure CheckIfTotalPaymentWhenPointsInUse(var SalesHeader: Record "Sales Header"; MagentoPaymentAmount: Decimal; CurrPaymentAmount: Decimal)
    var
        HasPoints: Boolean;
        TotalAmountErrorLbl: Label 'Partial posting is not allowed when points payment are in use. Current payment amount: %1, total payment amount: %2.', Comment = '%1 - the payment amount that is being posted. %2 - total payment amount in the magento lines.';
    begin
        HasPoints := HasMagentoPaymentPoints(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        if not HasPoints then
            exit;
        if MagentoPaymentAmount <= (CurrPaymentAmount) then
            exit;

        Error(TotalAmountErrorLbl, CurrPaymentAmount, MagentoPaymentAmount);
    end;

    local procedure CheckIfTotalPaymentWhenMixedPaymentAndRefund(var SalesHeader: Record "Sales Header"; MagentoPaymentAmount: Decimal; CurrPaymentAmount: Decimal)
    var
        HasPaymentsAndRefunds: Boolean;
        TotalAmountErrorLbl: Label 'Partial posting is not allowed when there is a mix of payments and refunds. Current payment amount: %1, total payment amount: %2.', Comment = '%1 - the payment amount that is being posted. %2 - total payment amount in the magento lines.';
    begin
        HasPaymentsAndRefunds := HasMagentoPaymentsAndRefunds(Database::"Sales Header", SalesHeader."Document Type", SalesHeader."No.");
        if not HasPaymentsAndRefunds then
            exit;

        if MagentoPaymentAmount <= CurrPaymentAmount then
            exit;

        Error(TotalAmountErrorLbl, CurrPaymentAmount, MagentoPaymentAmount);
    end;

    internal procedure PostPaymentLines(var PaymentLine: Record "NPR Magento Payment Line"; var GenJnlPostLine: Codeunit "Gen. Jnl.-Post Line")
    begin
        if not PaymentLine.FindSet() then
            exit;
        repeat
            PostPaymentLine(PaymentLine, GenJnlPostLine);
        until PaymentLine.Next() = 0;
    end;

    internal procedure GetAmountToPay(FullAmount: Decimal; DocumentTableNo: Integer; DocumentNo: Code[20]; SalesDocumentType: Enum "Sales Document Type") AmountToPay: Decimal;
    var
        PaidAmount: Decimal;
    begin
        CalculateCapturedAmount(DocumentTableNo, DocumentNo, SalesDocumentType, PaidAmount);

        CalculateRequestedAmount(DocumentTableNo, DocumentNo, SalesDocumentType, PaidAmount);

        CalculateVoucherAmount(DocumentTableNo, DocumentNo, SalesDocumentType, PaidAmount);

        if PaidAmount = 0 then
            AmountToPay := FullAmount
        else
            AmountToPay := FullAmount - PaidAmount;

        if AmountToPay < 0 then
            AmountToPay := 0;
    end;

    local procedure CalculateCapturedAmount(DocumentTableNo: Integer; DocumentNo: Code[20]; SalesDocumentType: Enum "Sales Document Type"; var PaidAmount: Decimal)
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
        MagentoPaymentLineTransactionID: Record "NPR Magento Payment Line";
    begin
        MagentoPaymentLineTransactionID.Reset();
        MagentoPaymentLineTransactionID.SetRange("Document No.", DocumentNo);
        MagentoPaymentLineTransactionID.SetRange("Document Type", SalesDocumentType);
        MagentoPaymentLineTransactionID.SetRange("Document Table No.", DocumentTableNo);
        MagentoPaymentLineTransactionID.SetLoadFields("Document No.", "Document Type", "Document Table No.", "Transaction ID");
        MagentoPaymentLineTransactionID.SetCurrentKey("Transaction ID");
        MagentoPaymentLineTransactionID.SetFilter("Transaction ID", '<>%1', '');
        if MagentoPaymentLineTransactionID.FindSet() then
            repeat
                MagentoPaymentLineTransactionID.SetRange("Transaction ID", MagentoPaymentLineTransactionID."Transaction ID");
                MagentoPaymentLineTransactionID.FindLast();
                MagentoPaymentLineTransactionID.SetRange("Transaction ID");

                MagentoPaymentLine.Reset();
                MagentoPaymentLine.SetRange("Transaction ID", MagentoPaymentLineTransactionID."Transaction ID");
                MagentoPaymentLine.SetLoadFields("Transaction ID", "Document No.", "Document Table No.", "Document Type", Amount);
                if MagentoPaymentLine.FindSet() then
                    repeat
                        case MagentoPaymentLine."Document Table No." of
                            DATABASE::"Sales Header":
                                begin
                                    if MagentoPaymentLine."Document Type" in [MagentoPaymentLine."Document Type"::Order, MagentoPaymentLine."Document Type"::Invoice] then
                                        PaidAmount += MagentoPaymentLine.Amount;
                                end;
                            DATABASE::"Sales Invoice Header":
                                PaidAmount += MagentoPaymentLine.Amount;

                        end;
                    until MagentoPaymentLine.Next() = 0;
            until MagentoPaymentLineTransactionID.Next() = 0;
    end;

    local procedure CalculateRequestedAmount(DocumentTableNo: Integer; DocumentNo: Code[20]; SalesDocumentType: Enum "Sales Document Type"; var PaidAmount: Decimal)
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        MagentoPaymentLine.Reset();
        MagentoPaymentLine.SetRange("Document No.", DocumentNo);
        MagentoPaymentLine.SetRange("Document Type", SalesDocumentType);
        MagentoPaymentLine.SetRange("Document Table No.", DocumentTableNo);
        MagentoPaymentLine.SetRange("Last Amount", 0);
        MagentoPaymentLine.SetRange(Amount, 0);
        MagentoPaymentLine.SetRange("Date Canceled", 0D);
        MagentoPaymentLine.SetRange("Manually Canceled Link", false);
        MagentoPaymentLine.SetFilter("Expires At", '>%1', CurrentDateTime());
        MagentoPaymentLine.CalcSums("Requested Amount");
        PaidAmount += MagentoPaymentLine."Requested Amount";
    end;

    local procedure CalculateVoucherAmount(DocumentTableNo: Integer; DocumentNo: Code[20]; SalesDocumentType: Enum "Sales Document Type"; var PaidAmount: Decimal)
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        MagentoPaymentLine.Reset();
        MagentoPaymentLine.SetRange("Document No.", DocumentNo);
        MagentoPaymentLine.SetRange("Document Type", SalesDocumentType);
        MagentoPaymentLine.SetRange("Document Table No.", DocumentTableNo);
        MagentoPaymentLine.SetRange("Payment Type", MagentoPaymentLine."Payment Type"::Voucher);
        MagentoPaymentLine.CalcSums(Amount);
        PaidAmount += MagentoPaymentLine.Amount;
    end;

    internal procedure GetRefundPaymentsAmount(DocumentTableNo: Integer; SalesDocumentType: Enum "Sales Document Type"; DocumentNo: Code[20]): Decimal
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        MagentoPaymentLine.Reset();
        MagentoPaymentLine.SetRange("Document No.", DocumentNo);
        MagentoPaymentLine.SetRange("Document Type", SalesDocumentType);
        MagentoPaymentLine.SetRange("Document Table No.", DocumentTableNo);
        MagentoPaymentLine.SetFilter(Amount, '<%1', 0);
        MagentoPaymentLine.CalcSums(Amount);
        exit(-MagentoPaymentLine.Amount);
    end;

    internal procedure GetPointsPaymentsAmount(DocumentTableNo: Integer; SalesDocumentType: Enum "Sales Document Type"; DocumentNo: Code[20]): Decimal
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        MagentoPaymentLine.Reset();
        MagentoPaymentLine.SetCurrentKey("Document Table No.", "Document Type", "Document No.", "Points Payment");
        MagentoPaymentLine.SetRange("Document Table No.", DocumentTableNo);
        MagentoPaymentLine.SetRange("Document Type", SalesDocumentType);
        MagentoPaymentLine.SetRange("Document No.", DocumentNo);
        MagentoPaymentLine.SetRange("Points Payment", true);
        MagentoPaymentLine.CalcSums(Amount);
        exit(MagentoPaymentLine.Amount);
    end;

    local procedure HasMagentoPaymentVouchers(DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20]) HasVouchers: Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", DocTableNo);
        PaymentLine.SetRange("Document Type", DocType);
        PaymentLine.SetRange("Document No.", DocNo);
        PaymentLine.SetRange("Payment Type", PaymentLine."Payment Type"::Voucher);
        HasVouchers := not PaymentLine.IsEmpty();
    end;

    procedure HasMagentoPaymentPoints(DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20]) HasPoints: Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", DocTableNo);
        PaymentLine.SetRange("Document Type", DocType);
        PaymentLine.SetRange("Document No.", DocNo);
        PaymentLine.SetRange("Points Payment", true);
        HasPoints := not PaymentLine.IsEmpty();
    end;

    local procedure HasMagentoPaymentsAndRefunds(DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20]) PaymentsAndRefundsExist: Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", DocTableNo);
        PaymentLine.SetRange("Document Type", DocType);
        PaymentLine.SetRange("Document No.", DocNo);
        PaymentLine.SetFilter(Amount, '<0');
        if PaymentLine.IsEmpty then
            exit;

        PaymentLine.SetFilter(Amount, '>=0');
        if PaymentLine.IsEmpty then
            exit;

        PaymentsAndRefundsExist := true;
    end;

    internal procedure GetNetVoucherAmount(DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20]): Decimal
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        SetVoucherPaymentLineFilters(MagentoPaymentLine, DocTableNo, DocType, DocNo);
        MagentoPaymentLine.CalcSums(Amount);
        exit(MagentoPaymentLine.Amount);
    end;

    internal procedure SetVoucherPaymentLineFilters(var MagentoPaymentLine: Record "NPR Magento Payment Line"; DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20])
    begin
        MagentoPaymentLine.SetRange("Document Table No.", DocTableNo);
        MagentoPaymentLine.SetRange("Document Type", DocType);
        MagentoPaymentLine.SetRange("Document No.", DocNo);
        MagentoPaymentLine.SetRange("Payment Type", MagentoPaymentLine."Payment Type"::Voucher);
    end;

    internal procedure CalcVoucherAmountBeforeLine(DocTableNo: Integer; DocType: Enum "Sales Document Type"; DocNo: Code[20]; CurrentLineNo: Integer; PositiveOnly: Boolean): Decimal
    var
        MagentoPaymentLine: Record "NPR Magento Payment Line";
    begin
        SetVoucherPaymentLineFilters(MagentoPaymentLine, DocTableNo, DocType, DocNo);
        MagentoPaymentLine.SetFilter("Line No.", '<%1', CurrentLineNo);
        if PositiveOnly then
            MagentoPaymentLine.SetFilter(Amount, '>0');
        MagentoPaymentLine.CalcSums(Amount);
        exit(MagentoPaymentLine.Amount);
    end;

    local procedure CreateMembershipPaymentMethods(SalesInvoiceHeader: Record "Sales Invoice Header")
    var
        TempMembership: Record "NPR MM Membership" temporary;
        TempPaymentLine: Record "NPR Magento Payment Line" temporary;
    begin
        if not GetPaymentTokenInforamtionBuffer(SalesInvoiceHeader."No.", TempPaymentLine) then
            exit;

        if not GetRelatedMembershipsBuffer(SalesInvoiceHeader, TempMembership) then
            exit;

        CreatePaymentMethodsFromSalesDocumentBuffers(SalesInvoiceHeader, TempPaymentLine, TempMembership);
    end;

    local procedure GetRelatedMembershipsBuffer(SalesInvoiceHeader: Record "Sales Invoice Header"; var TempMemebrship: Record "NPR MM Membership" temporary) Found: Boolean
    var
        MembershipEntry: Record "NPR MM Membership Entry";
        TempMemebrshipTempErrorLbl: Label 'TempMemebrship must be a temporary table. This is a programming error.';
    begin
        if not TempMemebrship.IsTemporary then
            Error(TempMemebrshipTempErrorLbl);

        TempMemebrship.Reset();
        if not TempMemebrship.IsEmpty then
            TempMemebrship.DeleteAll();

        MembershipEntry.Reset();
        MembershipEntry.SetRange("Source Type", MembershipEntry."Source Type"::SALESHEADER);
        MembershipEntry.SetRange("Document Type", Enum::"Sales Document Type"::Order);
        MembershipEntry.SetRange("Document No.", SalesInvoiceHeader."NPR External Order No.");
        MembershipEntry.SetLoadFields("Membership Entry No.");
        if not MembershipEntry.FindSet() then
            exit;

        repeat
            if not TempMemebrship.Get(MembershipEntry."Membership Entry No.") then begin
                TempMemebrship.Init();
                TempMemebrship."Entry No." := MembershipEntry."Membership Entry No.";
                TempMemebrship.Insert();
            end
        until MembershipEntry.Next() = 0;

        Found := true;
    end;

    local procedure GetPaymentTokenInforamtionBuffer(DocumentNo: Code[20]; var TempPaymentLine: Record "NPR Magento Payment Line" temporary) Found: Boolean;
    var
        PaymentLine: Record "NPR Magento Payment Line";
        TempPaymentLineErrorLbl: Label 'TempPaymentLine must be a temporary table. This is a programming error.';
    begin
        if not TempPaymentLine.IsTemporary then
            Error(TempPaymentLineErrorLbl);

        TempPaymentLine.Reset();
        if not TempPaymentLine.IsEmpty then
            TempPaymentLine.DeleteAll();

        PaymentLine.Reset();
        PaymentLine.SetRange("Document Table No.", Database::"Sales Invoice Header");
        PaymentLine.SetRange("Document Type", 0);
        PaymentLine.SetRange("Document No.", DocumentNo);
        PaymentLine.SetFilter("Date Captured", '<>%1', 0D);
        PaymentLine.SetFilter("Payment Token", '<>%1', '');
        PaymentLine.SetFilter("Payment Gateway Shopper Ref.", '<>%1', '');
        PaymentLine.SetLoadFields("Payment Token", "Payment Gateway Shopper Ref.", "Source No.", "Payment Gateway Code");
        if not PaymentLine.FindSet() then
            exit;

        repeat
            TempPaymentLine.Reset();
            TempPaymentLine.SetRange("Payment Token", PaymentLine."Payment Token");
            TempPaymentLine.SetRange("Payment Gateway Shopper Ref.", PaymentLine."Payment Gateway Shopper Ref.");
            if TempPaymentLine.IsEmpty then begin
                TempPaymentLine.Init();
                TempPaymentLine := PaymentLine;
                TempPaymentLine.SystemId := PaymentLine.SystemId;
                TempPaymentLine.Insert();
            end;
        until PaymentLine.Next() = 0;

        Found := true;
    end;

    local procedure CreatePaymentMethodsFromSalesDocumentBuffers(SalesInvoiceHeader: Record "Sales Invoice Header"; var TempPaymentLine: Record "NPR Magento Payment Line" temporary; var TempMembership: Record "NPR MM Membership" temporary)
    var
        MemberPaymentMethod: Record "NPR MM Member Payment Method";
        PaymentMethodMgt: Codeunit "NPR MM Payment Method Mgt.";
        UserAccountMgt: Codeunit "NPR UserAccountMgtImpl";
        MembershipMgtInternal: Codeunit "NPR MM MembershipMgtInternal";
        UserAccount: Record "NPR UserAccount";
        Membership: Record "NPR MM Membership";
        NameParts: List of [Text];
    begin
        TempMembership.Reset();
        if not TempMembership.FindSet() then
            exit;

        if (SalesInvoiceHeader."Sell-to E-Mail" = '') then
            exit;

        TempPaymentLine.Reset();
        if TempPaymentLine.FindSet() then
            repeat
                if not PaymentMethodMgt.FindMemberPaymentMethod(TempPaymentLine, MemberPaymentMethod) then begin
#pragma warning disable AA0139
                    if (not UserAccountMgt.FindAccountByEmail(SalesInvoiceHeader."Sell-to E-Mail".Trim().ToLower(), UserAccount)) then begin
#pragma warning restore AA0139
                        UserAccount.Init();
                        UserAccount.EmailAddress := SalesInvoiceHeader."Sell-to E-Mail";

                        if (SalesInvoiceHeader."Sell-to Customer Name" <> '') then begin
                            NameParts := SalesInvoiceHeader."Sell-to Customer Name".Trim().Split(' ');
#pragma warning disable AA0139
                            if not (NameParts.Get(1, UserAccount.FirstName)) then;
                            if not (NameParts.Get(2, UserAccount.LastName)) then;
#pragma warning restore AA0139
                        end;

                        UserAccount.PhoneNo := SalesInvoiceHeader."Sell-to Phone No.";

                        UserAccountMgt.CreateAccount(UserAccount);
                    end;

                    PaymentMethodMgt.AddMemberPaymentMethod(UserAccount, TempPaymentLine, MemberPaymentMethod);
                end;

                repeat
                    Membership.Get(TempMembership."Entry No.");
                    PaymentMethodMgt.SetMemberPaymentMethodAsDefault(Membership, MemberPaymentMethod);
                    MembershipMgtInternal.EnableMembershipInternalAutoRenewal(Membership, true, false);
                    CreateInitialSaleSubscrRequestFromMagento(Membership, MemberPaymentMethod, TempPaymentLine);
                until TempMembership.Next() = 0;
            until TempPaymentLine.Next() = 0;
    end;

    local procedure CreateInitialSaleSubscrRequestFromMagento(Membership: Record "NPR MM Membership"; MemberPaymentMethod: Record "NPR MM Member Payment Method"; var TempMagentoPaymentLine: Record "NPR Magento Payment Line" temporary)
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        PaymentLine.SetLoadFields("Transaction ID", Amount, "Document Table No.", "Document Type", "Document No.");
        if not PaymentLine.GetBySystemId(TempMagentoPaymentLine.SystemId) then
            exit;

        CreateInitialSaleSubscrRequestFromPaymentLine(Membership, MemberPaymentMethod, PaymentLine);
    end;

    internal procedure CreateInitialSaleSubscrRequestFromPaymentLine(Membership: Record "NPR MM Membership"; MemberPaymentMethod: Record "NPR MM Member Payment Method"; PaymentLine: Record "NPR Magento Payment Line")
    var
        Subscription: Record "NPR MM Subscription";
        MembershipEntry: Record "NPR MM Membership Entry";
        TempEFTTransactionRequest: Record "NPR EFT Transaction Request" temporary;
        SubscriptionMgtImpl: Codeunit "NPR MM Subscription Mgt. Impl.";
    begin
        Subscription.SetCurrentKey("Membership Entry No.");
        Subscription.SetRange("Membership Entry No.", Membership."Entry No.");
        if not Subscription.FindFirst() then
            exit;

        MembershipEntry.SetRange("Membership Entry No.", Membership."Entry No.");
        MembershipEntry.SetRange(Blocked, false);
        MembershipEntry.SetFilter(Context, '<>%1', MembershipEntry.Context::REGRET);
        if not MembershipEntry.FindLast() then
            exit;

        TempEFTTransactionRequest.Init();
        TempEFTTransactionRequest."PSP Reference" := CopyStr(PaymentLine."Transaction ID", 1, MaxStrLen(TempEFTTransactionRequest."PSP Reference"));
        TempEFTTransactionRequest."Result Amount" := PaymentLine.Amount;
        TempEFTTransactionRequest."Currency Code" := CopyStr(PaymentLine.TransactionCurrencyCode(true), 1, MaxStrLen(TempEFTTransactionRequest."Currency Code"));
        TempEFTTransactionRequest."Manual Capture" := false;

        SubscriptionMgtImpl.CreateInitialSaleSubscriptionRequest(Subscription, MembershipEntry, MemberPaymentMethod, TempEFTTransactionRequest, PaymentLine.Amount);
    end;

#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
    local procedure RegisterBillingEvents(var PaymentLine: Record "NPR Magento Payment Line")
    var
        SpfyPaymentGatewayHdlr: Codeunit "NPR Spfy Payment Gateway Hdlr";
    begin
        SpfyPaymentGatewayHdlr.RegisterBillingEvents(PaymentLine);
    end;

    /// <summary>
    /// Bills the part of the captured amount of the posted invoice's Entria order that is not billed yet.
    /// Commits the open transaction first. Does nothing for other ecommerce channels.
    /// </summary>
    internal procedure RegisterEcomBillingAfterCapture(SalesInvHdrNo: Code[20])
    var
        SalesInvHeader: Record "Sales Invoice Header";
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        EcomBillingMgt: Codeunit "NPR Ecom Billing Mgt.";
    begin
        SalesInvHeader.SetLoadFields("NPR Inc Ecom Sale Id");
        if not SalesInvHeader.Get(SalesInvHdrNo) then
            exit;
        if IsNullGuid(SalesInvHeader."NPR Inc Ecom Sale Id") then
            exit;
        if not EcomSalesHeader.GetBySystemId(SalesInvHeader."NPR Inc Ecom Sale Id") then
            exit;

        EcomBillingMgt.RegisterAmountEvent(EcomSalesHeader);
    end;
#endif

    [IntegrationEvent(false, false)]
    local procedure OnCheckPayment(SalesHeader: Record "Sales Header")
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnBeforePostPaymentLine(var PaymentLine: Record "NPR Magento Payment Line")
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnAfterPostMagentoPayment(SalesInvHeader: Record "Sales Invoice Header")
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnAfterCaptureSalesInvoice(SalesInvHdrNo: Code[20]; var PaymentLinesToCaptureFound: Boolean)
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnAfterRefundSalesCreditMemo(SalesCrMemoHdrNo: Code[20])
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnAfterProcessingPaymentLine(var PaymentLine: Record "NPR Magento Payment Line"; PaymentEventType: Option " ",Capture,Refund,Cancel; Response: Record "NPR PG Payment Response")
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnAfterSetupGenJnlLine(var PaymentLine: Record "NPR Magento Payment Line"; var GenJnlLine: Record "Gen. Journal Line")
    begin
    end;
}
