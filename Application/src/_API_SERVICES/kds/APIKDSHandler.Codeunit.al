#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6184839 "NPR API KDS Handler" implements "NPR API Request Handler"
{
    Access = Internal;

    procedure Handle(var Request: Codeunit "NPR API Request"): Codeunit "NPR API Response"
    var
        APIKDSOrders: Codeunit "NPR API KDS Orders";
    begin
        case true of
            Request.Match('GET', '/kds/setup'):
                exit(APIKDSOrders.GetSetup(Request));
            Request.Match('POST', '/kds/orders/refresh'):
                exit(APIKDSOrders.RefreshOrders(Request));
            Request.Match('GET', '/kds/orders/finished'):
                exit(APIKDSOrders.GetFinishedOrders(Request));
            Request.Match('POST', '/kds/orders/:orderId/production/started'):
                exit(APIKDSOrders.SetProductionStarted(Request));
            Request.Match('POST', '/kds/orders/:orderId/production/not-started'):
                exit(APIKDSOrders.SetProductionNotStarted(Request));
            Request.Match('POST', '/kds/orders/:orderId/production/finished'):
                exit(APIKDSOrders.SetProductionFinished(Request));
            Request.Match('POST', '/kds/orders/:orderId/served'):
                exit(APIKDSOrders.SetServed(Request));
            Request.Match('POST', '/kds/orders/:orderId/serving/revoke'):
                exit(APIKDSOrders.RevokeServing(Request));
            Request.Match('POST', '/kds/orders/:orderId/notify'):
                exit(APIKDSOrders.CreateOrderReadyNotifications(Request));
        end;
    end;
}

#endif
