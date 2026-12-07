codeunit 6184746 "NPR EcomCreateCouponTrySave"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Line";

    var
        _IssueErrorText: Text;
        _IssueSucceeded: Boolean;
        _UpdateRetryCount: Boolean;
        _PrevDocStatusWasError: Boolean;
        _NewStatusIsError: Boolean;
        _Attempts: Integer;
        _MaxRetryCount: Integer;

    trigger OnRun()
    var
        EcomCreateCouponProcess: Codeunit "NPR EcomCreateCouponProcess";
    begin
        EcomCreateCouponProcess.HandleResponse(_IssueSucceeded, Rec, _UpdateRetryCount, _IssueErrorText);
        EcomCreateCouponProcess.GetGaveUpContext(_PrevDocStatusWasError, _MaxRetryCount);
        _NewStatusIsError := Rec."Virtual Item Process Status" = Rec."Virtual Item Process Status"::Error;
        _Attempts := Rec."Virtual Item Proc Retry Count";
    end;

    internal procedure SetIssueResult(IssueSucceeded: Boolean; IssueErrorText: Text; UpdateRetryCount: Boolean)
    begin
        _IssueSucceeded := IssueSucceeded;
        _IssueErrorText := IssueErrorText;
        _UpdateRetryCount := UpdateRetryCount;
    end;

    internal procedure GetGaveUpContext(var PrevDocStatusWasError: Boolean; var NewStatusIsError: Boolean; var Attempts: Integer; var MaxRetryCount: Integer)
    begin
        PrevDocStatusWasError := _PrevDocStatusWasError;
        NewStatusIsError := _NewStatusIsError;
        Attempts := _Attempts;
        MaxRetryCount := _MaxRetryCount;
    end;
}
