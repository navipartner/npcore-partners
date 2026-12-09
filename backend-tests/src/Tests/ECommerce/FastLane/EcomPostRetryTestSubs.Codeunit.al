codeunit 85639 "NPR Ecom Post Retry Test Subs"
{
    EventSubscriberInstance = Manual;

    var
        _SalesOrderNo: Code[20];
        _LineNo: Integer;
        _QtyToShip: Decimal;
        _QtyToInvoice: Decimal;
        _DeleteLine: Boolean;
        _FailEcomPostId: Guid;
        _InvoiceOrderNo: Code[20];
        _InvoicePosted: Boolean;

    procedure ChangeLineWhenPostingStarts(SalesOrderNo: Code[20]; LineNo: Integer; QtyToShip: Decimal; QtyToInvoice: Decimal)
    begin
        _SalesOrderNo := SalesOrderNo;
        _LineNo := LineNo;
        _QtyToShip := QtyToShip;
        _QtyToInvoice := QtyToInvoice;
        _DeleteLine := false;
    end;

    procedure DeleteLineWhenPostingStarts(SalesOrderNo: Code[20]; LineNo: Integer)
    begin
        _SalesOrderNo := SalesOrderNo;
        _LineNo := LineNo;
        _DeleteLine := true;
    end;

    procedure FailWhenEcomPostStarts(EcomId: Guid)
    begin
        _FailEcomPostId := EcomId;
    end;

    procedure InvoiceWhenShipped(SalesOrderNo: Code[20])
    begin
        _InvoiceOrderNo := SalesOrderNo;
        _InvoicePosted := false;
    end;

    procedure InvoicePosted(): Boolean
    begin
        exit(_InvoicePosted);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnAfterPostSalesDoc', '', false, false)]
    local procedure InvoiceAfterShipment(var SalesHeader: Record "Sales Header")
    var
        OrderToInvoice: Record "Sales Header";
    begin
        if (_InvoiceOrderNo = '') or (SalesHeader."Document Type" <> SalesHeader."Document Type"::Order) or (SalesHeader."No." <> _InvoiceOrderNo) then
            exit;
        _InvoiceOrderNo := '';
        OrderToInvoice.Get(SalesHeader."Document Type", SalesHeader."No.");
        OrderToInvoice.Ship := false;
        OrderToInvoice.Invoice := true;
        _InvoicePosted := Codeunit.Run(Codeunit::"Sales-Post", OrderToInvoice);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnBeforePostSalesDoc', '', false, false)]
    local procedure ChangeLine(var SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        if (SalesHeader."Document Type" <> SalesHeader."Document Type"::Order) or (SalesHeader."No." <> _SalesOrderNo) then
            exit;
        SalesLine.Get(SalesHeader."Document Type", SalesHeader."No.", _LineNo);
        if _DeleteLine then begin
            SalesLine.Delete(true);
            exit;
        end;
        SalesLine.Validate("Qty. to Ship", _QtyToShip);
        SalesLine.Validate("Qty. to Invoice", _QtyToInvoice);
        SalesLine.Modify(true);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR EcomSalesDocImplEvents", 'OnBeforePostEcomSalesDoc', '', false, false)]
    local procedure FailEcomPost(var EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        if IsNullGuid(_FailEcomPostId) then
            exit;
        if EcomSalesHeader.SystemId = _FailEcomPostId then
            Error(EcomPostFailedMessage());
    end;

    procedure EcomPostFailedMessage(): Text
    var
        EcomPostFailedTok: Label 'MARKER-RETRY the post failed before it started', Locked = true;
    begin
        exit(EcomPostFailedTok);
    end;
}
