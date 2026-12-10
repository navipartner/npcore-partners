#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
enum 6059812 "NPR API Module" implements "NPR API Module Resolver"
{
    Extensible = true;

    value(0; helloworld)
    {
        Implementation = "NPR API Module Resolver" = "NPR API Hello World Resolver";
    }
    value(1; pos)
    {
        Implementation = "NPR API Module Resolver" = "NPR API POS Resolver";
    }
    value(2; externalpos)
    {
        ObsoleteState = Pending;
        ObsoleteTag = '2025-02-05';
        ObsoleteReason = 'Segment path changed from externalpos to pos.';
        Implementation = "NPR API Module Resolver" = "NPR API External POS Resolver";
    }
    value(3; inventory)
    {
        Implementation = "NPR API Module Resolver" = "NPR API Inventory Resolver";
    }
    value(4; account)
    {
        Implementation = "NPR API Module Resolver" = "NPR UserAccountResolver";
    }
    value(5; customer)
    {
        Implementation = "NPR API Module Resolver" = "NPR API Customer Resolver";
    }
    value(6; bi)
    {
        Implementation = "NPR API Module Resolver" = "NPR API BI Resolver";
    }
    value(7; tablemetadata)
    {
        Implementation = "NPR API Module Resolver" = "NPR API BI Resolver";
    }

    value(6151047; channelManager)
    {
        Implementation = "NPR API Module Resolver" = "NPR ChannelMgrModuleResolver";
    }

    value(6185039; ticketing)
    {
        Implementation = "NPR API Module Resolver" = "NPR TicketingModuleResolver";
        ObsoleteState = Pending;
        ObsoleteTag = '2024-11-27';
        ObsoleteReason = 'Segment path changed from ticketing to ticket';
    }
    value(6185040; ticket)
    {
        Implementation = "NPR API Module Resolver" = "NPR TicketingModuleResolver";
    }
    value(6185106; memberships)
    {
        Implementation = "NPR API Module Resolver" = "NPR MembershipsModuleResolver";
        ObsoleteState = Pending;
        ObsoleteTag = '2024-11-27';
        ObsoleteReason = 'Segment path changed from /memberships to /membership';
    }
    value(6185107; membership)
    {
        Implementation = "NPR API Module Resolver" = "NPR MembershipsModuleResolver";
    }
    value(6185116; speedgate)
    {
        Implementation = "NPR API Module Resolver" = "NPR ApiSpeedgateResolver";
    }
    value(6185120; voucher)
    {
        Implementation = "NPR API Module Resolver" = "NPR RetailVModuleResolver";
    }
    value(6248328; attractionWallet)
    {
        Implementation = "NPR API Module Resolver" = "NPR AttrWalletModuleResolver";
    }

    value(6248518; ecommerce)
    {
        Implementation = "NPR API Module Resolver" = "NPR EcomResolver";
    }
    value(6248329; loyalty)
    {
        Implementation = "NPR API Module Resolver" = "NPR LoyaltyModuleResolver";
    }
    value(6248330; coupon)
    {
        Implementation = "NPR API Module Resolver" = "NPR CouponModuleResolver";
    }
    value(6248598; npdesigner)
    {
        Implementation = "NPR API Module Resolver" = "NPR NPDesignerManifestResolver";
        ObsoleteState = Pending;
        ObsoleteTag = '2025-10-27';
        ObsoleteReason = 'Segment path changed from /npdesigner to /pdfdesigner.';
    }
    value(6248599; pdfdesigner)
    {
        Implementation = "NPR API Module Resolver" = "NPR NPDesignerManifestResolver";
    }
    value(6248650; retailprint)
    {
        Implementation = "NPR API Module Resolver" = "NPR API Retail Print Resolver";
    }
    value(6248660; sale)
    {
        Implementation = "NPR API Module Resolver" = "NPR SaleResolver";
    }
    value(6248682; system)
    {
        Implementation = "NPR API Module Resolver" = "NPR API System Resolver";
        ObsoleteState = Pending;
        ObsoleteTag = '2026-01-23';
        ObsoleteReason = 'Unsused API as the only service GetNodeId() is handled directly via OData.';
    }

    value(6150920; restaurant)
    {
        Implementation = "NPR API Module Resolver" = "NPR API Restaurant Resolver";
    }
    value(6014443; kds)
    {
        Implementation = "NPR API Module Resolver" = "NPR API KDS Resolver";
    }

    value(6248744; company)
    {
        Implementation = "NPR API Module Resolver" = "NPR ApiCompanyResolver";
    }

    value(6014400; shopify)
    {
        Implementation = "NPR API Module Resolver" = "NPR API Shopify Resolver";
    }

}
#endif