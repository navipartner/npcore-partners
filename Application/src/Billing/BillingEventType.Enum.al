#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
enum 6059854 "NPR Billing Event Type"
{
    Access = Internal;
    Extensible = false;

    value(0; InternalDevelopmentEvent)
    {
        Caption = 'Internal Development Event', Locked = true;
    }
    value(1; POSLogin)
    {
        Caption = 'POS Login', Locked = true;
    }
    value(2; ECOM_SHOPIFY_ORDERS_COUNT)
    {
        Caption = 'Ecommerce Shopify Orders Count', Locked = true;
    }
    value(3; ECOM_SHOPIFY_ORDERS_AMOUNT_PRESENTMENT)
    {
        Caption = 'Ecommerce Shopify Orders Amount Presentment', Locked = true;
    }
    value(4; ECOM_SHOPIFY_ORDERS_AMOUNT_SHOP)
    {
        Caption = 'Ecommerce Shopify Orders Amount Shop', Locked = true;
    }
    value(5; HOSPITALITY_SELFSERVICE_ORDERS_COUNT)
    {
        Caption = 'Hospitality Self-Service Orders Count', Locked = true;
    }
    value(6; HOSPITALITY_SELFSERVICE_ORDERS_AMOUNT_LCY)
    {
        Caption = 'Hospitality Self-Service Orders Amount LCY', Locked = true;
    }
    value(7; RETAIL_SELFSERVICE_ORDERS_COUNT)
    {
        Caption = 'Retail Self-Service Orders Count', Locked = true;
    }
    value(8; RETAIL_SELFSERVICE_ORDERS_AMOUNT_LCY)
    {
        Caption = 'Retail Self-Service Orders Amount LCY', Locked = true;
    }
    value(9; ECOM_ENTRIA_ORDERS_COUNT)
    {
        Caption = 'Ecommerce Entria Orders Count', Locked = true;
    }
    value(10; ECOM_ENTRIA_ORDERS_AMOUNT_SHOP)
    {
        Caption = 'Ecommerce Entria Orders Amount Shop', Locked = true;
    }
    value(11; POS_ACTIVE_UNITS_7D_COUNT)
    {
        Caption = 'POS Active Units 7 Days Count', Locked = true;
    }
    value(12; GL_REVENUE_AMOUNT_LCY)
    {
        Caption = 'G/L Revenue Amount LCY', Locked = true;
    }
    value(13; HOSPITALITY_QR_ORDERS_COUNT)
    {
        Caption = 'Hospitality QR Orders Count', Locked = true;
    }
    value(14; HOSPITALITY_QR_ORDERS_AMOUNT_LCY)
    {
        Caption = 'Hospitality QR Orders Amount LCY', Locked = true;
    }
    value(15; TICKETS_SOLD_COUNT)
    {
        Caption = 'Tickets Sold Count', Locked = true;
    }
    value(16; POS_ZREPORT_REVENUE_AMOUNT_LCY)
    {
        Caption = 'POS Z-Report Revenue Amount LCY', Locked = true;
    }
    value(17; BC_LICENSED_USERS_COUNT)
    {
        Caption = 'BC Licensed Users Count', Locked = true;
    }
    // Sent by the Cloudflare Worker media-r2-usage-metrics, not by Business Central.
    value(20; MEDIA_R2_STORAGE_USAGE_GB)
    {
        Caption = 'Media R2 Storage Usage GB', Locked = true;
    }
}
#endif
