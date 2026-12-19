// Ported from the legacy "NPR POS License Billing Mgt." Changes vs. the original are limited to: multi-module
// keying (the new tables carry Module), the /api/v1 base URL, the parser reading `module`,
// the Status enum + raw "Status (API)" helper, current-period selection by date, and minimal renames
// (POS Billing / Allowance -> License / Pool where the model changed). Everything else mirrors the legacy logic.
// CORE-2396: only users with a POS-granting SKU (POS, Attraction POS) can use the POS; see "POS license gate" below.
// How licensing works as a whole (model, where it is enforced, exemptions, expected behaviour): README.md here.
codeunit 6248739 "NPR License Mgt."
{
    Access = Internal;
    SingleInstance = true;

    // Developer symbols (never set by the pipeline):
    // - MODULE_LICENSING_INTEGRATION_DEV: enforce as in a production tenant and talk to the PRELIVE portal
    //   (integration development).
    // - MODULE_LICENSING_LOCAL_DEV: enforce as in a production tenant but never call the portal; the rows on
    //   NPR Licensed Users are the truth (activation, sync and the feature probe are skipped). For NpCore
    //   development that only needs the gates. Set at most one of the two.

    var
#if MODULE_LICENSING_INTEGRATION_DEV
        ApiBaseUrlTok: Label 'https://bc-pos-billing-api.npretail-prelive.app/api/v1', Locked = true;
        CustomerPortalAppUrlTok: Label 'https://customer-portal.npretail-prelive.app/', Locked = true;
#else
        ApiBaseUrlTok: Label 'https://bc-pos-billing-api.npretail.app/api/v1', Locked = true;
        CustomerPortalAppUrlTok: Label 'https://portal.navipartner.com', Locked = true;
#endif
        NotEnoughLicensesBuyMoreLicensesErr: Label 'Not enough licenses to activate this user.\Module: %1\License term: %2\Licenses purchased: %3', Comment = '%1 = Module, %2 = License Term, %3 = number of purchased licenses';
        OpenCustomerPortalActionLbl: Label 'Open %1', Comment = '%1 = what the action opens: the Customer Portal product name (locked token) or a page caption';
        CustomerPortalNameTok: Label 'Customer Portal', Locked = true;
        POSNotLicensedErr: Label 'Your user has no POS license, so the POS cannot be used. Ask your administrator to assign a %1 or %2 license on the %3 page.', Comment = '%1 = "Retail POS" SKU name, %2 = "Attraction POS" SKU name, %3 = Licensed Users page caption';
        BackOfficeNotLicensedMsg: Label 'NP Retail is hidden because your user has no NP Retail license (%1, %2, %3 or %4). Ask your administrator to assign one on the %5 page, then sign out and sign in again.', Comment = '%1..%4 = SKU names Retail POS, Retail without POS, Attraction POS, Attraction without POS, %5 = Licensed Users page caption';
        POSPageNotLicensedMsg: Label 'The POS cannot be opened because your user has no NP Retail license. Ask your administrator to assign a %1 or %2 license on the %3 page.', Comment = '%1 = "Retail POS" SKU name, %2 = "Attraction POS" SKU name, %3 = Licensed Users page caption';
        NoExternalAccountantPlanErr: Label 'The %1 license is only for users who have the Microsoft External Accountant license. If Microsoft 365 shows that this user has it, update the users from Microsoft 365 and try again.', Comment = '%1 = "External Accountant" SKU name';
        AccountantBackOfficeNotLicensedMsg: Label 'NP Retail is hidden because your user has no NP Retail license that opens it. Your user has the Microsoft External Accountant license, so ask your administrator to assign you the %1 license on the %6 page, or else one of the other NP Retail licenses (%2, %3, %4 or %5). Then sign out and sign in again.', Comment = '%1 = "External Accountant" SKU name, %2..%5 = SKU names Retail POS, Retail without POS, Attraction POS, Attraction without POS, %6 = Licensed Users page caption';
        ApiResponseErr: Label 'License verification service returned an error (Status: %1). Please contact your administrator.', Comment = '%1 = HTTP status';
        ApiCallFailedErr: Label 'Failed to send %1 request to API endpoint %2.', Comment = '%1 = HTTP method, %2 = endpoint';
        ApiResponseReadErr: Label 'Failed to read response content from API.';
        UnsupportedHttpErr: Label 'Unsupported HTTP method: %1', Comment = '%1 = HTTP method';
        CouldNotVerifyLicenseErr: Label 'Could not verify license information with the license server. Please try again later.';
        PortalSyncProductionOnlyMsg: Label 'License pools are synced from the portal only in production environments.';
        PortalNoPoolDataMsg: Label 'The license service did not return license data for this tenant, environment, or company (it may not be registered yet).';
        FailedToSyncTenantToRemoteErr: Label 'Failed to create tenant in the license system. Error: %1', Comment = '%1 = Error message';
        FailedToSyncEnvironmentToRemoteErr: Label 'Failed to create environment in the license system. Error: %1', Comment = '%1 = Error message';
        FailedToSyncCompanyToRemoteErr: Label 'Failed to create company in the license system. Error: %1', Comment = '%1 = Error message';
        FailedToSyncTenantEnvironmentCompanyErr: Label 'Failed to create tenant, environment or company in the license system. Error: %1', Comment = '%1 = Error message';
        MalformedPoolDatesErr: Label 'ParsePoolsJsonToTable() pool %1: missing or unparseable validSince/validUntil.', Comment = '%1 = license pool id', Locked = true;
        AkvApiKeyTok: Label 'NpPosBillingLicenseApiKey', Locked = true;
        _PoolsLoaded: Boolean;
        _PoolsSyncAttempted: Boolean;
        _TenantId: Text;
        _ApiSecretToken: SecretText;
        _HttpClient: HttpClient;
        _IsHttpClientInitialized: Boolean;
        _SyncTenantAttemptDone: Boolean;
        _TenantSynced: Boolean;
        _EnvironmentSynced: Boolean;
        _CompanySynced: Boolean;
        _LastSyncFailureReason: Text;

    internal procedure GetCustomerPortalUrl(): Text
    begin
        exit(CustomerPortalAppUrlTok);
    end;

    procedure OpenCustomerPortal(ErrorInfo: ErrorInfo)
    begin
        HyperLink(GetCustomerPortalUrl());
    end;

    procedure SyncLicensePools(ForceRefresh: Boolean): Boolean
    begin
        if ForceRefresh then
            _PoolsLoaded := false;
        if _PoolsLoaded then
            exit(true);
        exit(SyncCurrentPoolsFromApi());
    end;

    internal procedure GetLastSyncFailureReason(): Text
    begin
        // Reason set by the most recent SyncLicensePools/SyncCurrentPoolsFromApi failure, surfaced to the
        // "Refresh from Portal" action so the admin gets a brief cause (HTTP status, not-in-production, or no data).
        exit(_LastSyncFailureReason);
    end;

    procedure ValidateUserLicense(Module: Enum "NPR License Module"; UserSecID: Guid): Boolean
    var
        LicenseUser: Record "NPR License User";
    begin
        if not LicenseUser.Get(UserSecID, Module) then
            exit(false);
        exit(LicenseUser.Status = LicenseUser.Status::Active);
    end;

    procedure ActivateUser(Module: Enum "NPR License Module"; UserSecID: Guid; LicenseTerm: Enum "NPR License Term")
    var
        LicenseUser: Record "NPR License User";
    begin
        if not LicenseUser.Get(UserSecID, Module) then begin
            LicenseUser.Init();
            LicenseUser.Validate("User Security ID", UserSecID);
            LicenseUser.Module := Module;
            LicenseUser.Insert(true);
        end;
        LicenseUser.Validate("License Term", LicenseTerm);
        LicenseUser.Validate(Status, LicenseUser.Status::Active); // triggers OnActivateLicensedUser (allowance guard)
        LicenseUser.Modify(true);
    end;

    procedure DeactivateUser(Module: Enum "NPR License Module"; UserSecID: Guid)
    var
        LicenseUser: Record "NPR License User";
    begin
        if not LicenseUser.Get(UserSecID, Module) then
            exit;
        LicenseUser.Validate(Status, LicenseUser.Status::DisabledManually);
        LicenseUser.Modify(true);
    end;

    internal procedure OnActivateLicensedUser(var LicenseUser: Record "NPR License User")
    var
        ActiveUser: Record "NPR License User";
        TempLicensePool: Record "NPR License Pool" temporary;
        Allowance: Dictionary of [Text, Integer];
        AllowedLicenses: Integer;
        ErrInfo: ErrorInfo;
    begin
        LicenseUser.TestField("License Term");

        // CORE-2722: the External Accountant SKU is only for a user with Microsoft's External Accountant plan,
        // whatever other BC license they hold. Checked before the pool check, which is skipped outside a
        // controlled environment. A plan removed later does not suspend the seat, and a seat BC brings back
        // after an automatic suspension is not checked again.
        if LicenseUser.Module = LicenseUser.Module::ExternalAccountant then
            if not HasExternalAccountantPlan(LicenseUser."User Security ID") then
                Error(NoExternalAccountantPlanErr, LicenseUser.Module);

        // Pool checks need the portal. Outside a controlled env (e.g. a SaaS sandbox) there is no portal to
        // verify against, so activation is left unrestricted instead of hitting the prod portal -> 422 -> a
        // permanent "try again later". Same under MODULE_LICENSING_LOCAL_DEV.
        if not IsPortalSyncEnabled() then
            exit;

        if not _PoolsLoaded then begin
            if not GetCurrentPoolsFromApi(TempLicensePool) then
                Error(CouldNotVerifyLicenseErr);
            PersistPools(TempLicensePool);
            InvalidateLicensedUsers();
        end;

        ActiveUser.SetCurrentKey(Module, "License Term", Status);
        ActiveUser.SetRange(Module, LicenseUser.Module);
        ActiveUser.SetRange("License Term", LicenseUser."License Term");
        ActiveUser.SetRange(Status, ActiveUser.Status::Active);

        Allowance := GetAllowanceDictionary();
        if not Allowance.Get(ComboKeyOf(LicenseUser.Module, LicenseUser."License Term"), AllowedLicenses) then
            AllowedLicenses := 0;

        if ActiveUser.Count() >= AllowedLicenses then begin
            ErrInfo := ErrorInfo.Create(StrSubstNo(NotEnoughLicensesBuyMoreLicensesErr, LicenseUser.Module, LicenseUser."License Term", AllowedLicenses));
            ErrInfo.AddAction(StrSubstNo(OpenCustomerPortalActionLbl, CustomerPortalNameTok), Codeunit::"NPR License Mgt.", 'OpenCustomerPortal');
            Error(ErrInfo);
        end;
    end;

    internal procedure SyncTenantEnvironmentCompany(ShowErrorMessage: Boolean)
    var
        ErrorMsg: Text;
    begin
        if not TrySyncTenantEnvironmentCompany() then begin
            ErrorMsg := StrSubstNo(FailedToSyncTenantEnvironmentCompanyErr, GetLastErrorText());
            LogError(ErrorMsg, GetLastErrorCallStack());
            if GuiAllowed() and ShowErrorMessage then
                Message('%1', ErrorMsg); // ErrorMsg is runtime-built and can hold a %-encoded endpoint - never pass it as a format string.
        end;
    end;

    [TryFunction]
    local procedure TrySyncTenantEnvironmentCompany()
    begin
        SyncTenant();
        SyncEnvironment();
        SyncCompany();
    end;

    local procedure SyncTenant()
    begin
        if not IsPortalSyncEnabled() then
            exit;
        if _SyncTenantAttemptDone then
            exit;

        InitGlobalVars();

        _TenantSynced := TenantExists();
        if not _TenantSynced then begin
            CreateTenant();
            _TenantSynced := true;
        end;

        _SyncTenantAttemptDone := true;
    end;

    local procedure TenantExists(): Boolean
    var
        Client: HttpClient;
        Response: HttpResponseMessage;
        Endpoint: Text;
        IsSent: Boolean;
    begin
        Endpoint := StrSubstNo('/tenants/%1', _TenantId);
        GetConfiguredHttpClient(Client);
        IsSent := Client.Get(BuildApiUrl(Endpoint), Response);

        if not IsSent then
            Error(ApiCallFailedErr, "Http Method"::GET, Endpoint);
        if Response.HttpStatusCode = 422 then
            exit(false);
        if Response.IsSuccessStatusCode() then
            exit(true);

        Error(ApiResponseErr, Response.HttpStatusCode);
    end;

    local procedure CreateTenant()
    var
        AzureADTenant: Codeunit "Azure AD Tenant";
        JsonResponse: Codeunit "NPR Json Parser";
        RequestBody: JsonObject;
        TenantName: Text;
    begin
        TenantName := AzureADTenant.GetAadTenantDomainName();

        RequestBody.Add('id', _TenantId);
        RequestBody.Add('name', TenantName);

        if not ApiPost('/tenants', RequestBody, JsonResponse) then
            Error(FailedToSyncTenantToRemoteErr, GetLastErrorText());
    end;

    local procedure SyncEnvironment()
    begin
        if not IsPortalSyncEnabled() then
            exit;
        if (not _TenantSynced) or _EnvironmentSynced then
            exit;

        InitGlobalVars();

        if not EnvironmentExists() then
            CreateEnvironment();

        _EnvironmentSynced := true;
    end;

    local procedure EnvironmentExists(): Boolean
    var
        EnvInfo: Codeunit "Environment Information";
        Client: HttpClient;
        Response: HttpResponseMessage;
        Endpoint: Text;
        EnvironmentName: Text;
        IsSent: Boolean;
    begin
        EnvironmentName := EnvInfo.GetEnvironmentName();
        Endpoint := BuildEnvironmentEndpoint(_TenantId, EnvironmentName, '');
        GetConfiguredHttpClient(Client);
        IsSent := Client.Get(BuildApiUrl(Endpoint), Response);

        if not IsSent then
            Error(ApiCallFailedErr, "Http Method"::GET, Endpoint);
        if Response.HttpStatusCode = 422 then
            exit(false);
        if Response.IsSuccessStatusCode() then
            exit(true);

        Error(ApiResponseErr, Response.HttpStatusCode);
    end;

    local procedure CreateEnvironment()
    var
        EnvInfo: Codeunit "Environment Information";
        RequestBody: JsonObject;
        JsonResponse: Codeunit "NPR Json Parser";
        Endpoint: Text;
    begin
        Endpoint := StrSubstNo('/tenants/%1/environments', _TenantId);

        RequestBody.Add('name', EnvInfo.GetEnvironmentName());
        RequestBody.Add('status', 'active');
        // The portal reads `type`, and stores a push without it as production. Builds with the integration-dev
        // symbols push from sandboxes too (prelive testing), so say which one this is (CORE-2485).
        if EnvInfo.IsSandbox() then
            RequestBody.Add('type', 'sandbox')
        else
            RequestBody.Add('type', 'production');

        if not ApiPost(Endpoint, RequestBody, JsonResponse) then
            Error(FailedToSyncEnvironmentToRemoteErr, GetLastErrorText());
    end;

    local procedure SyncCompany()
    begin
        if not IsPortalSyncEnabled() then
            exit;
        if (not _TenantSynced) or (not _EnvironmentSynced) or _CompanySynced then
            exit;

        InitGlobalVars();

        if not CompanyExists() then
            CreateCompany();

        _CompanySynced := true;
    end;

    local procedure CompanyExists(): Boolean
    var
        EnvInfo: Codeunit "Environment Information";
        Client: HttpClient;
        Response: HttpResponseMessage;
        Endpoint: Text;
        EnvironmentName: Text;
        CompanyNameTxt: Text;
        IsSent: Boolean;
    begin
        EnvironmentName := EnvInfo.GetEnvironmentName();
        CompanyNameTxt := CompanyName();
        Endpoint := BuildCompanyEndpoint(_TenantId, EnvironmentName, CompanyNameTxt, '');
        GetConfiguredHttpClient(Client);
        IsSent := Client.Get(BuildApiUrl(Endpoint), Response);

        if not IsSent then
            Error(ApiCallFailedErr, "Http Method"::GET, Endpoint);
        if Response.HttpStatusCode = 422 then
            exit(false);
        if Response.IsSuccessStatusCode() then
            exit(true);

        Error(ApiResponseErr, Response.HttpStatusCode);
    end;

    local procedure CreateCompany()
    var
        EnvInfo: Codeunit "Environment Information";
        RequestBody: JsonObject;
        JsonResponse: Codeunit "NPR Json Parser";
        Endpoint: Text;
        EnvironmentName: Text;
    begin
        EnvironmentName := EnvInfo.GetEnvironmentName();
        Endpoint := BuildEnvironmentEndpoint(_TenantId, EnvironmentName, '/companies');

        RequestBody.Add('name', CompanyName());
        RequestBody.Add('status', 'active');

        if not ApiPost(Endpoint, RequestBody, JsonResponse) then
            Error(FailedToSyncCompanyToRemoteErr, GetLastErrorText());
    end;

    local procedure SyncCurrentPoolsFromApi(): Boolean
    var
        TempLicensePool: Record "NPR License Pool" temporary;
    begin
        Clear(_LastSyncFailureReason);
        if not IsPortalSyncEnabled() then begin
            _LastSyncFailureReason := PortalSyncProductionOnlyMsg;
            exit(false);
        end;
        if not GetCurrentPoolsFromApi(TempLicensePool) then // GetCurrentPoolsFromApi sets _LastSyncFailureReason
            exit(false);

        PersistPools(TempLicensePool);
        InvalidateLicensedUsers();
        ReportUsageToApi();
        exit(true);
    end;

    internal procedure PersistPools(var TempLicensePool: Record "NPR License Pool" temporary)
    var
        LicensePool: Record "NPR License Pool";
    begin
        // CROSS-REPO CONTRACT: "NPR License Pool" is DataPerCompany = false (env-wide within this BC database). The
        // portal projects pools per TENANT — the pool set and each Pool Id (bc-pos-api `periodPoolId(licenseId,
        // periodStart)`) are company-independent; the payload's companyName is echo-only and the cap varies per
        // ENVIRONMENT, not company. So this env-wide mark-and-sweep is idempotent across companies in the same
        // environment. If the portal ever keys a pool id or cap on company, this sweep would silently delete
        // cross-company rows — the two repos must stay in sync.
        LicensePool.Reset();
        if LicensePool.FindSet() then
            repeat
                LicensePool.Mark(true);
            until LicensePool.Next() = 0;

        TempLicensePool.Reset();
        if TempLicensePool.FindSet() then
            repeat
                if LicensePool.Get(TempLicensePool."Pool Id", TempLicensePool.Module, TempLicensePool."License Term") then begin
                    LicensePool.Mark(false);
                    if LicensePool."Updated At" <> TempLicensePool."Updated At" then begin
                        LicensePool.TransferFields(TempLicensePool, true);
                        LicensePool.Modify();
                    end;
                end else begin
                    LicensePool.Init();
                    LicensePool.TransferFields(TempLicensePool, true);
                    LicensePool.Insert();
                end;
            until TempLicensePool.Next() = 0;

        // Delete pools that are not valid anymore:
        LicensePool.MarkedOnly(true);
        LicensePool.DeleteAll();
        _PoolsLoaded := true;
    end;

    internal procedure InvalidateLicensedUsers()
    var
        LicenseUser: Record "NPR License User";
        LicenseUser2: Record "NPR License User";
        Allowance: Dictionary of [Text, Integer];
        AssignedCount: Integer;
        AllowedLicenses: Integer;
    begin
        Allowance := GetAllowanceDictionary();

        // Per (Module, License Term), keep the oldest activations within allowance and suspend the excess.
        LicenseUser.Reset();
        LicenseUser.SetCurrentKey(Module, "License Term", Status, "Status Changed At");
        LicenseUser.SetRange(Status, LicenseUser.Status::Active);
        if LicenseUser.FindSet() then
            repeat
                if (LicenseUser.Module <> LicenseUser2.Module) or (LicenseUser."License Term" <> LicenseUser2."License Term") then
                    AssignedCount := 0; // reset the running count when the (Module, License Term) group changes
                LicenseUser2 := LicenseUser;
                if not Allowance.Get(ComboKeyOf(LicenseUser.Module, LicenseUser."License Term"), AllowedLicenses) then
                    AllowedLicenses := 0;
                AssignedCount += 1;
                if AssignedCount > AllowedLicenses then
                    LicenseUser.Mark(true);
            until LicenseUser.Next() = 0;

        LicenseUser.SetRange(Status);
        LicenseUser.MarkedOnly(true);
        if LicenseUser.FindSet() then
            repeat
                LicenseUser2 := LicenseUser;
                LicenseUser2.Validate(Status, LicenseUser2.Status::SuspendedAutomatically);
                LicenseUser2.Modify(true);
            until LicenseUser.Next() = 0;

        // Bring auto-suspended users back into any freed headroom (most recent first).
        ReactivateWithinAllowance(Allowance);
    end;

    local procedure ReactivateWithinAllowance(Allowance: Dictionary of [Text, Integer])
    var
        Suspended: Record "NPR License User";
        ToActivate: Record "NPR License User";
        ActiveUser: Record "NPR License User";
        ComboKey: Text;
        PrevKey: Text;
        AllowedLicenses: Integer;
        Headroom: Integer;
    begin
        // Symmetric with the suspend pass: when a (Module, License Term) has fewer
        // active users than its allowance (pool grew, quota raised, or a transient
        // dip recovered), bring auto-suspended users back - MOST RECENTLY suspended
        // first - up to the headroom. DisabledManually is never touched. Direct
        // status writes bypass the activation guard (allowance is enforced here),
        // mirroring how the suspend pass writes without re-checking.
        Suspended.Reset();
        Suspended.SetCurrentKey(Module, "License Term", Status, "Status Changed At");
        Suspended.SetRange(Status, Suspended.Status::SuspendedAutomatically);
        Suspended.SetAscending("Status Changed At", false);
        PrevKey := '';
        Headroom := 0;
        if Suspended.FindSet() then
            repeat
                ComboKey := ComboKeyOf(Suspended.Module, Suspended."License Term");
                if ComboKey <> PrevKey then begin
                    PrevKey := ComboKey;
                    if not Allowance.Get(ComboKey, AllowedLicenses) then
                        AllowedLicenses := 0;
                    ActiveUser.Reset();
                    ActiveUser.SetRange(Module, Suspended.Module);
                    ActiveUser.SetRange("License Term", Suspended."License Term");
                    ActiveUser.SetRange(Status, ActiveUser.Status::Active);
                    Headroom := AllowedLicenses - ActiveUser.Count();
                end;
                if Headroom > 0 then begin
                    Suspended.Mark(true);
                    Headroom -= 1;
                end;
            until Suspended.Next() = 0;

        Suspended.SetRange(Status);
        Suspended.MarkedOnly(true);
        if Suspended.FindSet() then
            repeat
                ToActivate := Suspended;
                ToActivate.Status := ToActivate.Status::Active;
                ToActivate."Status Changed At" := CurrentDateTime();
                ToActivate."Activated At" := CurrentDateTime();
                ToActivate."Activated By" := UserSecurityId();
                ToActivate.Modify(false);
            until Suspended.Next() = 0;
    end;

    internal procedure BuildUsageArray(var UsageArray: JsonArray)
    var
        LicenseUser: Record "NPR License User";
        Counts: Dictionary of [Integer, Integer];
        Item: JsonObject;
        ModuleInt: Integer;
        Slug: Text;
        Seats: Integer;
    begin
        Clear(UsageArray);

        LicenseUser.SetRange(Status, LicenseUser.Status::Active);
        if LicenseUser.FindSet() then
            repeat
                ModuleInt := LicenseUser.Module.AsInteger();
                if Counts.ContainsKey(ModuleInt) then
                    Counts.Set(ModuleInt, Counts.Get(ModuleInt) + 1)
                else
                    Counts.Add(ModuleInt, 1);
            until LicenseUser.Next() = 0;

        // Emit every known module (not just those with users) so the portal can clear a module that dropped to zero.
        foreach ModuleInt in Enum::"NPR License Module".Ordinals() do begin
            Slug := ModuleSlugOf(ModuleInt);
            if Slug <> '' then begin
                if not Counts.Get(ModuleInt, Seats) then
                    Seats := 0;
                Clear(Item);
                Item.Add('module', Slug);
                Item.Add('activeSeats', Seats);
                UsageArray.Add(Item);
            end;
        end;
    end;

    local procedure ReportUsageToApi()
    var
        EnvInfo: Codeunit "Environment Information";
        JsonResponse: Codeunit "NPR Json Parser";
        Body: JsonObject;
        UsageArray: JsonArray;
        Endpoint: Text;
        EnvironmentName: Text;
        CompanyNameTxt: Text;
    begin
        // Advisory usage feed (INF-939): report active-assignment counts per module
        // to the portal, which drives the 'used vs quota' overview. Env-wide under
        // DataPerCompany=false, so the portal takes MAX across companies. Best-effort
        // - never fails the sync. Every known module is reported (incl. activeSeats 0)
        // so the portal can clear a module whose last active user was just deactivated.
        if not IsPortalSyncEnabled() then
            exit;
        InitGlobalVars();

        BuildUsageArray(UsageArray);

        EnvironmentName := EnvInfo.GetEnvironmentName();
        CompanyNameTxt := CompanyName();
        Body.Add('usage', UsageArray);
        Endpoint := BuildCompanyEndpoint(_TenantId, EnvironmentName, CompanyNameTxt, '/usage');

        if not ApiPost(Endpoint, Body, JsonResponse) then
            LogError(StrSubstNo('ReportUsageToApi() error: %1', GetLastErrorText()), GetLastErrorCallStack());
    end;

    local procedure ModuleSlugOf(ModuleInt: Integer): Text
    var
        Module: Enum "NPR License Module";
    begin
        Module := Enum::"NPR License Module".FromInteger(ModuleInt);
        case Module of
            Module::POS:
                exit('pos');
            Module::KDS:
                exit('kds');
            Module::Scanner:
                exit('scanner');
            Module::RetailWithoutPOS:
                exit('retail-without-pos');
            Module::AttractionPOS:
                exit('attraction-pos');
            Module::AttractionWithoutPOS:
                exit('attraction-without-pos');
            Module::ExternalAccountant:
                exit('external-accountant');
        end;
        exit('');
    end;

    internal procedure GetAllowanceDictionary() Result: Dictionary of [Text, Integer]
    var
        LicensePool: Record "NPR License Pool";
        ComboKey: Text;
        Total: Integer;
    begin
        Clear(Result);
        LicensePool.Reset();
        LicensePool.SetRange(Status, LicensePool.Status::Active);
        SetCurrentPeriodFilter(LicensePool);

        LicensePool.SetLoadFields(Module, "License Term", "Total Licenses");
        if LicensePool.FindSet() then
            repeat
                ComboKey := ComboKeyOf(LicensePool.Module, LicensePool."License Term");
                if Result.Get(ComboKey, Total) then
                    Result.Set(ComboKey, Total + LicensePool."Total Licenses")
                else
                    Result.Add(ComboKey, LicensePool."Total Licenses");
            until LicensePool.Next() = 0;
    end;

    internal procedure GetLicenseStats(var TempLicenseStats: Record "NPR License Stats" temporary)
    var
        LicensePool: Record "NPR License Pool";
        LicenseUser: Record "NPR License User";
        EntryNo: Integer;
    begin
        TempLicenseStats.Reset();
        TempLicenseStats.DeleteAll();

        LicensePool.Reset();
        LicensePool.SetRange(Status, LicensePool.Status::Active);
        SetCurrentPeriodFilter(LicensePool);
        LicensePool.SetLoadFields(Module, "License Term", "Total Licenses");
        if LicensePool.FindSet() then
            repeat
                FindOrInitStats(TempLicenseStats, LicensePool.Module, LicensePool."License Term", EntryNo);
                TempLicenseStats."Total Licenses" += LicensePool."Total Licenses";
                TempLicenseStats.Modify();
            until LicensePool.Next() = 0;

        LicenseUser.SetRange(Status, LicenseUser.Status::Active);
        LicenseUser.SetLoadFields(Module, "License Term");
        if LicenseUser.FindSet() then
            repeat
                FindOrInitStats(TempLicenseStats, LicenseUser.Module, LicenseUser."License Term", EntryNo);
                TempLicenseStats."Used Licenses" += 1;
                TempLicenseStats.Modify();
            until LicenseUser.Next() = 0;

        TempLicenseStats.Reset();
        if TempLicenseStats.FindSet() then
            repeat
                TempLicenseStats.Remaining := TempLicenseStats."Total Licenses" - TempLicenseStats."Used Licenses";
                if TempLicenseStats."Total Licenses" > 0 then
                    TempLicenseStats."Usage %" := Round(TempLicenseStats."Used Licenses" / TempLicenseStats."Total Licenses" * 100, 0.1);
                TempLicenseStats.Modify();
            until TempLicenseStats.Next() = 0;
    end;

    local procedure FindOrInitStats(var TempLicenseStats: Record "NPR License Stats" temporary; Module: Enum "NPR License Module"; LicenseTerm: Enum "NPR License Term"; var EntryNo: Integer)
    begin
        TempLicenseStats.Reset();
        TempLicenseStats.SetRange(Module, Module);
        TempLicenseStats.SetRange("License Term", LicenseTerm);
        if TempLicenseStats.FindFirst() then
            exit;
        EntryNo += 1;
        TempLicenseStats.Init();
        TempLicenseStats."Entry No." := EntryNo;
        TempLicenseStats.Module := Module;
        TempLicenseStats."License Term" := LicenseTerm;
        TempLicenseStats.Insert();
    end;

    local procedure GetCurrentPoolsFromApi(var TempLicensePool: Record "NPR License Pool" temporary): Boolean
    var
        JsonParser: Codeunit "NPR Json Parser";
        EnvInfo: Codeunit "Environment Information";
        Endpoint: Text;
        EnvironmentName: Text;
        CompanyNameTxt: Text;
    begin
        InitGlobalVars();

        EnvironmentName := EnvInfo.GetEnvironmentName();
        CompanyNameTxt := CompanyName();
        Endpoint := BuildCompanyEndpoint(_TenantId, EnvironmentName, CompanyNameTxt, '/licenses/current');

        if not ApiGet(Endpoint, JsonParser) then begin
            _LastSyncFailureReason := GetLastErrorText(); // user-facing API error - includes the HTTP status
            LogError(StrSubstNo('GetCurrentPoolsFromApi() error: %1', GetLastErrorText()), GetLastErrorCallStack());
            exit(false);
        end;

        if not ParsePoolsJsonToTable(JsonParser, TempLicensePool) then begin
            // False here means either an unregistered tenant/env/company (the tolerated 422 leaves the parser empty,
            // so EnterArray('value') throws) or a genuinely malformed response - both leave the local pool cache
            // untouched (no PersistPools), which is the safe outcome. Distinguishing the two is a deferred follow-up.
            _LastSyncFailureReason := PortalNoPoolDataMsg;
            LogError(StrSubstNo('GetCurrentPoolsFromApi() returned no usable pool data (unregistered tenant/env/company or malformed response): %1', GetLastErrorText()), GetLastErrorCallStack());
            exit(false);
        end;
        exit(true);
    end;

    internal procedure ParsePoolsJsonToTemp(JsonText: Text; var TempLicensePool: Record "NPR License Pool" temporary): Boolean
    var
        JsonParser: Codeunit "NPR Json Parser";
    begin
        JsonParser.Parse(JsonText);
        exit(ParsePoolsJsonToTable(JsonParser, TempLicensePool));
    end;

    [TryFunction]
    local procedure ParsePoolsJsonToTable(var JsonParser: Codeunit "NPR Json Parser"; var TempLicensePool: Record "NPR License Pool" temporary)
    var
        JsonPoolParser: Codeunit "NPR Json Parser";
        JsonPools: List of [JsonObject];
        JsonPool: JsonObject;
        ModuleSlug: Text;
        LicenseTypeCode: Text;
        LicenseStatus: Text;
        ParsedType: Enum "NPR License Term";
        HasValidSince: Boolean;
        HasValidUntil: Boolean;
    begin
        JsonParser
            .EnterArray('value')
                .GetValues(JsonPools)
            .ExitArray();

        foreach JsonPool in JsonPools do begin
            Clear(JsonPoolParser);
            JsonPoolParser.Load(JsonPool);

            TempLicensePool.Init();
            Clear(ModuleSlug);
            Clear(LicenseTypeCode);
            Clear(LicenseStatus);

            JsonPoolParser
                .EnterObject('pool')
#pragma warning disable AA0139
                    .GetProperty('id', TempLicensePool."Pool Id")
                    .GetProperty('module', ModuleSlug)
                    .GetProperty('licenseType', LicenseTypeCode)
                    .GetProperty('name', TempLicensePool.Name)
                    .GetProperty('totalLicenses', TempLicensePool."Total Licenses")
                    .GetProperty('tenantId', TempLicensePool."Tenant Id")
                    .GetProperty('environmentName', TempLicensePool."Environment Name")
                    .GetProperty('companyName', TempLicensePool."Company Name")
                    .GetProperty('status', LicenseStatus)
                    .GetProperty('renewalMonth', TempLicensePool."Renewal Month")
                    .GetProperty('renewalDay', TempLicensePool."Renewal Day")
                    .GetProperty('periodMonths', TempLicensePool."Period Months")
                    .GetProperty('validSince', TempLicensePool."Valid Since Date", HasValidSince)
                    .GetProperty('validUntil', TempLicensePool."Valid Until Date", HasValidUntil)
                    .GetProperty('createdAt', TempLicensePool."Created At")
                    .GetProperty('updatedAt', TempLicensePool."Updated At")
#pragma warning restore AA0139
                .ExitObject();

            // Module and License Term are PK parts: an unmappable value can't be stored/gated -> skip the pool (logged
            // so a term/module the portal emits but BC does not model is observable, not a silent allowance shortfall).
            if not TryMapModule(ModuleSlug, TempLicensePool) then begin
                LogError(StrSubstNo('ParsePoolsJsonToTable() skipped pool %1: unmappable module ''%2'' (portal returned a module we do not model).', Format(TempLicensePool."Pool Id"), ModuleSlug), '');
                continue;
            end;
            if not Evaluate(ParsedType, LicenseTypeCode) then begin
                LogError(StrSubstNo('ParsePoolsJsonToTable() skipped pool %1: unmappable licenseType ''%2'' (portal returned a term we do not model).', Format(TempLicensePool."Pool Id"), LicenseTypeCode), '');
                continue;
            end;
            if ParsedType = ParsedType::_ then begin
                LogError(StrSubstNo('ParsePoolsJsonToTable() skipped pool %1: empty licenseType.', Format(TempLicensePool."Pool Id")), '');
                continue;
            end;
            TempLicensePool."License Term" := ParsedType;

            if not (HasValidSince and HasValidUntil) then
                Error(MalformedPoolDatesErr, Format(TempLicensePool."Pool Id"));

            // Status is descriptive (non-key): keep the row, raw value in helper, enum falls back to empty.
            TempLicensePool."Status (API)" := CopyStr(LicenseStatus, 1, MaxStrLen(TempLicensePool."Status (API)"));
            MapPoolStatus(LicenseStatus, TempLicensePool);

            TempLicensePool.Insert(true);
        end;
    end;

    local procedure TryMapModule(ModuleSlug: Text; var TempLicensePool: Record "NPR License Pool" temporary): Boolean
    var
        ModuleInt: Integer;
        Slug: Text;
    begin
        // ModuleSlugOf is the single slug table; iterate it instead of keeping a second case list in sync.
        foreach ModuleInt in Enum::"NPR License Module".Ordinals() do begin
            Slug := ModuleSlugOf(ModuleInt);
            if (Slug <> '') and (Slug = LowerCase(ModuleSlug)) then begin
                TempLicensePool.Module := Enum::"NPR License Module".FromInteger(ModuleInt);
                exit(true);
            end;
        end;
        exit(false);
    end;

    local procedure MapPoolStatus(StatusText: Text; var TempLicensePool: Record "NPR License Pool" temporary)
    begin
        case LowerCase(StatusText) of
            'active':
                TempLicensePool.Status := TempLicensePool.Status::Active;
            else
                TempLicensePool.Status := TempLicensePool.Status::_;
        end;
    end;

    local procedure SetCurrentPeriodFilter(var LicensePool: Record "NPR License Pool")
    begin
        // Effectiveness is decided by BC's own date against the pool's validity window (validSince/validUntil).
        LicensePool.SetFilter("Valid Since Date", '<=%1', Today());
        LicensePool.SetFilter("Valid Until Date", '>=%1', Today());
    end;

    local procedure ComboKeyOf(Module: Enum "NPR License Module"; LicenseTerm: Enum "NPR License Term"): Text
    begin
        exit(StrSubstNo('%1|%2', Module.AsInteger(), LicenseTerm.AsInteger()));
    end;

    // ----------------------------------------------------------------- POS license gate (CORE-2396)
    // Checked when a POS session starts (every POS host raises OnInitialize), at salesperson login and on every
    // Dragonglass web-service request without an open sale. Reads local license rows only (README.md).

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Session", OnInitialize, '', false, false)]
    local procedure OnPOSSessionInitialize(FrontEnd: Codeunit "NPR POS Front End Management")
    begin
        if not IsEnforcementActive() then
            exit;
        // Backstop for the hosts without a page; the POS page has already asked IsPOSStartAllowed.
        if not IsPOSStartAllowed() then
            RaisePOSNotLicensedError();
        UpdateLastLoginForCurrentUser();
    end;

    // The POS page asks before it builds the session, so it can close itself before the error: an error raised while
    // a page the browser has cached is open crashes the web client ("Something went wrong").
    internal procedure IsPOSStartAllowed(): Boolean
    begin
        if not IsEnforcementActive() then
            exit(true);
        // Sync first: it can reactivate a seat the portal just restored.
        EnsurePoolsSyncedOnce();
        if IsPOSLicensed() then
            exit(true);
        // The refusal's error rolls back what the sync wrote, so a retry must sync again (as before CORE-2396);
        // otherwise the retry would pass on the rolled-back rows.
        _PoolsSyncAttempted := false;
        exit(false);
    end;

    // A POS can stay open for days and a seat can be suspended meanwhile, so check again at every salesperson
    // login. Raised before the POS unit is opened and before anything is written.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Action - Login", OnAfterFindSalesperson, '', false, false)]
    local procedure OnPOSLoginAfterFindSalesperson(var SalespersonPurchaser: Record "Salesperson/Purchaser")
    begin
        CheckPOSLicense();
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR License User", OnAfterValidateEvent, Status, false, false)]
    local procedure OnAfterValidateStatusEvent(var Rec: Record "NPR License User"; var xRec: Record "NPR License User")
    begin
        if Rec.IsTemporary() then
            exit;
        if Rec.Status <> xRec.Status then
            case Rec.Status of
                Rec.Status::Active:
                    OnActivateLicensedUser(Rec);
            end;
    end;

    // Strict: an auto-suspended row does not count here; that grace is for back-office visibility only.
    internal procedure IsPOSLicensed(): Boolean
    var
        LicenseCapabilityMgt: Codeunit "NPR License Capability Mgt.";
    begin
        if not IsEnforcementActive() then
            exit(true);
        exit(LicenseCapabilityMgt.UserHasCapability(UserSecurityId(), Enum::"NPR License Capability"::POSEndOfSale));
    end;

    internal procedure CheckPOSLicense()
    begin
        if not IsPOSLicensed() then
            RaisePOSNotLicensedError();
    end;

    internal procedure RaisePOSNotLicensedError()
    var
        ErrInfo: ErrorInfo;
    begin
        ErrInfo := ErrorInfo.Create(StrSubstNo(POSNotLicensedErr, Enum::"NPR License Module"::POS, Enum::"NPR License Module"::AttractionPOS, LicensedUsersPageCaption()));
        ErrInfo.AddAction(StrSubstNo(OpenCustomerPortalActionLbl, CustomerPortalNameTok), Codeunit::"NPR License Mgt.", 'OpenCustomerPortal');
        Error(ErrInfo);
    end;

    // Raised while a role center opens, the only moment a Notification sent from AL reliably renders (OnAfterLogin
    // is too early; GlobalScope is rejected by BC): Microsoft's role centers raise OnBeforeShowNotifications, and the
    // activities parts of Microsoft's and NP's role centers raise OnRoleCenterOpen. NP role centers keep that part
    // visible (ApplicationArea = All) because all their other parts are hidden without Back Office.
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Role Center Notification Mgt.", 'OnBeforeShowNotifications', '', false, false)]
    local procedure OnBeforeShowRoleCenterNotifications()
    begin
        NotifyMissingBackOfficeLicense();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Conf./Personalization Mgt.", 'OnRoleCenterOpen', '', false, false)]
    local procedure OnRoleCenterOpen()
    begin
        NotifyMissingBackOfficeLicense();
    end;

    // A Notification, never a Message: no modal at every role-center open. Notifications are not subject to
    // application areas.
    local procedure NotifyMissingBackOfficeLicense()
    var
        LicenseUser: Record "NPR License User";
        LicenseCapabilityMgt: Codeunit "NPR License Capability Mgt.";
        LicenseAppAreaFilter: Codeunit "NPR License App Area Filter";
        SessionModules: List of [Enum "NPR License Module"];
        MissingLicenseNotification: Notification;
        MissingLicenseNotificationIdTok: Label '7a1f3c2e-5d64-4b0b-9c1e-1f4710470001', Locked = true;
    begin
        // Whether this session's areas are filtered, decided once per session like the areas themselves.
        if not LicenseAppAreaFilter.IsSessionFiltered() then
            exit;
        // A pending assignment may already grant access. Explain that a new sign-in is needed instead of
        // claiming that the user has no license based on the running session's seats.
        if NotifyPendingLicenseChanges() then
            exit;
        // The seats this session's areas were built with, not the live rows: the notice must match what is shown.
        if not LicenseAppAreaFilter.GetSessionModules(SessionModules) then
            exit;
        if LicenseCapabilityMgt.AnyModuleGrants(SessionModules, Enum::"NPR License Capability"::BackOffice) then
            exit;
        MissingLicenseNotification.Message(BackOfficeNotLicensedText(UserSecurityId()));
        // Fixed id: both events can send it while one role center opens, and the client shows a given id once.
        MissingLicenseNotification.Id := MissingLicenseNotificationIdTok;
        MissingLicenseNotification.Scope := NotificationScope::LocalScope;
        // Admins get a direct way to the page; users who cannot edit license rows only get the text.
        if LicenseUser.WritePermission() then
            MissingLicenseNotification.AddAction(StrSubstNo(OpenCustomerPortalActionLbl, LicensedUsersPageCaption()), Codeunit::"NPR License Mgt.", 'OpenLicensedUsers');
        MissingLicenseNotification.Send();
    end;

    // CORE-2722: a user with Microsoft's External Accountant plan is sent first to the SKU made for them, so the admin
    // does not assign a paid one when an External Accountant seat is free; the paid SKUs stay named as the fallback.
    // Only when the tenant has External Accountant seats: without them the admin could not assign one.
    // Other users never see External Accountant named: it works only for users with the plan.
    internal procedure BackOfficeNotLicensedText(UserSecID: Guid): Text
    begin
        if HasExternalAccountantPlan(UserSecID) then
            if HasExternalAccountantSeats() then
                exit(StrSubstNo(AccountantBackOfficeNotLicensedMsg, Enum::"NPR License Module"::ExternalAccountant, Enum::"NPR License Module"::POS, Enum::"NPR License Module"::RetailWithoutPOS, Enum::"NPR License Module"::AttractionPOS, Enum::"NPR License Module"::AttractionWithoutPOS, LicensedUsersPageCaption()));
        exit(StrSubstNo(BackOfficeNotLicensedMsg, Enum::"NPR License Module"::POS, Enum::"NPR License Module"::RetailWithoutPOS, Enum::"NPR License Module"::AttractionPOS, Enum::"NPR License Module"::AttractionWithoutPOS, LicensedUsersPageCaption()));
    end;

    // Same pools as GetAllowanceDictionary: active and in their current period. A user who cannot read the pools
    // gets the four-SKU notice, not a permission error while the role center opens.
    local procedure HasExternalAccountantSeats(): Boolean
    var
        LicensePool: Record "NPR License Pool";
    begin
        if not LicensePool.ReadPermission() then
            exit(false);
        LicensePool.SetRange(Status, LicensePool.Status::Active);
        SetCurrentPeriodFilter(LicensePool);
        LicensePool.SetRange(Module, LicensePool.Module::ExternalAccountant);
        LicensePool.SetFilter("Total Licenses", '>%1', 0);
        exit(not LicensePool.IsEmpty());
    end;

    local procedure LicensedUsersPageCaption(): Text
    var
        PageMetadata: Record "Page Metadata";
    begin
        if PageMetadata.Get(Page::"NPR Licensed Users") then
            exit(PageMetadata.Caption);
    end;

    local procedure NotifyPendingLicenseChanges(): Boolean
    var
        LicenseAppAreaFilter: Codeunit "NPR License App Area Filter";
        LicenseChangeNotification: Notification;
        LicenseChangeNotificationIdTok: Label '7a1f3c2e-5d64-4b0b-9c1e-1f4710470002', Locked = true;
        LicenseChangePendingMsg: Label 'Your module licenses have changed. They are applied at your next sign-in or with Apply changes and restart; your other Business Central sessions are then closed.';
        ApplyAndRestartActionLbl: Label 'Apply changes and restart';
    begin
        if not LicenseAppAreaFilter.LicenseChangePending() then
            exit(false);
        LicenseChangeNotification.Id := LicenseChangeNotificationIdTok;
        LicenseChangeNotification.Scope := NotificationScope::LocalScope;
        LicenseChangeNotification.Message(LicenseChangePendingMsg);
        LicenseChangeNotification.AddAction(ApplyAndRestartActionLbl, Codeunit::"NPR License Mgt.", 'ApplyLicenseChangesAndRestart');
        LicenseChangeNotification.Send();
        exit(true);
    end;

    procedure ApplyLicenseChangesAndRestart(LicenseChangeNotification: Notification)
    var
        LicenseAppAreaFilter: Codeunit "NPR License App Area Filter";
    begin
        LicenseAppAreaFilter.SwitchToLiveModulesAndRestart();
    end;

    procedure OpenLicensedUsers(MissingLicenseNotification: Notification)
    begin
        Page.Run(Page::"NPR Licensed Users");
    end;

    // POS page: the add-in control is NPRRetail-tagged, so without Back Office it never loads and the POS
    // license check (at FrameworkReady) never runs. Explain it instead of showing a blank page. A Message, not an
    // Error: an error in OnOpenPage crashes the web client when the browser has cached the page.
    internal procedure CheckBackOfficeLicenseForPOSPage(): Boolean
    var
        LicenseCapabilityMgt: Codeunit "NPR License Capability Mgt.";
        LicenseAppAreaFilter: Codeunit "NPR License App Area Filter";
        SessionModules: List of [Enum "NPR License Module"];
    begin
        if not LicenseAppAreaFilter.IsSessionFiltered() then
            exit(true);
        // The seats this session's areas were built with: they decide whether the add-in is visible.
        if not LicenseAppAreaFilter.GetSessionModules(SessionModules) then
            exit(true);
        if LicenseCapabilityMgt.AnyModuleGrants(SessionModules, Enum::"NPR License Capability"::BackOffice) then
            exit(true);
        Message(POSPageNotLicensedMsg, Enum::"NPR License Module"::POS, Enum::"NPR License Module"::AttractionPOS, LicensedUsersPageCaption());
        exit(false);
    end;

    local procedure EnsurePoolsSyncedOnce()
    var
        TempLicensePool: Record "NPR License Pool" temporary;
    begin
        // One portal round-trip per session (a refused POS start retries it). A failed sync is tolerated: the local license rows are then the truth until the next session.
        if _PoolsSyncAttempted then
            exit;
        _PoolsSyncAttempted := true;
        if not IsPortalSyncEnabled() then
            exit;

        InitGlobalVars();
        if GetCurrentPoolsFromApi(TempLicensePool) then begin
            PersistPools(TempLicensePool);
            InvalidateLicensedUsers();
        end;
    end;

    local procedure IsFeatureEnabled(): Boolean
    var
        ModuleLicensingFeat: Codeunit "NPR Module Licensing Feat.";
    begin
        if IsEnforcementForcedByDevSymbol() then
            exit(true);
        exit(ModuleLicensingFeat.IsFeatureEnabled());
    end;

    // One switch for "is licensing enforced for the current user right now". The exemptions are product choices
    // (README.md, "Who is not enforced"); an emergency switch-off belongs first here (INF-1117).
    internal procedure IsEnforcementActive(): Boolean
    var
        User: Record User;
    begin
        if IsEnforcementForcedForTest() then
            exit(true);
        if not IsFeatureEnabled() then
            exit(false);
        if not IsControlledEnvironment() then
            exit(false);
        if IsDelegatedUser(UserSecurityId()) then
            exit(false);
        // An Entra application user cannot sign in to a client, so a session with a UI is a person. Decided without
        // reading User: a permission set that leaves User out must not switch off the POS page gate or the UI filter.
        if GuiAllowed() then
            exit(true);
        // Without a UI (web services): fail open when User cannot be read, as a person cannot be told apart from a
        // kiosk's application user, and refusing would stop the kiosks.
        if not User.ReadPermission() then
            exit(false);
        exit(not IsApplicationUser(UserSecurityId()));
    end;

    // Test seam: the Test app binds "NPR License Enforcement Mock" to run the gates as in a licensed SaaS
    // production tenant, whatever the container identity. It can only switch enforcement on, never off.
    // Application code must never subscribe.
    local procedure IsEnforcementForcedForTest() Force: Boolean
    begin
        OnForceEnforcementForTest(Force);
    end;

    [IntegrationEvent(false, false)]
    internal procedure OnForceEnforcementForTest(var Force: Boolean)
    begin
    end;

    // True when the CORE-2396 UI gates (application-area filter, role-center notice, POS page check) must
    // enforce for the current user: the rollout feature is on in this company AND the guards above hold.
    internal procedure IsModuleAccessEnforced(): Boolean
    var
        LicenseModuleAccessFeat: Codeunit "NPR License Module Access Feat";
    begin
        if not LicenseModuleAccessFeat.IsFeatureEnabled() then
            exit(false);
        exit(IsEnforcementActive());
    end;

    internal procedure IsControlledEnvironment(): Boolean
    var
        EnvInfo: Codeunit "Environment Information";
    begin
        if IsEnforcementForcedByDevSymbol() then
            exit(true);
        exit(EnvInfo.IsSaaSInfrastructure() and EnvInfo.IsProduction());
    end;

    // True where the Customer Portal may be called: a controlled environment, unless the local developer
    // symbol says the license rows are maintained by hand.
    internal procedure IsPortalSyncEnabled(): Boolean
    begin
#if MODULE_LICENSING_LOCAL_DEV
        exit(false);
#else
        exit(IsControlledEnvironment());
#endif
    end;

    local procedure IsEnforcementForcedByDevSymbol(): Boolean
    begin
#if MODULE_LICENSING_INTEGRATION_DEV
        exit(true);
#elif MODULE_LICENSING_LOCAL_DEV
        exit(true);
#else
        exit(false);
#endif
    end;

    [TryFunction]
    internal procedure IsPortalApiAccessible()
    var
        Client: HttpClient;
        Response: HttpResponseMessage;
    begin
        InitGlobalVars();
        GetConfiguredHttpClient(Client);
        if not Client.Get(BuildApiUrl(StrSubstNo('/tenants/%1', _TenantId)), Response) then
            Error(ApiResponseErr, 0);
        if not (Response.IsSuccessStatusCode() or (Response.HttpStatusCode = 422)) then
            Error(ApiResponseErr, Response.HttpStatusCode);
    end;

    local procedure InitGlobalVars()
    var
        AzureADTenant: Codeunit "Azure AD Tenant";
        EnvInfo: Codeunit "Environment Information";
    begin
        if EnvInfo.IsSaaSInfrastructure() then
            _TenantId := AzureADTenant.GetAadTenantId();
        _TenantId := DelChr(_TenantId, '<>', '{}');
    end;

    local procedure UpdateLastLoginForCurrentUser()
    var
        LicenseUser: Record "NPR License User";
        LicenseCapabilityMgt: Codeunit "NPR License Capability Mgt.";
        TypeHelper: Codeunit "Type Helper";
        CurrentDateTimeInUTC: DateTime;
        MarginDuration: Duration;
    begin
        CurrentDateTimeInUTC := TypeHelper.GetCurrUTCDateTime();
        MarginDuration := 5 * 60000; // Update max. every 5 minutes to avoid excessive writes (e.g. for WS calls).

        LicenseUser.SetRange("User Security ID", UserSecurityId());
        LicenseUser.SetRange(Status, LicenseUser.Status::Active);
        if LicenseUser.FindSet(true) then
            repeat
                // Only POS-granting SKUs: Last Login is read as "used the POS", and KDS/Scanner seats must not look used by a POS login.
                if LicenseCapabilityMgt.GrantsCapability(LicenseUser.Module, Enum::"NPR License Capability"::POSEndOfSale) then
                    if LicenseUser."Last Login (DateTime)" < CurrentDateTimeInUTC - MarginDuration then begin
                        LicenseUser."Last Login (DateTime)" := CurrentDateTimeInUTC;
                        LicenseUser.Modify(true);
                    end;
            until LicenseUser.Next() = 0;
    end;

    [TryFunction]
    local procedure ApiGet(Endpoint: Text; var JsonResponse: Codeunit "NPR Json Parser")
    var
        Response: HttpResponseMessage;
    begin
        ExecuteApiRequest("Http Method"::GET, Endpoint, Response);
        HandleApiResponse(Response, JsonResponse, true);
    end;

    [TryFunction]
    local procedure ApiPost(Endpoint: Text; RequestBody: JsonObject; var JsonResponse: Codeunit "NPR Json Parser")
    var
        Response: HttpResponseMessage;
        Content: HttpContent;
        Headers: HttpHeaders;
        ContentText: Text;
    begin
        RequestBody.WriteTo(ContentText);
        Content.WriteFrom(ContentText);
        Content.GetHeaders(Headers);
        Headers.Clear();
        Headers.Add('Content-Type', 'application/json');

        ExecuteApiRequest("Http Method"::POST, Endpoint, Content, Response);
        HandleApiResponse(Response, JsonResponse, false);
    end;

    local procedure ExecuteApiRequest(Method: Enum "Http Method"; Endpoint: Text; var Response: HttpResponseMessage)
    var
        NullContent: HttpContent;
    begin
        ExecuteApiRequest(Method, Endpoint, NullContent, Response);
    end;

    local procedure ExecuteApiRequest(Method: Enum "Http Method"; Endpoint: Text; Content: HttpContent; var Response: HttpResponseMessage)
    var
        Client: HttpClient;
        RequestUri: Text;
        IsSent: Boolean;
    begin
        RequestUri := BuildApiUrl(Endpoint);
        GetConfiguredHttpClient(Client);

        case Method of
            Method::GET:
                IsSent := Client.Get(RequestUri, Response);
            Method::DELETE:
                IsSent := Client.Delete(RequestUri, Response);
            Method::POST:
                IsSent := Client.Post(RequestUri, Content, Response);
            Method::PUT:
                IsSent := Client.Put(RequestUri, Content, Response);
            Method::PATCH:
                IsSent := Client.Patch(RequestUri, Content, Response);
            else
                Error(UnsupportedHttpErr, Method);
        end;

        if not IsSent then
            Error(ApiCallFailedErr, Method, Endpoint);
    end;

    local procedure HandleApiResponse(var Response: HttpResponseMessage; var JsonResponse: Codeunit "NPR Json Parser"; Tolerate422: Boolean)
    var
        JsonText: Text;
    begin
        case Response.HttpStatusCode of
            // 422 (e.g. missing tenant) is a valid "no data" for the pools GET; for POST creates it is a real
            // rejection that must surface, so only the GET caller tolerates it.
            422:
                if Tolerate422 then
                    exit
                else
                    Error(ApiResponseErr, Response.HttpStatusCode);
            200, 201, 204:
                if Response.Content().ReadAs(JsonText) then
                    JsonResponse.Parse(JsonText)
                else
                    if Response.HttpStatusCode <> 204 then
                        Error(ApiResponseReadErr);
            else
                Error(ApiResponseErr, Response.HttpStatusCode);
        end;
    end;

    // INF-1040: the dynamic environment/company segments are percent-encoded per RFC 3986 (space -> %20), NOT with
    // Type Helper.UrlEncode - that is a query/form encoder and renders a space as '+', which the portal reads as a
    // literal '+' and rejects with 422. Suffix is always a hardcoded sub-path, never user data, so it stays raw.
    internal procedure BuildEnvironmentEndpoint(TenantId: Text; EnvironmentName: Text; Suffix: Text): Text
    var
        Uri: Codeunit Uri;
    begin
        exit(StrSubstNo('/tenants/%1/environments/%2%3', TenantId, Uri.EscapeDataString(EnvironmentName), Suffix));
    end;

    internal procedure BuildCompanyEndpoint(TenantId: Text; EnvironmentName: Text; CompanyNameTxt: Text; Suffix: Text): Text
    var
        Uri: Codeunit Uri;
    begin
        exit(StrSubstNo('/tenants/%1/environments/%2/companies/%3%4',
            TenantId,
            Uri.EscapeDataString(EnvironmentName),
            Uri.EscapeDataString(CompanyNameTxt),
            Suffix));
    end;

    local procedure BuildApiUrl(Endpoint: Text): Text
    begin
        if not Endpoint.StartsWith('/') then
            Endpoint := '/' + Endpoint;
        exit(ApiBaseUrlTok + Endpoint);
    end;

    local procedure GetConfiguredHttpClient(var Client: HttpClient)
    begin
        if not _IsHttpClientInitialized then begin
            _HttpClient.Timeout(5000);
            _HttpClient.DefaultRequestHeaders.Clear();
            _HttpClient.DefaultRequestHeaders.Add('Authorization', SecretStrSubstNo('Bearer %1', GetAuthSecret()));
            _IsHttpClientInitialized := true;
        end;
        Client := _HttpClient;
    end;

    local procedure LogError(ErrorMsg: Text; ErrorCallStack: Text)
    var
        ActiveSession: Record "Active Session";
        CustomDimensions: Dictionary of [Text, Text];
    begin
        if not ActiveSession.Get(Database.ServiceInstanceId(), Database.SessionId()) then
            Clear(ActiveSession);

        CustomDimensions.Add('NPR_TenantId', _TenantId);
        CustomDimensions.Add('NPR_UserID', UserId());
        CustomDimensions.Add('NPR_UserSecurityId', UserSecurityId());
        CustomDimensions.Add('NPR_ClientComputerName', ActiveSession."Client Computer Name");
        CustomDimensions.Add('NPR_SessionUniqId', ActiveSession."Session Unique ID");
        CustomDimensions.Add('NPR_Error_CallStack', ErrorCallStack);

        Session.LogMessage('NPR_LicenseApiError', ErrorMsg, Verbosity::Error, DataClassification::SystemMetadata, TelemetryScope::All, CustomDimensions);
    end;

    [NonDebuggable]
    local procedure GetAuthSecret(): SecretText
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
    begin
        if _ApiSecretToken.IsEmpty() then
            _ApiSecretToken := AzureKeyVaultMgt.GetAzureKeyVaultSecret(AkvApiKeyTok);
        exit(_ApiSecretToken);
    end;

    local procedure IsDelegatedUser(UserSecID: Guid): Boolean
    var
        EntraIDUserMgt: Codeunit "Azure AD User Management";
    begin
        exit(EntraIDUserMgt.IsUserDelegated(UserSecID));
    end;

    local procedure HasExternalAccountantPlan(UserSecID: Guid): Boolean
    var
        AzureADPlan: Codeunit "Azure AD Plan";
        PlanIds: Codeunit "Plan Ids";
    begin
        exit(AzureADPlan.IsPlanAssignedToUser(PlanIds.GetExternalAccountantPlanId(), UserSecID));
    end;

    local procedure IsApplicationUser(UserSecID: Guid): Boolean
    var
        User: Record User;
    begin
        if not User.Get(UserSecID) then
            exit(false);
        exit(User."License Type" = User."License Type"::Application);
    end;
}
