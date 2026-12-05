#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6184838 "NPR API KDS Resolver" implements "NPR API Module Resolver"
{
    Access = Internal;

    procedure Resolve(var Request: Codeunit "NPR API Request"): Interface "NPR API Request Handler"
    var
        APIKDSHandler: Codeunit "NPR API KDS Handler";
    begin
        exit(APIKDSHandler);
    end;

    procedure GetRequiredPermissionSet(): Text
    begin
        exit('NPR API KDS');
    end;
}

#endif
