codeunit 85662 "NPR Library - AL Runner Feat."
{
    Access = Internal;

    // Simple offline-safe initializer for PR CI suites on al-runner.
    // Populates both local tables (NPR Feature and NPR Feature Flag), removes any
    // scheduled ConfigCat sync job so no further ConfigCat reads occur, and flips
    // every row in both tables uniformly to false or true with no module exceptions.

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

    internal procedure SetFeatureFlag(FeatureFlagName: Text[50]; Enabled: Boolean)
    var
        NPRFeatureFlag: Record "NPR Feature Flag";
    begin
        if not NPRFeatureFlag.Get(FeatureFlagName) then begin
            NPRFeatureFlag.Init();
            NPRFeatureFlag.Name := FeatureFlagName;
            NPRFeatureFlag.Value := Format(Enabled);
            NPRFeatureFlag.Insert();
            exit;
        end;

        NPRFeatureFlag.Value := Format(Enabled);
        NPRFeatureFlag.Modify();
    end;

    local procedure DiscoverFeatureFlags()
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        FlagsJson: JsonObject;
        FlagName: Text;
        JsonText: Text;
    begin
        // Prefer live-discovered ConfigCat JSON placed in filesDir by bridge runners;
        // fall back to the synced discovery snapshot for standalone `al-runner test`.
        if Exists('configcat-flags.json') then begin
            JsonText := BridgeCommon.ReadUtf8File('configcat-flags.json');
            if not FlagsJson.ReadFrom(JsonText) then
                Error('Invalid ConfigCat discovery JSON in configcat-flags.json.');
            foreach FlagName in FlagsJson.Keys() do
                EnsureDiscoveredFlag(CopyStr(FlagName, 1, 50));
            exit;
        end;

        // Synced from https://npconfigcatproxy.azurewebsites.net/api/npcore_staging_npcoreconfig/eval-all
        // via `node tools/al-tests/configcat-discovery.mjs --write-snapshot`.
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
