codeunit 6184753 "NPR EcomCreateWalletTrySave"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Line";

    var
        _EcomSalesHeader: Record "NPR Ecom Sales Header";
        _CreationErrorText: Text;
        _CreationSucceeded: Boolean;
        _StatusSaved: Boolean;
        _UpdateRetryCount: Boolean;
        _PrevDocStatusWasError: Boolean;
        _NewStatusIsError: Boolean;
        _Attempts: Integer;
        _MaxRetryCount: Integer;

    trigger OnRun()
    var
        EcomCreateWalletMgt: Codeunit "NPR EcomCreateWalletMgt";
    begin
        _StatusSaved := EcomCreateWalletMgt.HandleResponse(_CreationSucceeded, _EcomSalesHeader, Rec, _UpdateRetryCount, _CreationErrorText);
        EcomCreateWalletMgt.GetGaveUpContext(_PrevDocStatusWasError, _MaxRetryCount);
        _NewStatusIsError := Rec."Attr. Wallet Processing Status" = Rec."Attr. Wallet Processing Status"::Error;
        _Attempts := Rec."Attr. Wallet Retry Count";
    end;

    internal procedure SetCreationResult(CreationSucceeded: Boolean; CreationErrorText: Text; UpdateRetryCount: Boolean; EcomSalesHeader: Record "NPR Ecom Sales Header")
    begin
        _CreationSucceeded := CreationSucceeded;
        _CreationErrorText := CreationErrorText;
        _UpdateRetryCount := UpdateRetryCount;
        _EcomSalesHeader := EcomSalesHeader;
    end;

    internal procedure StatusSaved(): Boolean
    begin
        exit(_StatusSaved);
    end;

    internal procedure GetGaveUpContext(var PrevDocStatusWasError: Boolean; var NewStatusIsError: Boolean; var Attempts: Integer; var MaxRetryCount: Integer)
    begin
        PrevDocStatusWasError := _PrevDocStatusWasError;
        NewStatusIsError := _NewStatusIsError;
        Attempts := _Attempts;
        MaxRetryCount := _MaxRetryCount;
    end;
}
