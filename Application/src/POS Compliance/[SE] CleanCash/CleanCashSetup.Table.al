table 6184500 "NPR CleanCash Setup"
{
    Access = Internal;

    Caption = 'CleanCash Setup';
    DataClassification = CustomerContent;

    fields
    {
        field(1; Register; Code[20])
        {
            Caption = 'POS Unit No.';
            DataClassification = CustomerContent;
            TableRelation = "NPR POS Unit";
        }
        field(2; "Connection String"; Text[100])
        {
            Caption = 'Connection String';
            DataClassification = CustomerContent;
        }
        field(3; "Organization ID"; Text[10])
        {
            Caption = 'Organization ID';
            DataClassification = CustomerContent;
        }
        field(4; "Last Z Reort Date"; Date)
        {
            Caption = 'Last Report Date';
            DataClassification = CustomerContent;
            ObsoleteReason = 'This field is not used anymore';
            ObsoleteState = Pending;
            ObsoleteTag = '2023-06-28';
        }
        field(5; "Last Z Report Time"; Time)
        {
            Caption = 'Last Report Time';
            DataClassification = CustomerContent;
        }
        field(6; "Multi Organization ID Per POS"; Boolean)
        {
            Caption = 'Multi Organization ID Per POS';
            DataClassification = CustomerContent;
            ObsoleteReason = 'This field is not used anymore';
            ObsoleteState = Pending;
            ObsoleteTag = '2023-06-28';
        }
        field(7; Training; Boolean)
        {
            Caption = 'Training';
            DataClassification = CustomerContent;
        }
        field(8; "Show Error Message"; Boolean)
        {
            Caption = 'Show Error Message';
            DataClassification = CustomerContent;
            InitValue = true;
        }
        field(9; "CleanCash Register No."; Text[16])
        {
            Caption = 'CleanCash POS Unit No.';
            DataClassification = CustomerContent;

        }

        field(20; "CleanCash No. Series"; Code[20])
        {
            Caption = 'CleanCash No. Series';
            DataClassification = CustomerContent;
            TableRelation = "No. Series";

            trigger OnValidate()
            begin
                CheckNoSeriesFitsReceiptId(true);
            end;
        }

        field(10; "Run Local"; Boolean)
        {
            Caption = 'Run Local';
            DataClassification = CustomerContent;
            Description = 'Used to tell where the CleanCashAPI dll is placed (third part application)';
            ObsoleteReason = 'This field is not used anymore';
            ObsoleteState = Pending;
            ObsoleteTag = '2023-06-28';
        }
    }

    keys
    {
        key(Key1; Register)
        {
        }
    }

    trigger OnInsert()
    begin
        if Rec."CleanCash Register No." = '' then
            Rec."CleanCash Register No." := CopyStr(Register, 1, MaxStrLen(Rec."CleanCash Register No."));
    end;

    internal procedure CheckNoSeriesFitsReceiptId(CheckAllLines: Boolean)
    var
        NoSeriesLine: Record "No. Series Line";
        NoSeries: Codeunit "No. Series";
    begin
        if Rec."CleanCash No. Series" = '' then
            exit;

        if not NoSeries.GetNoSeriesLine(NoSeriesLine, Rec."CleanCash No. Series", Today(), CheckAllLines) then begin
            if CheckAllLines then
                CheckOpenLinesFitReceiptId(0D);
            exit;
        end;

        CheckNextReceiptIdsFit(NoSeriesLine, 1, not CheckAllLines);

        if CheckAllLines then
            CheckOpenLinesFitReceiptId(NoSeriesLine."Starting Date");
    end;

    internal procedure CheckNextReceiptIdsFit(NumbersNeeded: Integer)
    var
        NoSeriesLine: Record "No. Series Line";
        NoSeries: Codeunit "No. Series";
    begin
        if Rec."CleanCash No. Series" = '' then
            exit;

        if not NoSeries.GetNoSeriesLine(NoSeriesLine, Rec."CleanCash No. Series", Today(), false) then
            exit;

        CheckNextReceiptIdsFit(NoSeriesLine, NumbersNeeded, true);
    end;

    local procedure CheckNextReceiptIdsFit(NoSeriesLine: Record "No. Series Line"; NumbersNeeded: Integer; CheckEndingNo: Boolean)
    var
        NextNoSeriesLine: Record "No. Series Line";
        NoSeriesRec: Record "No. Series";
        NoSeries: Codeunit "No. Series";
        NoSeriesRunsOutErr: Label 'The %1 %2 does not have enough numbers left. %3 more receipt ids are needed, but the last one would be %4, which is after the %5 %6. Change the %1.', Comment = '%1 = No. Series table caption, %2 = No. Series code, %3 = receipt ids needed, %4 = last needed number, %5 = Ending No. field caption, %6 = Ending No.';
        NextNo: Text;
        LastTakenNo: Text;
        LastNeededNo: Text;
        Increment: Integer;
        NumbersTaken: Integer;
    begin
        Increment := NoSeriesLine."Increment-by No.";
        if Increment < 1 then
            Increment := 1;

        NextNo := NoSeries.GetLastNoUsed(NoSeriesLine);
        while NumbersTaken < NumbersNeeded do begin
            if NextNo = '' then
                NextNo := NoSeriesLine."Starting No."
            else
                NextNo := IncStr(NextNo, Increment);

            if CheckEndingNo and IsAfterEndingNo(NextNo, NoSeriesLine."Ending No.") then begin
                if LastTakenNo <> '' then begin
                    CheckReceiptIdLength(LastTakenNo);

                    if FindNextOpenLineOfSameDate(NoSeriesLine, NextNoSeriesLine) then begin
                        CheckNextReceiptIdsFit(NextNoSeriesLine, NumbersNeeded - NumbersTaken, true);
                        exit;
                    end;
                end;

                LastNeededNo := NextNo;
                if NumbersNeeded - NumbersTaken > 1 then
                    LastNeededNo := IncStr(NextNo, (NumbersNeeded - NumbersTaken - 1) * Increment);
                Error(NoSeriesRunsOutErr, NoSeriesRec.TableCaption(), Rec."CleanCash No. Series", NumbersNeeded, LastNeededNo, NoSeriesLine.FieldCaption("Ending No."), NoSeriesLine."Ending No.");
            end;

            LastTakenNo := NextNo;
            NumbersTaken += 1;
        end;

        CheckReceiptIdLength(LastTakenNo);
    end;

    local procedure IsAfterEndingNo(No: Text; EndingNo: Code[20]): Boolean
    begin
        if EndingNo = '' then
            exit(false);

        exit((StrLen(No) > StrLen(EndingNo)) or (No > EndingNo));
    end;

    local procedure FindNextOpenLineOfSameDate(NoSeriesLine: Record "No. Series Line"; var NextNoSeriesLine: Record "No. Series Line"): Boolean
    begin
        NextNoSeriesLine.SetCurrentKey("Series Code", "Starting Date", "Starting No.");
        NextNoSeriesLine.SetRange("Series Code", NoSeriesLine."Series Code");
        NextNoSeriesLine.SetRange("Starting Date", NoSeriesLine."Starting Date");
        NextNoSeriesLine.SetRange(Open, true);
        NextNoSeriesLine.Get(NoSeriesLine."Series Code", NoSeriesLine."Line No.");
        exit(NextNoSeriesLine.Next() <> 0);
    end;

    local procedure CheckOpenLinesFitReceiptId(FromDate: Date)
    var
        NoSeriesLine: Record "No. Series Line";
    begin
        NoSeriesLine.SetRange("Series Code", Rec."CleanCash No. Series");
        NoSeriesLine.SetRange(Open, true);
        if FromDate <> 0D then
            NoSeriesLine.SetFilter("Starting Date", '>=%1', FromDate);
        NoSeriesLine.SetLoadFields("Starting No.", "Ending No.");
        if not NoSeriesLine.FindSet() then
            exit;

        repeat
            CheckReceiptIdLength(NoSeriesLine."Starting No.");
            CheckReceiptIdLength(NoSeriesLine."Ending No.");
            CheckReceiptIdDigits(NoSeriesLine."Starting No.");
            CheckReceiptIdDigits(NoSeriesLine."Ending No.");
        until NoSeriesLine.Next() = 0;
    end;

    local procedure CheckReceiptIdDigits(ReceiptId: Text)
    var
        CleanCashTransRequest: Record "NPR CleanCash Trans. Request";
        NoSeries: Record "No. Series";
        ReceiptIdNotDigitsErr: Label 'The %1 %2 uses the number %3, which contains characters other than digits. The %4 in %5 can only contain digits. Change the %1 so that its numbers only contain digits.', Comment = '%1 = No. Series table caption, %2 = No. Series code, %3 = number, %4 = Receipt Id field caption, %5 = CleanCash Trans. Request table caption';
    begin
        if DelChr(ReceiptId, '=', '0123456789') = '' then
            exit;

        Error(ReceiptIdNotDigitsErr, NoSeries.TableCaption(), Rec."CleanCash No. Series", ReceiptId, CleanCashTransRequest.FieldCaption("Receipt Id"), CleanCashTransRequest.TableCaption());
    end;

    internal procedure CheckReceiptIdLength(ReceiptId: Text)
    var
        CleanCashTransRequest: Record "NPR CleanCash Trans. Request";
        NoSeries: Record "No. Series";
        ReceiptIdTooLongErr: Label 'The %1 %2 uses the number %3, which has %4 characters. The %5 in %6 can have at most %7 characters. Change the %1 so that its numbers have at most %7 characters.', Comment = '%1 = No. Series table caption, %2 = No. Series code, %3 = number, %4 = number length, %5 = Receipt Id field caption, %6 = CleanCash Trans. Request table caption, %7 = maximum length';
    begin
        if StrLen(ReceiptId) <= MaxStrLen(CleanCashTransRequest."Receipt Id") then
            exit;

        Error(ReceiptIdTooLongErr, NoSeries.TableCaption(), Rec."CleanCash No. Series", ReceiptId, StrLen(ReceiptId), CleanCashTransRequest.FieldCaption("Receipt Id"), CleanCashTransRequest.TableCaption(), MaxStrLen(CleanCashTransRequest."Receipt Id"));
    end;
}
