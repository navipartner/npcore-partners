codeunit 6150920 "NPR PG Vipps Integration Mgt." implements "NPR IPaymentGateway"
{
    Access = Internal;

    var
        _CaptureTok: Label 'capture', Locked = true;
        _RefundTok: Label 'refund', Locked = true;
        _CancelTok: Label 'cancel', Locked = true;

    #region Payment Integration
    // Uses the ePayment API, which also handles payments created through the legacy eCom API.
    // Ref: https://developer.vippsmobilepay.com/docs/APIs/epayment-api/migration
    local procedure SendOperation(Operation: Text; var Request: Record "NPR PG Payment Request"; var Response: Record "NPR PG Payment Response")
    var
        VippsSetup: Record "NPR PG Vipps Setup";
        Client: HttpClient;
        Content: HttpContent;
        ContentHeaders: HttpHeaders;
        ResponseMsg: HttpResponseMessage;
        ContentTxt: Text;
        Path: Text;
        ResponseTxt: Text;
        TransportErr: Label 'An error happened while calling the API.\\Error message: %1', Comment = '%1 = last error message';
    begin
        VippsSetup.Get(Request."Payment Gateway Code");
        ContentTxt := BuildRequestBody(Operation, Request);
        Path := BuildOperationPath(Operation, Request."Transaction ID");
        InitClient(VippsSetup, BuildIdempotencyKey(Operation, Request."Payment Line System Id"), Client);

        Request.AddBody(ContentTxt);
        Content.WriteFrom(ContentTxt);
        Content.GetHeaders(ContentHeaders);
        ContentHeaders.Clear();
        ContentHeaders.Add('Content-Type', 'application/json');

        if not Client.Post(Path, Content, ResponseMsg) then
            Error(TransportErr, GetLastErrorText());

        ResponseMsg.Content.ReadAs(ResponseTxt);
        Response.AddResponse(ResponseTxt);
        HandleResponse(Operation, Path, Request."Request Amount", ResponseMsg, ResponseTxt, Response);
    end;

    internal procedure BuildRequestBody(Operation: Text; Request: Record "NPR PG Payment Request") Body: Text
    var
        Json: JsonObject;
        ModificationAmount: JsonObject;
        UnknownOperationErr: Label 'Vipps operation %1 is not supported. This is a programming bug.', Comment = '%1 = operation', Locked = true;
    begin
        case Operation of
            _CaptureTok, _RefundTok:
                begin
                    ModificationAmount.Add('value', GetVippsAmount(Request."Request Amount"));
                    ModificationAmount.Add('currency', GetCurrencyISOCode(Request."Payment Line System Id"));
                    Json.Add('modificationAmount', ModificationAmount);
                end;
            _CancelTok:
                // false also releases an amount the customer has already authorized
                Json.Add('cancelTransactionOnly', false);
            else
                Error(UnknownOperationErr, Operation);
        end;
        Json.WriteTo(Body);
    end;

    internal procedure BuildOperationPath(Operation: Text; Reference: Text): Text
    var
        Uri: Codeunit Uri;
    begin
        exit(StrSubstNo('epayment/v1/payments/%1/%2', Uri.EscapeDataString(Reference), Operation));
    end;

    /// <summary>
    /// One key per payment line and operation: a retry after a timeout reuses it, so Vipps does not repeat the operation,
    /// while every partial capture or refund lives on its own payment line and gets its own key.
    /// </summary>
    internal procedure BuildIdempotencyKey(Operation: Text; PaymentLineSystemId: Guid): Text[50]
    var
        VippsMpUtil: Codeunit "NPR Vipps Mp Util";
        NoPaymentLineErr: Label 'The Vipps %1 request has no payment line to derive its idempotency key from. This is a programming bug.', Comment = '%1 = operation', Locked = true;
    begin
        if IsNullGuid(PaymentLineSystemId) then
            Error(NoPaymentLineErr, Operation);
        exit(CopyStr(Operation + '-' + LowerCase(VippsMpUtil.RemoveCurlyBraces(PaymentLineSystemId)), 1, 50));
    end;

    local procedure HandleResponse(Operation: Text; Path: Text; RequestAmount: Decimal; ResponseMsg: HttpResponseMessage; ResponseTxt: Text; var Response: Record "NPR PG Payment Response")
    var
        APIErr: Label 'The Vipps API returned an error\Request: %1\Status Code: %2 - %3\Error: %4', Comment = '%1 = request path, %2 = http status code, %3 = http reason phrase, %4 = error description';
    begin
        // Capture, refund and cancel all answer 200 on success. Ref: https://developer.vippsmobilepay.com/api/epayment
        if ResponseMsg.HttpStatusCode() <> 200 then
            Error(APIErr, Path, ResponseMsg.HttpStatusCode(), ResponseMsg.ReasonPhrase(), ErrorDescription(ResponseTxt));

        // Must come before Response Success is set: the caller reads that flag even when this run ends in an error
        case Operation of
            _CaptureTok:
                CheckConfirmedAmount(Path, 'aggregate.capturedAmount.value', RequestAmount, ResponseTxt);
            _RefundTok:
                CheckConfirmedAmount(Path, 'aggregate.refundedAmount.value', RequestAmount, ResponseTxt);
        end;

        Response."Response Success" := true;
    end;

    /// <summary>
    /// Vipps states that the status code alone does not confirm the amount. The aggregate is the running total of the payment,
    /// so after an earlier partial capture or refund this is a lower bound.
    /// </summary>
    local procedure CheckConfirmedAmount(Path: Text; TotalAmountPath: Text; RequestAmount: Decimal; ResponseTxt: Text)
    var
        Json: JsonObject;
        Token: JsonToken;
        TotalAmount: Integer;
        AmountNotConfirmedErr: Label 'Vipps accepted the request %1 for %2, but reports only %3 in total for the payment. Check the payment in the Vipps portal.', Comment = '%1 = request path, %2 = requested amount, %3 = total amount reported by Vipps';
    begin
        if Json.ReadFrom(ResponseTxt) then
            if Json.SelectToken(TotalAmountPath, Token) then
                TotalAmount := Token.AsValue().AsInteger();

        if TotalAmount < GetVippsAmount(RequestAmount) then
            Error(AmountNotConfirmedErr, Path, RequestAmount, TotalAmount / 100);
    end;

    local procedure ErrorDescription(ResponseTxt: Text) Description: Text
    var
        VippsMpResponseHandler: Codeunit "NPR Vipps Mp Response Handler";
        ProblemJson: JsonObject;
    begin
        if not ProblemJson.ReadFrom(ResponseTxt) then
            exit(ResponseTxt);
        if not VippsMpResponseHandler.HttpErrorResponseMessage(ProblemJson, Description) then
            Description := ResponseTxt;
    end;
    #endregion

    #region aux
    local procedure InitClient(VippsSetup: Record "NPR PG Vipps Setup"; IdempotencyKey: Text; var Client: HttpClient)
    var
        VippsMpUtil: Codeunit "NPR Vipps Mp Util";
        Headers: HttpHeaders;
        AccessToken: SecretText;
        AccessTokenErr: Label 'Could not get an access token from Vipps for %1 %2.\\%3', Comment = '%1 = Vipps setup table caption, %2 = payment gateway code, %3 = error message';
    begin
        if not GetAccessToken(VippsSetup, AccessToken) then
            Error(AccessTokenErr, VippsSetup.TableCaption(), VippsSetup.Code, GetLastErrorText());

        VippsMpUtil.InitHttpClient(Client, IsSandbox(VippsSetup));
        Headers := Client.DefaultRequestHeaders();
        Headers.Add('Authorization', SecretStrSubstNo('Bearer %1', AccessToken));
        Headers.Add(VippsMpUtil.HeaderNameClientSubKey(), VippsSetup.GetOcpApimSubscriptionKey());
        Headers.Add(VippsMpUtil.HeaderNameMerchantSerialNo(), VippsSetup."Merchant Serial Number");
        Headers.Add(VippsMpUtil.HeaderNameIdempotencyKey(), IdempotencyKey);
    end;

    [TryFunction]
    procedure TryGetAccessToken(VippsSetup: Record "NPR PG Vipps Setup"; var TokenOut: SecretText)
    var
        AccessTokenAPI: Codeunit "NPR Vipps Mp AccessToken API";
    begin
        Clear(TokenOut);
        // Test the credentials as they are entered now, not a token cached for earlier ones
        AccessTokenAPI.ClearCachedAccessTokens();
        GetAccessToken(VippsSetup, TokenOut);
    end;

    [TryFunction]
    local procedure GetAccessToken(VippsSetup: Record "NPR PG Vipps Setup"; var AccessToken: SecretText)
    var
        AccessTokenAPI: Codeunit "NPR Vipps Mp AccessToken API";
    begin
        VippsSetup.TestField("Merchant Serial Number");
        VippsSetup.TestField("API Client ID");
        VippsSetup.VerifyHasAPIClientSecret();
        VippsSetup.VerifyHasOcpApimSubscriptionKey();

        AccessTokenAPI.GetAccessToken(VippsSetup."Merchant Serial Number", VippsSetup."API Client ID", VippsSetup.GetAPIClientSecret(), VippsSetup.GetOcpApimSubscriptionKey(), IsSandbox(VippsSetup), AccessToken);
    end;

    local procedure IsSandbox(VippsSetup: Record "NPR PG Vipps Setup"): Boolean
    begin
        exit(VippsSetup.Environment = VippsSetup.Environment::Test);
    end;

    local procedure GetCurrencyISOCode(PaymentLineSystemId: Guid): Code[3]
    var
        Currency: Record Currency;
        GLSetup: Record "General Ledger Setup";
        PaymentLine: Record "NPR Magento Payment Line";
        CurrencyCode: Code[10];
        ISOCode: Code[3];
        PaymentLineNotFoundErr: Label 'Payment line %1 of the Vipps request was not found. This is a programming bug.', Comment = '%1 = payment line system id', Locked = true;
        NoISOCodeErr: Label 'Vipps needs the ISO code of currency %1. Fill in %2 on currency %1.', Comment = '%1 = currency code, %2 = ISO Code field caption';
        UnsupportedCurrencyErr: Label 'Vipps accepts payments in NOK, DKK and EUR only. This payment is in currency %1, read as ISO code %2. If that ISO code is wrong, fill in %3 on currency %1, or for the local currency correct %4 in %5.', Comment = '%1 = currency code, %2 = ISO code, %3 = ISO Code field caption, %4 = LCY Code field caption, %5 = General Ledger Setup table caption';
    begin
        if not PaymentLine.GetBySystemId(PaymentLineSystemId) then
            Error(PaymentLineNotFoundErr, PaymentLineSystemId);

        CurrencyCode := PaymentLine.TransactionCurrencyCode(false);
        Currency.SetLoadFields("ISO Code");
        if Currency.Get(CurrencyCode) then
            ISOCode := Currency."ISO Code";
        if (ISOCode = '') and (StrLen(CurrencyCode) = MaxStrLen(ISOCode)) then
            ISOCode := CopyStr(CurrencyCode, 1, MaxStrLen(ISOCode));
        if ISOCode = '' then
            Error(NoISOCodeErr, CurrencyCode, Currency.FieldCaption("ISO Code"));

        if not (ISOCode in ['NOK', 'DKK', 'EUR']) then
            Error(UnsupportedCurrencyErr, CurrencyCode, ISOCode, Currency.FieldCaption("ISO Code"), GLSetup.FieldCaption("LCY Code"), GLSetup.TableCaption());
        exit(ISOCode);
    end;

    local procedure GetVippsAmount(Amount: Decimal): Integer
    begin
        exit(Round(Amount, 0.01) * 100);
    end;
    #endregion

    #region Interface implementation
    procedure Capture(var Request: Record "NPR PG Payment Request"; var Response: Record "NPR PG Payment Response")
    begin
        SendOperation(_CaptureTok, Request, Response);
    end;

    procedure Refund(var Request: Record "NPR PG Payment Request"; var Response: Record "NPR PG Payment Response")
    begin
        SendOperation(_RefundTok, Request, Response);
    end;

    procedure Cancel(var Request: Record "NPR PG Payment Request"; var Response: Record "NPR PG Payment Response")
    begin
        SendOperation(_CancelTok, Request, Response);
    end;

    procedure RunSetupCard(PaymentGatewayCode: Code[10]);
    var
        PGVippsSetup: Record "NPR PG Vipps Setup";
    begin
        if (not PGVippsSetup.Get(PaymentGatewayCode)) then begin
            PGVippsSetup.Init();
            PGVippsSetup.Code := PaymentGatewayCode;
            PGVippsSetup.Insert(true);
            Commit();
        end;

        Page.Run(Page::"NPR PG Vipps Setup Card", PGVippsSetup);
    end;
    #endregion
}
