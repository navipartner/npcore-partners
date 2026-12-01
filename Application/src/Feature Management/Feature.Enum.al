enum 6014577 "NPR Feature" implements "NPR Feature Management"
{
#if not BC17  
    Access = Internal;
    UnknownValueImplementation = "NPR Feature Management" = "NPR Unknown Feature";
#endif
    Extensible = true;

    value(0; " ")
    {
        Caption = ' ', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Unknown Feature";
    }
    value(1; Retail)
    {
        Caption = 'Retail', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Retail Feature";
    }
    value(10; "Ticket Essential")
    {
        Caption = 'Ticket Essential', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Ticket Essential Feature";
    }
    value(20; "Ticket Advanced")
    {
        Caption = 'Ticket Advanced', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Ticket Advanced Feature";
    }
    value(30; "Ticket Wallet")
    {
        Caption = 'Ticket Wallet', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Ticket Wallet Feature";
    }
    value(40; "Ticket Dynamic Price")
    {
        Caption = 'Ticket Dynamic Price', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Ticket Dyn. Price Feature";
    }
    value(50; NaviConnect)
    {
        Caption = 'NaviConnect', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR NaviConnect Feature";
    }
    value(60; "Membership Essential")
    {
        Caption = 'Membership Essential', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Membership Essent. Feature";
    }
    value(70; "Membership Advanced")
    {
        Caption = 'Membership Advanced', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Membership Adv. Feature";
    }
    value(80; HeyLoyalty)
    {
        Caption = 'HeyLoyalty', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR HeyLoyalty Feature";
    }
#if not BC17
    value(94; "Shopify Description UTF8")
    {
        Caption = 'Shopify Descriptions in UTF-8';
        Implementation = "NPR Feature Management" = "NPR Spfy Description Feature";
    }
    value(90; Shopify)
    {
        Caption = 'Shopify Integration', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Spfy Integration Feature";
    }
#endif
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    value(91; "Shopify Ecommerce Order Experience")
    {
        Caption = 'Shopify Ecommerce Order Experience', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Spfy Ecommerce Order Exp";
    }
#endif
    value(92; "Shopify RowVersion Change Detection")
    {
        Caption = 'Shopify RowVersion Change Detection', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Spfy RowVersion Feature";
    }
    value(93; "Shopify Task List")
    {
        Caption = 'Shopify Task List', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Spfy Task List Feature";
    }
    value(100; "POS Scenarios Obsoleted")
    {
        Caption = 'POS Scenarios Obsoleted', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Scenario Obsoleted Feature";
    }
    value(110; "New POS Editor")
    {
        Caption = 'New POS Editor', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR New POS Editor Feature";
    }
    value(120; "POS Statistics Dashboard")
    {
        Caption = 'POS Statistics Dashboard', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR POS Stat Dashboard Feature";
    }
#if not (BC17 or BC18 or BC19 or BC20 or BC21)
    value(130; "NP Email")
    {
        Caption = 'NP Email', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR NP Email Feature";
    }
    value(131; "New Email Experience")
    {
        Caption = 'New Email Experience', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR NewEmailExpFeature";
    }
    value(5; "NP Email for Click & Collect")
    {
        Caption = 'NP Email for Click & Collect', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR CnC NP Email Feature";
    }
#endif
    value(140; "POS Webservice Sessions")
    {
        Caption = 'POS Webservice Sessions', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR POS Webservice Sessions";
    }
    value(150; "New Sales Receipt Experience")
    {
        Caption = 'New Sales Receipt Experience';
        Implementation = "NPR Feature Management" = "NPR New Sales Receipt Exp";
    }
    value(160; "New EFT Receipt Experience")
    {
        Caption = 'New EFT Receipt Experience';
        Implementation = "NPR Feature Management" = "NPR New EFT Receipt Exp";
    }
    value(170; Magento)
    {
        Caption = 'Magento Integration', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Magento Feature";
    }
#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
    value(180; "POS License Billing Integration")
    {
        Caption = 'POS License Billing Integration', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR POS License Billing Feat.";
    }
#endif

    value(185; MemberMediaInCloudflare)
    {
        Caption = 'BC Media in Cloudflare R2 Storage', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR MemberImageMediaFeature";
    }
    value(186; "MemberUniqueIDConcurrencyGuard")
    {
        Caption = 'Member Unique ID Concurrency Guard', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR MemberUniqueIdGuardFeature";
    }
    value(190; "New Attraction Print Exerience")
    {
        Caption = 'New Attraction Print Experience';
        Implementation = "NPR Feature Management" = "NPR New Attraction Print Exp";
    }
    value(200; "New Restaurant Print Experience")
    {
        Caption = 'New Restaurant Print Experience';
        Implementation = "NPR Feature Management" = "NPR New Restaurant Print Exp.";
    }
    value(210; "New Voucher Reservation")
    {
        Caption = 'New Voucher Reservation';
        Implementation = "NPR Feature Management" = "NPR New Voucher Reservation";
    }
    value(220; "External JQ Refresher Only")
    {
        Caption = 'External Job Queue Refresher Only';
        Implementation = "NPR Feature Management" = "NPR Ext JQ Refresher Only Feat";
    }
    value(221; "Customer GDPR V2")
    {
        Caption = 'Customer Data Anonymization';
        Implementation = "NPR Feature Management" = "NPR Customer GDPR v2";
    }
    value(230; "New Z-Report Experience")
    {
        Caption = 'New Z-Report Experience';
        Implementation = "NPR Feature Management" = "NPR New Z-Report Exp";
    }
    value(240; "New NpRv Print Experience")
    {
        Caption = 'New NpRv Print Experience';
        Implementation = "NPR Feature Management" = "NPR New NpRv Print Exp.";
    }
    value(250; "New Sales Doc Confirmation Experience")
    {
        Caption = 'New Sales Doc Confirmation Experience';
        Implementation = "NPR Feature Management" = "NPR New Sales Doc Conf. Exp";
    }
    value(260; "New Begin Workshift Experience")
    {
        Caption = 'New Begin Workshift Experience';
        Implementation = "NPR Feature Management" = "NPR New Begin Workshift Exp";
    }
    value(270; "New Cash Drawer Open Experience")
    {
        Caption = 'New Cash Drawer Open Experience';
        Implementation = "NPR Feature Management" = "NPR New Cash Drawer Open Exp";
    }
    value(280; "NPR Module Licensing")
    {
        Caption = 'NPR Module Licensing', Locked = true, MaxLength = 50;
        Implementation = "NPR Feature Management" = "NPR Module Licensing Feat.";
    }
    value(290; "Shopify Order No. Without Prefix")
    {
        Caption = 'Shopify Order No. Without Store Code Prefix';
        Implementation = "NPR Feature Management" = "NPR Spfy No Store Code Prefix";
    }
    value(300; "JQ Notifications via NP Email")
    {
        Caption = 'Job Queue Notifications via NP Email';
        Implementation = "NPR Feature Management" = "NPR JQNotifNPEmailFeature";
    }
    value(310; "Pay by Link Notif. via NP Email")
    {
        Caption = 'Pay by Link Notifications via NP Email';
        Implementation = "NPR Feature Management" = "NPR PayByLinkNPEmailFeature";
    }
    value(320; "Async Adyen Payment Processing")
    {
        Caption = 'Asynchronous Adyen Payment Processing';
        Implementation = "NPR Feature Management" = "NPR AdyenAsyncPmtProcesFeature";
    }
    value(330; "License-Based Module Access")
    {
        Caption = 'License-Based Module Access';
        Implementation = "NPR Feature Management" = "NPR License Module Access Feat";
    }
    value(340; "Order Notes in Kitchen Ticket Header")
    {
        Caption = 'Order Notes in Kitchen Ticket Header';
        Implementation = "NPR Feature Management" = "NPR NPRE Order Notes Feature";
    }
}
