codeunit 85702 "NPR POS Bridge RapidStart"
{
    Access = Internal;

    var
        _BatchTableId: Integer;
        _BatchSkipTriggers: Boolean;
        _BatchRows: JsonArray;
        _BatchApplied: Integer;
        _BatchSkipped: Integer;
        _BatchTableOpened: Boolean;
        _BatchErrorSamples: JsonArray;

    trigger OnRun()
    begin
        _BatchApplied := 0;
        _BatchSkipped := 0;
        Clear(_BatchErrorSamples);
        _BatchTableOpened := ApplyTableRows(_BatchTableId, _BatchSkipTriggers, _BatchRows, _BatchApplied, _BatchSkipped, _BatchErrorSamples);
    end;

    internal procedure SetBatch(TableIdParam: Integer; SkipTriggersParam: Boolean; RowsArrParam: JsonArray)
    begin
        _BatchTableId := TableIdParam;
        _BatchSkipTriggers := SkipTriggersParam;
        _BatchRows := RowsArrParam;
        _BatchApplied := 0;
        _BatchSkipped := 0;
        _BatchTableOpened := false;
        Clear(_BatchErrorSamples);
    end;

    internal procedure GetBatchStats(var TableOpenedOut: Boolean; var AppliedOut: Integer; var SkippedOut: Integer; var ErrorSamplesOut: JsonArray)
    var
        ErrTok: JsonToken;
    begin
        TableOpenedOut := _BatchTableOpened;
        AppliedOut := _BatchApplied;
        SkippedOut := _BatchSkipped;
        foreach ErrTok in _BatchErrorSamples do
            if ErrorSamplesOut.Count() < 15 then
                ErrorSamplesOut.Add(ErrTok);
    end;

    internal procedure ApplyManifestFromFile(ManifestFileName: Text; var TablesApplied: Integer; var RowsApplied: Integer; var RowsSkipped: Integer; var ErrorSamples: JsonArray)
    var
        BatchWorker: Codeunit "NPR POS Bridge RapidStart";
        TempBlob: Codeunit "Temp Blob";
        ManifestFile: File;
        RawInS: InStream;
        BlobOutS: OutStream;
        InS: InStream;
        LineText: Text;
        TableObj: JsonObject;
        Tok: JsonToken;
        TableId: Integer;
        SkipTriggers: Boolean;
        RowsArr: JsonArray;
        BatchOpened: Boolean;
        BatchApplied: Integer;
        BatchSkipped: Integer;
    begin
        TablesApplied := 0;
        RowsApplied := 0;
        RowsSkipped := 0;

        if not Exists(ManifestFileName) then
            exit;

        ManifestFile.TextMode(false);
        ManifestFile.WriteMode(false);
        ManifestFile.Open(ManifestFileName);
        ManifestFile.CreateInStream(RawInS);
        TempBlob.CreateOutStream(BlobOutS);
        CopyStream(BlobOutS, RawInS);
        ManifestFile.Close();
        TempBlob.CreateInStream(InS, TextEncoding::UTF8);

        while not InS.EOS() do begin
            InS.ReadText(LineText);
            if LineText <> '' then
                if TableObj.ReadFrom(LineText) then begin
                    if TableObj.Get('tableId', Tok) then begin
                        TableId := Tok.AsValue().AsInteger();
                        SkipTriggers := true;
                        if TableObj.Get('skipTriggers', Tok) then
                            SkipTriggers := Tok.AsValue().AsBoolean();
                        if TableObj.Get('rows', Tok) then begin
                            RowsArr := Tok.AsArray();
                            Commit();
                            ClearLastError();
                            BatchWorker.SetBatch(TableId, SkipTriggers, RowsArr);
                            if BatchWorker.Run() then begin
                                Commit();
                                BatchWorker.GetBatchStats(BatchOpened, BatchApplied, BatchSkipped, ErrorSamples);
                                if BatchOpened then
                                    TablesApplied += 1;
                                RowsApplied += BatchApplied;
                                RowsSkipped += BatchSkipped;
                            end else begin
                                RowsSkipped += RowsArr.Count();
                                if ErrorSamples.Count() < 15 then
                                    ErrorSamples.Add(StrSubstNo('Table %1: %2', TableId, GetLastErrorText()));
                            end;
                        end;
                    end;
                end else begin
                    RowsSkipped += 1;
                    if ErrorSamples.Count() < 15 then
                        ErrorSamples.Add(StrSubstNo('Malformed JSONL line (len=%1): %2', StrLen(LineText), CopyStr(LineText, 1, 80)));
                end;
        end;
    end;

    [TryFunction]
    local procedure TryOpenTable(var RecRef: RecordRef; TableId: Integer)
    begin
        RecRef.Open(TableId);
    end;

    local procedure ApplyTableRows(TableId: Integer; SkipTriggers: Boolean; RowsArr: JsonArray; var RowsApplied: Integer; var RowsSkipped: Integer; var ErrorSamples: JsonArray): Boolean
    var
        RecRef: RecordRef;
        FldRef: FieldRef;
        KeyRef: KeyRef;
        PkFieldNos: List of [Integer];
        FieldMap: Dictionary of [Text, Integer];
        FieldIdx: Integer;
        KeyIdx: Integer;
        RowTok: JsonToken;
        RowObj: JsonObject;
        NormName: Text;
    begin
        if TableId >= 2000000000 then begin
            RowsSkipped += RowsArr.Count();
            exit(false);
        end;

        if not TryOpenTable(RecRef, TableId) then begin
            RowsSkipped += RowsArr.Count();
            exit(false);
        end;

        KeyRef := RecRef.KeyIndex(1);
        for KeyIdx := 1 to KeyRef.FieldCount() do begin
            FldRef := KeyRef.FieldIndex(KeyIdx);
            PkFieldNos.Add(FldRef.Number);
        end;

        for FieldIdx := 1 to RecRef.FieldCount() do begin
            FldRef := RecRef.FieldIndex(FieldIdx);
            if (FldRef.Number > 0) and (FldRef.Number < 2000000000) and (FldRef.Class = FieldClass::Normal) and (FldRef.Active) then begin
                NormName := NormalizeFieldName(FldRef.Name);
                if (NormName <> '') and (not FieldMap.ContainsKey(NormName)) then
                    FieldMap.Add(NormName, FldRef.Number);
            end;
        end;

        foreach RowTok in RowsArr do begin
            RowObj := RowTok.AsObject();
            if UpsertRow(TableId, PkFieldNos, FieldMap, RowObj, SkipTriggers, ErrorSamples) then
                RowsApplied += 1
            else
                RowsSkipped += 1;
        end;

        RecRef.Close();
        exit(true);
    end;

    local procedure UpsertRow(TableId: Integer; PkFieldNos: List of [Integer]; FieldMap: Dictionary of [Text, Integer]; RowObj: JsonObject; SkipTriggers: Boolean; var ErrorSamples: JsonArray): Boolean
    var
        RecRef: RecordRef;
        FieldsTok: JsonToken;
        FieldsObj: JsonObject;
        KeyName: Text;
        ValTok: JsonToken;
        ValText: Text;
        FieldNo: Integer;
        FldRef: FieldRef;
        RecordExists: Boolean;
        RunTriggers: Boolean;
        Ok: Boolean;
    begin
        RunTriggers := not SkipTriggers;
        if not RowObj.Get('fields', FieldsTok) then
            exit(false);
        FieldsObj := FieldsTok.AsObject();

        // Open a fresh RecordRef per row because RecordRef.Init() preserves primary key values
        // from the previous row in Business Central (causing blank PK components to inherit stale keys).
        RecRef.Open(TableId);
        RecRef.Init();

        // Populate primary key fields from `fields` using table metadata (RapidStart XML only marks PrimaryKey="1" on row 1).
        foreach KeyName in FieldsObj.Keys() do begin
            if FieldMap.Get(NormalizeFieldName(KeyName), FieldNo) then
                if PkFieldNos.Contains(FieldNo) then begin
                    FieldsObj.Get(KeyName, ValTok);
                    ValText := ValTok.AsValue().AsText();
                    FldRef := RecRef.Field(FieldNo);
                    if not TryAssignFieldValue(RecRef, FldRef, ValText) then begin
                        if ErrorSamples.Count() < 15 then
                            ErrorSamples.Add(StrSubstNo('Table %1 PK field %2 (%3): %4', TableId, FieldNo, KeyName, GetLastErrorText()));
                        RecRef.Close();
                        exit(false);
                    end;
                end;
        end;

        RecordExists := RecRef.Find('=');
        if not RecordExists then begin
            RecRef.Close();
            RecRef.Open(TableId);
            RecRef.Init();
        end;

        foreach KeyName in FieldsObj.Keys() do begin
            if FieldMap.Get(NormalizeFieldName(KeyName), FieldNo) then
                if (not RecordExists) or (not PkFieldNos.Contains(FieldNo)) then begin
                    FieldsObj.Get(KeyName, ValTok);
                    ValText := ValTok.AsValue().AsText();
                    FldRef := RecRef.Field(FieldNo);
                    if not TryAssignFieldValue(RecRef, FldRef, ValText) then
                        if ErrorSamples.Count() < 15 then
                            ErrorSamples.Add(StrSubstNo('Table %1 field %2 (%3): %4', TableId, FieldNo, KeyName, GetLastErrorText()));
                end;
        end;

        if RecordExists then
            Ok := RecRef.Modify(RunTriggers)
        else
            Ok := RecRef.Insert(RunTriggers);
        RecRef.Close();
        exit(Ok);
    end;

    [TryFunction]
    local procedure TryAssignFieldValue(var RecRef: RecordRef; var FldRef: FieldRef; ValText: Text)
    var
        TempBlob: Codeunit "Temp Blob";
        Base64Convert: Codeunit "Base64 Convert";
        BlobFile: File;
        BlobInS: InStream;
        BlobFileName: Text;
        OutS: OutStream;
        BoolVal: Boolean;
        IntVal: Integer;
        BigIntVal: BigInteger;
        DecVal: Decimal;
        DateVal: Date;
        TimeVal: Time;
        DateTimeVal: DateTime;
        DateFormulaVal: DateFormula;
        GuidVal: Guid;
        Trimmed: Text;
        MaxLen: Integer;
        CR: Char;
        LF: Char;
    begin
        case FldRef.Type of
            FieldType::Text,
            FieldType::Code:
                begin
                    MaxLen := FldRef.Length;
                    if (MaxLen > 0) and (StrLen(ValText) > MaxLen) then
                        FldRef.Value := CopyStr(ValText, 1, MaxLen)
                    else
                        FldRef.Value := ValText;
                end;
            FieldType::Boolean:
                begin
                    Trimmed := LowerCase(DelChr(ValText, '<>', ' '));
                    if (Trimmed = '1') or (Trimmed = 'true') or (Trimmed = 'yes') then
                        BoolVal := true
                    else
                        BoolVal := false;
                    FldRef.Value := BoolVal;
                end;
            FieldType::Integer,
            FieldType::Option:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        IntVal := 0
                    else
                        if not Evaluate(IntVal, Trimmed, 9) then
                            if not Evaluate(IntVal, Trimmed) then
                                exit;
                    FldRef.Value := IntVal;
                end;
            FieldType::BigInteger:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        BigIntVal := 0
                    else
                        if not Evaluate(BigIntVal, Trimmed, 9) then
                            exit;
                    FldRef.Value := BigIntVal;
                end;
            FieldType::Decimal:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        DecVal := 0
                    else
                        if not Evaluate(DecVal, Trimmed, 9) then
                            if not Evaluate(DecVal, Trimmed) then
                                exit;
                    FldRef.Value := DecVal;
                end;
            FieldType::Date:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        DateVal := 0D
                    else begin
                        if StrPos(Trimmed, 'T') > 0 then begin
                            if Evaluate(DateTimeVal, Trimmed, 9) then
                                DateVal := DT2Date(DateTimeVal)
                            else
                                if not Evaluate(DateVal, CopyStr(Trimmed, 1, StrPos(Trimmed, 'T') - 1), 9) then
                                    exit;
                        end else
                            if not Evaluate(DateVal, Trimmed, 9) then
                                exit;
                    end;
                    FldRef.Value := DateVal;
                end;
            FieldType::Time:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        TimeVal := 0T
                    else
                        if not Evaluate(TimeVal, Trimmed, 9) then
                            exit;
                    FldRef.Value := TimeVal;
                end;
            FieldType::DateTime:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        DateTimeVal := 0DT
                    else
                        if not Evaluate(DateTimeVal, Trimmed, 9) then
                            exit;
                    FldRef.Value := DateTimeVal;
                end;
            FieldType::DateFormula:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        Clear(DateFormulaVal)
                    else
                        if not Evaluate(DateFormulaVal, Trimmed, 9) then
                            if not Evaluate(DateFormulaVal, Trimmed) then
                                exit;
                    FldRef.Value := DateFormulaVal;
                end;
            FieldType::Guid:
                begin
                    Trimmed := DelChr(ValText, '<>', ' ');
                    if Trimmed = '' then
                        Clear(GuidVal)
                    else
                        if not Evaluate(GuidVal, Trimmed) then
                            exit;
                    FldRef.Value := GuidVal;
                end;
            FieldType::Blob:
                begin
                    if ValText.StartsWith('__BLOB_FILE__:') then begin
                        BlobFileName := CopyStr(ValText, 15);
                        if Exists(BlobFileName) then begin
                            BlobFile.TextMode(false);
                            BlobFile.WriteMode(false);
                            BlobFile.Open(BlobFileName);
                            BlobFile.CreateInStream(BlobInS);
                            TempBlob.CreateOutStream(OutS);
                            CopyStream(OutS, BlobInS);
                            BlobFile.Close();
                            TempBlob.ToRecordRef(RecRef, FldRef.Number);
                        end;
                    end else begin
                        CR := 13;
                        LF := 10;
                        Trimmed := DelChr(ValText, '=', ' ' + Format(CR) + Format(LF));
                        if Trimmed <> '' then begin
                            TempBlob.CreateOutStream(OutS);
                            Base64Convert.FromBase64(Trimmed, OutS);
                            TempBlob.ToRecordRef(RecRef, FldRef.Number);
                        end;
                    end;
                end;
        end;
    end;

    local procedure NormalizeFieldName(RawName: Text): Text
    var
        i: Integer;
        Ch: Char;
        Result: Text;
    begin
        for i := 1 to StrLen(RawName) do begin
            Ch := RawName[i];
            if ((Ch >= 'A') and (Ch <= 'Z')) or
               ((Ch >= 'a') and (Ch <= 'z')) or
               ((Ch >= '0') and (Ch <= '9')) then
                Result += Format(Ch);
        end;
        exit(LowerCase(Result));
    end;
}
