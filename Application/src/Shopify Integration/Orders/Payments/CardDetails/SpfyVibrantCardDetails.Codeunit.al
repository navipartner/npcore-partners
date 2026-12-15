codeunit 6184901 "NPR Spfy Vibrant Card Details" implements "NPR Spfy ICard Details Provider"
{
    Access = Internal;

    procedure GetPaymentDetails(CardDetailsSource: Record "NPR Spfy Card Details Source"; ShopifyPaymentId: Text; var PaymentDetails: JsonObject): Boolean
    begin
        exit(ParseCharges(GetCharges(CardDetailsSource, ShopifyPaymentId), ShopifyPaymentId, PaymentDetails));
    end;

    [NonDebuggable]
    local procedure GetCharges(CardDetailsSource: Record "NPR Spfy Card Details Source"; ShopifyPaymentId: Text) ResponseText: Text
    var
        Uri: Codeunit Uri;
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Headers: HttpHeaders;
        ChargesUrlTok: Label 'https://pos.api.vibrant.app/pos/v1/charges/shopify/%1', Locked = true;
        NotReachedErr: Label 'Vibrant could not be reached for %1 %2, %3 "%4": %5', Comment = '%1 = Store Code field caption, %2 = Shopify store code, %3 = Payment Gateway field caption, %4 = payment gateway, %5 = error text';
        KeyRejectedErr: Label 'Vibrant rejected the API key of %1 %2, %3 "%4" (HTTP %5). Check the key in %6.', Comment = '%1 = Store Code field caption, %2 = Shopify store code, %3 = Payment Gateway field caption, %4 = payment gateway, %5 = HTTP status code, %6 = table caption';
        RequestFailedErr: Label 'Vibrant answered HTTP %1 %2 when asked for the card of Shopify payment %3.', Comment = '%1 = HTTP status code, %2 = reason phrase, %3 = Shopify payment id';
    begin
        Request.Method('GET');
        Request.SetRequestUri(StrSubstNo(ChargesUrlTok, Uri.EscapeDataString(ShopifyPaymentId)));
        Request.GetHeaders(Headers);
        Headers.Add('apikey', CardDetailsSource.GetApiKey());
        Client.Timeout := 30000;
        if not Client.Send(Request, Response) then
            Error(NotReachedErr, CardDetailsSource.FieldCaption("Store Code"), CardDetailsSource."Store Code", CardDetailsSource.FieldCaption("Payment Gateway"), CardDetailsSource."Payment Gateway", GetLastErrorText());

        Response.Content.ReadAs(ResponseText);
        case Response.HttpStatusCode() of
            200:
                exit;
            401, 403:
                Error(KeyRejectedErr, CardDetailsSource.FieldCaption("Store Code"), CardDetailsSource."Store Code", CardDetailsSource.FieldCaption("Payment Gateway"), CardDetailsSource."Payment Gateway", Response.HttpStatusCode(), CardDetailsSource.TableCaption());
            else
                Error(RequestFailedErr, Response.HttpStatusCode(), Response.ReasonPhrase(), ShopifyPaymentId);
        end;
    end;

    /// <summary>
    /// Reads Vibrant's charges for one Shopify payment and returns the card of the newest succeeded charge, shaped like Shopify's
    /// CardPaymentDetails. Failed attempts are separate charges and are skipped. An authorized-only or refunded payment is still succeeded.
    /// A payment with only a pending charge stops with an error, so it is retried rather than settled as one without a card.
    /// </summary>
    internal procedure ParseCharges(ResponseText: Text; ShopifyPaymentId: Text; var PaymentDetails: JsonObject): Boolean
    var
        Response: JsonToken;
        Charges: JsonToken;
        Charge: JsonToken;
        NewestCharge: JsonToken;
        Card: JsonToken;
        Created: Decimal;
        NewestCreated: Decimal;
        JsonHelper: Codeunit "NPR Json Helper";
        Found: Boolean;
        HasCharges: Boolean;
        HasPendingCharge: Boolean;
        ChargePendingErr: Label 'Vibrant has not completed the charge for Shopify payment %1 yet (status pending), so its card is not known.', Comment = '%1 = Shopify payment id';
        UnexpectedResponseErr: Label 'Vibrant answered without a data array of charges: %1. This is a programming bug.', Locked = true;
    begin
        Clear(PaymentDetails);
        // A broken contract stops the import: read as "no card", every payment would quietly fall back to the gateway mapping.
        if Response.ReadFrom(ResponseText) then
            if Response.SelectToken('data', Charges) then
                HasCharges := Charges.IsArray();
        if not HasCharges then
            Error(UnexpectedResponseErr, CopyStr(ResponseText, 1, 250));

        foreach Charge in Charges.AsArray() do
            case LowerCase(JsonHelper.GetJText(Charge, 'status', false)) of
                'succeeded':
                    begin
                        Created := JsonHelper.GetJDecimal(Charge, 'created', false);
                        if (not Found) or (Created > NewestCreated) then begin
                            NewestCharge := Charge;
                            NewestCreated := Created;
                            Found := true;
                        end;
                    end;
                'pending':
                    HasPendingCharge := true;
            end;
        if not Found then begin
            if HasPendingCharge then
                Error(ChargePendingErr, ShopifyPaymentId);
            exit(false);
        end;

        if not NewestCharge.SelectToken('paymentMethodDetails.cardNotPresent', Card) then
            if not NewestCharge.SelectToken('paymentMethodDetails.cardPresent', Card) then
                exit(false);
        if not Card.IsObject() then
            exit(false);

        AddText(PaymentDetails, 'company', ShopifyCardCompany(JsonHelper.GetJText(Card, 'brand', false)));
        AddText(PaymentDetails, 'number', JsonHelper.GetJText(Card, 'last4', false));
        AddInteger(PaymentDetails, 'expirationMonth', JsonHelper.GetJInteger(Card, 'expMonth', false));
        AddInteger(PaymentDetails, 'expirationYear', JsonHelper.GetJInteger(Card, 'expYear', false));
        exit(PaymentDetails.Keys().Count() > 0);
    end;

    /// <summary>
    /// Vibrant's brand in the spelling Shopify uses for paymentDetails.company, so one payment mapping setup works for every gateway.
    /// </summary>
    local procedure ShopifyCardCompany(VibrantBrand: Text): Text
    begin
        case LowerCase(VibrantBrand) of
            '', 'unknown':
                exit('');
            'visa':
                exit('Visa');
            'mastercard':
                exit('Mastercard');
            'dankort':
                exit('Dankort');
            else
                exit(VibrantBrand);
        end;
    end;

    local procedure AddText(var PaymentDetails: JsonObject; KeyName: Text; Value: Text)
    begin
        if Value <> '' then
            PaymentDetails.Add(KeyName, Value);
    end;

    local procedure AddInteger(var PaymentDetails: JsonObject; KeyName: Text; Value: Integer)
    begin
        if Value <> 0 then
            PaymentDetails.Add(KeyName, Value);
    end;
}
