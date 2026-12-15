#if not BC17 and not BC18 and not BC19 and not BC20 and not BC21 and not BC22
codeunit 6248582 "NPR Spfy Order ApiHelper"
{
    Access = Internal;
    Permissions = tabledata "NPR Spfy Store" = rm;
    TableNo = "NPR Spfy Event Log Entry";
    trigger OnRun()
    var
        ShopifyResponse: JsonToken;
    begin
        Clear(_ShopifyResponse);
        GetOrderDetails(Rec, ShopifyResponse);
        _ShopifyResponse := ShopifyResponse;
    end;

    internal procedure GetOrderDetails(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var ShopifyResponse: JsonToken)
    var
        FulfilmentsArr: JsonArray;
        LineItemsArr: JsonArray;
        ShippingLinesArr: JsonArray;
        HeaderResponse: JsonObject;
        OutStr: OutStream;
        JsonText: Text;
        OrderGID: Text[100];
        Replayed: Boolean;
        WrongJSONFormatErr: Label 'Unable to serialize Shopify JSON response.';
        ReturnOrderEntryErr: Label 'A %1 log entry reached the order details fetch, but returns and refunds are imported by the refund engine. This is a programming bug.', Locked = true;
    begin
        if SpfyEventLogEntry.IsRefundEngineEntry() then
            Error(ReturnOrderEntryErr, Format(SpfyEventLogEntry."Document Type"));

        OrderGID := 'gid://shopify/Order/' + SpfyEventLogEntry."Shopify ID";

        if not _HasExternalCache then
            _FulfillmentCache.ClearCache();
        Replayed := TryReplayOrderData(SpfyEventLogEntry, ShopifyResponse);
        if not Replayed then begin
            if not TryGetOrderDetails(OrderGID, SpfyEventLogEntry, LineItemsArr, HeaderResponse, FulfilmentsArr, ShippingLinesArr, _FulfillmentCache) then
                Error(GetLastErrorText());

            ShopifyResponse := BuildUnifiedOrderJson(HeaderResponse, LineItemsArr, FulfilmentsArr, ShippingLinesArr);
        end;

        if ShouldSkipEcommerceDocumentImport(SpfyEventLogEntry, ShopifyResponse) then
            Error(GetLastErrorText());
        // Before the entry is written, so its lock is not held while the payment provider answers; the stored order data keeps the cards.
        LookUpNewPaymentCards(SpfyEventLogEntry, ShopifyResponse);
        if Replayed then
            exit;
        SpfyEventLogEntry.CalcFields("Order Data");
        if SpfyEventLogEntry."Order Data".HasValue() then
            Clear(SpfyEventLogEntry."Order Data");
        if not ShopifyResponse.WriteTo(JsonText) then
            Error(WrongJSONFormatErr);
        SpfyEventLogEntry."Order Data".CreateOutStream(OutStr, TextEncoding::UTF8);
        ShopifyResponse.WriteTo(OutStr);
        SpfyEventLogEntry.Modify();
    end;

    internal procedure GetResponse() ShopifyResponse: JsonToken;
    begin
        exit(_ShopifyResponse);
    end;

    internal procedure SetFulfillmentCache(var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        _FulfillmentCache := FulfillmentCache;
        _HasExternalCache := true;
    end;

    internal procedure GetFulfillmentCache(var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        FulfillmentCache := _FulfillmentCache;
    end;

    internal procedure CacheFulfillment(FulfilmentResponseArr: JsonArray; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    begin
        ClearLastError();
        exit(TryCacheFulfillment(FulfilmentResponseArr, FulfillmentCache));
    end;

    internal procedure BuildFulfillmentCacheFromOrderJson(OrderResponse: JsonToken; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache") HasGiftCard: Boolean
    var
        LineItemsToken: JsonToken;
        FulfillmentsToken: JsonToken;
    begin
        FulfillmentCache.ClearCache();
        if OrderResponse.SelectToken('data.order.fulfillments', FulfillmentsToken) and FulfillmentsToken.IsArray() then
            if not TryCacheFulfillment(FulfillmentsToken.AsArray(), FulfillmentCache) then
                Error(GetLastErrorText());
        if OrderResponse.SelectToken('data.order.lineItems', LineItemsToken) and LineItemsToken.IsArray() then
            HasGiftCard := FindAndCacheGiftCards(LineItemsToken.AsArray(), FulfillmentCache);
    end;

    local procedure TryReplayOrderData(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var ShopifyResponse: JsonToken): Boolean
    var
        InStr: InStream;
        OrderObject: JsonObject;
    begin
        SpfyEventLogEntry.CalcFields("Order Data");
        if not SpfyEventLogEntry."Order Data".HasValue() then
            exit(false);

        SpfyEventLogEntry."Order Data".CreateInStream(InStr, TextEncoding::UTF8);
        if not ShopifyResponse.ReadFrom(InStr) then
            exit(false);

        ClearLastError();
        if BuildFulfillmentCacheFromOrderJson(ShopifyResponse, _FulfillmentCache) then begin
            _FulfillmentCache.ClearCache();
            exit(false);
        end;

        OrderObject := ShopifyResponse.AsObject();
        if HandleAnonymizedCustomerOrder(OrderObject, SpfyEventLogEntry) then
            Error(GetLastErrorText());
        if not ValidateTransactions(OrderObject) then
            Error(GetLastErrorText());

        exit(true);
    end;

    local procedure BuildUnifiedOrderJson(HeaderResponse: JsonObject; LineItemsArr: JsonArray; FulfilmentsArr: JsonArray; ShippingLinesArr: JsonArray): JsonToken
    var
        RootObj: JsonObject;
        DataObj: JsonObject;
        OrderObj: JsonObject;
        DataToken: JsonToken;
        OrderToken: JsonToken;
        MissingDataLbl: Label 'Invalid Shopify response: missing "data" node.', Locked = true;
        MissingOrderLbl: Label 'Invalid Shopify response: missing "data.order" node.', Locked = true;
    begin
        if not HeaderResponse.Get('data', DataToken) then
            Error(MissingDataLbl);
        DataObj := DataToken.AsObject();
        if not DataObj.Get('order', OrderToken) then
            Error(MissingOrderLbl);

        OrderObj := OrderToken.AsObject();
        OrderObj.Add('lineItems', LineItemsArr);
        OrderObj.Add('fulfillments', FulfilmentsArr);
        OrderObj.Add('shippingLines', ShippingLinesArr);
        Clear(DataObj);
        DataObj.Add('order', OrderObj);

        Clear(RootObj);
        RootObj.Add('data', DataObj);
        exit(RootObj.AsToken());
    end;

    local procedure TryGetOrderDetails(OrderGID: Text[100]; var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var LineItemsArr: JsonArray; var HeaderResponse: JsonObject; var FulfilmentsArr: JsonArray; var ShippingLinesArr: JsonArray; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        HeaderRequest: Label 'query GetHeader($OrderId: ID!) { order(id: $OrderId) { id taxesIncluded displayFinancialStatus createdAt reservationToken: metafield(namespace: "np-ticket", key: "reservation_token") { value } lineItemsData: metafield(namespace: "np-ticket", key: "line_items_data") { value } customAttributes { key value } email phone note sourceName customer{id firstName lastName defaultEmailAddress{emailAddress} defaultPhoneNumber{phoneNumber} defaultAddress{phone}} billingAddress { firstName lastName company countryCodeV2 zip address1 address2 city } shippingAddress { firstName lastName company address1 address2 zip city countryCodeV2 phone } name number note sourceName createdAt closedAt cancelledAt totalPriceSet { presentmentMoney { amount } shopMoney { amount } } currentTotalPriceSet { presentmentMoney { amount } shopMoney { amount } } currencyCode presentmentCurrencyCode capturable transactions(first: 250) { id kind status amountSet { presentmentMoney { amount currencyCode } shopMoney { amount currencyCode } } authorizationCode authorizationExpiresAt processedAt createdAt gateway multiCapturable parentTransaction { id kind } paymentId processedAt status totalUnsettledSet { presentmentMoney { amount currencyCode } shopMoney { amount currencyCode } } paymentDetails { ... on CardPaymentDetails { avsResultCode bin company expirationMonth expirationYear name number paymentMethodName wallet } ... on LocalPaymentMethodsPaymentDetails { paymentDescriptor paymentMethodName } } receiptJson } } }', Locked = true;
        ItemLinesRequest: Label 'query GetOrderLines($OrderId: ID!, $afterCursor:String) { order(id: $OrderId) { lineItems(after:$afterCursor, first: 50) { pageInfo { hasNextPage endCursor } edges { node { id sku  taxLines{ratePercentage priceSet{presentmentMoney{amount}}} originalUnitPriceSet { presentmentMoney { amount } shopMoney { amount } } customAttributes {key value} isGiftCard product {id productType} name title variant{id price inventoryItem{id}} quantity variantTitle unfulfilledQuantity currentQuantity nonFulfillableQuantity discountAllocations { allocatedAmountSet { presentmentMoney { amount } } } } } } } }', Locked = true;
        ShippingLinesRequest: Label 'query GetShippingLines($OrderId: ID!, $afterCursor:String) { order(id: $OrderId) { shippingLines(first: 10, after:$afterCursor) { pageInfo { endCursor hasNextPage } edges { node { id code title taxLines{ratePercentage priceSet{presentmentMoney{amount}}} discountAllocations { allocatedAmountSet { presentmentMoney { amount } } } code originalPriceSet { presentmentMoney { amount } } } } } } }', Locked = true;
    begin
        if not TryGetOrderLines(OrderGID, SpfyEventLogEntry."Store Code", 'lineItems', ItemLinesRequest, LineItemsArr) then
            exit(false);

        if not TryGetOrderHeader(OrderGID, SpfyEventLogEntry."Store Code", HeaderRequest, HeaderResponse) then
            exit(false)
        else
            if HandleAnonymizedCustomerOrder(HeaderResponse, SpfyEventLogEntry) then
                exit(false);

        if not ValidateTransactions(HeaderResponse) then
            exit(false);

        if not TryGetAndCacheFulfilments(OrderGID, SpfyEventLogEntry, FulfilmentsArr, FulfillmentCache) then
            exit(false);

        if FindAndCacheGiftCards(LineItemsArr, FulfillmentCache) then
            if not CheckIfGiftCardsReady(SpfyEventLogEntry."Document Status", TempSpfyFulfillmentBuffer, FulfillmentCache) then
                PostponeProcessing(SpfyEventLogEntry)
            else
                if not TryGetOrderGiftCards(OrderGID, SpfyEventLogEntry."Store Code", TempSpfyFulfillmentBuffer, FulfillmentCache) then
                    exit(false);

        exit(TryGetOrderLines(OrderGID, SpfyEventLogEntry."Store Code", 'shippingLines', ShippingLinesRequest, ShippingLinesArr));
    end;

    local procedure HandleAnonymizedCustomerOrder(HeaderResponse: JsonObject; SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"): Boolean
    var
        EcomSalesDocImport: Codeunit "NPR Spfy Ecom Sales Doc Import";
        OrderToken: JsonToken;
        AnonymizedCustomerOrderErr: Label 'The order is for an anonymous customer. If the order has not yet been posted, the system has deleted it. Further processing has been skipped.';
    begin
        HeaderResponse.SelectToken('data.order', OrderToken);
        if not OrderMgt.IsAnonymizedCustomerOrder(JsonHelper.GetJText(OrderToken, 'customer.firstName', false), JsonHelper.GetJText(OrderToken, 'customer.lastName', false)) then
            exit(false);
        EcomSalesDocImport.DeleteDocument(SpfyEventLogEntry);
        if not SetLastErrorMessage(AnonymizedCustomerOrderErr) then;
        exit(true);
    end;

    [TryFunction]
    local procedure SetLastErrorMessage(Input: Text)
    begin
        Error(input);
    end;

    local procedure PostponeProcessing(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        JobQueueManagement: Codeunit "NPR Job Queue Management";
    begin
        SpfyEventLogEntry.Postponed := true;
        SpfyEventLogEntry."Not Before Date-Time" := CurrentDateTime + JobQueueManagement.MinutesToDuration(5);
        SpfyEventLogEntry."Last Error Message" := CopyStr(GetLastErrorText(), 1, MaxStrLen(SpfyEventLogEntry."Last Error Message"));
    end;

    local procedure TryGetAndCacheFulfilments(OrderGID: Text[100]; SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; var Result: JsonArray; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    begin
        //don't check for canceled orders
        Clear(Result);
        ClearLastError();
        if SpfyEventLogEntry."Document Status" <> SpfyEventLogEntry."Document Status"::Cancelled then begin
            if not TryGetOrderFulfilments(OrderGID, SpfyEventLogEntry."Store Code", Result) then
                exit(false);
            exit(TryCacheFulfillment(Result, FulfillmentCache));
        end;
        exit(true);
    end;

    [TryFunction]
    local procedure TryGetOrderGiftCards(OrderGID: Text[100]; StoreCode: Code[20]; var TempTempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        ClearLastError();
        ProcessGiftCardLines(TempTempSpfyFulfillmentBuffer, OrderGID, StoreCode, FulfillmentCache);
    end;

    [TryFunction]
    local procedure CheckIfGiftCardsReady(OrderStatus: Enum "NPR SpfyAPIDocumentStatus"; var TempTempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        NoGiftCardsErr: Label 'No gift cards found in the Fulfillments';
        VouchersNotReadyErr: Label 'The order cannot be processed yet because not all gift cards are fulfilled in Shopify.';
    begin
        ClearLastError();
        if not FulfillmentCache.GetOrderLines(TempTempSpfyFulfillmentBuffer, true) then
            Error(NoGiftCardsErr);

        //in closed they are All fulfilled
        if OrderStatus = OrderStatus::Open then
            if not FulfillmentCache.AllFulfilled() then
                Error(VouchersNotReadyErr);
    end;

    local procedure ProcessGiftCardLines(var TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; OrderGID: Text[100]; StoreCode: Code[20]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        if TempSpfyFulfillmentBuffer.FindSet() then
            repeat
                GetGiftCard(TempSpfyFulfillmentBuffer."Order Line ID", TempSpfyFulfillmentBuffer."Initial Amount", TempSpfyFulfillmentBuffer."Created At", OrderGID, StoreCode, TempSpfyFulfillmentBuffer.Email, FulfillmentCache);
            until TempSpfyFulfillmentBuffer.Next() = 0;
    end;

    local procedure GetGiftCard(GCOrderLineId: Text[30]; InitialAmt: Decimal; CreatedAt: DateTime; OrderGID: Text[100]; StoreCode: Code[20]; CustEmail: Text; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        GiftCardsArr: JsonArray;
        Cursor: Text;
        HasNext: Boolean;
        FetchedAll: Boolean;
        NoGiftCardErr: Label 'No gift cards found for order %1', Comment = '%1=Shopify Order Id';
    begin
        ClearLastError();
        SpfyCommunicationHandler.InitializePagingState(Cursor, HasNext);
        repeat
            Clear(GiftCardsArr);
            if not MakeGiftCardsRequest(GiftCardsArr, HasNext, Cursor, InitialAmt, CreatedAt, StoreCode, CustEmail) then
                Error(GetLastErrorText());
            if GiftCardsArr.Count = 0 then
                Error(NoGiftCardErr, GetNumericId(OrderGID));
            FetchedAll := CacheGiftCardDetailsForOrder(GCOrderLineId, OrderGID, GiftCardsArr, FulfillmentCache);
        until (not HasNext) or FetchedAll;
    end;

    local procedure CacheGiftCardDetailsForOrder(GCOrderLineId: Text[30]; OrderGID: Text[100]; GiftCardsArr: JsonArray; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        GiftNode: JsonToken;
        ExpectedCount: Integer;
        FoundCount: Integer;
        GiftCardGID: Text;
        LastCharacters: Text;
        NoMatchingGiftCardsErr: Label 'Unable to find the expected gift card(s) for Shopify Order Line %1 (Shopify Order %2).', Comment = '%1 = GCOrderLineId; %2 = OrderGID';
    begin
        ExpectedCount := FulfillmentCache.GetExpectedGiftCardCount(GCOrderLineId);
        foreach GiftNode in GiftCardsArr do
            if (JsonHelper.GetJText(GiftNode, 'node.order.id', false) = OrderGID) then begin
                GiftCardGID := JsonHelper.GetJText(GiftNode, 'node.id', true);
                LastCharacters := JsonHelper.GetJText(GiftNode, 'node.lastCharacters', true);
                FulfillmentCache.AddGiftCardDetails(GCOrderLineId, GiftCardGID, LastCharacters);
                FoundCount += 1;
                if FoundCount >= ExpectedCount then
                    exit(true);
            end;
        Error(NoMatchingGiftCardsErr, GCOrderLineId, OrderGID);
    end;

    [TryFunction]
    local procedure MakeGiftCardsRequest(var GiftCardsArr: JsonArray; var HasNext: Boolean; var Cursor: Text; InitialAmt: Decimal; CreatedAt: DateTime; StoreCode: Code[20]; CustEmail: Text)
    var
        NcTask: Record "NPR Nc Task";
        Response: JsonToken;
        ResponseBody: JsonToken;
        DateTimeSingleQ: Text;
        GiftCardRequest: Label 'query giftCards($afterCursor:String,$queryFilters:String){giftCards(first:100,after:$afterCursor,query:$queryFilters,sortKey: CREATED_AT){pageInfo{hasNextPage endCursor}edges{node{id createdAt updatedAt order{id email} initialValue{amount} lastCharacters maskedCode note recipientAttributes{sendNotificationAt message recipient{id}}}}}}', Locked = true;
    begin
        HasNext := false;
        ClearLastError();
        DateTimeSingleQ := SingleQuotes(Format(GiftCardSearchLowerBound(CreatedAt), 0, 9));
        CreateRequestForList(NcTask, Cursor, StoreCode, GiftCardRequest, StrSubstNo('created_at:>=%1 AND initial_value:%2 AND %3', DateTimeSingleQ, InitialAmt, CustEmail));
        if not SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(NcTask, false, Response) then
            Error(GetLastErrorText());
        Cursor := JsonHelper.GetJText(Response, 'data.giftCards.pageInfo.endCursor', false);
        HasNext := JsonHelper.GetJBoolean(Response, 'data.giftCards.pageInfo.hasNextPage', true);
        Response.SelectToken('data.giftCards.edges', ResponseBody);
        GiftCardsArr := ResponseBody.AsArray();
    end;

    [TryFunction]
    local procedure TryGetOrderHeader(OrderGID: Text[100]; ShopifyStoreCode: Code[20]; HeaderRequest: Text; var Result: JsonObject)
    var
        NcTask: Record "NPR Nc Task";
        HeaderResponse: JsonToken;
    begin
        ClearLastError();
        Clear(Result);
        SpfyCommunicationHandler.CreateGraphQLRequestWithOrderIdFilter(NcTask, '', ShopifyStoreCode, HeaderRequest, OrderGID, false);
        if not SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(NcTask, false, HeaderResponse) then
            Error(GetLastErrorText());

        Result := HeaderResponse.AsObject();
    end;

    local procedure ValidateTransactions(Response: JsonObject): Boolean
    var
        SpfyCapturePayment: Codeunit "NPR Spfy Capture Payment";
        PaymentLinesJsonToken: JsonToken;
        PaymentLineJsonToken: JsonToken;
        ShopifyTransactionKind: Text;
        AuthTxt: label 'Authorization', locked = true;
        NoArrayErr: Label 'The %1 property is not an array.', Locked = true;
        SaleTxt: Label 'Sale', locked = true;
        TransactionsErr: Label 'There are no successful transactions of type %1 or %2', Comment = '%1=Authorization;%2=Sale', Locked = true;
    begin
        PaymentLinesJsonToken := JsonHelper.GetJsonToken(Response.AsToken(), 'data.order.transactions');
        if (not PaymentLinesJsonToken.IsArray()) then
            Error(NoArrayErr, 'data.order.transactions');

        foreach PaymentLineJsonToken in PaymentLinesJsonToken.AsArray() do
            if JsonHelper.GetJText(PaymentLineJsonToken, 'status', true).ToUpper() = 'SUCCESS' then begin
                ShopifyTransactionKind := JsonHelper.GetJText(PaymentLineJsonToken, 'kind', false).ToUpper();
                if SpfyCapturePayment.IsAuthorizationTransaction(ShopifyTransactionKind) or SpfyCapturePayment.IsSaleTransaction(ShopifyTransactionKind) then
                    exit(true);
            end;
        Error(TransactionsErr, AuthTxt, SaleTxt);
    end;

    [TryFunction]
    local procedure TryGetOrderLines(OrderGID: Text[100]; StoreCode: Code[20]; PropertyName: Text; RequestText: Text; var FullResults: JsonArray)
    var
        NcTask: Record "NPR Nc Task";
        Results: JsonArray;
        ResponseBody: JsonToken;
        ResultToken: JsonToken;
        Cursor: Text;
        HasNext: Boolean;
    begin
        ClearLastError();
        Clear(FullResults);
        SpfyCommunicationHandler.InitializePagingState(Cursor, HasNext);
        repeat
            Clear(NcTask);
            SpfyCommunicationHandler.CreateGraphQLRequestWithOrderIdFilter(NcTask, Cursor, StoreCode, RequestText, OrderGID, true);
            if not SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(NcTask, false, ResponseBody) then
                Error(GetLastErrorText());
            if not Parse(ResponseBody, PropertyName, Results, HasNext, Cursor, true) then
                Error(GetLastErrorText());
        until not HasNext;
        foreach ResultToken in Results do
            FullResults.Add(ResultToken);
    end;

    [TryFunction]
    local procedure TryGetOrderFulfilments(OrderGID: Text[100]; ShopifyStoreCode: Code[20]; var FullResults: JsonArray)
    var
        NcTask: Record "NPR Nc Task";
        FulfillmentByIds: Dictionary of [Text, JsonObject];
        FulfilmentArr: JsonArray;
        Results: JsonArray;
        FulfilmentJToken: JsonToken;
        ResponseBody: JsonToken;
        FulfillmentIdGID: Text;
        LinesArr: JsonArray;
        FulfillmentObj: JsonObject;
        FulfilmentRequest: Label 'query GetFulfilments($OrderId: ID!) { order(id: $OrderId) { fulfillmentsCount { count } fulfillments { createdAt order{id email} updatedAt displayStatus status id } } }', Locked = true;
        MissingFulfilmentsErr: Label 'Shopify did not return the fulfillments of order %1, so the quantities to ship cannot be determined.', Comment = '%1 = Shopify order ID';
    begin
        Clear(FullResults);
        Clear(NcTask);
        Clear(FulfilmentArr);
        Clear(FulfillmentByIds);
        ClearLastError();
        SpfyCommunicationHandler.CreateGraphQLRequestWithOrderIdFilter(NcTask, '', ShopifyStoreCode, FulfilmentRequest, OrderGID, false);
        if not SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(NcTask, false, ResponseBody) then
            Error(GetLastErrorText());

        // "order(id:)" is nullable, so an absent "fulfillments" node is not the same thing as an empty one: the order
        // may genuinely have none ("fulfillments": [] with count 0), or the GID may not have resolved at all
        // ("order": null), which still arrives as HTTP 200. The legacy importer cannot hit the second case, because
        // there the fulfillments come inside the order payload itself.
        if not ResponseBody.SelectToken('data.order.fulfillments', FulfilmentJToken) then
            Error(MissingFulfilmentsErr, OrderGID);
        if not FulfilmentJToken.IsArray() then
            Error(MissingFulfilmentsErr, OrderGID);
        FulfilmentArr := FulfilmentJToken.AsArray();
        // "fulfillments" is a plain list with a "first" truncation argument, not a paginated connection, so there is no
        // hasNextPage to detect a short result. Compare against the order's own count instead - and require the count,
        // allowing only zero, because that is what separates the two cases above. A silenced guard leaves an empty
        // cache, which makes every line look unfulfilled and zeroes the item quantities to post. The closed order is
        // then left unposted while its entry is marked Processed, or, if it has a shipping fee, only the fee is posted
        // and the rest of the order is deleted when "Delete After Final Post" is on.
        CheckFulfilmentsNotTruncated(ResponseBody, FulfilmentArr, OrderGID);
        if FulfilmentArr.Count() = 0 then
            exit;
        foreach FulfilmentJToken in FulfilmentArr do begin
            Clear(Results);
            Clear(FulfillmentObj);
            AddFulfilmentInfo(FulfillmentObj, FulfilmentJToken);
            FulfillmentIdGID := JsonHelper.GetJText(FulfilmentJToken, 'id', true);
            if not FulfillmentByIds.ContainsKey(FulfillmentIdGID) then
                FulfillmentByIds.Add(FulfillmentIdGID, FulfillmentObj);
        end;
        foreach FulfillmentIdGID in FulfillmentByIds.Keys() do begin
            Clear(LinesArr);
            FulfillmentByIds.Get(FulfillmentIdGID, FulfillmentObj);
            // The line items are paged with one request per fulfillment, so only fetch them where they can matter:
            // TryCacheFulfillment contributes fulfilled quantities from successful fulfillments only, and ignores the
            // rest. Paging a cancelled fulfillment costs a request per fulfillment on every attempt and changes nothing.
            if FulfilmentSucceeded(FulfillmentObj) then
                GetFulfillmentLineItemsByFulfillmentId(ShopifyStoreCode, FulfillmentIdGID, LinesArr);
            FulfillmentObj.Add('fulfillmentLineItems', LinesArr);
            FulfillmentByIds.Set(FulfillmentIdGID, FulfillmentObj);
        end;

        foreach FulfillmentIdGID in FulfillmentByIds.Keys() do begin
            FulfillmentByIds.Get(FulfillmentIdGID, FulfillmentObj);
            FullResults.Add(FulfillmentObj);
        end;
    end;

    internal procedure CheckFulfilmentsNotTruncated(ResponseBody: JsonToken; FulfilmentArr: JsonArray; OrderGID: Text)
    var
        ExpectedFulfilmentCount: Integer;
        TruncatedFulfilmentsErr: Label 'Shopify returned only %1 of the %2 fulfillments registered on the order, so the quantities to ship cannot be determined reliably.', Comment = '%1 = number of fulfillments received, %2 = number of fulfillments the order has in Shopify';
    begin
        ExpectedFulfilmentCount := JsonHelper.GetJInteger(ResponseBody, 'data.order.fulfillmentsCount.count', true, true);
        if FulfilmentArr.Count() < ExpectedFulfilmentCount then
            Error(TruncatedFulfilmentsErr, FulfilmentArr.Count(), ExpectedFulfilmentCount);
    end;

    /// <summary>
    /// Reads the status off a fulfillment node the way TryCacheFulfillment does, so the two never disagree about which
    /// fulfillments count.
    /// </summary>
    internal procedure FulfilmentSucceeded(FulfillmentObj: JsonObject): Boolean
    begin
        exit(JsonHelper.GetJText(FulfillmentObj.AsToken(), 'status', false).ToLower() = 'success');
    end;

    local procedure GetFulfillmentLineItemsByFulfillmentId(ShopifyStoreCode: Code[20]; FulfillmentGID: Text; var OutLineItemsEdges: JsonArray)
    var
        NcTask: Record "NPR Nc Task";
        ResponseBody: JsonToken;
        Cursor: Text;
        HasNext: Boolean;
        Results: JsonArray;
        LinesRequest: Label 'query GetFulfilmentLines($OrderId: ID!, $afterCursor: String) { fulfillment(id: $OrderId) { fulfillmentLineItems(first: 50, after: $afterCursor) { pageInfo { hasNextPage endCursor } edges { node { id quantity lineItem { id currentQuantity variant{price} unfulfilledQuantity nonFulfillableQuantity isGiftCard originalUnitPriceSet{presentmentMoney{amount}} } } } } } }', Locked = true;
    begin
        Clear(OutLineItemsEdges);
        SpfyCommunicationHandler.InitializePagingState(Cursor, HasNext);
        repeat
            Clear(NcTask);
            SpfyCommunicationHandler.CreateGraphQLRequestWithOrderIdFilter(NcTask, Cursor, ShopifyStoreCode, LinesRequest, FulfillmentGID, true);
            if not SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(NcTask, false, ResponseBody) then
                Error(GetLastErrorText());
            Clear(Results);
            if not Parse(ResponseBody, 'data.fulfillment.fulfillmentLineItems', Results, HasNext, Cursor, false) then
                Error(GetLastErrorText());
            AppendJsonArray(OutLineItemsEdges, Results);
        until not HasNext;
    end;

    local procedure AppendJsonArray(var Target: JsonArray; Source: JsonArray)
    var
        Token: JsonToken;
    begin
        foreach Token in Source do
            Target.Add(token);
    end;

    local procedure AddFulfilmentInfo(var TargetObj: JsonObject; FJToken: JsonToken)
    begin
        Clear(TargetObj);
        TargetObj.Add('id', JsonHelper.GetJText(FJToken, 'id', false));
        TargetObj.Add('status', JsonHelper.GetJText(FJToken, 'status', false));
        TargetObj.Add('displayStatus', JsonHelper.GetJText(FJToken, 'displayStatus', false));
        TargetObj.Add('createdAt', JsonHelper.GetJDT(FJToken, 'createdAt', false));
        TargetObj.Add('updatedAt', JsonHelper.GetJDT(FJToken, 'updatedAt', false));
        TargetObj.Add('orderId', JsonHelper.GetJText(FJToken, 'order.id', false));
        TargetObj.Add('email', JsonHelper.GetJText(FJToken, 'order.email', false));
    end;

    [TryFunction]
    procedure Parse(Response: JsonToken; PropertyName: Text; var Results: JsonArray; var HasNext: Boolean; var Cursor: Text; IncludeOrderPath: Boolean)
    var
        EdgesArr: JsonArray;
        LinesJObj: JsonObject;
        EdgeJToken: JsonToken;
        EdgesJToken: JsonToken;
        LinesJToken: JsonToken;
        PageInfo: JsonToken;
        WrongJSONFormatErr: Label 'Invalid JSON format passed to the procedure, this is a programming issue.';
    begin
        HasNext := false;
        if not Response.SelectToken(SetPath(PropertyName, IncludeOrderPath), LinesJToken) then
            Error(WrongJSONFormatErr);

        LinesJObj := LinesJToken.AsObject();
        if LinesJObj.SelectToken('pageInfo', PageInfo) then begin
            HasNext := JsonHelper.GetJBoolean(PageInfo, 'hasNextPage', true);
            Cursor := JsonHelper.GetJText(PageInfo, 'endCursor', false);
        end;

        if LinesJObj.SelectToken('edges', EdgesJToken) then begin
            EdgesArr := EdgesJToken.AsArray();
            foreach EdgeJToken in EdgesArr do begin
                Results.Add(EdgeJToken);
            end;
        end;
    end;

    local procedure CacheGiftCardOrderLine(OrderLine: JsonToken; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        OrderLineId: Text[30];
    begin
        OrderLineId := GetNumericId(JsonHelper.GetJText(OrderLine, 'id', false));
        if not FulfillmentCache.GetLineFromCache(OrderLineId, TempSpfyFulfillmentBuffer) then begin
            TempSpfyFulfillmentBuffer.Init();
            MapFulfillmentSharedFields(TempSpfyFulfillmentBuffer, OrderLine, OrderLineId, FulfillmentCache);
            TempSpfyFulfillmentBuffer.Insert();
        end;
        if not TempSpfyFulfillmentBuffer.IsEmpty() then
            FulfillmentCache.CacheLine(TempSpfyFulfillmentBuffer);
    end;

    local procedure MapFulfillmentSharedFields(var TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary; OrderLine: JsonToken; OrderLineId: Text[30]; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    begin
        TempSpfyFulfillmentBuffer."Order Line ID" := OrderLineId;
        TempSpfyFulfillmentBuffer."Entry No." := FulfillmentCache.GetLastFulfillmentEntryNo() + 1;
        TempSpfyFulfillmentBuffer."Gift Card" := JsonHelper.GetJBoolean(OrderLine, 'isGiftCard', false);
        if TempSpfyFulfillmentBuffer."Gift Card" then
            TempSpfyFulfillmentBuffer."Initial Amount" := JsonHelper.GetJDecimal(OrderLine, 'variant.price', true)
        else
            TempSpfyFulfillmentBuffer."Initial Amount" := JsonHelper.GetJDecimal(OrderLine, 'originalUnitPriceSet.presentmentMoney.amount', true);

        TempSpfyFulfillmentBuffer."Fulfillable Quantity" := LineOpenQuantity(OrderLine);
    end;

    local procedure SetPath(PropertyName: Text; IncludeOrderPath: Boolean) Path: Text
    begin
        if IncludeOrderPath then
            Path := 'data.order.' + PropertyName
        else
            Path := PropertyName;
        exit(Path);
    end;

    [TryFunction]
    internal procedure GetOrderList(var HasNext: Boolean; var ShopifyResponse: JsonToken; ShopifyStore: Record "NPR Spfy Store"; var OrdersArr: JsonArray; var Cursor: Text; QueryFilters: Text)
    var
        NcTask: Record "NPR Nc Task";
        ResponseBody: JsonToken;
        OrderListRequest: Label 'query ($queryFilters: String!, $afterCursor: String) { orders(first: 100, after: $afterCursor, query: $queryFilters, sortKey:UPDATED_AT) { edges { node { id email number displayFinancialStatus createdAt closedAt updatedAt cancelledAt sourceName name tags customer { firstName lastName } currentTotalPriceSet { presentmentMoney { amount } shopMoney { amount } } presentmentCurrencyCode currencyCode } } pageInfo { endCursor hasNextPage } } }', Locked = true;
    begin
        HasNext := false;
        Clear(OrdersArr);
        ClearLastError();
        CreateRequestForList(NcTask, Cursor, ShopifyStore.Code, OrderListRequest, QueryFilters);
        if not SpfyCommunicationHandler.ExecuteShopifyGraphQLRequest(NcTask, false, ShopifyResponse) then
            Error(GetLastErrorText());
        Cursor := JsonHelper.GetJText(ShopifyResponse, 'data.orders.pageInfo.endCursor', false);
        HasNext := JsonHelper.GetJBoolean(ShopifyResponse, 'data.orders.pageInfo.hasNextPage', true);
        ShopifyResponse.SelectToken('data.orders.edges', ResponseBody);
        OrdersArr := ResponseBody.AsArray();
    end;

    // The Shopify Admin API has no top-level returns query, so we poll orders updated since the marker and read their closed returns
    // (orders filtered by updated_at; the inner returns connection filters status:CLOSED). A return_status pre-filter could optimize this later.
    [TryFunction]
    internal procedure GetReturnList(var HasNext: Boolean; var ShopifyResponse: JsonToken; ShopifyStore: Record "NPR Spfy Store"; var OrdersArr: JsonArray; var Cursor: Text; QueryFilters: Text)
    var
        ReturnListRequest: Label 'query ($queryFilters: String!, $afterCursor: String) { orders(first: 100, after: $afterCursor, query: $queryFilters, sortKey:UPDATED_AT) { edges { node { id updatedAt returns(first: 10, query: "status:CLOSED") { edges { node { id name status createdAt closedAt } } pageInfo { endCursor hasNextPage } } } } pageInfo { endCursor hasNextPage } } }', Locked = true;
    begin
        GetOrderListPage(ReturnListRequest, HasNext, ShopifyResponse, ShopifyStore, OrdersArr, Cursor, QueryFilters);
    end;

    /// <summary>
    /// The return list plus each order's refunds, for both engines, which also import refunds made without a return.
    /// </summary>
    [TryFunction]
    internal procedure GetReturnAndRefundList(var HasNext: Boolean; var ShopifyResponse: JsonToken; ShopifyStore: Record "NPR Spfy Store"; var OrdersArr: JsonArray; var Cursor: Text; QueryFilters: Text)
    var
        SpfyRefundMgt: Codeunit "NPR Spfy Refund Mgt.";
        ReturnAndRefundListRequest: Label 'query ($queryFilters: String!, $afterCursor: String) { orders(first: 100, after: $afterCursor, query: $queryFilters, sortKey:UPDATED_AT) { edges { node { id name sourceName updatedAt returns(first: 10, query: "status:CLOSED") { edges { node { id name status createdAt closedAt } } pageInfo { endCursor hasNextPage } } refunds(first: %1) { id createdAt return { id } } } } pageInfo { endCursor hasNextPage } } }', Locked = true;
    begin
        GetOrderListPage(StrSubstNo(ReturnAndRefundListRequest, SpfyRefundMgt.RefundListSize()), HasNext, ShopifyResponse, ShopifyStore, OrdersArr, Cursor, QueryFilters);
    end;

    local procedure GetOrderListPage(RequestText: Text; var HasNext: Boolean; var ShopifyResponse: JsonToken; ShopifyStore: Record "NPR Spfy Store"; var OrdersArr: JsonArray; var Cursor: Text; QueryFilters: Text)
    var
        NcTask: Record "NPR Nc Task";
        ResponseBody: JsonToken;
    begin
        HasNext := false;
        Clear(OrdersArr);
        ClearLastError();
        CreateRequestForList(NcTask, Cursor, ShopifyStore.Code, RequestText, QueryFilters);
        if not GetGraphQLClient().ExecuteRequest(NcTask, false, ShopifyResponse) then
            Error(GetLastErrorText());
        Cursor := JsonHelper.GetJText(ShopifyResponse, 'data.orders.pageInfo.endCursor', false);
        HasNext := JsonHelper.GetJBoolean(ShopifyResponse, 'data.orders.pageInfo.hasNextPage', true);
        ShopifyResponse.SelectToken('data.orders.edges', ResponseBody);
        OrdersArr := ResponseBody.AsArray();
    end;

    [TryFunction]
    internal procedure GetOrderReturns(ShopifyStore: Record "NPR Spfy Store"; OrderGID: Text; var Cursor: Text; var HasNext: Boolean; var ReturnsArr: JsonArray)
    var
        NcTask: Record "NPR Nc Task";
        ShopifyResponse: JsonToken;
        ResponseBody: JsonToken;
        OrderReturnsRequest: Label 'query ($OrderId: ID!, $afterCursor: String) { order(id: $OrderId) { returns(first: 10, after: $afterCursor, query: "status:CLOSED") { edges { node { id name status createdAt closedAt } } pageInfo { endCursor hasNextPage } } } }', Locked = true;
    begin
        HasNext := false;
        Clear(ReturnsArr);
        ClearLastError();
        SpfyCommunicationHandler.CreateGraphQLRequestWithOrderIdFilter(NcTask, Cursor, ShopifyStore.Code, OrderReturnsRequest, OrderGID, true);
        if not GetGraphQLClient().ExecuteRequest(NcTask, false, ShopifyResponse) then
            Error(GetLastErrorText());
        Cursor := JsonHelper.GetJText(ShopifyResponse, 'data.order.returns.pageInfo.endCursor', false);
        HasNext := JsonHelper.GetJBoolean(ShopifyResponse, 'data.order.returns.pageInfo.hasNextPage', false);
        ShopifyResponse.SelectToken('data.order.returns.edges', ResponseBody);
        ReturnsArr := ResponseBody.AsArray();
    end;

    local procedure FindAndCacheGiftCards(ItemLineResponseArr: JsonArray; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache"): Boolean
    var
        HasGiftCard: Boolean;
    begin
        ClearLastError();
        if not TryFindAndCacheGiftCard(ItemLineResponseArr, HasGiftCard, FulfillmentCache) then
            Error(GetLastErrorText);
        exit(HasGiftCard);
    end;

    [TryFunction]
    local procedure TryFindAndCacheGiftCard(ItemLineResponseArr: JsonArray; var HasGiftCard: Boolean; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        ItemLineToken: JsonToken;
        LineToken: JsonToken;
    begin
        Clear(HasGiftCard);
        foreach ItemLineToken in ItemLineResponseArr do begin
            ItemLineToken.SelectToken('node', LineToken);
            if LineOrderedQuantity(LineToken) <> 0 then
                if JsonHelper.GetJBoolean(LineToken, 'isGiftCard', false) then begin
                    HasGiftCard := true;
                    CacheGiftCardOrderLine(LineToken, FulfillmentCache);
                end;
        end;
    end;

    [TryFunction]
    local procedure TryCacheFulfillment(FulfilmentResponseArr: JsonArray; var FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache")
    var
        TempSpfyFulfillmentBuffer: Record "NPR Spfy Fulfillment Buffer" temporary;
        LineEdgesArr: JsonArray;
        FulfillmentObj: JsonObject;
        FulfillmentToken: JsonToken;
        LineEdgeToken: JsonToken;
        Node: JsonToken;
        UpdatedAt: DateTime;
        CreatedAt: DateTime;
        FulfilledQty: Decimal;
        LineItemId: Text[30];
        OrderId: Text[30];
        Email: Text[100];
    begin
        if FulfilmentResponseArr.Count() = 0 then
            exit;

        foreach FulfillmentToken in FulfilmentResponseArr do begin
            FulfillmentObj := FulfillmentToken.AsObject();
#pragma warning disable AA0139
            UpdatedAt := JsonHelper.GetJDT(FulfillmentToken, 'updatedAt', true);
            CreatedAt := JsonHelper.GetJDT(FulfillmentToken, 'createdAt', true);
            OrderId := GetNumericId(JsonHelper.GetJText(FulfillmentToken, 'orderId', true));
            Email := JsonHelper.GetJText(FulfillmentToken, 'email', false);
#pragma warning restore AA0139
            if JsonHelper.GetJText(FulfillmentToken, 'status', true).ToLower() = 'success' then begin
                if FulfillmentObj.Get('fulfillmentLineItems', LineEdgeToken) then begin
                    LineEdgesArr := LineEdgeToken.AsArray();
                    foreach LineEdgeToken in LineEdgesArr do begin
                        FulfilledQty := JsonHelper.GetJDecimal(LineEdgeToken, 'node.quantity', true);
                        if FulfilledQty > 0 then begin
                            LineEdgeToken.SelectToken('node.lineItem', Node);
                            LineItemId := GetNumericId(JsonHelper.GetJText(Node, 'id', true));
                            if not FulfillmentCache.GetLineFromCache(LineItemId, TempSpfyFulfillmentBuffer) then begin
                                TempSpfyFulfillmentBuffer.Init();
                                MapFulfillmentSharedFields(TempSpfyFulfillmentBuffer, Node, LineItemId, FulfillmentCache);
                                TempSpfyFulfillmentBuffer."Updated At" := UpdatedAt;
                                TempSpfyFulfillmentBuffer."Created At" := CreatedAt;
                                TempSpfyFulfillmentBuffer."Fulfilled Quantity" := FulfilledQty;
                                TempSpfyFulfillmentBuffer.Email := Email;
                                TempSpfyFulfillmentBuffer.Insert();
                            end else begin
                                TempSpfyFulfillmentBuffer."Fulfillable Quantity" := LineOpenQuantity(Node);
                                TempSpfyFulfillmentBuffer."Fulfilled Quantity" += FulfilledQty;
                                if TempSpfyFulfillmentBuffer."Gift Card" then begin
                                    TempSpfyFulfillmentBuffer."Updated At" := UpdatedAt;
                                    TempSpfyFulfillmentBuffer."Created At" := CreatedAt;
                                    TempSpfyFulfillmentBuffer.Email := Email;
                                    TempSpfyFulfillmentBuffer."Initial Amount" := JsonHelper.GetJDecimal(Node, 'variant.price', true);
                                end;
                            end;
                            TempSpfyFulfillmentBuffer.Modify();
                            FulfillmentCache.CacheLine(TempSpfyFulfillmentBuffer);
                        end;
                    end;
                end;
            end;
        end;
    end;


    local procedure ShouldSkipEcommerceDocumentImport(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; OrderJson: JsonToken) SkipImport: Boolean
    var
        SpfyIntegrationEvents: Codeunit "NPR Spfy Integration Events";
    begin
        SpfyIntegrationEvents.OnCheckShouldSkipEcommerceDocumentImport(SpfyEventLogEntry."Store Code", OrderJson, SkipImport);
        if SkipImport then
            exit(not ApplySkipImport(SpfyEventLogEntry));
    end;

    [TryFunction]
    local procedure ApplySkipImport(var SpfyEventLogEntry: Record "NPR Spfy Event Log Entry")
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        SkipImportErr: Label 'The document import was skipped based on external integration logic.';
    begin
        SpfyEventLogEntry."Process Retry Count" := SpfyIntegrationMgt.GetMaxDocRetryCount();
        Error(SkipImportErr);
    end;

    local procedure CreateRequestForList(var NcTask: Record "NPR Nc Task"; Cursor: Text; ShopifyStoreCode: Code[20]; RequestString: Text; queryFilters: Text)
    var
        VariablesJson: JsonObject;
    begin
        Clear(NcTask);
        NcTask."Store Code" := ShopifyStoreCode;
        VariablesJson.Add('queryFilters', queryFilters);
        SpfyCommunicationHandler.AddGraphQLCursor(VariablesJson, Cursor);
        SpfyCommunicationHandler.CompleteGraphQLRequest(RequestString, VariablesJson, NcTask);
    end;

    local procedure SingleQuotes(Input: Text): Text
    begin
        exit('''' + Input + '''');
    end;

    #region line quantities
    internal procedure LineOrderedQuantity(SalesLineJsonToken: JsonToken): Decimal
    begin
        // What the order holds now - refunded and removed units excluded.
        exit(JsonHelper.GetJDecimal(SalesLineJsonToken, 'currentQuantity', true));
    end;

    internal procedure LineOpenQuantity(SalesLineJsonToken: JsonToken): Decimal
    begin
        exit(JsonHelper.GetJDecimal(SalesLineJsonToken, 'unfulfilledQuantity', true));
    end;

    internal procedure LineDiscountBaseQuantity(SalesLineJsonToken: JsonToken): Decimal
    begin
        exit(JsonHelper.GetJDecimal(SalesLineJsonToken, 'quantity', false) - JsonHelper.GetJDecimal(SalesLineJsonToken, 'nonFulfillableQuantity', false));
    end;

    internal procedure LineIsNoLongerOnOrder(SalesLineJsonToken: JsonToken): Boolean
    begin
        // Nothing left to order and nothing left to fulfill: the line was removed or fully refunded.
        exit((LineOrderedQuantity(SalesLineJsonToken) = 0) and (LineOpenQuantity(SalesLineJsonToken) = 0));
    end;
    #endregion

    internal procedure GetSafetyOverlapWindow(): Duration
    var
        BufferMs: Integer;
    begin
        // Shopify's updated_at search index is eventually consistent, and Shopify documents neither a lag bound nor a
        // recommended overlap. The window is anchored to the stored marker rather than to the time of the last poll, so
        // polling more often does not widen it: the tolerated lag is this buffer plus one poll interval, and the busiest
        // stores poll every second (PollInterval in "NPR Spfy Order Import JQ"). The legacy REST importer
        // (SpfyOrderMgt.DownloadOrders) uses 10 minutes for the same reason. Over-fetching costs only rows that
        // DocExists rejects; under-fetching loses the order permanently and without any error.
        BufferMs := 6 * 60 * 1000;
        exit(BufferMs);
    end;

    /// <summary>
    /// The list filter for one poll cycle. A Shopify cursor points into the result set of one specific query, so the
    /// filter is built once per cycle and handed to every page
    /// </summary>
    internal procedure OrderListFilter(OrderStatus: Enum "NPR SpfyAPIDocumentStatus"; FromDT: DateTime): Text
    begin
        exit(StrSubstNo('status:%1 AND updated_at:>=%2', MapStatusToQueryParam(OrderStatus), SingleQuotes(Format(FromDT - GetSafetyOverlapWindow(), 0, 9))));
    end;

    /// <summary>
    /// The return list filter for one poll cycle. See <see cref="OrderListFilter"/> for why it is built once.
    /// </summary>
    internal procedure ReturnListFilter(FromDT: DateTime): Text
    begin
        exit(StrSubstNo('updated_at:>=%1', SingleQuotes(Format(FromDT - GetSafetyOverlapWindow(), 0, 9))));
    end;

    internal procedure GiftCardSearchLowerBound(FulfillmentCreatedAt: DateTime): DateTime
    var
        SafetyMarginMs: Integer;
    begin
        // Widen the search lower bound so a valid gift card is never excluded
        if FulfillmentCreatedAt = 0DT then
            exit(0DT);
        SafetyMarginMs := 60000; // 1 minute
        exit(FulfillmentCreatedAt - SafetyMarginMs);
    end;

    local procedure MapStatusToQueryParam(Status: Enum "NPR SpfyAPIDocumentStatus") Result: Text
    begin
        Status.Names().Get(Status.Ordinals().IndexOf(Status.AsInteger()), Result);
    end;

    internal procedure GetOrderNo(Order: JsonToken; MaxLen: Integer) OrderNo: Text
    var
        OrderNoLbl: Label 'order number';
    begin
        OrderNo := JsonHelper.GetJText(Order, 'number', true);
        if MaxLen <= 0 then
            exit;
        if StrLen(OrderNo) > MaxLen then
            Error(TooLongValueErr, OrderNoLbl, OrderNo, MaxLen);
    end;

    internal procedure GetOrderName(Order: JsonToken; MaxLen: Integer) OrderName: Text
    var
        SpfyNoStorePrefixFeature: Codeunit "NPR Spfy No Store Code Prefix";
        OrderNameLbl: Label 'order name';
    begin
        if not SpfyNoStorePrefixFeature.IsFeatureEnabled() then
            exit('');
        OrderName := JsonHelper.GetJText(Order, 'name', true);
        if MaxLen <= 0 then
            exit;
        if StrLen(OrderName) > MaxLen then
            Error(TooLongValueErr, OrderNameLbl, OrderName, MaxLen);
    end;

    internal procedure GetNumericId(GlobalId: Text) ShopifyId: Text[30]
    var
        SpfyIntegrationMgt: Codeunit "NPR Spfy Integration Mgt.";
        FullShopifyId: Text;
        ShopifyIdLbl: Label 'Shopify Id';
    begin
        FullShopifyId := SpfyIntegrationMgt.RemoveUntil(GlobalId, '/');
        OrderMgt.ValidateMaxLength(FullShopifyId, MaxStrLen(ShopifyId), ShopifyIdLbl);
        ShopifyId := CopyStr(FullShopifyId, 1, MaxStrLen(ShopifyId));
    end;

    internal procedure OrderLineIsGiftCard(OrderLine: JsonToken): Boolean
    var
        OrderLineProperties: JsonToken;
        OrderLineProperty: JsonToken;
    begin
        if JsonHelper.GetJBoolean(OrderLine, 'isGiftCard', false) then
            exit(true);
        if not (JsonHelper.GetJsonToken(OrderLine, 'customAttributes', OrderLineProperties) and OrderLineProperties.IsArray()) then
            exit(false);
        foreach OrderLineProperty in OrderLineProperties.AsArray() do
            // The legacy order import reads the key without its leading underscores; the same key rule applies here.
            if JsonHelper.GetJText(OrderLineProperty, 'key', false).TrimStart('_') = 'is_giftcard' then
                exit(IsGiftCardPropertyValue(JsonHelper.GetJText(OrderLineProperty, 'value', false)));
    end;

    /// <summary>
    /// The storefront writes the NP gift card property as 1, true or on; both order imports and the return import read it with this one rule.
    /// </summary>
    internal procedure IsGiftCardPropertyValue(PropertyValue: Text): Boolean
    begin
        exit(PropertyValue.Trim().ToLower() in ['1', 'true', 'on']);
    end;

    internal procedure SetGraphQLClient(GraphQLClient: Interface "NPR Spfy IGraphQL Client")
    begin
        _GraphQLClient := GraphQLClient;
        _GraphQLClientSet := true;
    end;

    internal procedure SetCardDetailsProvider(Provider: Interface "NPR Spfy ICard Details Provider")
    begin
        _SpfyCardDetailsMgt.SetProvider(Provider);
    end;

    /// <summary>
    /// Looks up the cards of the order's payments that will get a new payment line: all of them while the Ecommerce document does not
    /// exist yet, only those without a line on its sales order once it does, and none when it has no sales order to add lines to or
    /// when the read is postponed.
    /// </summary>
    local procedure LookUpNewPaymentCards(SpfyEventLogEntry: Record "NPR Spfy Event Log Entry"; ShopifyResponse: JsonToken)
    var
        EcomSalesHeader: Record "NPR Ecom Sales Header";
        SalesHeader: Record "Sales Header";
        SpfyEventLogDocProcessr: Codeunit "NPR Spfy Event Log DocProcessr";
        NoDocument: RecordId;
    begin
        // A postponed read (gift cards not ready yet) builds nothing, and a provider error here would replace the postponement.
        if SpfyEventLogEntry.Postponed then
            exit;
        if not SpfyEventLogDocProcessr.EcommerceDocAlreadyProcessed(SpfyEventLogEntry, EcomSalesHeader, false) then begin
            _SpfyCardDetailsMgt.EnrichDocumentTransactions(ShopifyResponse, SpfyEventLogEntry."Store Code", NoDocument);
            exit;
        end;
        if EcomSalesHeader."Created Doc No." = '' then
            exit;
        if not SalesHeader.Get(SpfyEventLogDocProcessr.MapSalesDocumentType(SpfyEventLogEntry."Document Type"), EcomSalesHeader."Created Doc No.") then
            exit;
        _SpfyCardDetailsMgt.EnrichDocumentTransactions(ShopifyResponse, SpfyEventLogEntry."Store Code", SalesHeader.RecordId());
    end;

    local procedure GetGraphQLClient(): Interface "NPR Spfy IGraphQL Client"
    var
        DefaultGraphQLClient: Codeunit "NPR Spfy GraphQL Client";
    begin
        if not _GraphQLClientSet then begin
            _GraphQLClient := DefaultGraphQLClient;
            _GraphQLClientSet := true;
        end;
        exit(_GraphQLClient);
    end;

    var
        JsonHelper: Codeunit "NPR Json Helper";
        SpfyCommunicationHandler: Codeunit "NPR Spfy Communication Handler";
        OrderMgt: Codeunit "NPR Spfy Order Mgt.";
        _FulfillmentCache: Codeunit "NPR Spfy Fulfillment Cache";
        _SpfyCardDetailsMgt: Codeunit "NPR Spfy Card Details Mgt.";
        _ShopifyResponse: JsonToken;
        _HasExternalCache: Boolean;
        _GraphQLClient: Interface "NPR Spfy IGraphQL Client";
        _GraphQLClientSet: Boolean;
        TooLongValueErr: Label 'Incoming Shopify %1 "%2" exceeds maximum allowed length of %3 characters', Comment = '%1 - incoming field name, %2 - incoming field value, %3 - number of characters';

}
#endif
