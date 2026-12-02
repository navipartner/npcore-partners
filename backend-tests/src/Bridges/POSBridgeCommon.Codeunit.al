codeunit 85661 "NPR POS Bridge Common"
{
    Access = Internal;

    internal procedure ReadUtf8File(FileName: Text) Content: Text
    var
        TempBlob: Codeunit "Temp Blob";
        InFile: File;
        RawInS: InStream;
        BlobOutS: OutStream;
        Utf8InS: InStream;
        LineText: Text;
    begin
        InFile.TextMode(false);
        InFile.WriteMode(false);
        InFile.Open(FileName);
        InFile.CreateInStream(RawInS);
        TempBlob.CreateOutStream(BlobOutS);
        CopyStream(BlobOutS, RawInS);
        InFile.Close();

        TempBlob.CreateInStream(Utf8InS, TextEncoding::UTF8);
        while not Utf8InS.EOS() do begin
            Utf8InS.ReadText(LineText);
            Content += LineText;
        end;
    end;

    internal procedure WriteUtf8File(FileName: Text; Content: Text)
    var
        TempBlob: Codeunit "Temp Blob";
        OutFile: File;
        BlobOutS: OutStream;
        BlobInS: InStream;
        RawOutS: OutStream;
    begin
        TempBlob.CreateOutStream(BlobOutS, TextEncoding::UTF8);
        BlobOutS.WriteText(Content);
        TempBlob.CreateInStream(BlobInS);

        OutFile.TextMode(false);
        OutFile.WriteMode(true);
        OutFile.Create(FileName);
        OutFile.CreateOutStream(RawOutS);
        CopyStream(RawOutS, BlobInS);
        OutFile.Close();
    end;

    internal procedure FormatErrorJson(ErrText: Text) OutText: Text
    var
        Obj: JsonObject;
    begin
        Obj.Add('Success', false);
        Obj.Add('ErrorMessage', ErrText);
        Obj.WriteTo(OutText);
    end;

    internal procedure FormatUnitStatus(StatusParam: Option OPEN,CLOSED,EOD,INACTIVE): Text
    begin
        case StatusParam of
            StatusParam::OPEN:
                exit('OPEN');
            StatusParam::CLOSED:
                exit('CLOSED');
            StatusParam::EOD:
                exit('EOD');
            StatusParam::INACTIVE:
                exit('INACTIVE');
            else
                exit(UpperCase(Format(StatusParam)));
        end;
    end;

    internal procedure BuildQueryStateJson(UnitNoParam: Code[10]; IncludeUnitLayout: Boolean) ResText: Text
    var
        POSUnit: Record "NPR POS Unit";
        POSSale: Record "NPR POS Sale";
        POSSaleLine: Record "NPR POS Sale Line";
        POSPaymentLine: Record "NPR POS Sale Line";
        POSEntry: Record "NPR POS Entry";
        POSCheckpoint: Record "NPR POS Workshift Checkpoint";
        EftReq: Record "NPR EFT Transaction Request";
        Resp: JsonObject;
        SalesArr: JsonArray;
        LinesArr: JsonArray;
        PaymentsArr: JsonArray;
        EntriesArr: JsonArray;
        CheckpointsArr: JsonArray;
        EftArr: JsonArray;
        Obj: JsonObject;
    begin
        Resp.Add('Success', true);
        Resp.Add('unitNo', UnitNoParam);
        if POSUnit.Get(UnitNoParam) then begin
            Resp.Add('unitStatus', FormatUnitStatus(POSUnit.Status));
            if IncludeUnitLayout then
                Resp.Add('unitLayoutCode', POSUnit."POS Layout Code");
        end;

        if UnitNoParam <> '' then
            POSSale.SetRange("Register No.", UnitNoParam);
        if POSSale.FindSet() then
            repeat
                Clear(Obj);
                Obj.Add('posUnitNo', POSSale."Register No.");
                Obj.Add('salesTicketNo', POSSale."Sales Ticket No.");
                Obj.Add('salespersonCode', POSSale."Salesperson Code");
                SalesArr.Add(Obj);
            until POSSale.Next() = 0;
        Resp.Add('sales', SalesArr);

        if UnitNoParam <> '' then
            POSSaleLine.SetRange("Register No.", UnitNoParam);
        POSSaleLine.SetFilter("Line Type", '<>%1', POSSaleLine."Line Type"::"POS Payment");
        if POSSaleLine.FindSet() then
            repeat
                Clear(Obj);
                Obj.Add('salesTicketNo', POSSaleLine."Sales Ticket No.");
                Obj.Add('lineNo', POSSaleLine."Line No.");
                Obj.Add('no', POSSaleLine."No.");
                Obj.Add('description', POSSaleLine.Description);
                Obj.Add('quantity', POSSaleLine.Quantity);
                Obj.Add('unitPrice', POSSaleLine."Unit Price");
                Obj.Add('amount', POSSaleLine."Amount Including VAT");
                LinesArr.Add(Obj);
            until POSSaleLine.Next() = 0;
        Resp.Add('saleLines', LinesArr);

        if UnitNoParam <> '' then
            POSPaymentLine.SetRange("Register No.", UnitNoParam);
        POSPaymentLine.SetRange("Line Type", POSPaymentLine."Line Type"::"POS Payment");
        if POSPaymentLine.FindSet() then
            repeat
                Clear(Obj);
                Obj.Add('salesTicketNo', POSPaymentLine."Sales Ticket No.");
                Obj.Add('lineNo', POSPaymentLine."Line No.");
                Obj.Add('paymentType', POSPaymentLine."No.");
                Obj.Add('amount', POSPaymentLine."Amount Including VAT");
                PaymentsArr.Add(Obj);
            until POSPaymentLine.Next() = 0;
        Resp.Add('paymentLines', PaymentsArr);

        if UnitNoParam <> '' then
            POSEntry.SetRange("POS Unit No.", UnitNoParam);
        if POSEntry.FindSet() then
            repeat
                Clear(Obj);
                Obj.Add('entryNo', POSEntry."Entry No.");
                Obj.Add('documentNo', POSEntry."Document No.");
                Obj.Add('entryType', Format(POSEntry."Entry Type"));
                EntriesArr.Add(Obj);
            until POSEntry.Next() = 0;
        Resp.Add('entries', EntriesArr);

        if UnitNoParam <> '' then
            POSCheckpoint.SetRange("POS Unit No.", UnitNoParam);
        if POSCheckpoint.FindSet() then
            repeat
                Clear(Obj);
                Obj.Add('entryNo', POSCheckpoint."Entry No.");
                Obj.Add('open', POSCheckpoint.Open);
                Obj.Add('type', Format(POSCheckpoint.Type));
                CheckpointsArr.Add(Obj);
            until POSCheckpoint.Next() = 0;
        Resp.Add('workshiftCheckpoints', CheckpointsArr);

        if UnitNoParam <> '' then
            EftReq.SetRange("Register No.", UnitNoParam);
        if EftReq.FindSet() then
            repeat
                Clear(Obj);
                Obj.Add('entryNo', EftReq."Entry No.");
                Obj.Add('successful', EftReq.Successful);
                Obj.Add('amountInput', EftReq."Amount Input");
                Obj.Add('amountOutput', EftReq."Amount Output");
                Obj.Add('integrationType', EftReq."Integration Type");
                EftArr.Add(Obj);
            until EftReq.Next() = 0;
        Resp.Add('eftRequests', EftArr);

        Resp.WriteTo(ResText);
    end;
}
