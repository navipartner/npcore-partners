codeunit 85383 "NPR Library - Time Zone"
{
    Access = Internal;

    var
        _WSSessionMock: Codeunit "NPR Library - WS Session Mock";
        TestTimeZoneIdLbl: Label 'Central Pacific Standard Time', Locked = true;
        TestEntraAppDescriptionLbl: Label 'NPR Time Zone Test App', Locked = true;
        TestAPIKeyDescriptionLbl: Label 'NPR Time Zone Test Key', Locked = true;

    procedure SetSessionEntraAppTimeZone()
    begin
        SetSessionEntraAppTimeZone(CopyStr(TestTimeZoneIdLbl, 1, 180));
    end;

    procedure SetSessionEntraAppTimeZone(TimeZoneId: Text[180])
    begin
        SetEntraAppTimeZone(TimeZoneId);
        BindSubscription(_WSSessionMock);
    end;

    procedure SetEntraAppTimeZone()
    begin
        SetEntraAppTimeZone(CopyStr(TestTimeZoneIdLbl, 1, 180));
    end;

    procedure SetEntraAppTimeZone(TimeZoneId: Text[180])
    var
        AADApplication: Record "AAD Application";
    begin
        ClearSessionEntraAppTimeZone();

        AADApplication.Init();
        AADApplication."Client Id" := CreateGuid();
        AADApplication.Description := CopyStr(TestEntraAppDescriptionLbl, 1, MaxStrLen(AADApplication.Description));
        AADApplication."User ID" := UserSecurityId();
        AADApplication."NPR Time Zone Id" := CopyStr(TimeZoneId, 1, MaxStrLen(AADApplication."NPR Time Zone Id"));
        AADApplication.Insert(false);
        Commit();
    end;

    procedure SetSessionEntraAppAndAPIKeyTimeZone(EntraAppTimeZoneId: Text[180]; APIKeyTimeZoneId: Text[180])
    var
        AADApplication: Record "AAD Application";
        NPAPIKey: Record "NPR NaviPartner API Key";
    begin
        SetEntraAppTimeZone(EntraAppTimeZoneId);

        NPAPIKey.Init();
        NPAPIKey.Id := CreateGuid();
        NPAPIKey.Description := CopyStr(TestAPIKeyDescriptionLbl, 1, MaxStrLen(NPAPIKey.Description));
        NPAPIKey.Status := NPAPIKey.Status::Active;
        NPAPIKey."Time Zone Id" := CopyStr(APIKeyTimeZoneId, 1, MaxStrLen(NPAPIKey."Time Zone Id"));
        NPAPIKey.Insert(false);

        AADApplication.SetRange("User ID", UserSecurityId());
        AADApplication.SetRange(Description, CopyStr(TestEntraAppDescriptionLbl, 1, MaxStrLen(AADApplication.Description)));
        AADApplication.FindFirst();
        AADApplication."NPR NaviPartner API Key Id" := NPAPIKey.Id;
        AADApplication.Modify(false);
        Commit();

        BindSubscription(_WSSessionMock);
    end;

    procedure InsertUnlinkedAPIKey(TimeZoneId: Text[180])
    var
        NPAPIKey: Record "NPR NaviPartner API Key";
    begin
        NPAPIKey.Init();
        // The lowest possible Id, so a read of the first key returns this key.
        Evaluate(NPAPIKey.Id, '{00000000-0000-0000-0000-000000000001}');
        NPAPIKey.Description := CopyStr(TestAPIKeyDescriptionLbl, 1, MaxStrLen(NPAPIKey.Description));
        NPAPIKey.Status := NPAPIKey.Status::Active;
        NPAPIKey."Time Zone Id" := TimeZoneId;
        NPAPIKey.Insert(false);
        Commit();
    end;

    procedure ClearSessionEntraAppTimeZone()
    var
        AADApplication: Record "AAD Application";
        NPAPIKey: Record "NPR NaviPartner API Key";
    begin
        UnbindSubscription(_WSSessionMock);

        AADApplication.SetRange("User ID", UserSecurityId());
        AADApplication.SetRange(Description, CopyStr(TestEntraAppDescriptionLbl, 1, MaxStrLen(AADApplication.Description)));
        AADApplication.DeleteAll(false);
        NPAPIKey.SetRange(Description, CopyStr(TestAPIKeyDescriptionLbl, 1, MaxStrLen(NPAPIKey.Description)));
        NPAPIKey.DeleteAll(false);
        Commit();
    end;

    // al-runner off Windows reads a zone offset only for a moment in the session clock's year.
    procedure CurrentYear(): Integer
    begin
        exit(Date2DMY(Today(), 3));
    end;

    procedure UtcMomentOn(UtcDate: Date; UtcTimeText: Text) Result: DateTime
    begin
        Evaluate(Result, Format(UtcDate, 0, 9) + 'T' + UtcTimeText + 'Z', 9);
    end;

    procedure LastSundayOfMonth(Month: Integer; Year: Integer): Date
    begin
        exit(CalcDate('<CM+1D-WD7>', DMY2Date(1, Month, Year)));
    end;

    procedure AssertDateTimePartsInTimeZoneRange(ActualDate: Date; ActualTime: Time; FromUtc: DateTime; ToUtc: DateTime; Context: Text)
    var
        Assert: Codeunit Assert;
        FromLocalDateTime: DateTime;
        ToLocalDateTime: DateTime;
    begin
        FromLocalDateTime := GetExpectedLocalWallClockDateTime(FromUtc) - 1000;
        ToLocalDateTime := GetExpectedLocalWallClockDateTime(ToUtc) + 1000;

        // Compare date and time parts directly. CreateDateTime on the actual parts would resolve a repeated DST hour to the wrong occurrence.
        Assert.IsTrue(
            IsAtOrAfter(ActualDate, ActualTime, DT2Date(FromLocalDateTime), DT2Time(FromLocalDateTime)) and IsAtOrAfter(DT2Date(ToLocalDateTime), DT2Time(ToLocalDateTime), ActualDate, ActualTime),
            StrSubstNo('%1 was %2, expected between %3 and %4.', Context, Format(ActualDate, 0, 9) + ' ' + Format(ActualTime, 0, 9), Format(DT2Date(FromLocalDateTime), 0, 9) + ' ' + Format(DT2Time(FromLocalDateTime), 0, 9), Format(DT2Date(ToLocalDateTime), 0, 9) + ' ' + Format(DT2Time(ToLocalDateTime), 0, 9)));
    end;

    local procedure IsAtOrAfter(Date1: Date; Time1: Time; Date2: Date; Time2: Time): Boolean
    begin
        exit((Date1 > Date2) or ((Date1 = Date2) and (Time1 >= Time2)));
    end;

    procedure AssertTimeInTimeZoneRange(ActualTime: Time; FromUtc: DateTime; ToUtc: DateTime; Context: Text)
    var
        Assert: Codeunit Assert;
        FromLocalDateTime: DateTime;
        ToLocalDateTime: DateTime;
        FromLocalTime: Time;
        ToLocalTime: Time;
        MatchesRange: Boolean;
    begin
        FromLocalDateTime := GetExpectedLocalWallClockDateTime(FromUtc);
        ToLocalDateTime := GetExpectedLocalWallClockDateTime(ToUtc) + 1000;
        FromLocalTime := DT2Time(FromLocalDateTime);
        ToLocalTime := DT2Time(ToLocalDateTime);

        if DT2Date(FromLocalDateTime) = DT2Date(ToLocalDateTime) then
            MatchesRange := (ActualTime >= FromLocalTime) and (ActualTime <= ToLocalTime)
        else
            MatchesRange := (ActualTime >= FromLocalTime) or (ActualTime <= ToLocalTime);

        Assert.IsTrue(
            MatchesRange,
            StrSubstNo('%1 was %2, expected between %3 and %4.', Context, Format(ActualTime), Format(FromLocalTime), Format(ToLocalTime)));
    end;

    local procedure GetExpectedLocalWallClockDateTime(SourceUtcDateTime: DateTime): DateTime
    var
        TestTimeZoneFixedOffsetFromUtcMs: Integer;
    begin
        TestTimeZoneFixedOffsetFromUtcMs := 11 * 60 * 60 * 1000;
        exit(GetUtcWallClockDateTime(SourceUtcDateTime) + TestTimeZoneFixedOffsetFromUtcMs);
    end;

    local procedure GetUtcWallClockDateTime(SourceDateTime: DateTime): DateTime
    var
        UtcDateTimeText: Text;
        UtcDate: Date;
        UtcTime: Time;
    begin
        UtcDateTimeText := DelChr(Format(SourceDateTime, 0, 9), '>', 'Z');
        Evaluate(UtcDate, CopyStr(UtcDateTimeText, 1, 10), 9);
        Evaluate(UtcTime, CopyStr(UtcDateTimeText, 12), 9);
        exit(CreateDateTime(UtcDate, UtcTime));
    end;
}
