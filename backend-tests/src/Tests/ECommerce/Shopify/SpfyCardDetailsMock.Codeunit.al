codeunit 85713 "NPR Spfy Card Details Mock" implements "NPR Spfy ICard Details Provider"
{
    Access = Internal;

    // Test double for "NPR Spfy ICard Details Provider": answers every lookup with the card set up here, with no card, or with an
    // error, and records the Shopify payment ids it was asked for and, for a watched document, the most payment lines it had at a lookup.

    var
        _PaymentDetails: JsonObject;
        _HasCard: Boolean;
        _ErrorText: Text;
        _RequestedPaymentIds: List of [Text];
        _WatchedDocumentTableNo: Integer;
        _WatchedDocumentNo: Code[20];
        _MostPaymentLinesAtLookup: Integer;

    procedure SetCard(CardCompany: Text; Last4: Text; ExpirationMonth: Integer; ExpirationYear: Integer)
    begin
        Clear(_PaymentDetails);
        if CardCompany <> '' then
            _PaymentDetails.Add('company', CardCompany);
        _PaymentDetails.Add('number', Last4);
        _PaymentDetails.Add('expirationMonth', ExpirationMonth);
        _PaymentDetails.Add('expirationYear', ExpirationYear);
        _HasCard := true;
    end;

    procedure SetNoCard()
    begin
        Clear(_PaymentDetails);
        _HasCard := false;
    end;

    procedure SetError(ErrorText: Text)
    begin
        _ErrorText := ErrorText;
    end;

    procedure RequestCount(): Integer
    begin
        exit(_RequestedPaymentIds.Count());
    end;

    procedure RequestedPaymentId(Index: Integer): Text
    begin
        exit(_RequestedPaymentIds.Get(Index));
    end;

    procedure WatchPaymentLines(DocumentTableNo: Integer; DocumentNo: Code[20])
    begin
        _WatchedDocumentTableNo := DocumentTableNo;
        _WatchedDocumentNo := DocumentNo;
        _MostPaymentLinesAtLookup := 0;
    end;

    procedure MostPaymentLinesAtLookup(): Integer
    begin
        exit(_MostPaymentLinesAtLookup);
    end;

    procedure GetPaymentDetails(CardDetailsSource: Record "NPR Spfy Card Details Source"; ShopifyPaymentId: Text; var PaymentDetails: JsonObject): Boolean
    begin
        _RequestedPaymentIds.Add(ShopifyPaymentId);
        CountWatchedPaymentLines();
        if _ErrorText <> '' then
            Error(_ErrorText);
        if not _HasCard then
            exit(false);
        PaymentDetails := _PaymentDetails.Clone().AsObject();
        exit(true);
    end;

    local procedure CountWatchedPaymentLines()
    var
        PaymentLine: Record "NPR Magento Payment Line";
    begin
        if _WatchedDocumentTableNo = 0 then
            exit;
        PaymentLine.SetRange("Document Table No.", _WatchedDocumentTableNo);
        PaymentLine.SetRange("Document No.", _WatchedDocumentNo);
        if PaymentLine.Count() > _MostPaymentLinesAtLookup then
            _MostPaymentLinesAtLookup := PaymentLine.Count();
    end;
}
