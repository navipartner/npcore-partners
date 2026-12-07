codeunit 85638 "NPR EcomCouponSaveFailure"
{
    // Bind before the coupon processor runs: by default the status save fails when it marks the line Processed; after SetFailEveryModify(true) every change of the line fails, the first with "Simulated status save failure" and every later one (the recorded attempt) with "Simulated recorded attempt failure".
    Access = Internal;
    EventSubscriberInstance = Manual;

    var
        _FailEveryModify: Boolean;
        _FailedModifyCount: Integer;

    procedure SetFailEveryModify(FailEveryModify: Boolean)
    begin
        _FailEveryModify := FailEveryModify;
        _FailedModifyCount := 0;
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR Ecom Sales Line", 'OnAfterModifyEvent', '', false, false)]
    local procedure FailLineModify(var Rec: Record "NPR Ecom Sales Line"; var xRec: Record "NPR Ecom Sales Line"; RunTrigger: Boolean)
    var
        SimulatedStatusSaveFailureErr: Label 'Simulated status save failure', Locked = true;
        SimulatedRecordedAttemptFailureErr: Label 'Simulated recorded attempt failure', Locked = true;
    begin
        if Rec.IsTemporary() then
            exit;
        if _FailEveryModify then begin
            _FailedModifyCount += 1;
            if _FailedModifyCount > 1 then
                Error(SimulatedRecordedAttemptFailureErr);
            Error(SimulatedStatusSaveFailureErr);
        end;
        if Rec."Virtual Item Process Status" = Rec."Virtual Item Process Status"::Processed then
            Error(SimulatedStatusSaveFailureErr);
    end;
}
