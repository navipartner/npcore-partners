codeunit 85640 "NPR EcomWalletSaveFailure"
{
    // Bind and set the target line before the wallet processor runs: by default its status save then fails at the moment it marks that line Processed; after SetFailEveryModify(true) every change of that line fails, the first with "Simulated status save failure" and every later one (the recorded attempt) with "Simulated recorded attempt failure".
    // Run(EcomSalesLine) runs the wallet processor for the line with the job flags, so a test can record whether that run raised an error.
    Access = Internal;
    EventSubscriberInstance = Manual;
    TableNo = "NPR Ecom Sales Line";

    var
        _TargetLineSystemId: Guid;
        _FailEveryModify: Boolean;
        _FailedModifyCount: Integer;

    trigger OnRun()
    var
        WalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        WalletMgt.CreateWalletsForTopLevelParentLineWithCheck(Rec, false, true);
    end;

    procedure SetTargetLine(EcomSalesLine: Record "NPR Ecom Sales Line")
    begin
        _TargetLineSystemId := EcomSalesLine.SystemId;
    end;

    procedure SetFailEveryModify(FailEveryModify: Boolean)
    begin
        _FailEveryModify := FailEveryModify;
        _FailedModifyCount := 0;
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR Ecom Sales Line", 'OnAfterModifyEvent', '', false, false)]
    local procedure FailTargetLineModify(var Rec: Record "NPR Ecom Sales Line"; var xRec: Record "NPR Ecom Sales Line"; RunTrigger: Boolean)
    var
        SimulatedStatusSaveFailureErr: Label 'Simulated status save failure', Locked = true;
        SimulatedRecordedAttemptFailureErr: Label 'Simulated recorded attempt failure', Locked = true;
    begin
        if Rec.IsTemporary() then
            exit;
        if Rec.SystemId <> _TargetLineSystemId then
            exit;
        if _FailEveryModify then begin
            _FailedModifyCount += 1;
            if _FailedModifyCount > 1 then
                Error(SimulatedRecordedAttemptFailureErr);
            Error(SimulatedStatusSaveFailureErr);
        end;
        if Rec."Attr. Wallet Processing Status" = Rec."Attr. Wallet Processing Status"::Processed then
            Error(SimulatedStatusSaveFailureErr);
    end;
}
