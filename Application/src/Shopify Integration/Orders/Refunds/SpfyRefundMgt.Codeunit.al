codeunit 6184584 "NPR Spfy Refund Mgt."
{
    Access = Internal;

    /// <summary>
    /// The ID type a Shopify return or refund is stamped with on its documents. Each has a type of its own, since Shopify numbers orders, returns and refunds separately and the same number can stand for one of each.
    /// </summary>
    internal procedure SourceDocIdType(SourceDocType: Enum "NPR Spfy Legacy Return Source"): Enum "NPR Spfy ID Type"
    begin
        if SourceDocType = SourceDocType::Refund then
            exit("NPR Spfy ID Type"::"Refund ID");
        exit("NPR Spfy ID Type"::"Return ID");
    end;

    /// <summary>
    /// The Shopify return or refund a document is stamped with: a refund id first, else a return id.
    /// </summary>
    internal procedure GetSourceDocStamp(DocumentRecordId: RecordId; var SourceDocType: Enum "NPR Spfy Legacy Return Source"; var ShopifyId: Text[30]): Boolean
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
    begin
        ShopifyId := SpfyAssignedIDMgt.GetAssignedShopifyID(DocumentRecordId, SourceDocIdType(SourceDocType::Refund));
        if ShopifyId <> '' then begin
            SourceDocType := SourceDocType::Refund;
            exit(true);
        end;
        SourceDocType := SourceDocType::Return;
        ShopifyId := SpfyAssignedIDMgt.GetAssignedShopifyID(DocumentRecordId, SourceDocIdType(SourceDocType::Return));
        exit(ShopifyId <> '');
    end;

    /// <summary>
    /// The Shopify order line a document line belongs to: its Entry ID, or the line a discount given after the sale credits.
    /// </summary>
    internal procedure GetOrderLineItemStamp(DocumentLineRecordId: RecordId): Text[30]
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        LineItemId: Text[30];
    begin
        LineItemId := SpfyAssignedIDMgt.GetAssignedShopifyID(DocumentLineRecordId, "NPR Spfy ID Type"::"Entry ID");
        if LineItemId = '' then
            LineItemId := SpfyAssignedIDMgt.GetAssignedShopifyID(DocumentLineRecordId, "NPR Spfy ID Type"::"Post-Sale Disc. Line Item ID");
        exit(LineItemId);
    end;

    internal procedure FindPostedDocumentForReturn(ShopifyStoreCode: Code[20]; SourceDocType: Enum "NPR Spfy Legacy Return Source"; ShopifyId: Text[30]; var PostedDocNo: Code[20]): Boolean
    var
        IsCreditMemo: Boolean;
    begin
        exit(FindPostedDocumentForReturn(ShopifyStoreCode, SourceDocType, ShopifyId, PostedDocNo, IsCreditMemo));
    end;

    /// <summary>
    /// Finds a posted credit memo or return receipt stamped with the return or refund, credit memo first.
    /// </summary>
    internal procedure FindPostedDocumentForReturn(ShopifyStoreCode: Code[20]; SourceDocType: Enum "NPR Spfy Legacy Return Source"; ShopifyId: Text[30]; var PostedDocNo: Code[20]; var IsCreditMemo: Boolean): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SalesCrMemoHeader: Record "Sales Cr.Memo Header";
        ReturnReceiptHeader: Record "Return Receipt Header";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        RecRef: RecordRef;
    begin
        Clear(PostedDocNo);
        IsCreditMemo := false;
        if ShopifyId = '' then
            exit(false);
        // Table 114 sorts before 6660, so a credit memo is found first.
        ShopifyAssignedID.SetCurrentKey("Table No.", "Shopify ID Type", "Shopify ID");
        ShopifyAssignedID.SetFilter("Table No.", '%1|%2', Database::"Sales Cr.Memo Header", Database::"Return Receipt Header");
        ShopifyAssignedID.SetRange("Shopify ID Type", SourceDocIdType(SourceDocType));
        ShopifyAssignedID.SetRange("Shopify ID", ShopifyId);
        if not ShopifyAssignedID.FindSet() then
            exit(false);
        repeat
            if SpfyAssignedIDMgt.GetAssignedShopifyID(ShopifyAssignedID."BC Record ID", "NPR Spfy ID Type"::"Store Code") = ShopifyStoreCode then
                if RecRef.Get(ShopifyAssignedID."BC Record ID") then
                    case ShopifyAssignedID."Table No." of
                        Database::"Sales Cr.Memo Header":
                            begin
                                RecRef.SetTable(SalesCrMemoHeader);
                                PostedDocNo := SalesCrMemoHeader."No.";
                                IsCreditMemo := true;
                                exit(true);
                            end;
                        Database::"Return Receipt Header":
                            begin
                                RecRef.SetTable(ReturnReceiptHeader);
                                PostedDocNo := ReturnReceiptHeader."No.";
                                exit(true);
                            end;
                    end;
        until ShopifyAssignedID.Next() = 0;
        exit(false);
    end;

    internal procedure FindDraftForReturn(ShopifyStoreCode: Code[20]; SourceDocType: Enum "NPR Spfy Legacy Return Source"; ShopifyId: Text[30]; var SalesHeader: Record "Sales Header"): Boolean
    var
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt.";
        RecRef: RecordRef;
    begin
        if ShopifyId = '' then
            exit(false);
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"Sales Header", SourceDocIdType(SourceDocType), ShopifyId, ShopifyAssignedID);
        if not ShopifyAssignedID.FindSet() then
            exit(false);
        repeat
            if SpfyAssignedIDMgt.GetAssignedShopifyID(ShopifyAssignedID."BC Record ID", "NPR Spfy ID Type"::"Store Code") = ShopifyStoreCode then
                if RecRef.Get(ShopifyAssignedID."BC Record ID") then begin
                    RecRef.SetTable(SalesHeader);
                    if SalesHeader."Document Type" = SalesHeader."Document Type"::"Return Order" then
                        exit(true);
                end;
        until ShopifyAssignedID.Next() = 0;
        exit(false);
    end;

    /// <summary>
    /// The return's open Return Order: the named draft, a draft carrying its ids, or the order its receipt awaits an invoice for.
    /// </summary>
    internal procedure FindOpenReturnOrderNo(ShopifyStoreCode: Code[20]; SourceDocType: Enum "NPR Spfy Legacy Return Source"; SourceDocId: Text[30]; NamedDraftNo: Code[20]): Code[20]
    var
        ReturnReceiptHeader: Record "Return Receipt Header";
        SalesHeader: Record "Sales Header";
        PostedDocNo: Code[20];
        IsCreditMemo: Boolean;
    begin
        if NamedDraftNo <> '' then
            if SalesHeader.Get(SalesHeader."Document Type"::"Return Order", NamedDraftNo) then
                exit(SalesHeader."No.");
        if FindDraftForReturn(ShopifyStoreCode, SourceDocType, SourceDocId, SalesHeader) then
            exit(SalesHeader."No.");
        if FindPostedDocumentForReturn(ShopifyStoreCode, SourceDocType, SourceDocId, PostedDocNo, IsCreditMemo) then
            if not IsCreditMemo then
                if ReturnReceiptHeader.Get(PostedDocNo) then
                    if ReturnOrderAwaitsInvoice(ReturnReceiptHeader) then
                        exit(ReturnReceiptHeader."Return Order No.");
        exit('');
    end;

    /// <summary>
    /// Whether the user closed the return or refund by hand on either import path: Dismissed in the legacy queue, or Credited by Hand in the event log. Neither path may credit it then; the note says where it was closed.
    /// </summary>
    internal procedure ClosedByHand(ShopifyStoreCode: Code[20]; SourceDocType: Enum "NPR Spfy Legacy Return Source"; ShopifyId: Text[30]; DocumentCaption: Text; var ClosedByHandNote: Text): Boolean
    var
        QueueRow: Record "NPR Spfy NC Return Queue";
        LogEntry: Record "NPR Spfy Event Log Entry";
        DismissedMsg: Label 'This %1 was dismissed in the %2, so it is not imported.', Comment = '%1 = Shopify document caption, e.g. refund 5714 of order #1146, %2 = Shopify Legacy Return Queue table caption';
        CreditedByHandMsg: Label 'This %1 was marked as credited by hand in the %2, so it is not imported.', Comment = '%1 = Shopify document caption, e.g. refund 5714 of order #1146, %2 = Shopify Event Log table caption';
    begin
        ClosedByHandNote := '';
        if ShopifyId = '' then
            exit(false);

        QueueRow.SetCurrentKey("Shopify Store Code", "Source Doc. Type", "Source Doc. ID");
        QueueRow.SetRange("Shopify Store Code", ShopifyStoreCode);
        QueueRow.SetRange("Source Doc. Type", SourceDocType);
        QueueRow.SetRange("Source Doc. ID", ShopifyId);
        QueueRow.SetRange(Status, QueueRow.Status::Dismissed);
        QueueRow.ReadIsolation := IsolationLevel::ReadCommitted;
        if not QueueRow.IsEmpty() then begin
            ClosedByHandNote := StrSubstNo(DismissedMsg, DocumentCaption, QueueRow.TableCaption());
            exit(true);
        end;

        LogEntry.SetCurrentKey(Type, "Store Code", "Shopify ID");
        LogEntry.SetRange(Type, LogEntry.Type::"Incoming Sales Order");
        LogEntry.SetRange("Store Code", ShopifyStoreCode);
        LogEntry.SetRange("Shopify ID", ShopifyId);
        if SourceDocType = SourceDocType::Refund then
            LogEntry.SetRange("Document Type", LogEntry."Document Type"::Refund)
        else
            LogEntry.SetRange("Document Type", LogEntry."Document Type"::"Return Order");
        LogEntry.SetRange("Review Status", LogEntry."Review Status"::"Credited by Hand");
        LogEntry.ReadIsolation := IsolationLevel::ReadCommitted;
        if not LogEntry.IsEmpty() then begin
            ClosedByHandNote := StrSubstNo(CreditedByHandMsg, DocumentCaption, LogEntry.TableCaption());
            exit(true);
        end;
        exit(false);
    end;

    internal procedure IsGiftCardRefundTxn(var TempRefundTxnBuffer: Record "NPR Spfy Refund Txn Buffer" temporary): Boolean
    begin
        exit((TempRefundTxnBuffer."Gift Card Id" <> '') or IsGiftCardGateway(TempRefundTxnBuffer.Gateway));
    end;

    /// <summary>
    /// Shopify store credit is a customer liability like a gift card, but has no retail voucher behind it.
    /// </summary>
    internal procedure IsStoreCreditRefundTxn(var TempRefundTxnBuffer: Record "NPR Spfy Refund Txn Buffer" temporary): Boolean
    begin
        exit(IsStoreCreditGateway(TempRefundTxnBuffer.Gateway));
    end;

    /// <summary>
    /// A refund to a gift card or to store credit stays with Shopify as a customer liability; told apart by the gateway, which the refund payment lines carry too.
    /// </summary>
    internal procedure IsLiabilityGateway(Gateway: Text): Boolean
    begin
        exit(IsGiftCardGateway(Gateway) or IsStoreCreditGateway(Gateway));
    end;

    internal procedure IsGiftCardGateway(Gateway: Text): Boolean
    begin
        exit(StrPos(UpperCase(Gateway), 'GIFT') > 0);
    end;

    local procedure IsStoreCreditGateway(Gateway: Text): Boolean
    begin
        exit(StrPos(UpperCase(Gateway), 'STORE_CREDIT') > 0);
    end;

    /// <summary>
    /// Reports the last error to Sentry when it is a programming bug, tagged with the store and the return; true when it reported.
    /// </summary>
    internal procedure ReportProgrammingBugToSentry(ShopifyStoreCode: Code[20]; ReturnId: Text[30]; TransactionName: Text; Operation: Text): Boolean
    var
        Sentry: Codeunit "NPR Sentry";
        SentryErrorHandling: Codeunit "NPR Sentry Error Handling";
    begin
        if not SentryErrorHandling.IsLastErrorAProgrammingBug() then
            exit(false);
        Sentry.InitScopeAndTransaction(TransactionName, Operation);
        Sentry.AddTransactionTag('shopify.store_code', ShopifyStoreCode);
        if ReturnId <> '' then
            Sentry.AddTransactionTag('shopify.return_id', ReturnId);
        Sentry.AddLastErrorIfProgrammingBug();
        Sentry.FinalizeScope();
        exit(true);
    end;

    /// <summary>
    /// Reports the last error as ReportProgrammingBugToSentry does, but once per store and error site for the run that owns ReportedToSentry.
    /// </summary>
    internal procedure ReportProgrammingBugOnce(var ReportedToSentry: List of [Text]; ShopifyStoreCode: Code[20]; ReturnId: Text[30]; LastError: Text; TransactionName: Text; Operation: Text)
    var
        ReportKey: Text;
    begin
        // One report per store and error site per run; the error text names the return and cannot be the key.
        ReportKey := ShopifyStoreCode + '|' + CopyStr(GetLastErrorCallStack(), 1, 250);
        if ReportKey.EndsWith('|') then
            ReportKey += CopyStr(LastError, 1, 250);
        if ReportedToSentry.Contains(ReportKey) then
            exit;
        // The key is recorded only after a report, so a harmless failure at the same site never hides a later bug.
        if ReportProgrammingBugToSentry(ShopifyStoreCode, ReturnId, TransactionName, Operation) then
            ReportedToSentry.Add(ReportKey);
    end;

    /// <summary>
    /// Raises why a return received but not credited cannot be imported: its Return Order still awaits the invoice, or it was invoiced outside the import.
    /// </summary>
    internal procedure ErrorReceivedNotInvoiced(DisplayName: Text[50]; ReturnReceiptHeader: Record "Return Receipt Header"; InvoicedElsewhereHint: Text)
    var
        SalesHeader: Record "Sales Header";
        AlreadyReceivedErr: Label 'Shopify %1 has been received as %2 but not yet invoiced, so the customer has not been credited. Invoice %3 %4 to raise the credit memo.', Comment = '%1 = Shopify document caption, %2 = return receipt no., %3 = document type, e.g. Return Order, %4 = Return Order no.';
        InvoicedElsewhereErr: Label 'Shopify %1 was received as %2, and %3 %4 no longer exists, so it was invoiced outside this import. %5', Comment = '%1 = Shopify document caption, %2 = return receipt no., %3 = document type, e.g. Return Order, %4 = Return Order no., %5 = what the caller suggests doing next';
    begin
        if not ReturnOrderAwaitsInvoice(ReturnReceiptHeader) then begin
            Error(InvoicedElsewhereErr, DisplayName, ReturnReceiptHeader."No.", Format(SalesHeader."Document Type"::"Return Order"), ReturnReceiptHeader."Return Order No.", InvoicedElsewhereHint);
        end;
        Error(AlreadyReceivedErr, DisplayName, ReturnReceiptHeader."No.", Format(SalesHeader."Document Type"::"Return Order"), ReturnReceiptHeader."Return Order No.");
    end;

    /// <summary>
    /// True while the receipt's Return Order still exists; once it is invoiced and gone, there is nothing left to settle.
    /// </summary>
    internal procedure ReturnOrderAwaitsInvoice(ReturnReceiptHeader: Record "Return Receipt Header"): Boolean
    var
        SalesHeader: Record "Sales Header";
    begin
        exit(SalesHeader.Get(SalesHeader."Document Type"::"Return Order", ReturnReceiptHeader."Return Order No."));
    end;

    /// <summary>
    /// Refunds are imported from the later of the store's two start dates. A tie keeps the returns date.
    /// </summary>
    internal procedure RefundsStartingFrom(ShopifyStore: Record "NPR Spfy Store"): DateTime
    var
        StartingFromCaption: Text;
    begin
        exit(RefundsStartingFrom(ShopifyStore, StartingFromCaption));
    end;

    /// <summary>
    /// As above, with the caption of the field the date came from.
    /// </summary>
    internal procedure RefundsStartingFrom(ShopifyStore: Record "NPR Spfy Store"; var StartingFromCaption: Text): DateTime
    begin
        if ShopifyStore."Get Refunds Starting From" > ShopifyStore."Get Returns Starting From" then begin
            StartingFromCaption := ShopifyStore.FieldCaption("Get Refunds Starting From");
            exit(ShopifyStore."Get Refunds Starting From");
        end;
        StartingFromCaption := ShopifyStore.FieldCaption("Get Returns Starting From");
        exit(ShopifyStore."Get Returns Starting From");
    end;

    /// <summary>
    /// A refund belongs to a return when its return node is an object.
    /// </summary>
    internal procedure RefundHasReturn(RefundNode: JsonToken): Boolean
    var
        ReturnToken: JsonToken;
    begin
        if not RefundNode.SelectToken('return', ReturnToken) then
            exit(false);
        exit(ReturnToken.IsObject());
    end;

    /// <summary>
    /// How a user closes a return or refund handled by hand on the import that is active: the legacy queue row is dismissed, the Ecommerce event log entry is marked as credited by hand.
    /// </summary>
    internal procedure CloseByHandAction(): Text
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyEcommOrderExp: Codeunit "NPR Spfy Ecommerce Order Exp";
        DismissQueueRowLbl: Label 'dismiss the queue row', Comment = 'Ends a sentence such as "Handle it manually and ..."';
        MarkCreditedByHandLbl: Label 'run Mark as Credited by Hand on its %1 entry', Comment = 'Ends a sentence such as "Handle it manually and ...". %1 = Shopify Event Log table caption';
    begin
        if ShopifyEcommOrderExp.IsFeatureEnabled() then
            exit(StrSubstNo(MarkCreditedByHandLbl, SpfyEventLogEntry.TableCaption()));
        exit(DismissQueueRowLbl);
    end;

    /// <summary>
    /// How a user imports a return again on the import that is active.
    /// </summary>
    internal procedure ImportAgainAction(): Text
    var
        SpfyEventLogEntry: Record "NPR Spfy Event Log Entry";
        ShopifyEcommOrderExp: Codeunit "NPR Spfy Ecommerce Order Exp";
        DiscardDraftAndRetryLbl: Label 'Discard Draft and Retry queues it again', Comment = 'Ends a sentence such as "Once the return is closed, ..."';
        ProcessDocumentLbl: Label 'Process Document on its %1 entry imports it', Comment = 'Ends a sentence such as "Once the return is closed, ...". %1 = Shopify Event Log table caption';
    begin
        if ShopifyEcommOrderExp.IsFeatureEnabled() then
            exit(StrSubstNo(ProcessDocumentLbl, SpfyEventLogEntry.TableCaption()));
        exit(DiscardDraftAndRetryLbl);
    end;

    /// <summary>
    /// The refunds the order list reads per order; as many back means more may exist.
    /// </summary>
    internal procedure RefundListSize(): Integer
    begin
        exit(50);
    end;
}
