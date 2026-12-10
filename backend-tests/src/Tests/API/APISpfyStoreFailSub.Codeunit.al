codeunit 85717 "NPR API Spfy Store Fail Sub"
{
    // Bound by NPR API Shopify Store Tests to make saving a Shopify store fail.
    EventSubscriberInstance = Manual;

    var
        _FailureTok: Label 'Simulated Shopify store save failure', Locked = true;

    [EventSubscriber(ObjectType::Table, Database::"NPR Spfy Store", 'OnBeforeModifyEvent', '', false, false)]
    local procedure FailOnBeforeModify()
    begin
        Error(_FailureTok);
    end;

    procedure GetFailureText(): Text
    begin
        exit(_FailureTok);
    end;
}
