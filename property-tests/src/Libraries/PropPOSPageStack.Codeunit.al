codeunit 87013 "NPR Prop POS Page Stack"
{
    Access = Internal;
    SingleInstance = true;

    // Signals POS page stack context when running property tests against a headless POS Session.

    var
        _IsPOSStack: Boolean;

    procedure SetIsPOSStack(IsPOSStackParam: Boolean)
    begin
        _IsPOSStack := IsPOSStackParam;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Page Stack Check", 'OnCurrentStackWasStartedByPOSTriggerPublisher', '', false, false)]
    local procedure OnCurrentStackWasStartedByPOSTrigger(var Result: Boolean)
    begin
        Result := _IsPOSStack;
    end;
}
