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

    local procedure IsGiftCardGateway(Gateway: Text): Boolean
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
    /// Raises why a return received but not credited cannot be imported: its Return Order still awaits the invoice, or it was invoiced outside the import.
    /// </summary>
    internal procedure ErrorReceivedNotInvoiced(DisplayName: Text[50]; ReturnReceiptHeader: Record "Return Receipt Header"; InvoicedElsewhereHint: Text)
    var
        SalesHeader: Record "Sales Header";
        AlreadyReceivedErr: Label 'Shopify %1 has been received as %2 but not yet invoiced, so the customer has not been credited. Invoice %3 %4 to raise the credit memo.', Comment = '%1 = Shopify document caption, %2 = return receipt no., %3 = Sales Header table caption, %4 = Return Order no.';
        InvoicedElsewhereErr: Label 'Shopify %1 was received as %2, and %3 %4 no longer exists, so it was invoiced outside this import. %5', Comment = '%1 = Shopify document caption, %2 = return receipt no., %3 = Sales Header table caption, %4 = Return Order no., %5 = what the caller suggests doing next';
    begin
        if not ReturnOrderAwaitsInvoice(ReturnReceiptHeader) then begin
            Error(InvoicedElsewhereErr, DisplayName, ReturnReceiptHeader."No.", SalesHeader.TableCaption(), ReturnReceiptHeader."Return Order No.", InvoicedElsewhereHint);
        end;
        Error(AlreadyReceivedErr, DisplayName, ReturnReceiptHeader."No.", SalesHeader.TableCaption(), ReturnReceiptHeader."Return Order No.");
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
}
