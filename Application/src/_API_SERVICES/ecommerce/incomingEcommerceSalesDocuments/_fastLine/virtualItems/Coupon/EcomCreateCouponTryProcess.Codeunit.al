#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6151119 "NPR EcomCreateCouponTryProcess"
{
    Access = Internal;
    TableNo = "NPR Ecom Sales Line";

    var
        _StatusSaveRequired: Boolean;

    trigger OnRun()
    var
        EcomCreateCouponImpl: Codeunit "NPR EcomCreateCouponImpl";
    begin
        _StatusSaveRequired := EcomCreateCouponImpl.Process(Rec);
    end;

    internal procedure StatusSaveRequired(): Boolean
    begin
        exit(_StatusSaveRequired);
    end;
}
#endif
