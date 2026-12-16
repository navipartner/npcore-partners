codeunit 6151157 "NPR Time Zone Mgt."
{
    Access = Internal;

    internal procedure GetLocalDateTime(SourceDateTime: DateTime; var LocalDate: Date; var LocalTime: Time)
    var
        LocalDateTime: DateTime;
    begin
        if GetLocalWallClockDateTime(SourceDateTime, LocalDateTime) then begin
            LocalDate := DT2Date(LocalDateTime);
            LocalTime := DT2Time(LocalDateTime);
            exit;
        end;

        LocalDate := DT2Date(SourceDateTime);
        LocalTime := DT2Time(SourceDateTime);
    end;

    internal procedure GetLocalTime(SourceDateTime: DateTime): Time
    var
        LocalDate: Date;
        LocalTime: Time;
    begin
        GetLocalDateTime(SourceDateTime, LocalDate, LocalTime);
        exit(LocalTime);
    end;

    internal procedure GetLocalDate(SourceDateTime: DateTime): Date
    var
        LocalDate: Date;
        LocalTime: Time;
    begin
        GetLocalDateTime(SourceDateTime, LocalDate, LocalTime);
        exit(LocalDate);
    end;

    internal procedure GetWebserviceTimeZoneId(): Text[180]
    begin
        if not IsWebserviceSession() then
            exit('');
        exit(GetWebserviceSessionTimeZoneId());
    end;

    // Not WallClock - GetTimezoneOffset(WallClock): that offset is wrong for the hours around a daylight saving change.
    internal procedure ConvertLocalToUtc(LocalDate: Date; LocalTime: Time; TimeZoneId: Text[180]) UtcDateTime: DateTime
    var
        TimeZone: Codeunit "Time Zone";
        WallClock: DateTime;
        OffsetBefore: Duration;
        OffsetAfter: Duration;
        OneDay: Duration;
    begin
        Evaluate(WallClock, Format(LocalDate, 0, 9) + 'T00:00:00Z', 9);
        if LocalTime <> 0T then
            WallClock += LocalTime - 000000T;
        OneDay := 24 * 60 * 60 * 1000;

        OffsetBefore := TimeZone.GetTimezoneOffset(WallClock - OneDay, TimeZoneId);
        UtcDateTime := WallClock - OffsetBefore;
        if TimeZone.GetTimezoneOffset(UtcDateTime, TimeZoneId) = OffsetBefore then
            exit;

        OffsetAfter := TimeZone.GetTimezoneOffset(WallClock + OneDay, TimeZoneId);
        if TimeZone.GetTimezoneOffset(WallClock - OffsetAfter, TimeZoneId) = OffsetAfter then
            UtcDateTime := WallClock - OffsetAfter;
    end;

    internal procedure GetStartOfLocalToday(): DateTime
    var
        TimeZoneId: Text[180];
    begin
        TimeZoneId := GetWebserviceTimeZoneId();
        if TimeZoneId = '' then
            exit(CreateDateTime(Today(), 0T));

        exit(ConvertLocalToUtc(DT2Date(GetWallClockDateTimeInZone(CurrentDateTime(), TimeZoneId)), 0T, TimeZoneId));
    end;

    internal procedure CalcLocalDateTime(DateExpression: DateFormula; SourceDateTime: DateTime): DateTime
    var
        TimeZoneId: Text[180];
        LocalDateTime: DateTime;
    begin
        TimeZoneId := GetWebserviceTimeZoneId();
        if TimeZoneId = '' then
            exit(CreateDateTime(CalcDate(DateExpression, DT2Date(SourceDateTime)), DT2Time(SourceDateTime)));

        LocalDateTime := GetWallClockDateTimeInZone(SourceDateTime, TimeZoneId);
        exit(ConvertLocalToUtc(CalcDate(DateExpression, DT2Date(LocalDateTime)), DT2Time(LocalDateTime), TimeZoneId));
    end;

    local procedure GetLocalWallClockDateTime(SourceDateTime: DateTime; var LocalDateTime: DateTime): Boolean
    var
        TimeZoneId: Text[180];
    begin
        LocalDateTime := 0DT;
        if SourceDateTime = 0DT then
            exit(false);
        if not IsWebserviceSession() then
            exit(false);

        TimeZoneId := GetWebserviceSessionTimeZoneId();
        if TimeZoneId = '' then
            exit(false);

        LocalDateTime := GetWallClockDateTimeInZone(SourceDateTime, TimeZoneId);
        exit(true);
    end;

    local procedure GetWallClockDateTimeInZone(SourceDateTime: DateTime; TimeZoneId: Text[180]): DateTime
    var
        TimeZone: Codeunit "Time Zone";
        UtcWallClock: DateTime;
        Offset: Duration;
    begin
        UtcWallClock := GetUtcWallClockDateTime(SourceDateTime);
        Offset := TimeZone.GetTimezoneOffset(SourceDateTime, TimeZoneId);
        if Offset > 0 then begin
            if UtcWallClock > CreateDateTime(99991231D, 235959.999T) - Offset then
                exit(UtcWallClock);
        end else
            if Offset < 0 then
                if UtcWallClock < CreateDateTime(17530101D, 0T) - Offset then
                    exit(UtcWallClock);
        exit(UtcWallClock + Offset);
    end;

    local procedure IsWebserviceSession() Result: Boolean
    begin
        Result := CurrentClientType() in [ClientType::Api, ClientType::OData, ClientType::ODataV4, ClientType::SOAP];
        OnAfterIsWebserviceSession(Result);
    end;

    [InternalEvent(false, false)]
    local procedure OnAfterIsWebserviceSession(var IsWebserviceSession: Boolean)
    begin
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR NaviPartner API Key", 'R')]
    local procedure GetWebserviceSessionTimeZoneId(): Text[180]
    var
        AADApplication: Record "AAD Application";
        NPAPIKey: Record "NPR NaviPartner API Key";
    begin
        if not AADApplication.ReadPermission() then
            exit('');

        AADApplication.SetLoadFields("NPR Time Zone Id", "NPR NaviPartner API Key Id");
        AADApplication.SetRange("User ID", UserSecurityId());
        if not AADApplication.FindFirst() then
            exit('');

        if AADApplication."NPR Time Zone Id" <> '' then
            exit(AADApplication."NPR Time Zone Id");
        if IsNullGuid(AADApplication."NPR NaviPartner API Key Id") then
            exit('');

        NPAPIKey.SetLoadFields("Time Zone Id");
        if not NPAPIKey.Get(AADApplication."NPR NaviPartner API Key Id") then
            exit('');

        exit(NPAPIKey."Time Zone Id");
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
