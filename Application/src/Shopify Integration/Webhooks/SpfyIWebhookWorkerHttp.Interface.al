#if not BC17
interface "NPR Spfy IWebhook Worker Http"
{
    Access = Internal;

    /// <summary>
    /// Address of the Shopify webhook service (the Cloudflare Worker "shopify-webhook") that this environment uses, without a slash at the end.
    /// </summary>
    procedure BaseUrl(): Text

    /// <summary>
    /// Sends a POST with a JSON body to the Shopify webhook service, with the API key of this environment.
    /// Abstracts the HTTP boundary so callers can be tested against a mock.
    /// Returns false when the service gave no answer; the reason is then available via GetLastErrorText().
    /// An answer with an error status still returns true: the caller reads StatusCode.
    /// </summary>
    procedure Post(Path: Text; RequestBody: Text; var StatusCode: Integer; var ResponseBody: Text): Boolean

    /// <summary>
    /// Sends a test notification with the given topic to a webhook address of the Shopify webhook service, the way Shopify sends a notification: to the address alone, without the API key.
    /// Returns false when the service gave no answer; the reason is then available via GetLastErrorText().
    /// An answer with an error status still returns true: the caller reads StatusCode.
    /// </summary>
    procedure PostTestNotification(WebhookUrl: Text; Topic: Text; var StatusCode: Integer; var ResponseBody: Text): Boolean

    /// <summary>Whether the last Post failed because the API key of the service could not be read.</summary>
    procedure ApiKeyMissing(): Boolean

    /// <summary>
    /// Whether this is the service that production environments of Business Central online use. Sandboxes and Business Central on-prem use the prelive one.
    /// </summary>
    procedure UsesProductionService(): Boolean
}
#endif
