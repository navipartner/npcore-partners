#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
/// <summary>Captures Sentry payloads in memory so tests can assert on them without sending anything to telemetry.</summary>
codeunit 85494 "NPR Library - Sentry Capture"
{
    Access = Internal;
    EventSubscriberInstance = Manual;

    var
        _Payloads: List of [Text];

    /// <summary>Binds before flushing the open scope, so a scope left over from earlier code is captured and discarded instead of sent.</summary>
    procedure Start()
    var
        Sentry: Codeunit "NPR Sentry";
    begin
        BindSubscription(this);
        Sentry.FinalizeScope();
        Clear(_Payloads);
    end;

    procedure Stop()
    begin
        UnbindSubscription(this);
    end;

    procedure Contains(Needle: Text): Boolean
    var
        Payload: Text;
    begin
        foreach Payload in _Payloads do
            if Payload.Contains(Needle) then
                exit(true);
        exit(false);
    end;

    /// <summary>Counts the payloads that contain both texts anywhere. A short value such as an id can also occur by chance inside a random event, trace or span id, so use CountTag to check a tag's value.</summary>
    procedure Count(Needle: Text; SecondNeedle: Text): Integer
    var
        Payload: Text;
        Matches: Integer;
    begin
        foreach Payload in _Payloads do
            if Payload.Contains(Needle) and Payload.Contains(SecondNeedle) then
                Matches += 1;
        exit(Matches);
    end;

    /// <summary>Counts the payloads whose own tag TagKey has the value TagValue.</summary>
    procedure CountTag(TagKey: Text; TagValue: Text) Matches: Integer
    var
        Payload: Text;
        EventJson: JsonObject;
        Tags: JsonObject;
    begin
        foreach Payload in _Payloads do begin
            EventJson.ReadFrom(Payload);
            Tags := EventJson.GetObject('tags');
            if Tags.Contains(TagKey) then
                if Tags.GetText(TagKey) = TagValue then
                    Matches += 1;
        end;
    end;

    procedure HasExceptionFrames(WarningKind: Text; ThrowingProcedure: Text): Boolean
    var
        Payload: Text;
        EventJson: JsonObject;
        FramesToken: JsonToken;
        Frames: JsonArray;
        KindFrame: JsonToken;
        ThrowSiteFrame: JsonToken;
    begin
        foreach Payload in _Payloads do begin
            EventJson.ReadFrom(Payload);
            if EventJson.SelectToken('$.exception.values[0].stacktrace.frames', FramesToken) then begin
                Frames := FramesToken.AsArray();
                if Frames.Count() >= 2 then begin
                    Frames.Get(Frames.Count() - 1, KindFrame);
                    Frames.Get(Frames.Count() - 2, ThrowSiteFrame);
                    if (KindFrame.AsObject().GetText('function') = 'NPR Ecom Sentry Warning(' + WarningKind + ')') and
                       ThrowSiteFrame.AsObject().GetText('function').EndsWith('.' + ThrowingProcedure) and
                       HasStableFrames(Frames)
                    then
                        exit(true);
                end;
            end;
        end;
        exit(false);
    end;

    local procedure HasStableFrames(Frames: JsonArray): Boolean
    var
        Frame: JsonToken;
        FunctionName: Text;
    begin
        foreach Frame in Frames do begin
            FunctionName := Frame.AsObject().GetText('function');
            if FunctionName.Contains(' line ') or FunctionName.Contains(' version ') then
                exit(false);
        end;
        exit(true);
    end;

    procedure ExceptionCount() Counted: Integer
    var
        Payload: Text;
        EventJson: JsonObject;
    begin
        foreach Payload in _Payloads do begin
            EventJson.ReadFrom(Payload);
            if EventJson.Contains('exception') then
                Counted += 1;
        end;
    end;

    procedure PayloadCount(): Integer
    begin
        exit(_Payloads.Count());
    end;

    procedure GetPayload(Index: Integer): Text
    begin
        exit(_Payloads.Get(Index));
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR Sentry Transaction", 'OnBeforeSendSentryPayload', '', false, false)]
    local procedure CapturePayload(PayloadJson: Text; var Handled: Boolean)
    begin
        _Payloads.Add(PayloadJson);
        Handled := true;
    end;
}
#endif
