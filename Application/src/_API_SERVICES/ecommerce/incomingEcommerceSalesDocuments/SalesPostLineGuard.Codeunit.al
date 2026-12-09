codeunit 6184749 "NPR Sales Post Line Guard"
{
    Access = Internal;
    EventSubscriberInstance = Manual;

    var
        _DocumentType: Enum "Sales Document Type";
        _DocumentNo: Code[20];
        _PreparedQuantities: Dictionary of [Integer, Text];

    internal procedure RememberPreparedLines(SalesHeader: Record "Sales Header")
    var
        SalesLine: Record "Sales Line";
    begin
        _DocumentType := SalesHeader."Document Type";
        _DocumentNo := SalesHeader."No.";
        Clear(_PreparedQuantities);

        SalesLine.SetRange("Document Type", SalesHeader."Document Type");
        SalesLine.SetRange("Document No.", SalesHeader."No.");
        SalesLine.SetLoadFields("Qty. to Ship", "Return Qty. to Receive", "Qty. to Invoice");
        if SalesLine.FindSet() then
            repeat
                _PreparedQuantities.Add(SalesLine."Line No.", QuantitiesToPost(SalesLine));
            until SalesLine.Next() = 0;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Sales-Post", 'OnBeforePostLines', '', false, false)]
    local procedure StopIfPreparedLinesChanged(var SalesLine: Record "Sales Line"; SalesHeader: Record "Sales Header")
    var
        TempSalesLine: Record "Sales Line" temporary;
        LineNo: Integer;
        LinesChangedErr: Label 'The quantities to post on line %3 of %1 %2 were changed while the document was being posted. Nothing was posted.', Comment = '%1 = document type, %2 = document no., %3 = line no.';
    begin
        if (SalesHeader."Document Type" <> _DocumentType) or (SalesHeader."No." <> _DocumentNo) then
            exit;
        _DocumentNo := '';

        TempSalesLine.Copy(SalesLine, true);
        TempSalesLine.Reset();
        foreach LineNo in _PreparedQuantities.Keys() do
            if TempSalesLine.Get(SalesHeader."Document Type", SalesHeader."No.", LineNo) then
                if QuantitiesToPost(TempSalesLine) <> _PreparedQuantities.Get(LineNo) then
                    Error(LinesChangedErr, SalesHeader."Document Type", SalesHeader."No.", LineNo);
    end;

    local procedure QuantitiesToPost(SalesLine: Record "Sales Line"): Text
    begin
        exit(Format(SalesLine."Qty. to Ship", 0, 9) + '|' + Format(SalesLine."Return Qty. to Receive", 0, 9) + '|' + Format(SalesLine."Qty. to Invoice", 0, 9));
    end;
}
