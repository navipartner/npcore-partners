codeunit 6184900 "NPR Spfy Card Details Mgt."
{
    Access = Internal;

    var
        _JsonHelper: Codeunit "NPR Json Helper";
        _Provider: Interface "NPR Spfy ICard Details Provider";
        _ProviderSet: Boolean;
        _LookedUpKeyTok: Label 'nprCardDetailsLookedUp', Locked = true;

    /// <summary>
    /// Replaces the provider the card details source names, so tests never call a payment provider.
    /// </summary>
    internal procedure SetProvider(Provider: Interface "NPR Spfy ICard Details Provider")
    begin
        _Provider := Provider;
        _ProviderSet := true;
    end;

    /// <summary>
    /// Replaces the transaction with a copy carrying the card Shopify did not send, looked up at the provider of the gateway's enabled
    /// card details source. Refunds and captures are looked up through their authorization or sale in OrderTransactions.
    /// </summary>
    internal procedure EnrichTransaction(var Transaction: JsonToken; OrderTransactions: JsonArray; ShopifyStoreCode: Code[20])
    var
        LookedUpCards: Dictionary of [Text, Text];
    begin
        EnrichTransaction(Transaction, OrderTransactions, ShopifyStoreCode, LookedUpCards);
    end;

    local procedure EnrichTransaction(var Transaction: JsonToken; OrderTransactions: JsonArray; ShopifyStoreCode: Code[20]; var LookedUpCards: Dictionary of [Text, Text])
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
        PaymentTransaction: JsonToken;
        PaymentDetails: JsonObject;
        ShopifyPaymentId: Text;
        CardJson: Text;
    begin
        if _JsonHelper.GetJText(Transaction, 'paymentDetails.company', false) <> '' then
            exit;
        if WasLookedUp(Transaction) then
            exit;
        if not FindEnabledSource(Transaction, ShopifyStoreCode, CardDetailsSource) then
            exit;
        if not FindPaymentTransaction(Transaction, OrderTransactions, PaymentTransaction) then
            exit;
        ShopifyPaymentId := _JsonHelper.GetJText(PaymentTransaction, 'paymentId', false);
        if ShopifyPaymentId = '' then
            exit;
        if LookedUpCards.Get(ShopifyPaymentId, CardJson) then
            PaymentDetails.ReadFrom(CardJson)
        else begin
            if not GetProvider(CardDetailsSource).GetPaymentDetails(CardDetailsSource, ShopifyPaymentId, PaymentDetails) then
                Clear(PaymentDetails);
            PaymentDetails.WriteTo(CardJson);
            LookedUpCards.Add(ShopifyPaymentId, CardJson);
        end;

        Transaction := Transaction.Clone();
        if PaymentDetails.Keys().Count() > 0 then
            MergePaymentDetails(Transaction, PaymentDetails);
        // Also when no card was found, so the payment line does not ask the provider a second time.
        Transaction.AsObject().Add(_LookedUpKeyTok, true);
    end;

    local procedure WasLookedUp(Transaction: JsonToken): Boolean
    begin
        if not Transaction.IsObject() then
            exit(false);
        exit(Transaction.AsObject().Contains(_LookedUpKeyTok));
    end;

    /// <summary>
    /// EnrichNewPayments for the transactions of a Shopify order JSON, as the Ecommerce import reads it.
    /// </summary>
    internal procedure EnrichDocumentTransactions(Response: JsonToken; ShopifyStoreCode: Code[20]; DocumentRecordId: RecordId)
    var
        Transactions: JsonToken;
    begin
        if not Response.SelectToken('data.order.transactions', Transactions) then
            exit;
        if Transactions.IsArray() then
            EnrichNewPayments(Transactions.AsArray(), ShopifyStoreCode, DocumentRecordId);
    end;

    /// <summary>
    /// Looks up, in place, the cards of the order's successful authorizations and sales that have no payment line on the document yet,
    /// before the caller writes anything, so no lock is held while the provider answers and the payment lines built afterwards need no
    /// lookup of their own. An empty DocumentRecordId stands for a document not created yet, whose payments are all new.
    /// </summary>
    internal procedure EnrichNewPayments(Transactions: JsonArray; ShopifyStoreCode: Code[20]; DocumentRecordId: RecordId)
    var
        Transaction: JsonToken;
        LookupTransactions: JsonArray;
        LookedUpCards: Dictionary of [Text, Text];
        Index: Integer;
    begin
        LookupTransactions := Transactions.Clone().AsArray();
        for Index := 0 to Transactions.Count() - 1 do begin
            Transactions.Get(Index, Transaction);
            if IsSuccessfulPayment(Transaction) then
                if NeedsLookup(Transaction, ShopifyStoreCode) then
                    if not HasPaymentLine(Transaction, DocumentRecordId) then begin
                        EnrichTransaction(Transaction, LookupTransactions, ShopifyStoreCode, LookedUpCards);
                        Transactions.Set(Index, Transaction);
                    end;
        end;
    end;

    /// <summary>
    /// The cheap checks EnrichTransaction starts with, so a store without a card details source reads no payment lines.
    /// </summary>
    local procedure NeedsLookup(Transaction: JsonToken; ShopifyStoreCode: Code[20]): Boolean
    var
        CardDetailsSource: Record "NPR Spfy Card Details Source";
    begin
        if _JsonHelper.GetJText(Transaction, 'paymentDetails.company', false) <> '' then
            exit(false);
        if WasLookedUp(Transaction) then
            exit(false);
        exit(FindEnabledSource(Transaction, ShopifyStoreCode, CardDetailsSource));
    end;

    /// <summary>
    /// Whether the document already has a payment line for the transaction, found the way the payment line update finds it: through
    /// the line's Entry ID.
    /// </summary>
    local procedure HasPaymentLine(Transaction: JsonToken; DocumentRecordId: RecordId): Boolean
    var
        PaymentLine: Record "NPR Magento Payment Line";
        SalesHeader: Record "Sales Header";
        SalesInvoiceHeader: Record "Sales Invoice Header";
        ShopifyAssignedID: Record "NPR Spfy Assigned ID";
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        DocumentRecRef: RecordRef;
        DocumentType: Enum "Sales Document Type";
        DocumentNo: Code[20];
        TransactionId: Text[30];
    begin
        if DocumentRecordId.TableNo() = 0 then
            exit(false);
        if not DocumentRecRef.Get(DocumentRecordId) then
            exit(false);
        case DocumentRecordId.TableNo() of
            Database::"Sales Header":
                begin
                    DocumentRecRef.SetTable(SalesHeader);
                    DocumentType := SalesHeader."Document Type";
                    DocumentNo := SalesHeader."No.";
                end;
            Database::"Sales Invoice Header":
                begin
                    DocumentRecRef.SetTable(SalesInvoiceHeader);
                    DocumentNo := SalesInvoiceHeader."No.";
                end;
            else
                exit(false);
        end;

        TransactionId := CopyStr(SpfyIntegrationMgt.RemoveUntil(_JsonHelper.GetJText(Transaction, 'id', false), '/'), 1, MaxStrLen(TransactionId));
        SpfyAssignedIDMgt.FilterWhereUsedInTable(Database::"NPR Magento Payment Line", "NPR Spfy ID Type"::"Entry ID", TransactionId, ShopifyAssignedID);
        if ShopifyAssignedID.FindSet() then
            repeat
                if PaymentLine.Get(ShopifyAssignedID."BC Record ID") then
                    if (PaymentLine."Document Table No." = DocumentRecordId.TableNo()) and (PaymentLine."Document No." = DocumentNo) then
                        if (DocumentRecordId.TableNo() = Database::"Sales Invoice Header") or (PaymentLine."Document Type" = DocumentType) then
                            exit(true);
            until ShopifyAssignedID.Next() = 0;
        exit(false);
    end;

    local procedure IsSuccessfulPayment(Transaction: JsonToken): Boolean
    begin
        if UpperCase(_JsonHelper.GetJText(Transaction, 'status', false)) <> 'SUCCESS' then
            exit(false);
        exit(UpperCase(_JsonHelper.GetJText(Transaction, 'kind', false)) in ['AUTHORIZATION', 'SALE']);
    end;

    local procedure FindEnabledSource(Transaction: JsonToken; ShopifyStoreCode: Code[20]; var CardDetailsSource: Record "NPR Spfy Card Details Source"): Boolean
    var
        PaymentGateway: Text;
    begin
        PaymentGateway := _JsonHelper.GetJText(Transaction, 'gateway', false);
        if (ShopifyStoreCode = '') or (PaymentGateway = '') or (StrLen(PaymentGateway) > MaxStrLen(CardDetailsSource."Payment Gateway")) then
            exit(false);
        if not CardDetailsSource.Get(ShopifyStoreCode, PaymentGateway) then
            exit(false);
        exit(CardDetailsSource.Enabled);
    end;

    local procedure FindPaymentTransaction(Transaction: JsonToken; OrderTransactions: JsonArray; var PaymentTransaction: JsonToken): Boolean
    var
        ParentTransactionId: Text;
        Kind: Text;
        Step: Integer;
    begin
        // A refund's parent is the capture, whose parent is the authorization. The step limit only guards against a parent cycle.
        PaymentTransaction := Transaction;
        for Step := 1 to 5 do begin
            Kind := UpperCase(_JsonHelper.GetJText(PaymentTransaction, 'kind', false));
            if Kind in ['AUTHORIZATION', 'SALE'] then
                exit(true);
            ParentTransactionId := _JsonHelper.GetJText(PaymentTransaction, 'parentTransaction.id', false);
            if ParentTransactionId = '' then
                exit(false);
            if not FindTransaction(OrderTransactions, ParentTransactionId, PaymentTransaction) then
                exit(false);
        end;
        exit(false);
    end;

    local procedure FindTransaction(OrderTransactions: JsonArray; TransactionId: Text; var Transaction: JsonToken): Boolean
    var
        Candidate: JsonToken;
    begin
        foreach Candidate in OrderTransactions do
            if _JsonHelper.GetJText(Candidate, 'id', false) = TransactionId then begin
                Transaction := Candidate;
                exit(true);
            end;
        exit(false);
    end;

    local procedure MergePaymentDetails(var Transaction: JsonToken; PaymentDetails: JsonObject)
    var
        TransactionObject: JsonObject;
        ExistingDetails: JsonToken;
        MergedDetails: JsonObject;
        DetailValue: JsonToken;
        KeyName: Text;
    begin
        TransactionObject := Transaction.AsObject();
        if TransactionObject.Get('paymentDetails', ExistingDetails) then
            if ExistingDetails.IsObject() then
                MergedDetails := ExistingDetails.AsObject();
        foreach KeyName in PaymentDetails.Keys() do begin
            PaymentDetails.Get(KeyName, DetailValue);
            if MergedDetails.Contains(KeyName) then
                MergedDetails.Replace(KeyName, DetailValue)
            else
                MergedDetails.Add(KeyName, DetailValue);
        end;
        if TransactionObject.Contains('paymentDetails') then
            TransactionObject.Replace('paymentDetails', MergedDetails)
        else
            TransactionObject.Add('paymentDetails', MergedDetails);
    end;

    local procedure GetProvider(CardDetailsSource: Record "NPR Spfy Card Details Source"): Interface "NPR Spfy ICard Details Provider"
    begin
        if _ProviderSet then
            exit(_Provider);
        exit(CardDetailsSource.Provider);
    end;
}
