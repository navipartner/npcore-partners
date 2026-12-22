codeunit 87010 "NPR Prop Feature Initializer"
{
    Access = Internal;

    // Offline-safe uniform feature initializer for standalone property-test runs on al-runner.
    // Keeps property-tests completely independent of backend-tests while honoring the exact same
    // NPR_FEATURE_MODE=off/on contract.

    internal procedure InitializeAllFeatures(Enabled: Boolean)
    begin
        InitializeFeatureFlags(Enabled);
        InitializeFeatureManagement(Enabled);
    end;

    internal procedure InitializeFeatureManagement(Enabled: Boolean)
    var
        NPRFeature: Record "NPR Feature";
        FeatureManagementInstall: Codeunit "NPR Feature Management Install";
        ApplicationAreaMgmtFacade: Codeunit "Application Area Mgmt. Facade";
    begin
        FeatureManagementInstall.AddFeatures();

        NPRFeature.Reset();
        if not NPRFeature.IsEmpty() then
            NPRFeature.ModifyAll(Enabled, Enabled);

        ApplicationAreaMgmtFacade.RefreshExperienceTierCurrentCompany();
    end;

    internal procedure InitializeFeatureFlags(Enabled: Boolean)
    var
        FeatureFlagSetup: Record "NPR Feature Flags Setup";
        NPRFeatureFlag: Record "NPR Feature Flag";
        JobQueueEntry: Record "Job Queue Entry";
    begin
        if FeatureFlagSetup.IsEmpty() then begin
            FeatureFlagSetup.Init();
            FeatureFlagSetup.Identifier := CreateGuid();
            FeatureFlagSetup.Insert();
        end;

        // Remove any scheduled ConfigCat sync job so no further ConfigCat reads overwrite local values.
        JobQueueEntry.Reset();
        JobQueueEntry.SetRange("Object Type to Run", JobQueueEntry."Object Type to Run"::Codeunit);
        JobQueueEntry.SetRange("Object ID to Run", Codeunit::"NPR Get Feature Flags JQ");
        if not JobQueueEntry.IsEmpty() then
            JobQueueEntry.DeleteAll();

        DiscoverFeatureFlags();

        NPRFeatureFlag.Reset();
        if not NPRFeatureFlag.IsEmpty() then
            NPRFeatureFlag.ModifyAll(Value, Format(Enabled));
    end;

    local procedure DiscoverFeatureFlags()
    begin
        // Synced from https://npconfigcatproxy.azurewebsites.net/api/npcore_staging_npcoreconfig/eval-all
        // via `npm run flags:sync`.
        // BEGIN DISCOVERED CONFIGCAT FLAGS
        EnsureDiscoveredFlag('adyenBackgroundTaskOptimization');
        EnsureDiscoveredFlag('adyencloudwithoutdotnet');
        EnsureDiscoveredFlag('adyencloudwithoutdotnet_v2');
        EnsureDiscoveredFlag('allowTopupFromMaster');
        EnsureDiscoveredFlag('alterationPriceCalcInterface');
        EnsureDiscoveredFlag('backendGeneratedBinReferences');
        EnsureDiscoveredFlag('basicUsernameAsText');
        EnsureDiscoveredFlag('bcRestApiProxyRawJsonStringTransfer');
        EnsureDiscoveredFlag('bestPriceCalculationAdjustments');
        EnsureDiscoveredFlag('binTransferDragonglassDialog');
        EnsureDiscoveredFlag('binTransferDragonglassDialog_v2');
        EnsureDiscoveredFlag('blockNonpartialVouchersAsEcommercePayment');
        EnsureDiscoveredFlag('blocksalespersononposviabutton');
        EnsureDiscoveredFlag('calculaterefundpaymentsamount');
        EnsureDiscoveredFlag('checkCollectDocumentDeliveryStatus');
        EnsureDiscoveredFlag('cleanMgtPaymentLine');
        EnsureDiscoveredFlag('CopyPOSInfoOnReverseSale');
        EnsureDiscoveredFlag('couponItemListApplicationReordering');
        EnsureDiscoveredFlag('couponListItemFacadeEvents');
        EnsureDiscoveredFlag('couponsVatAmountCalculationFix');
        EnsureDiscoveredFlag('couponsVatAmountCalculationFix_v2');
        EnsureDiscoveredFlag('couponTypeFacadeEvents');
        EnsureDiscoveredFlag('decodeReplicaitonEnumUnicodeEscapes');
        EnsureDiscoveredFlag('disableApiEcomDocumentPreprocessing');
        EnsureDiscoveredFlag('disallowCommitsDuringPosItemTransactionsPosting');
        EnsureDiscoveredFlag('discountModuleRefreshRec');
        EnsureDiscoveredFlag('docLxCityCardDirectCall');
        EnsureDiscoveredFlag('doubleRoundingLineFix');
        EnsureDiscoveredFlag('dragonglassHttpNewSaleKey');
        EnsureDiscoveredFlag('emptyZReportOwnBalancingEntry');
        EnsureDiscoveredFlag('enableTriStateLockingFeaturesInTicketModule');
        EnsureDiscoveredFlag('endSalePerformanceImprovements');
        EnsureDiscoveredFlag('enforceTicketPrePaymentReservationCheck');
        EnsureDiscoveredFlag('findVoucherTypeByExactReferenceMatch');
        EnsureDiscoveredFlag('forcePosSalelineDimensions');
        EnsureDiscoveredFlag('fullyDiscountedPOSLineNetsToZero');
        EnsureDiscoveredFlag('increasedAdyenCloudAbortTimeout');
        EnsureDiscoveredFlag('itemWkshtExcelImportValidateItemCategoryCode');
        EnsureDiscoveredFlag('itemWkshtExcelImportValidateItemCategoryCode_v2');
        EnsureDiscoveredFlag('loyalty_AsYouGo_InclReservInAvailPoints');
        EnsureDiscoveredFlag('m2pospricewebserviceassignposunitno');
        EnsureDiscoveredFlag('memberCardFieldNonEditable');
        EnsureDiscoveredFlag('modernRestaurantLayout');
        EnsureDiscoveredFlag('netscloudnewurl');
        EnsureDiscoveredFlag('newMixDiscountCalculation');
        EnsureDiscoveredFlag('newMixDiscountCalculation_v2');
        EnsureDiscoveredFlag('newPriceListCurrency');
        EnsureDiscoveredFlag('newRetailJournalDiscountCalculation');
        EnsureDiscoveredFlag('newsurchargeandtipaccountsetup');
        EnsureDiscoveredFlag('newvouchercalculationonsalesorderreleasedoc');
        EnsureDiscoveredFlag('newVoucherCustomReferenceNoExperienceEnabled');
        EnsureDiscoveredFlag('newVoucherFilterInitialEntryExist');
        EnsureDiscoveredFlag('newVoucherReservation');
        EnsureDiscoveredFlag('noSeriesMgtWarningFix');
        EnsureDiscoveredFlag('oauthControladdinHandler');
        EnsureDiscoveredFlag('pepperblock');
        EnsureDiscoveredFlag('pepperwarning');
        EnsureDiscoveredFlag('perioddiscountvatcheckpospostingsetup');
        EnsureDiscoveredFlag('posActionQuantityRestrictLines');
        EnsureDiscoveredFlag('posLayoutOAuthAccessToken');
        EnsureDiscoveredFlag('posLayoutOAuthAccessToken_v2');
        EnsureDiscoveredFlag('posLifeCycleEventsWorkflowsEnabled');
        EnsureDiscoveredFlag('posLifeCycleEventsWorkflowsEnabled_v2');
        EnsureDiscoveredFlag('POSoptimisticLineOperation');
        EnsureDiscoveredFlag('posPaymentMethodsItemsBalanceCalculationFix');
        EnsureDiscoveredFlag('pospostingbuffertypefix');
        EnsureDiscoveredFlag('posStoreLocalTimezoneStamping');
        EnsureDiscoveredFlag('quickpaySynchronizedCapture');
        EnsureDiscoveredFlag('refreshcacheadyenaborttrx');
        EnsureDiscoveredFlag('regexStartingIndexChange');
        EnsureDiscoveredFlag('removeCouponDiscountAfterChangeQuantity');
        EnsureDiscoveredFlag('removeEcomTicketHolderNameAndLanguage');
        EnsureDiscoveredFlag('removeviewswitchscenarios');
        EnsureDiscoveredFlag('retryAdyenEftTransactionRequestGet');
        EnsureDiscoveredFlag('reuseShopifyVoucherStoreCurrencyAmount');
        EnsureDiscoveredFlag('shopifyEncodingUpdate');
        EnsureDiscoveredFlag('skipDoubleLookUpOnItemInsert');
        EnsureDiscoveredFlag('softpayblock');
        EnsureDiscoveredFlag('softpaywarning');
        EnsureDiscoveredFlag('subscriptionRefundToPaymentMerchant');
        EnsureDiscoveredFlag('textEnterFastItem');
        EnsureDiscoveredFlag('uiBalancingWindowClose');
        EnsureDiscoveredFlag('uniqueDocumentNoCheck');
        EnsureDiscoveredFlag('useExternalNoInEcommerceFlow');
        EnsureDiscoveredFlag('useFlexFiscalGateways');
        EnsureDiscoveredFlag('useLanguageAgnosticDataKeys');
        EnsureDiscoveredFlag('usePOSDataRowIds');
        EnsureDiscoveredFlag('useTaxCalculationTypeValueNamesForPosVatAssignment');
        EnsureDiscoveredFlag('webOrdersCorrectPostingDate');
        // END DISCOVERED CONFIGCAT FLAGS
    end;

    local procedure EnsureDiscoveredFlag(FlagName: Text[50])
    var
        NPRFeatureFlag: Record "NPR Feature Flag";
    begin
        if NPRFeatureFlag.Get(FlagName) then
            exit;
        NPRFeatureFlag.Init();
        NPRFeatureFlag.Name := FlagName;
        NPRFeatureFlag.Value := Format(false);
        NPRFeatureFlag.Insert();
    end;
}
