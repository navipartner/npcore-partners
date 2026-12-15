interface "NPR Spfy ICard Details Provider"
{
    Access = Internal;

    /// <summary>
    /// Finds the card behind a Shopify payment at the payment provider and returns it shaped like Shopify's CardPaymentDetails
    /// (company, number, expirationMonth, expirationYear). Returns false when the provider knows no usable payment for the id.
    /// Raises an error when the provider cannot be reached or rejects the request, so the import is retried.
    /// </summary>
    procedure GetPaymentDetails(CardDetailsSource: Record "NPR Spfy Card Details Source"; ShopifyPaymentId: Text; var PaymentDetails: JsonObject): Boolean
}
