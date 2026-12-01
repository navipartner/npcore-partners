codeunit 6151434 "NPR Feature Management Install"
{
    Access = Internal;
    Subtype = Install;

    trigger OnInstallAppPerCompany()
    begin
        AddFeatures();
        HandleNewFeatures();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Company-Initialize", 'OnCompanyInitialize', '', true, false)]
    local procedure HandleOnCompanyInitialize()
    var
        NewFeatureHandler: Codeunit "NPR New Feature Handler";
    begin
        InitFeatures();
        NewFeatureHandler.EnableForNewCompany();
        RefreshExperienceTierCurrentCompany();
    end;

    // NOTE: use procedure RefreshExperienceTierCurrentCompany every time new feature is added if you want to update related application area accordingly
    internal procedure AddFeatures()
    var
        LogMessageStopwatch: Codeunit "NPR LogMessage Stopwatch";
    begin
        LogMessageStopwatch.LogStart(CompanyName(), 'NPR Feature Management Install', 'AddFeatures');

        InitFeatures();
        RefreshExperienceTierCurrentCompany(); // refresh of experience tier has to be done in order to trigger OnGetEssentialExperienceAppAreas publisher

        LogMessageStopwatch.LogFinish();
    end;

    local procedure InitFeatures()
    var
        ExistingFeature: Record "NPR Feature";
        TempExistingFeature: Record "NPR Feature" temporary;
        FeatureManagement: Interface "NPR Feature Management";
        Feature: Enum "NPR Feature";
    begin
        if ExistingFeature.FindSet() then
            repeat
                TempExistingFeature := ExistingFeature;
                TempExistingFeature.Insert();
            until ExistingFeature.Next() = 0;
        ExistingFeature.DeleteAll();

        AddFeature(Feature::Retail);
        AddFeature(Feature::"Ticket Essential");
        AddFeature(Feature::"Ticket Advanced");
        AddFeature(Feature::"Ticket Wallet");
        AddFeature(Feature::"Ticket Dynamic Price");
        AddFeature(Feature::NaviConnect);
        AddFeature(Feature::"Membership Essential");
        AddFeature(Feature::"Membership Advanced");
        AddFeature(Feature::HeyLoyalty);
#if not BC17
        AddFeature(Feature::Shopify);
        AddFeature(Feature::"Shopify Description UTF8");
#endif
        AddFeature(Feature::"Shopify RowVersion Change Detection");
        AddFeature(Feature::"Shopify Task List");
        AddFeature(Feature::"POS Scenarios Obsoleted");
        AddFeature(Feature::"New POS Editor");
        AddFeature(Feature::"POS Statistics Dashboard");
#if not (BC17 or BC18 or BC19 or BC20 or BC21)
        AddFeature(Feature::"NP Email");
        AddFeature(Feature::"New Email Experience");
        AddFeature(Feature::"NP Email for Click & Collect");
#endif
        AddFeature(Feature::"POS Webservice Sessions");
        AddFeature(Feature::"New Sales Receipt Experience");
        AddFeature(Feature::"New EFT Receipt Experience");
        AddFeature(Feature::Magento);
        AddFeature(Feature::MemberMediaInCloudflare);
        AddFeature(Feature::MemberUniqueIDConcurrencyGuard);
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
        AddFeature(Feature::"POS License Billing Integration");
        AddFeature(Feature::"Shopify Ecommerce Order Experience");
        AddFeature(Feature::"NPR Module Licensing");
        AddFeature(Feature::"Async Adyen Payment Processing");
        AddFeature(Feature::"License-Based Module Access");
#endif
        AddFeature(Feature::"New Attraction Print Exerience");
        AddFeature(Feature::"New Restaurant Print Experience");
        AddFeature(Feature::"New Voucher Reservation");
        AddFeature(Feature::"New NpRv Print Experience");
        AddFeature(Feature::"Customer GDPR V2");
        AddFeature(Feature::"External JQ Refresher Only");
        AddFeature(Feature::"New Z-Report Experience");
        AddFeature(Feature::"New Sales Doc Confirmation Experience");
        AddFeature(Feature::"New Begin Workshift Experience");
        AddFeature(Feature::"New Cash Drawer Open Experience");
        AddFeature(Feature::"Shopify Order No. Without Prefix");
        AddFeature(Feature::"JQ Notifications via NP Email");
        AddFeature(Feature::"Pay by Link Notif. via NP Email");
        AddFeature(Feature::"Order Notes in Kitchen Ticket Header");

        if ExistingFeature.FindSet() then
            repeat
                TempExistingFeature.SetRange(Feature, ExistingFeature.Feature);
                if TempExistingFeature.FindFirst() and TempExistingFeature.Enabled then begin
                    FeatureManagement := ExistingFeature.Feature;
                    if not FeatureManagement.IsFeatureEnabled() then
                        FeatureManagement.SetFeatureEnabled(true);
                end;
            until ExistingFeature.Next() = 0;

    end;

    local procedure HandleNewFeatures()
    var
        NewFeatureHandler: Codeunit "NPR New Feature Handler";
    begin
        NewFeatureHandler.HandlePOSEditorFeature();
        NewFeatureHandler.HandleScenarioObsoletedFeature();
        NewFeatureHandler.HandlePOSStatisticsDashboardFeature();
        NewFeatureHandler.HandlePOSWebserviceSessionsFeature();
#if not (BC17 or BC18 or BC19 or BC20 or BC21)
        NewFeatureHandler.HandleNewEmailFeature();
#endif
        NewFeatureHandler.HandleNewSalesReceiptExperience();
        NewFeatureHandler.HandleNewEFTReceiptExperience();
        NewFeatureHandler.HandleNewMagentoFeature();
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
        NewFeatureHandler.HandleNewPOSLicenseBillingFeature();
#endif
        NewFeatureHandler.HandleNewAttractionPrintExperience();
        NewFeatureHandler.HandleNewRestaurantPrintExperience();
        NewFeatureHandler.HandleNewVoucherReservation();
        NewFeatureHandler.HandleNewNpRvPrintExperience();
        NewFeatureHandler.HandleExtJQRefresherOnly();
        NewFeatureHandler.HandleNewZReportExperience();
        NewFeatureHandler.HandleNewSalesDocConfirmationExperience();
        NewFeatureHandler.HandleNewBeginWorkshiftExperience();
        NewFeatureHandler.HandleNewCashDrawerOpenExperience();
        NewFeatureHandler.HandleShopifyOrderNoWithoutPrefix();
        NewFeatureHandler.HandleJQNotifNPEmail();
        NewFeatureHandler.HandlePayByLinkNPEmail();
        RefreshExperienceTierCurrentCompany();
    end;

    local procedure AddFeature(FeatureToAdd: Enum "NPR Feature")
    var
        FeatureManagement: Interface "NPR Feature Management";
    begin
        FeatureManagement := FeatureToAdd;
        FeatureManagement.AddFeature();
    end;

    // this procedure should be called every time new feature is added if you want to update related application area accordingly
    local procedure RefreshExperienceTierCurrentCompany()
    var
        ApplicationAreaMgmtFacade: Codeunit "Application Area Mgmt. Facade";
    begin
        ApplicationAreaMgmtFacade.RefreshExperienceTierCurrentCompany();
    end;
}
