#if not BC17
page 6184704 "NPR Spfy Store Card"
{
    Extensible = true;
    Caption = 'Shopify Store';
    PageType = Card;
    SourceTable = "NPR Spfy Store";
    UsageCategory = None;

    layout
    {
        area(content)
        {
            group(General)
            {
                Caption = 'General';
                field("Code"; Rec."Code")
                {
                    ToolTip = 'Specifies a unique ID that will be used by Business Central to refer to this store.';
                    ApplicationArea = NPRShopify;
                    ShowMandatory = true;
                }
                field(Description; Rec.Description)
                {
                    ToolTip = 'Specifies the description of the Shopify store.';
                    ApplicationArea = NPRShopify;
                    Importance = Promoted;
                }
                field(Enabled; Rec.Enabled)
                {
                    ToolTip = 'Specifies whether the integration with this Shopify store is enabled.';
                    ApplicationArea = NPRShopify;
                    Importance = Promoted;
                }
                field("Language Code"; Rec."Language Code")
                {
                    ToolTip = 'Specifies the language code of the Shopify store. The system will use this to select appropriate master data translations, if available.';
                    ApplicationArea = NPRShopify;
                }
                field("Currency Code"; Rec."Currency Code")
                {
                    ToolTip = 'Specifies the currency code of the Shopify Store.';
                    ApplicationArea = NPRShopify;
                    Style = Unfavorable;
                    StyleExpr = _InvalidCurrencyCode;
                }
                field("Check Webhook Signatures"; Rec."Check Webhook Signatures")
                {
                    ToolTip = 'Specifies whether the NaviPartner Shopify webhook handler checks that every notification for this store really comes from Shopify, before it passes the notification on to Business Central. Shopify signs each notification with the client secret of the Shopify app that the store is connected with, and a notification without the right signature is refused. The setting can only be turned on when the webhook handler holds the client secret of that app. Once every webhook subscription of the store has its address with the check, Business Central also refuses every notification for the store that the webhook handler did not verify: see the field Webhook Signatures Enforced From.';
                    ApplicationArea = NPRShopify;
                    Importance = Additional;
                    Visible = _SignatureCheckOffered;

                    trigger OnValidate()
                    begin
                        CurrPage.Update(false);
                    end;
                }
                field("Signatures Enforced From"; Rec."Signatures Enforced From")
                {
                    ToolTip = 'Specifies from when Business Central refuses every notification for this store whose signature the NaviPartner Shopify webhook handler did not verify. The time is set a day after every webhook subscription of the store got its address with the signature check, so that notifications which Shopify still sends to the earlier address are not lost. It is empty while the check is off, and while a subscription still waits for its new address.';
                    ApplicationArea = NPRShopify;
                    Importance = Additional;
                    Visible = _SignatureCheckOffered;
                }
            }
            group(ItemListIntegrationArea)
            {
                Caption = 'Item List Integration';
                AboutTitle = 'Set up your item flow';
                AboutText = 'Control how items/products are synched between Shopify and Business Central.';

                field("Item List Integration"; Rec."Item List Integration")
                {
                    Caption = 'Enabled';
                    ToolTip = 'Specifies whether item list integration is enabled. This allows item information to be sent to Shopify.';
                    ApplicationArea = NPRShopify;

                    trigger OnValidate()
                    begin
                        UpdateControlVisibility();
                    end;
                }
                field("New Product Status"; Rec."New Product Status")
                {
                    ToolTip = 'Specifies the status that will be assigned by default to new products created in Shopify from Business Central.';
                    ApplicationArea = NPRShopify;
                    Enabled = _ItemListIntegrationIsEnabled;
                }
                field("Default Weight Unit"; Rec."Default Weight Unit")
                {
                    ToolTip = 'Specifies the default weight unit to use when sending product weights to Shopify. This also serves as a general switch for enabling or disabling the sending of weights to Shopify: select the empty value to disable this. Please note that even if you disable the sending of weights from BC to Shopify, the weight in the "Shopify integration" section of item variants will still be updated from Shopify.';
                    ApplicationArea = NPRShopify;
                    Enabled = _ItemListIntegrationIsEnabled;
                }
                field("Set Shopify Name/Descr. in BC"; Rec."Set Shopify Name/Descr. in BC")
                {
                    ToolTip = 'Specifies whether you want to be able to update Shopify item names and descriptions from within Business Central.';
                    ApplicationArea = NPRShopify;
                    Enabled = _ItemListIntegrationIsEnabled;
                }
                field("Item Category as Metafield"; Rec."Item Category as Metafield")
                {
                    ToolTip = 'Specifies whether the item category should be sent to Shopify as a product metafield. If enabled, the system will create a metaobject definition in Shopify to store the BC item category metafield entries. Please note that enabling this option will deactivate sending the item categories as Shopify product tags.';
                    ApplicationArea = NPRShopify;
                    Enabled = _ItemListIntegrationIsEnabled;

                    trigger OnValidate()
                    var
                        ConfirmManagement: Codeunit "Confirm Management";
                        ConfirmMetafieldCreationQst: Label 'This option requires a Shopify product metafield linked to a metaobject. Would you like the system to create the new entities now? If a metafield and metaobject definitions of the same type already exist, the system will use those instead.';
                    begin
                        if Rec."Item Category as Metafield" then
                            if ConfirmManagement.GetResponseOrDefault(ConfirmMetafieldCreationQst, true) then begin
                                Rec.SetItemCategoryMetafieldID(_ItemCategoryMetafieldID);
                                CurrPage.Update(true);
                            end;
                    end;
                }
                group(ItemCategoryMetafield)
                {
                    ShowCaption = false;
                    Visible = Rec."Item Category as Metafield";
                    field("Item Category Metafield ID"; _ItemCategoryMetafieldID)
                    {
                        Caption = 'Item Category Metafield ID';
                        ToolTip = 'Specifies the ID of the metafield that will be used to store the BC item category in Shopify.';
                        ApplicationArea = NPRShopify;
                        Editable = false;
                        Enabled = _ItemListIntegrationIsEnabled;

                        trigger OnAssistEdit()
                        var
                            SpfyMetafieldMgt: Codeunit "NPR Spfy Metafield Mgt.";
                        begin
                            Rec.TestField("Code");
                            if SpfyMetafieldMgt.SelectShopifyMetafield(Rec."Code", Enum::"NPR Spfy Metafield Owner Type"::PRODUCT, SpfyMetafieldMgt.MetaobjectReferenceShopifyMetafieldType(), _ItemCategoryMetafieldID) then begin
                                CurrPage.SaveRecord();
                                Rec.SaveItemCategoryMetafieldID(_ItemCategoryMetafieldID);
                                CurrPage.Update(false);
                            end;
                        end;
                    }
                }
                group(SalesPrices)
                {
                    Caption = 'Sales Prices';
                    field("Do Not Sync. Sales Prices"; Rec."Do Not Sync. Sales Prices")
                    {
                        ToolTip = 'Specifies whether you want to disable sending the item sales prices to Shopify.';
                        ApplicationArea = NPRShopify;
                        Enabled = _ItemListIntegrationIsEnabled;
                    }
                    field("Customer No. (Price)"; Rec."Customer No. (Price)")
                    {
                        ToolTip = 'Specifies the customer that will be used to calculate the prices of Shopify synchronisable items.';
                        ApplicationArea = NPRShopify;
                        Enabled = _ItemListIntegrationIsEnabled;
                    }
                    field("No. of Prices per Request"; Rec."No. of Prices per Request")
                    {
                        Caption = 'Batch Size';
                        ToolTip = 'Specifies the number of item prices that can be sent to Shopify in a single batch price update request. The default value is 100.';
                        ApplicationArea = NPRShopify;
                        Enabled = _ItemListIntegrationIsEnabled;
                    }
                }
                group(ItemWebhooks)
                {
                    Caption = 'Item Webhooks';
                    Visible = _WebhooksSupported;

                    field(AutoSyncItemChanges; _AutoSyncItemChanges)
                    {
                        Caption = 'Auto Sync Item Changes from Shopify';
                        ToolTip = 'Specifies whether product changes made directly in Shopify should be automatically synced to Business Central.';
                        ApplicationArea = NPRShopify;
                        Enabled = (_AutoSetAsShopifyItem = _AutoUpdateItemInfo);

                        trigger OnValidate()
                        begin
                            _AutoSetAsShopifyItem := _AutoSyncItemChanges;
                            _AutoUpdateItemInfo := _AutoSyncItemChanges;
                            UpdateItemWebhookRegistration(true, true);
                        end;
                    }
                    field(AutoSetAsShopifyItem; _AutoSetAsShopifyItem)
                    {
                        Caption = 'Auto Enable Item Integration';
                        ToolTip = 'Specifies whether the system should automatically mark/unmark items as Shopify items in Business Central when related products are created/deleted in Shopify.';
                        ApplicationArea = NPRShopify;
                        Importance = Additional;
                        Visible = false;

                        trigger OnValidate()
                        begin
                            UpdateItemWebhookRegistration(true, false);
                        end;
                    }
                    field(AutoUpdateItems; _AutoUpdateItemInfo)
                    {
                        Caption = 'Auto Sync Item Info';
                        ToolTip = 'Specifies whether to automatically update item information in Business Central when related product information is changed in Shopify.';
                        ApplicationArea = NPRShopify;
                        Importance = Additional;
                        Visible = false;

                        trigger OnValidate()
                        begin
                            UpdateItemWebhookRegistration(false, true);
                        end;
                    }
                }
            }
            group(InventoryIntegrationArea)
            {
                Caption = 'Inventory Integration';

                field("Send Inventory Updates"; Rec."Send Inventory Updates")
                {
                    ToolTip = 'Specifies whether to send available-to-sell inventory (stock balances) to Shopify.';
                    ApplicationArea = NPRShopify;

                    trigger OnValidate()
                    begin
                        UpdateControlVisibility();
                    end;
                }
                field("Invent.Level Update Batch Size"; Rec."Invent.Level Update Batch Size")
                {
                    Caption = 'Batch Size';
                    ToolTip = 'Specifies the number of entries that can be sent to Shopify in a single batch inventory level update request. The default value is 100.';
                    ApplicationArea = NPRShopify;
                    Enabled = _InventoryIntegrationIsEnabled;
                }
                field("Include Transfer Orders"; Rec."Include Transfer Orders")
                {
                    ToolTip = 'Specifies whether outstanding transfer order lines should be taken into account when calculating available-to-sell inventory.';
                    ApplicationArea = NPRShopify;
                    Enabled = _InventoryIntegrationIsEnabled;
                }
                field("Send Negative Inventory"; Rec."Send Negative Inventory")
                {
                    ToolTip = 'Specifies whether negative inventory should be sent to Shopify. If disabled, zero will be sent instead.';
                    ApplicationArea = NPRShopify;
                    Enabled = _InventoryIntegrationIsEnabled;
                }
            }
            group(RetailVoucherIntegrationArea)
            {
                Caption = 'Retail Voucher Integration';

                field("Retail Voucher Integration"; Rec."Retail Voucher Integration")
                {
                    Caption = 'Enabled';
                    ToolTip = 'Specifies whether retail voucher integration is enabled. Retail vouchers are created as Shopify gift cards.';
                    ApplicationArea = NPRShopify;
                }
                field("Voucher Type (Sold at Shopify)"; Rec."Voucher Type (Sold at Shopify)")
                {
                    ToolTip = 'Specifies the voucher type to create retail vouchers in Business Central for gift cards sold directly on Shopify.';
                    ApplicationArea = NPRShopify;

                    trigger OnLookup(var Text: Text): Boolean
                    begin
                        exit(Rec.LookupVoucherType(Text));
                    end;
                }
            }
            group(SalesOrderIntegrationArea)
            {
                Caption = 'Sales Order Integration';

                field("Sales Order Integration"; Rec."Sales Order Integration")
                {
                    Caption = 'Enabled';
                    ToolTip = 'Specifies whether sales order integration is enabled. If enabled, the system will set up and use a job queue to download new and updated orders from Shopify.';
                    ApplicationArea = NPRShopify;

                    trigger OnValidate()
                    begin
                        UpdateControlVisibility();
                    end;
                }
                field("Currency Blank for LCY"; Rec."Currency Blank for LCY")
                {
                    ToolTip = 'Specifies whether the currency code should be left blank on sales orders created from Shopify orders when the order transaction currency is the same as the local currency of the Business Central environment.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                }
                field("Default Ec Store Code"; Rec."Default Ec Store Code")
                {
                    ToolTip = 'Specifies the default e-commerce store code that will be used when creating sales orders from Shopify orders. This is used when the Shopify order does not specify a source name, or when the specified source name is not linked to an e-commerce store in Business Central.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                }
                field("Set Location from Fulfillment"; Rec."Set Location from Fulfillment")
                {
                    ToolTip = 'Specifies whether the location code on sales order lines created from Shopify orders is taken from the Shopify location that the order line has been assigned to for fulfillment. Only orders imported through the ecommerce order flow use this setting. The Shopify locations must be linked to Business Central locations with the Linked Locations action, and those locations must allow posting shipments without warehouse documents. If Shopify has assigned the quantity of one order line to more than one location, the order line is split into one sales order line per location. When the order is closed in Shopify, each stock line is moved or split to the location Shopify shipped it from, and any reservation on the line is cancelled first. Lines that are linked to a purchase order or have item tracking keep their location and quantity. Lines that are assembled to order keep their location, but their quantity follows the Shopify order. Lines that are not for inventory items get a blank location. When this option is disabled, new sales order lines get the location code of the sales order header. Lines of orders that were imported while the option was enabled keep their locations.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                }
                field("Sales Price on Order Lines"; Rec."Sales Price on Order Lines")
                {
                    ToolTip = 'Specifies whether the system should use the actual sales price or the "compare at price" when creating sales order lines from incoming Shopify orders. If the latter option is selected, the difference between the "compare at price" and the actual sales price will be recorded as a discount amount on the sales order line.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                }
                field("Allowed Payment Statuses"; _SpfyIntegrationMgt.GetAllowedFinancialStatusesAsCommaString(Rec.Code))
                {
                    Caption = 'Allowed Financial Statuses';
                    ToolTip = 'Specifies allowed Shopify order financial (payment) statuses. New orders will only be imported from Shopify if the order has an allowed financial status.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                    Importance = Additional;
                    Editable = false;
                    AssistEdit = true;

                    trigger OnAssistEdit()
                    begin
                        CurrPage.SaveRecord();
                        _SpfyIntegrationMgt.SelectAllowedFinancialStatuses(Rec.Code);
                        CurrPage.Update(false);
                    end;
                }
                field("Get Payment Lines from Shopify"; Rec."Get Payment Lines from Shopify")
                {
                    ToolTip = 'Specifies when the system should retrieve order payment information from Shopify and create sales order payment lines in Business Central. This can be when the order is first imported or just before the payment capture requests are sent to Shopify.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                    Editable = Rec."Send Payment Capture Requests";
                    Importance = Additional;
                }
                field("Post on Completion"; Rec."Post on Completion")
                {
                    ToolTip = 'Specifies whether the system should automatically post the sales order in Business Central when the associated Shopify order is marked as closed in Shopify. If this is off while sales returns are imported, a line Shopify refunds before it ships stays on the sales order, and refunds of that order wait until someone reduces or deletes that line.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                    Importance = Additional;
                }
                field("Delete After Final Post"; Rec."Delete After Final Post")
                {
                    ToolTip = 'Specifies whether the system should automatically delete the unposted part of the sales order in Business Central once the final posting process has been completed. This option is only available when the sales order is posted automatically based on information from Shopify indicating that the order has been closed. Therefore, the "Post on Completion" setup option must also be enabled.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled and Rec."Post on Completion";
                    Importance = Additional;
                }
                field("Delete on Cancellation"; Rec."Delete on Cancellation")
                {
                    ToolTip = 'Specifies whether the system should automatically delete the sales order in Business Central when the associated Shopify order is cancelled in Shopify.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                    Importance = Additional;
                }
                field("Send Order Fulfillments"; Rec."Send Order Fulfillments")
                {
                    ToolTip = 'Specifies whether to send order fulfillment requests from Business Central to Shopify. Order fulfillment requests are sent for sales orders that have been posted as shipped.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                }
                field("Send Payment Capture Requests"; Rec."Send Payment Capture Requests")
                {
                    ToolTip = 'Specifies whether to send payment capture requests from Business Central to Shopify. Payment capture requests are sent for sales orders that have been posted as invoiced.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                }
                field("Send Close Order Requets"; Rec."Send Close Order Requets")
                {
                    ToolTip = 'Specifies whether close order requests are sent to Shopify when Shopify sales orders are manually deleted in Business Central.';
                    ApplicationArea = NPRShopify;
                    Enabled = _SalesOrderIntegrationIsEnabled;
                    Importance = Additional;
                }
                field("Get Orders Starting From"; Rec."Get Orders Starting From")
                {
                    ToolTip = 'Specifies the date and time from which sales orders should be downloaded from the Shopify store on the first run. Thereafter, the system will only download new or updated orders since the last time the process was run.';
                    ApplicationArea = NPRShopify;
                    Importance = Additional;
                }
                field("Last Orders Imported At"; _LastOrdersImportedAt)
                {
                    Caption = 'Last Orders Imported At';
                    ToolTip = 'Specifies the date and time sales orders were last imported from the Shopify store. The next time, the system will only import orders created or updated after this time. Setting it to an earlier time makes the import job re-read that period, and the stored Shopify order data of the store''s failed log entries is discarded so that they download the order again.';
                    ApplicationArea = NPRShopify;
                    Importance = Additional;

                    trigger OnValidate()
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
                    var
                        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
                        DiscardedCount: Integer;
                        EntriesGivenAFreshStartMsg: Label '%1 failed log entries of this store were given a fresh start: their downloaded Shopify order data was discarded and they will be retried.', Comment = '%1 = number of log entries';
#endif
                    begin
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
                        DiscardedCount := SpfyEventLogMgt.RewindImportMarker(Rec.Code, "NPR SpfyEventLogDocType"::Order, _LastOrdersImportedAt);
                        Rec.SetLastOrdersImportedAt(_LastOrdersImportedAt);
                        if GuiAllowed() and (DiscardedCount > 0) then
                            Message(EntriesGivenAFreshStartMsg, DiscardedCount);
#else
                        Rec.SetLastOrdersImportedAt(_LastOrdersImportedAt);
#endif
                    end;
                }
                field("Spfy C&C Order Workflow Code"; Rec."Spfy C&C Order Workflow Code")
                {
                    ApplicationArea = NPRShopify;
                    ToolTip = 'Specifies the workflow code to be used for Click&Collect orders from this store.';
                }

                field("Send C&C Order Ready for Pickup"; Rec."Send Order Ready for Pickup")
                {
                    ApplicationArea = NPRShopify;
                    ToolTip = 'Specifies whether confirming a Click&Collect order updates its status in Shopify to Ready for Pickup.';
                }
                group(CustomerIntegration)
                {
                    Caption = 'Customer Integration';
                    field("Auto Sync New Customers"; Rec."Auto Sync New Customers")
                    {
                        ToolTip = 'Specifies whether new customers created in Business Central should be automatically created as customers in Shopify.';
                        ApplicationArea = NPRShopify;
                        Enabled = _SalesOrderIntegrationIsEnabled;
                    }
                    field("Update Cust. Phone No. from BC"; Rec."Update Cust. Phone No. from BC")
                    {
                        ToolTip = 'Specifies whether customer phone numbers in Shopify should be updated when the corresponding customer phone number is changed in Business Central.';
                        ApplicationArea = NPRShopify;
                        Enabled = _SalesOrderIntegrationIsEnabled;
                        trigger OnValidate()
                        var
                            EnsurePhoneNumbersAreInCorrectFormatMsg: Label 'Please ensure that the customer phone numbers in Business Central are in the correct format before enabling this option.\Shopify requirements for customer phone numbers:\  - Must start with a plus sign and a country code.\  - E.164 Format.\  - Uniqueness: phone numbers must be unique across customers in Shopify.\ - Separators (spaces, dashes, or parentheses) may be accepted, but aren’t strictly required.';
                        begin
                            if Rec."Update Cust. Phone No. from BC" then
                                Message(EnsurePhoneNumbersAreInCorrectFormatMsg);
                        end;
                    }
                    group(CustomerWebhooks)
                    {
                        Caption = 'Customer Webhooks';
                        ShowCaption = false;
                        Visible = _WebhooksSupported;
                        field("Auto Update Cust. from Shopify"; Rec."Auto Update Cust. from Shopify")
                        {
                            ToolTip = 'Specifies whether to automatically update customer information in Business Central when related customer information is changed in Shopify.';
                            ApplicationArea = NPRShopify;
                            Importance = Additional;
                            Enabled = _SalesOrderIntegrationIsEnabled;

                            trigger OnValidate()
                            begin
                                CurrPage.Update(false);
                            end;
                        }
                    }
                    field("Loyalty Points as Metafield"; Rec."Loyalty Points as Metafield")
                    {
                        ToolTip = 'Specifies whether the membership loyalty points should be sent to Shopify as a customer metafield.';
                        ApplicationArea = NPRShopify;
                        Enabled = _SalesOrderIntegrationIsEnabled;
                    }
                    group(MMPointsMetafield)
                    {
                        ShowCaption = false;
                        Visible = Rec."Loyalty Points as Metafield";
                        field("Loyalty Points Metafield ID"; _LoyaltyPointsMetafieldID)
                        {
                            Caption = 'Loyalty Points Metafield ID';
                            ToolTip = 'Specifies the ID of the metafield that will be used to store the BC membership loyalty points in Shopify.';
                            ApplicationArea = NPRShopify;
                            Editable = false;
                            Enabled = _SalesOrderIntegrationIsEnabled;

                            trigger OnAssistEdit()
                            var
                                SpfyMetafieldMgt: Codeunit "NPR Spfy Metafield Mgt.";
                            begin
                                Rec.TestField("Code");
                                if SpfyMetafieldMgt.SelectShopifyMetafield(Rec."Code", Enum::"NPR Spfy Metafield Owner Type"::CUSTOMER, _LoyaltyPointsMetafieldID) then begin
                                    CurrPage.SaveRecord();
                                    Rec.SaveLoyaltyPointsMetafieldID(_LoyaltyPointsMetafieldID);
                                    CurrPage.Update(false);
                                end;
                            end;
                        }
                    }
                }
#if not (BC18 or BC19 or BC20)
                group(BCCustomerTransSync)
                {
                    Caption = 'POS Customer Transactions';
                    field("BC Customer Transactions"; Rec."BC Customer Transactions")
                    {
                        ToolTip = 'Specifies whether POS customer purchases should be sent to Shopify for customers who are synchronized between BC and Shopify. Returns of sales sent to Shopify are sent as refunds.';
                        ApplicationArea = NPRShopify;
                        Enabled = _SalesOrderIntegrationIsEnabled;

                        trigger OnValidate()
                        begin
                            CurrPage.Update(false);  //the record is saved by the fields OnValidate triggers in the table
                        end;
                    }
                    field("Auto-Send Historical BC Orders"; Rec."Auto-Send Historical BC Orders")
                    {
                        ToolTip = 'When enabled, the system automatically schedules POS historical transaction synchronization for a customer as soon as it becomes known for the system that the customer account has been created on Shopify. If disabled, the procedure for sending POS historical transactions must be triggered manually. This setting only applies to POS transactions on or after the Histor. POS Trans. Cut-Off Date.';
                        ApplicationArea = NPRShopify;
                        Enabled = _SalesOrderIntegrationIsEnabled and _BCCustomerTransactionsEnabled;
                    }
                    field("Historical Data Cut-Off Date"; Rec."Historical Data Cut-Off Date")
                    {
                        ToolTip = 'Specifies the earliest date from which customer POS transactions will be synchronized with Shopify. POS transactions created before this date will be permanently excluded from synchronization. This helps to control the volume of data and ensures that only relevant historical transactions are sent.';
                        ApplicationArea = NPRShopify;
                        Enabled = _SalesOrderIntegrationIsEnabled and _BCCustomerTransactionsEnabled;
                    }
                    field("Last POS Entry Row Version"; _LastPOSEntryRowVersion)
                    {
                        Caption = 'Last POS Entry Row Version';
                        ToolTip = 'Specifies the SystemRowVersion up to which the data export background job has evaluated customer POS transactions for this store. The next run only evaluates POS transactions with a higher row version number.';
                        ApplicationArea = NPRShopify;
                        Enabled = _SalesOrderIntegrationIsEnabled and _BCCustomerTransactionsEnabled;
                        Importance = Additional;

                        trigger OnValidate()
                        begin
                            Rec.SetLastPOSRowVersion(_LastPOSEntryRowVersion);
                        end;
                    }
                }
#endif
            }
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
            group(SalesReturnIntegrationArea)
            {
                Caption = 'Sales Return Order Integration';
                field("Sales Return Order Integration"; Rec."Sales Return Order Integration")
                {
                    Caption = 'Enabled';
                    ToolTip = 'Specifies whether the system imports completed (closed) sales returns from the Shopify store as sales return orders.';
                    ApplicationArea = NPRShopify;
                }
                field("Get Returns Starting From"; Rec."Get Returns Starting From")
                {
                    ToolTip = 'Specifies from when completed returns are imported. Returns closed before then are skipped and left to manual handling. With the Shopify Ecommerce Order Experience on, orders updated since then are scanned for returns and refunds.';
                    ApplicationArea = NPRShopify;
                    ShowMandatory = true;
                }
                field("Last Returns Imported At"; _LastReturnsImportedAt)
                {
                    Caption = 'Last Returns Imported At';
                    Visible = _EcomFeatureEnabled;
                    ToolTip = 'Specifies the date and time returns were last imported from the Shopify store. On the next run, the system scans Shopify orders updated after this point and imports their closed returns and the refunds made without a return. Setting it to an earlier time makes the import job re-scan that period, and the stored Shopify order data of the store''s failed return and refund log entries is discarded so that they download the return or refund again.';
                    ApplicationArea = NPRShopify;
                    Importance = Additional;

                    trigger OnValidate()
                    var
                        SpfyEventLogMgt: Codeunit "NPR Spfy Event Log Mgt.";
                        DiscardedCount: Integer;
                        EntriesGivenAFreshStartMsg: Label '%1 failed log entries of this store were given a fresh start: their downloaded Shopify order data was discarded and they will be retried.', Comment = '%1 = number of log entries';
                    begin
                        DiscardedCount := SpfyEventLogMgt.RewindImportMarker(Rec.Code, "NPR SpfyEventLogDocType"::"Return Order", _LastReturnsImportedAt);
                        Rec.SetLastReturnsImportedAt(_LastReturnsImportedAt);
                        if GuiAllowed() and (DiscardedCount > 0) then
                            Message(EntriesGivenAFreshStartMsg, DiscardedCount);
                    end;
                }
                group(LegacyReturnImport)
                {
                    Caption = 'Return and Refund Accounting';

                    field("Post Returns Automatically"; Rec."Post Returns Automatically") { ToolTip = 'Specifies whether imported returns are posted at once. Switch it off to review the Sales Return Orders before posting.'; ApplicationArea = NPRShopify; }
                    field("Return Poll Lookback (Days)"; Rec."Return Poll Lookback (Days)") { Visible = not _EcomFeatureEnabled; ToolTip = 'Specifies how many days back the return poll searches for orders whose returns closed. 0 means 30.'; ApplicationArea = NPRShopify; }
                    field("Return Refund G/L Account No."; Rec."Return Refund G/L Account No.") { ToolTip = 'Specifies the clearing account that settles the card part of a Shopify refund against the credit memo.'; ApplicationArea = NPRShopify; }
                    field("Ret. Gift Card Refund G/L Acc."; Rec."Ret. Gift Card Refund G/L Acc.") { ToolTip = 'Specifies the liability account that settles the part of a refund that went back to a gift card or to Shopify store credit. Blank uses the refund account.'; ApplicationArea = NPRShopify; }
                    field("Ret. Shipping Refund G/L Acc."; Rec."Ret. Shipping Refund G/L Acc.") { ToolTip = 'Specifies the account for a refunded shipping cost. A return or refund that refunds shipping is refused while it is blank.'; ApplicationArea = NPRShopify; }
                    field("Return Fee G/L Account No."; Rec."Return Fee G/L Account No.") { ToolTip = 'Specifies the account for fees Shopify withheld from the refund. Its VAT posting setup decides whether the fee carries VAT.'; ApplicationArea = NPRShopify; }
                    field("Refund Discrepancy G/L Acc."; Rec."Refund Discrepancy G/L Acc.") { ToolTip = 'Specifies the account for money refunded beyond the lines, such as a goodwill amount or a discount given after the sale. Goodwill takes this account''s VAT; a discount takes the VAT of its line.'; ApplicationArea = NPRShopify; }
                    field("Get Refunds Starting From"; Rec."Get Refunds Starting From") { ToolTip = 'Specifies from when refunds made without a return are imported, on the legacy and on the Ecommerce import. Older refunds, and refunds before Get Returns Starting From, are skipped as credited by hand. Blank uses Get Returns Starting From.'; ApplicationArea = NPRShopify; }
                    field("Refund Item Charge No."; Rec."Refund Item Charge No.") { ToolTip = 'Specifies the item charge that credits a line Shopify refunded without the goods coming back. The charge is assigned to the original shipment, so the sale is reduced and no stock is created.'; ApplicationArea = NPRShopify; }
                    field("Return Generic Item No."; Rec."Return Generic Item No.") { ToolTip = 'Specifies the non-inventory item used for returned products whose SKU starts with the generic prefix and never exists in Business Central.'; ApplicationArea = NPRShopify; }
                    field("Return Generic SKU Prefix"; Rec."Return Generic SKU Prefix") { ToolTip = 'Specifies the SKU prefix that marks per-order products to import on the generic item.'; ApplicationArea = NPRShopify; }
                }
            }
#endif
            group(Connection)
            {
                Caption = 'Connection Parameters';

                field("Shopify Url"; Rec."Shopify Url")
                {
                    ToolTip = 'Specifies the Url to your Shopify store. The URL must refer to the internal shop location at myshopify.com. For example, https://navipartner.myshopify.com.';
                    ApplicationArea = NPRShopify;
                    ShowMandatory = true;
                }
                field("Shopify Access Token"; Rec."Shopify Access Token")
                {
                    ToolTip = 'Specifies the Shopify access token, which is the "Admin API access token" from the Shopify private app setup.';
                    ApplicationArea = NPRShopify;
                    ShowMandatory = true;
                }
                field(TestShopifyConnection; _TestShopifyConnectionLbl)
                {
                    ApplicationArea = NPRShopify;
                    DrillDown = true;
                    Editable = false;
                    ShowCaption = false;
                    Style = StrongAccent;
                    StyleExpr = true;

                    trigger OnDrillDown()
                    begin
                        Rec.TestField("Shopify Url");
                        Rec.TestField("Shopify Access Token");
                        CurrPage.SaveRecord();
                        Commit();
                        _SpfyIntegrationMgt.TestShopifyStoreConnection(Rec.Code);
                        CurrPage.Update(false);
                    end;
                }
                field("Shopify Store ID"; _SpfyAssignedIDMgt.GetAssignedShopifyID(Rec.RecordId(), "NPR Spfy ID Type"::"Entry ID"))
                {
                    Caption = 'Shopify Store ID';
                    ToolTip = 'Specifies the Shopify internal ID assigned to this store. Run the "Test connection ..." procedure to update this field with the information from Shopify.';
                    Editable = false;
                    ApplicationArea = NPRShopify;
                }
                field("Plan Display Name"; Rec."Plan Display Name")
                {
                    ToolTip = 'Specifies the subscription plan that is currently in effect for the Shopify store. Run the "Test connection ..." procedure to update this field with the latest information from Shopify.';
                    ApplicationArea = NPRShopify;
                    Editable = false;
                }
                field("Shopify Plus Subscription"; Rec."Shopify Plus Subscription")
                {
                    ToolTip = 'Specifies whether the Shopify Plus subscription is enabled for the Shopify store. Run the "Test connection ..." procedure to update this field with the latest information from Shopify.';
                    ApplicationArea = NPRShopify;
                    Editable = false;
                }
            }
        }

        area(factboxes)
        {
            systempart(Links; Links)
            {
                ApplicationArea = NPRShopify;
                Visible = false;
            }
            systempart(Notes; Notes)
            {
                ApplicationArea = NPRShopify;
                Visible = false;
            }
        }
    }
    actions
    {
        area(Processing)
        {
            group(InitialSetup)
            {
                Caption = 'Initial Setup';
                action(SyncItems)
                {
                    Caption = 'Sync. Items';
                    ToolTip = 'Executes initial item synchronization between Business Central and Shopify. The system will iterate through items in Business Central and identify those that already exist in Shopify. The system will also update item statuses, names, descriptions and metafields from Shopify and create requests to assign product tags in Shopify based on the item categories selected for the items in Business Central.';
                    ApplicationArea = NPRShopify;
                    Image = CheckList;

                    trigger OnAction()
                    var
                        SendItemAndInventory: Codeunit "NPR Spfy Send Items&Inventory";
                    begin
                        CurrPage.SaveRecord();
                        SendItemAndInventory.EnableIntegrationForItemsAlreadyOnShopify(Rec.Code, true);
                    end;
                }
                action(SyncCustomers)
                {
                    Caption = 'Sync. Customers';
                    ToolTip = 'Executes initial customer synchronization between Business Central and Shopify. The system will iterate through customers in Business Central and identify those that already exist in Shopify. The system will also update customer information from Shopify.';
                    ApplicationArea = NPRShopify;
                    Image = CheckList;

                    trigger OnAction()
                    var
                        SpfySendCustomers: Codeunit "NPR Spfy Send Customers";
                    begin
                        CurrPage.SaveRecord();
                        SpfySendCustomers.EnableIntegrationForCustomersAlreadyOnShopify(Rec.Code, true);
                    end;
                }
#if not (BC18 or BC19 or BC20)
                action(ExportCustSalesTrans)
                {
                    Caption = 'Export Cust. POS Sales';
                    ToolTip = 'Executes the initial export of customer POS sales transactions from Business Central to Shopify. The system will iterate through customers and their existing POS entries in Business Central and create transaction export requests for Shopify.';
                    ApplicationArea = NPRShopify;
                    Image = TransmitElectronicDoc;

                    trigger OnAction()
                    var
                        ShopifyStore: Record "NPR Spfy Store";
                    begin
                        CurrPage.SaveRecord();
                        ShopifyStore.SetRange(Code, Rec.Code);
                        Report.Run(Report::"NPR Spfy Export POS Entries", true, false, ShopifyStore);
                    end;
                }
#endif
                action(SyncRetailVouchers)
                {
                    Caption = 'Sync. Vouchers';
                    ToolTip = 'Executes initial retail voucher migration from Business Central to Shopify. The system will iterate through retail vouchers in Business Central and create those marked as synchronizable with your selected Shopify store as gift cards in the store. The system will also update gift card balances in Shopify as needed.';
                    ApplicationArea = NPRShopify;
                    Image = Migration;

                    trigger OnAction()
                    var
                        ShopifyStore: Record "NPR Spfy Store";
                    begin
                        CurrPage.SaveRecord();
                        ShopifyStore.SetRange(Code, Rec.Code);
                        Report.Run(Report::"NPR Spfy Initial Voucher Sync", true, false, ShopifyStore);
                    end;
                }
                group(ItemCategory)
                {
                    Caption = 'Item Categories';
                    Image = ItemGroup;

                    action(SyncItemCategories)
                    {
                        Caption = 'Sync. Item Categories';
                        ToolTip = 'Executes the initial migration of item categories from Business Central to Shopify. The system will iterate through the item categories in Business Central and create any that do not already exist in your selected Shopify store.';
                        ApplicationArea = NPRShopify;
                        Image = LinkAccount;

                        trigger OnAction()
                        var
                            ShopifyStore: Record "NPR Spfy Store";
                        begin
                            CurrPage.SaveRecord();
                            ShopifyStore.SetRange(Code, Rec.Code);
                            Report.Run(Report::"NPR Spfy Item Category Sync", true, false, ShopifyStore);
                        end;
                    }
                    action(InitItemCatMetafieldVals)
                    {
                        Caption = 'Init Item Metafield values';
                        ToolTip = 'Updates item metafield values based on the item categories currently assigned to items in Business Central.';
                        ApplicationArea = NPRShopify;
                        Image = CalculateLines;

                        trigger OnAction()
                        var
                            ShopifyStore: Record "NPR Spfy Store";
                        begin
                            CurrPage.SaveRecord();
                            ShopifyStore.SetRange(Code, Rec.Code);
                            Report.Run(Report::"NPR Spfy Init Item Cat.MF Vals", true, false, ShopifyStore);
                        end;
                    }
                }
            }
        }
        area(Navigation)
        {
            action(LocationLinks)
            {
                Caption = 'Linked Locations';
                ToolTip = 'View and set up Business Central-Shopify location links.';
                ApplicationArea = NPRShopify;
                Image = LinkWeb;
                RunObject = Page "NPR Spfy Store-Location Links";
                RunPageLink = "Shopify Store Code" = field(Code);
            }
            action(SalesChannels)
            {
                Caption = 'Sales Channels';
                ToolTip = 'View the list of Shopify sales channels for your shop and select the ones you want to use when creating new products in Shopify.';
                ApplicationArea = NPRShopify;
                Image = List;
                RunObject = Page "NPR Spfy Sales Channels";
                RunPageLink = "Shopify Store Code" = field(Code);
            }
            action(CardDetailsSources)
            {
                Caption = 'Card Details Sources';
                ToolTip = 'View and set up the payment gateways whose card details are looked up at the payment provider, because Shopify does not send them. The card company found picks the payment mapping.';
                ApplicationArea = NPRShopify;
                Image = CreditCard;
                RunObject = Page "NPR Spfy Card Details Sources";
                RunPageLink = "Store Code" = field(Code);
            }
            action(LegacyReturnQueue)
            {
                Caption = 'Shopify Legacy Return Queue';
                Image = ReturnOrder;
                ToolTip = 'View the returns found for this store by the legacy order import engine and what happened to each.';
                ApplicationArea = NPRShopify;
                Visible = not _EcomFeatureEnabled;
                RunObject = page "NPR Spfy Legacy Return Queue";
                RunPageLink = "Shopify Store Code" = field(Code);
            }
            action(WebhookSubscriptions)
            {
                Caption = 'Webhook Subscriptions';
                ToolTip = 'View the webhook subscriptions Shopify holds for this store next to the ones Business Central registered, and see which of them do not match.';
                ApplicationArea = NPRShopify;
                Image = CheckList;
                Visible = _WebhooksSupported;

                trigger OnAction()
                var
                    SpfyWebhookSubscriptions: Page "NPR Spfy Webhook Subscriptions";
                begin
                    SpfyWebhookSubscriptions.SetShopifyStore(Rec.Code);
                    SpfyWebhookSubscriptions.Run();
                end;
            }
        }
        area(Reporting)
        {
            action(EventLogEntries)
            {
                Caption = 'Event Log';
                ToolTip = 'View the list of registered Shopify events for this store.';
                ApplicationArea = NPRShopify;
                Image = ImportLog;
                RunObject = Page "NPR Spfy Event Log Entries";
                RunPageView = sorting("Store Code", "Event Date-Time", Type);
                RunPageLink = "Store Code" = field(Code);
            }
        }
    }

    trigger OnOpenPage()
    var
        AzureADTenant: Codeunit "Azure AD Tenant";
        SpfyWebhookWorker: Codeunit "NPR Spfy Webhook Worker";
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
        ShopifyEcommOrderExp: Codeunit "NPR Spfy Ecommerce Order Exp";
#endif
    begin
        PreparexDataSet();
        _WebhooksSupported := (AzureADTenant.GetAadTenantId() <> '') or SpfyWebhookWorker.IsOnPrem();
        _SignatureCheckOffered := SpfyWebhookWorker.OffersSignatureCheck();
        _SpfyIntegrationMgt.NotifyWhenWebhookHandlerAppIsMissing();
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
        _EcomFeatureEnabled := ShopifyEcommOrderExp.IsFeatureEnabled();
#endif
    end;

    trigger OnAfterGetCurrRecord()
    var
        Parameters: Dictionary of [Text, Text];
    begin
        UpdateControlVisibility();
        CheckCurrencyCode();

        _ItemCategoryMetafieldID := Rec.ItemCategoryMetafieldID();
        _LoyaltyPointsMetafieldID := Rec.LoyaltyPointsMetafieldID();

#if BC18 or BC19 or BC20
        Rec.CalcFields("Last Orders Imported At (FF)");
#else
        Rec.CalcFields("Last Orders Imported At (FF)", "Last POS Entry Row Version");
        _LastPOSEntryRowVersion := Rec."Last POS Entry Row Version";
#endif
        _LastOrdersImportedAt := Rec."Last Orders Imported At (FF)";
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
        Rec.CalcFields("Last Returns Imported At (FF)");
        _LastReturnsImportedAt := Rec."Last Returns Imported At (FF)";
#endif

        if _SpfyIntegrationMgt.IsEnabled(Enum::"NPR Spfy Integration Area"::" ", Rec.Code) then begin
            Parameters.Add('StoreCode', Rec.Code);
            CurrPage.EnqueueBackgroundTask(_BackgroundTaskId, Codeunit::"NPR Spfy Store Background Task", Parameters);
        end;
    end;

    trigger OnPageBackgroundTaskCompleted(TaskId: Integer; Results: Dictionary of [Text, Text])
    var
        SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        NewShopifyStoreID: Text[30];
        OldShopifyStoreID: Text[30];
    begin
        if Results.ContainsKey(Format(Rec.FieldNo("Plan Display Name"))) then
            Rec."Plan Display Name" := CopyStr(Results.Get(Format(Rec.FieldNo("Plan Display Name"))), 1, MaxStrLen(Rec."Plan Display Name"));
        if Results.ContainsKey(Format(Rec.FieldNo("Shopify Plus Subscription"))) then
            Evaluate(Rec."Shopify Plus Subscription", Results.Get(Format(Rec.FieldNo("Shopify Plus Subscription"))), 9);

        if Results.ContainsKey('ShopifyStoreID') then begin
            NewShopifyStoreID := CopyStr(Results.Get('ShopifyStoreID'), 1, MaxStrLen(NewShopifyStoreID));
            OldShopifyStoreID := _SpfyAssignedIDMgt.GetAssignedShopifyID(Rec.RecordId(), "NPR Spfy ID Type"::"Entry ID");
            SpfyAssignedIDMgt.AssignShopifyID(Rec.RecordId(), "NPR Spfy ID Type"::"Entry ID", NewShopifyStoreID, true);
            if NewShopifyStoreID <> OldShopifyStoreID then begin
                CurrPage.SaveRecord();
                CurrPage.Update(false);
            end;
        end;
    end;

    trigger OnPageBackgroundTaskError(TaskId: Integer; ErrorCode: Text; ErrorText: Text; ErrorCallStack: Text; var IsHandled: Boolean)
    var
        BackgrndTaskMgt: Codeunit "NPR Page Background Task Mgt.";
    begin
        if (TaskId = _BackgroundTaskId) then
            BackgrndTaskMgt.FailedTaskError(CurrPage.Caption(), ErrorCode, ErrorText);
    end;

    trigger OnQueryClosePage(CloseAction: Action): Boolean
    var
        SessionSetting: SessionSettings;
        ReloginRequiredMsg: Label 'You have changed %1. All active users will have to restart their sessions for the changes to take effect.\Do you want to restart your session now?', Comment = '%1 - tablecaption';
    begin
        CurrPage.SaveRecord();
        if DataChanged() then
            if Confirm(ReloginRequiredMsg, true, Rec.TableCaption) then
                SessionSetting.RequestSessionUpdate(false);
    end;

    local procedure UpdateControlVisibility()
    begin
        _AutoSetAsShopifyItem := Rec."Auto Set as Shopify Item";
        _AutoUpdateItemInfo := Rec."Auto Update Items from Shopify";
        _AutoSyncItemChanges := Rec."Auto Set as Shopify Item" or Rec."Auto Update Items from Shopify";
        _ItemListIntegrationIsEnabled := Rec."Item List Integration";
        _InventoryIntegrationIsEnabled := Rec."Send Inventory Updates";
        _SalesOrderIntegrationIsEnabled := Rec."Sales Order Integration";
#if not (BC18 or BC19 or BC20)
        _BCCustomerTransactionsEnabled := Rec."BC Customer Transactions";
#endif
    end;

    local procedure UpdateItemWebhookRegistration(Update1st: Boolean; Update2nd: Boolean)
    var
        Window: Dialog;
        ApplyingChangesLbl: Label 'Applying changes. Please wait...';
    begin
        Window.Open(ApplyingChangesLbl);
        if Update1st then
            Rec.Validate("Auto Set as Shopify Item", _AutoSetAsShopifyItem);
        if Update2nd then
            Rec.Validate("Auto Update Items from Shopify", _AutoUpdateItemInfo);
        Window.Close();
        CurrPage.Update(false);
    end;

    local procedure PreparexDataSet()
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        if ShopifyStore.FindSet() then
            repeat
                TempxShopifyStore := ShopifyStore;
                TempxShopifyStore.Insert()
            until ShopifyStore.Next() = 0;
    end;

    local procedure DataChanged(): Boolean
    var
        ShopifyStore: Record "NPR Spfy Store";
    begin
        if ShopifyStore.FindSet() then
            repeat
                if not TempxShopifyStore.Get(ShopifyStore.Code) then
                    exit(true);
                if Format(ShopifyStore) <> Format(TempxShopifyStore) then
                    exit(true);
                TempxShopifyStore.Delete();
            until ShopifyStore.Next() = 0;
        exit(not TempxShopifyStore.IsEmpty());
    end;

    local procedure CheckCurrencyCode()
    var
        Currency: Record Currency;
    begin
        _InvalidCurrencyCode := false;
        if Rec."Currency Code" = '' then
            exit;
        _InvalidCurrencyCode := not Currency.Get(Rec."Currency Code");
    end;

    var
        TempxShopifyStore: Record "NPR Spfy Store" temporary;
        _SpfyAssignedIDMgt: Codeunit "NPR Spfy Assigned ID Mgt Impl.";
        _SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        _ItemCategoryMetafieldID: Text[30];
        _LoyaltyPointsMetafieldID: Text[30];
        _LastOrdersImportedAt: DateTime;
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
        _LastReturnsImportedAt: DateTime;
#endif
#if not (BC18 or BC19 or BC20)
        _LastPOSEntryRowVersion: BigInteger;
#endif
        _BackgroundTaskId: Integer;
        _AutoSetAsShopifyItem: Boolean;
        _AutoSyncItemChanges: Boolean;
        _AutoUpdateItemInfo: Boolean;
#if not (BC18 or BC19 or BC20)        
        _BCCustomerTransactionsEnabled: Boolean;
#endif
        _WebhooksSupported: Boolean;
#if not (BC18 or BC19 or BC20 or BC21 or BC22)
        _EcomFeatureEnabled: Boolean;
#endif
        _InvalidCurrencyCode: Boolean;
        _InventoryIntegrationIsEnabled: Boolean;
        _ItemListIntegrationIsEnabled: Boolean;
        _SalesOrderIntegrationIsEnabled: Boolean;
        _SignatureCheckOffered: Boolean;
        _TestShopifyConnectionLbl: Label 'Test connection and retrieve store data from Shopify';
}
#endif