codeunit 6184727 "NPR MM Loyalty Point Facade"
{
    procedure ReservePoints(MembershipSystemId: Guid; CardNumber: Text[100]; POSStoreCode: Code[10]; POSUnitCode: Code[10]; BusinessUnit: Text[80]; ReferenceNo: Code[20]; RequestId: Text[50]; Points: Integer; ReservationType: Text; Reason: Text[100]; ExpiresAt: DateTime): Text[40]
    var
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        LoyaltyClientMgr: Codeunit "NPR MM Loy. Point Mgr (Client)";
        LoyaltyServerMgr: Codeunit "NPR MM Loy. Point Mgr (Server)";
    begin
        if LoyaltyClientMgr.GetReservationClientSetup(POSStoreCode, POSUnitCode, LoyaltyStoreSetup) then
            exit(LoyaltyClientMgr.ReservePoints(LoyaltyStoreSetup, MembershipSystemId, CardNumber, POSStoreCode, POSUnitCode, BusinessUnit, ReferenceNo, RequestId, Points, ReservationType, Reason, ExpiresAt));
        exit(LoyaltyServerMgr.ReservePoints(MembershipSystemId, POSStoreCode, POSUnitCode, BusinessUnit, ReferenceNo, RequestId, Points, ReservationType, Reason, ExpiresAt));
    end;

    procedure CancelPointsReservation(MembershipSystemId: Guid; CardNumber: Text[100]; AuthorizationCode: Text[40]; POSStoreCode: Code[10]; POSUnitCode: Code[10])
    var
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        LoyaltyClientMgr: Codeunit "NPR MM Loy. Point Mgr (Client)";
        LoyaltyServerMgr: Codeunit "NPR MM Loy. Point Mgr (Server)";
    begin
        if LoyaltyClientMgr.GetReservationClientSetup(POSStoreCode, POSUnitCode, LoyaltyStoreSetup) then
            LoyaltyClientMgr.CancelPointsReservation(LoyaltyStoreSetup, MembershipSystemId, CardNumber, AuthorizationCode)
        else
            LoyaltyServerMgr.CancelPointsReservation(MembershipSystemId, AuthorizationCode);
    end;

    procedure CalculatePointsForTransactions(MembershipEntryNo: Integer; ReferenceDate: Date; ItemNo: Code[20]; VariantCode: Code[10]; Quantity: Decimal; AmountBase: Decimal; AmountIsDiscounted: Boolean; SalesChannel: Code[20]; var AwardedAmount: Decimal; var AwardedPoints: Integer; var PointsEarned: Integer; RuleReference: Integer): Integer
    var
        LoyaltyPointMgt: Codeunit "NPR MM Loyalty Point Mgt.";
    begin
        exit(LoyaltyPointMgt.CalculatePointsForTransactions(MembershipEntryNo, ReferenceDate, ItemNo, VariantCode, Quantity, AmountBase, AmountIsDiscounted, SalesChannel, AwardedAmount, AwardedPoints, PointsEarned, RuleReference));
    end;

    procedure GetLoyaltyEndpointCode(PosUnitNo: Code[10]): Code[10]
    var
        LoyaltyStoreSetup: Record "NPR MM Loyalty Store Setup";
        LoyaltyClientMgr: Codeunit "NPR MM Loy. Point Mgr (Client)";
        ResponseMessage: Text;
    begin
        if LoyaltyClientMgr.GetStoreSetup(PosUnitNo, ResponseMessage, LoyaltyStoreSetup) then
            exit(LoyaltyStoreSetup."Store Endpoint Code")
    end;

    procedure GetLoyaltyEFTIntegrationType(): Code[20]
    var
        MMLoyPointPSPClient: Codeunit "NPR MM Loy. Point PSP (Client)";
    begin
        exit(MMLoyPointPSPClient.IntegrationName());
    end;

    procedure ExpirePointsPerPeriod(LoyaltySetup: Record "NPR MM Loyalty Setup"; Membership: Record "NPR MM Membership")
    var
        LoyaltyPointMgt: Codeunit "NPR MM Loyalty Point Mgt.";
    begin
        LoyaltyPointMgt.ExpirePointsPerPeriodWorker(LoyaltySetup, Membership);
    end;

    procedure ValidateFixedPeriodCalculation(LoyaltySetup: Record "NPR MM Loyalty Setup"; var ReasonText: Text) PeriodCalculationIssue: Boolean
    var
        LoyaltyPointMgt: Codeunit "NPR MM Loyalty Point Mgt.";
    begin
        exit(LoyaltyPointMgt.ValidateFixedPeriodCalculation(LoyaltySetup, ReasonText));
    end;

    procedure FindSingleVoucherMaxPointsRate(LoyaltySetup: Record "NPR MM Loyalty Setup"; Points: Integer): Decimal
    var
        LoyaltyPointMgt: Codeunit "NPR MM Loyalty Point Mgt.";
    begin
        exit(LoyaltyPointMgt.FindSingleVoucherMaxPointsRate(LoyaltySetup, Points));
    end;

}
