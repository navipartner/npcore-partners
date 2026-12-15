enum 6059829 "NPR Spfy Card Details Provider" implements "NPR Spfy ICard Details Provider"
{
    Access = Internal;
    Extensible = false;
    Caption = 'Shopify Card Details Provider';

    value(0; Vibrant)
    {
        Caption = 'Vibrant';
        Implementation = "NPR Spfy ICard Details Provider" = "NPR Spfy Vibrant Card Details";
    }
}
