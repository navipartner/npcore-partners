#if not (BC17 or BC18 or BC19 or BC20 or BC21 or BC22)
codeunit 6248331 "NPR WalletApiAgent"
{
    Access = Internal;

    var
        _InvalidWalletId: Label 'Invalid wallet id', Locked = true;
        _WalletExpired: Label 'The wallet has expired', Locked = true;
        _AssetNotFound: Label 'The %1 %2 was not found', Locked = true;
        _AssetNotUsable: Label 'The %1 %2 cannot be used', Locked = true;


    #region API functions
    internal procedure FindWalletUsingReferenceNumber(Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        ReferenceNumberText: Text;
        ReferenceNumbersText: List of [Text];
        ReferenceNumber: Text[100];
        ReferenceNumbers: List of [Text[100]];
        Wallets: List of [Integer];
        FindWallet: Query "NPR FindAttractionWallets";
        AttractionWallet: Codeunit "NPR AttractionWalletFacade";
        ResponseJson: Codeunit "NPR Json Builder";
        ReferenceNumberParameterRequired: Label 'Missing required parameter: referenceNumber or referenceNumbers', Locked = true;
        ReferenceNumberRequired: Label 'Parameter value for referenceNumber cannot be empty.', Locked = true;
        InvalidLength: Label 'Reference number exceeds maximum length of 100 characters.', Locked = true;
        Wallet: Record "NPR AttractionWallet";
        WithDetails, WithAssets, OnlyActiveAssets : Boolean;
        LanguageCode: Code[10];
    begin

        if (not (Request.QueryParams().ContainsKey('referenceNumber') or Request.QueryParams().ContainsKey('referenceNumbers'))) then
            exit(Response.RespondBadRequest(ReferenceNumberParameterRequired));

        if (Request.QueryParams().ContainsKey('referenceNumbers')) then
            ReferenceNumbersText := Request.QueryParams().Get('referenceNumbers').Split(',');

        if (Request.QueryParams().ContainsKey('referenceNumber')) then
            ReferenceNumbersText.Add(Request.QueryParams().Get('referenceNumber'));

        if (Request.QueryParams().ContainsKey('withAssets')) then
            WithAssets := (Request.QueryParams().Get('withAssets').ToLower() = 'true');

        if (Request.QueryParams().ContainsKey('withDetails')) then
            WithDetails := (Request.QueryParams().Get('withDetails').ToLower() = 'true');

        if (Request.QueryParams().ContainsKey('activeAssetsOnly')) then
            OnlyActiveAssets := (Request.QueryParams().Get('activeAssetsOnly').ToLower() = 'true');

        if (Request.QueryParams().ContainsKey('languageCode')) then
            LanguageCode := CopyStr(Request.QueryParams().Get('languageCode'), 1, MaxStrLen(LanguageCode));

        // Validate and prepare reference numbers
        foreach ReferenceNumberText in ReferenceNumbersText do begin
            ReferenceNumber := CopyStr(ReferenceNumberText.Trim(), 1, 100);

            if (ReferenceNumber = '') then
                exit(Response.RespondBadRequest(ReferenceNumberRequired));

            if (StrLen(ReferenceNumberText.Trim()) > 100) then
                exit(Response.RespondBadRequest(InvalidLength));

            if (not ReferenceNumbers.Contains(ReferenceNumber)) then
                ReferenceNumbers.Add(ReferenceNumber);
        end;

        // Retrieve wallets
        ResponseJson.StartArray();
        foreach ReferenceNumber in ReferenceNumbers do begin
            AttractionWallet.FindWalletByReferenceNumber(ReferenceNumber, FindWallet);
            while (FindWallet.Read()) do begin
                if (not Wallets.Contains(FindWallet.WalletEntryNo)) then begin
                    Wallets.Add(FindWallet.WalletEntryNo);
                    if (Wallet.Get(FindWallet.WalletEntryNo)) then
                        ResponseJson := GetWalletAssetsDTO(ResponseJson, Wallet, (WithAssets or WithDetails), WithDetails, OnlyActiveAssets, LanguageCode);
                end;
            end;
            FindWallet.Close();
        end;
        ResponseJson.EndArray();

        exit(Response.RespondOk(ResponseJson.BuildAsArray()));
    end;

    internal procedure GetWalletUsingId(Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        Wallet: Record "NPR AttractionWallet";
        WithDetails: Boolean;
        OnlyActiveAssets: Boolean;
        LanguageCode: Code[10];
    begin

        if (not GetWalletById(Request, 2, Wallet)) then
            exit(Response.RespondBadRequest(_InvalidWalletId));

        if (Request.QueryParams().ContainsKey('withDetails')) then
            WithDetails := (Request.QueryParams().Get('withDetails').ToLower() = 'true');

        if (Request.QueryParams().ContainsKey('activeAssetsOnly')) then
            OnlyActiveAssets := (Request.QueryParams().Get('activeAssetsOnly').ToLower() = 'true');

        if (Request.QueryParams().ContainsKey('languageCode')) then
            LanguageCode := CopyStr(Request.QueryParams().Get('languageCode'), 1, MaxStrLen(LanguageCode));

        exit(GetWalletAssetsResponse(Wallet, WithDetails, OnlyActiveAssets, LanguageCode));
    end;

    internal procedure AddAssets(Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        Wallet: Record "NPR AttractionWallet";
        TempAsset: Record "NPR WalletAssetLine" temporary;
        WalletManager: Codeunit "NPR AttractionWallet";
        ErrorText: Text;
    begin

        if (not GetWalletById(Request, 2, Wallet)) then
            exit(Response.RespondBadRequest(_InvalidWalletId));

        if (WalletManager.IsWalletExpired(Wallet)) then
            exit(Response.RespondBadRequest(_WalletExpired));

        if (not CollectAssets(Request.BodyJson().AsObject(), TempAsset, ErrorText)) then
            exit(Response.RespondBadRequest(ErrorText));

        WalletManager.MoveAssetsToWallet(Wallet.EntryNo, TempAsset);

        exit(GetWalletAssetsResponse(Wallet, false));
    end;

    internal procedure CreateWallet(Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        Wallet: Record "NPR AttractionWallet";
        TempAsset: Record "NPR WalletAssetLine" temporary;
        WalletManager: Codeunit "NPR AttractionWallet";
        WalletReferenceNumber: Text[50];
        WalletName: Text[100];
        OriginatesFromItemNo: Code[20];
        Body: JsonObject;
        JToken: JsonToken;
        AttractionWallet: Codeunit "NPR AttractionWalletFacade";
        ErrorText: Text;
    begin
        Wallet.Init();

        Body := Request.BodyJson().AsObject();
        if (not CollectAssets(Body, TempAsset, ErrorText)) then
            exit(Response.RespondBadRequest(ErrorText));

        if (Body.Get('name', JToken)) then
            WalletName := CopyStr(JToken.AsValue().AsText(), 1, MaxStrLen(WalletName));

        if (Body.Get('originatesFromItemNo', JToken)) then
            OriginatesFromItemNo := CopyStr(JToken.AsValue().AsText(), 1, MaxStrLen(OriginatesFromItemNo));

        Wallet.Get(AttractionWallet.CreateWallet(OriginatesFromItemNo, WalletName, WalletReferenceNumber));

        WalletManager.MoveAssetsToWallet(Wallet.EntryNo, TempAsset);

        if (Body.Get('externalReferenceNumbers', JToken)) then
            if (JToken.IsArray()) then
                AddWalletExternalReferences(Wallet, JToken.AsArray());

        exit(GetWalletAssetsResponse(Wallet, false));
    end;

    internal procedure GetAssetHistory(Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        AssetLine: Record "NPR WalletAssetLine";
        ResponseJson: Codeunit "NPR Json Builder";
        AssetHistory: Query "NPR AttractionWalletAssetHist";
    begin
        if (not GetAssetLineById(Request, 3, AssetLine)) then
            exit(Response.RespondBadRequest(_InvalidWalletId));

        ResponseJson.StartObject()
            .AddProperty('id', Format(AssetLine.SystemId, 0, 4).ToLower())
            .AddProperty('type', AssetLine.Type.Names.Get(AssetLine.Type.Ordinals.IndexOf(AssetLine.Type.AsInteger())).ToLower())
            .AddProperty('assetId', Format(AssetLine.LineTypeSystemId, 0, 4).ToLower())
            .AddProperty('itemNo', AssetLine.ItemNo)
            .AddProperty('description', AssetLine.Description)
            .AddProperty('referenceNumber', AssetLine.LineTypeReference)
            .AddProperty('transactionId', Format(AssetLine.TransactionId, 0, 4).ToLower());

        ResponseJson.StartArray('history');
        AssetHistory.SetFilter(SystemId, '=%1', AssetLine.SystemId);
        AssetHistory.Open();
        while (AssetHistory.Read()) do begin
            ResponseJson.StartObject()
                .AddProperty('entryNo', AssetHistory.AssetReferenceEntryNo)
                .AddProperty('supersededByEntryNo', AssetHistory.AssetReferenceSupersededByEntryNo)
                .AddObject(AddOptionalProperty(ResponseJson, 'expiryDatetime', AssetHistory.AssetReferenceExpirationDate))

                .AddProperty('walletId', Format(AssetHistory.WalletSystemId, 0, 4).ToLower())
                .AddProperty('walletReferenceNumber', AssetHistory.WalletReferenceNumber)
                .AddProperty('walletExpirationDate', AssetHistory.WalletExpirationDate)

                .AddProperty('createdAt', AssetHistory.AssetReferenceCreatedAt)
                .AddProperty('modifiedAt', AssetHistory.AssetReferenceModifiedAt)
                .EndObject()
        end;
        ResponseJson.EndArray().EndObject();
        AssetHistory.Close();

        exit(Response.RespondOk(ResponseJson.Build()));
    end;

    internal procedure ConfirmPrintWallet(Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        Wallet: Record "NPR AttractionWallet";
        WalletFacade: Codeunit "NPR AttractionWalletFacade";
    begin
        if (not GetWalletById(Request, 2, Wallet)) then
            exit(Response.RespondBadRequest(_InvalidWalletId));

        WalletFacade.IncrementPrintCount(Wallet.EntryNo);

        // Refresh the record after incrementing print count
        Wallet.Get(Wallet.EntryNo);

        exit(GetWalletAssetsResponse(Wallet, false));
    end;

    internal procedure ClearConfirmPrintWallet(Request: Codeunit "NPR API Request") Response: Codeunit "NPR API Response"
    var
        Wallet: Record "NPR AttractionWallet";
    begin
        Wallet.ReadIsolation := IsolationLevel::UpdLock;
        if (not GetWalletById(Request, 2, Wallet)) then
            exit(Response.RespondBadRequest(_InvalidWalletId));

        Wallet.LastPrintAt := 0DT;
        Wallet.Modify();

        exit(GetWalletAssetsResponse(Wallet, false));
    end;

    #endregion


    #region Helper methods
    internal procedure WalletContentDTO(ResponseJson: Codeunit "NPR Json Builder"; Wallet: Record "NPR AttractionWallet"; LanguageCode: Code[10]): Codeunit "NPR Json Builder"
    var
        AttractionWallet: Codeunit "NPR AttractionWallet";
        ExternalReference: Text[100];
        Item: Record Item;
        ItemTranslation: Record "Item Translation";
        ItemDescription: Text[250];
    begin

        ItemDescription := '';
        Item.SetLoadFields("No.", Description);
        if (Wallet.OriginatesFromItemNo <> '') then begin
            if (not Item.Get(Wallet.OriginatesFromItemNo)) then
                Item.Init();

            ItemDescription := Item.Description;
            if (ItemTranslation.Get(Wallet.OriginatesFromItemNo, '', LanguageCode)) then
                ItemDescription := ItemTranslation.Description;
        end;

        ResponseJson
            .AddProperty('walletId', Format(Wallet.SystemId, 0, 4).ToLower())
            .AddProperty('referenceNumber', Wallet.ReferenceNumber)
            .AddProperty('description', Wallet.Description)
            .AddProperty('originatesFromItemNo', Wallet.OriginatesFromItemNo)
            .AddProperty('originatesFromDescription', ItemDescription)
            .AddProperty('expiryDatetime', Wallet.ExpirationDate)
            .AddProperty('lastPrintedAt', Wallet.LastPrintAt)
            .AddProperty('printCount', Wallet.PrintCount);

        if (AttractionWallet.GetWalletExternalReferenceNumber(Wallet.EntryNo, ExternalReference)) then
            ResponseJson.AddProperty('externalReferenceNumber', ExternalReference)
        else
            ResponseJson.AddProperty('externalReferenceNumber');

        exit(ResponseJson);
    end;

    local procedure GetWalletAssetsResponse(Wallet: Record "NPR AttractionWallet"; WithDetails: Boolean) Response: Codeunit "NPR API Response"
    var
        ResponseJson: Codeunit "NPR Json Builder";
    begin
        exit(Response.RespondOk(GetWalletAssetsDTO(ResponseJson, Wallet, true, WithDetails, false, '').Build()));
    end;

    local procedure GetWalletAssetsResponse(Wallet: Record "NPR AttractionWallet"; WithDetails: Boolean; OnlyActiveAssets: Boolean; LanguageCode: Code[10]) Response: Codeunit "NPR API Response"
    var
        ResponseJson: Codeunit "NPR Json Builder";
    begin
        exit(Response.RespondOk(GetWalletAssetsDTO(ResponseJson, Wallet, true, WithDetails, OnlyActiveAssets, LanguageCode).Build()));
    end;

    local procedure GetWalletAssetsDTO(var ResponseJson: Codeunit "NPR Json Builder"; Wallet: Record "NPR AttractionWallet"; WithAssets: Boolean; WithDetails: Boolean; OnlyActiveAssets: Boolean; LanguageCode: Code[10]): Codeunit "NPR Json Builder"
    var
        WalletAssets: Query "NPR AttractionWalletAssets";
        Ticket: Record "NPR TM Ticket";
        ItemTranslation: Record "Item Translation";
        WalletManager: Codeunit "NPR AttractionWallet";
        CouponAgent: Codeunit "NPR CouponApiAgent";
        ItemDescription: Text[250];
        EvaluatedAt: DateTime;
    begin
        EvaluatedAt := CurrentDateTime();
        ResponseJson := WalletContentDTO(ResponseJson.StartObject(), Wallet, LanguageCode);
        if (not WithAssets) then
            exit(ResponseJson.EndObject());

        ResponseJson.StartArray('assets');

        WalletAssets.SetFilter(WalletSystemId, '=%1', Wallet.SystemId);
        if (OnlyActiveAssets) then begin
            WalletAssets.SetFilter(SupersededByEntryNo, '=%1', 0);
            WalletAssets.SetFilter(AssetExpirationDate, '=%1|>=%2', 0DT, EvaluatedAt);
        end;

        WalletAssets.Open();
        while (WalletAssets.Read()) do begin

            if (OnlyActiveAssets) then begin
                if (WalletManager.IsAssetDead(WalletAssets.AssetType, WalletAssets.AssetSystemId)) then
                    continue;
            end;

            ItemDescription := WalletAssets.AssetDescription;
            if (ItemTranslation.Get(WalletAssets.AssetItemNo, '', LanguageCode)) then
                ItemDescription := ItemTranslation.Description;

            ResponseJson.StartObject()
                .AddProperty('id', Format(WalletAssets.SystemId, 0, 4).ToLower())
                .AddProperty('type', WalletAssets.AssetType.Names.Get(WalletAssets.AssetType.Ordinals.IndexOf(WalletAssets.AssetType.AsInteger())).ToLower())
                .AddProperty('assetId', Format(WalletAssets.AssetSystemId, 0, 4).ToLower())
                .AddProperty('itemNo', WalletAssets.AssetItemNo)
                .AddProperty('description', ItemDescription)
                .AddProperty('referenceNumber', WalletAssets.AssetReferenceNumber)
                .AddProperty('isSuperseded', WalletAssets.SupersededByEntryNo <> 0)
                .AddObject(AddOptionalProperty(ResponseJson, 'expiryDatetime', WalletAssets.AssetExpirationDate));

            if (WithDetails) then begin
                if (WalletAssets.AssetType = WalletAssets.AssetType::Ticket) then
                    if (Ticket.GetBySystemId(WalletAssets.AssetSystemId)) then
                        ResponseJson.AddObject(AddTicketDetails(ResponseJson, Ticket, LanguageCode));

                if (WalletAssets.AssetType = WalletAssets.AssetType::MEMBERSHIP) then begin
                    // Add member card details in future
                    ResponseJson.StartObject('membershipDetails').EndObject();
                end;

                if (WalletAssets.AssetType = WalletAssets.AssetType::COUPON) then
                    if (not CouponAgent.CouponDetailsDTO(WalletAssets.AssetSystemId, WalletAssets.AssetReferenceNumber, 'couponDetails', ResponseJson)) then
                        ResponseJson.StartObject('couponDetails').EndObject();

                if (WalletAssets.AssetType = WalletAssets.AssetType::VOUCHER) then begin
                    // Add voucher details in future
                    ResponseJson.StartObject('voucherDetails').EndObject();
                end;
            end;

            ResponseJson.EndObject();
        end;

        ResponseJson.EndArray()
            .EndObject();
        WalletAssets.Close();

        exit(ResponseJson);
    end;

    local procedure AddTicketDetails(ResponseJson: Codeunit "NPR Json Builder"; Ticket: Record "NPR TM Ticket"; LanguageCode: Code[10]): Codeunit "NPR Json Builder"
    var
        TicketAgent: Codeunit "NPR TicketingTicketAgent";
        TicketType: Record "NPR TM Ticket Type";
        GeneralLedgerSetup: Record "General Ledger Setup";
    begin
        TicketType.Get(Ticket."Ticket Type Code");
        GeneralLedgerSetup.Get();

        ResponseJson
            .StartObject('ticketDetails')
            .AddObject(TicketAgent.TicketValidDateProperties(ResponseJson, Ticket))
            .AddObject(TicketAgent.TicketPriceInformation(ResponseJson, Ticket, GeneralLedgerSetup."LCY Code"))
            .AddObject(TicketAgent.AdmissionDetailsDTO(ResponseJson, 'content', Ticket, LanguageCode))
            .AddArray(TicketAgent.TicketHistoryDTO(ResponseJson, 'accessHistory', Ticket, TicketType, false))
            .EndObject();
        exit(ResponseJson);
    end;

    local procedure AddOptionalProperty(Json: Codeunit "NPR Json Builder"; PropertyName: Text; Value: DateTime): Codeunit "NPR Json Builder"
    begin
        if (Value <> 0DT) then
            Json.AddProperty(PropertyName, Value);

        if (Value = 0DT) then
            Json.AddProperty(PropertyName);

        exit(Json);
    end;



    // All or nothing: every asset must exist and be usable before any is moved.
    local procedure CollectAssets(Body: JsonObject; var TempAsset: Record "NPR WalletAssetLine" temporary; var ErrorText: Text): Boolean
    var
        WalletManager: Codeunit "NPR AttractionWallet";
    begin
        if (not CollectAssets(Body, 'tickets', Enum::"NPR WalletLineType"::TICKET, TempAsset, ErrorText)) then
            exit(false);
        if (not CollectAssets(Body, 'memberCards', Enum::"NPR WalletLineType"::MEMBERSHIP, TempAsset, ErrorText)) then
            exit(false);
        if (not CollectAssets(Body, 'coupons', Enum::"NPR WalletLineType"::COUPON, TempAsset, ErrorText)) then
            exit(false);
        if (not CollectAssets(Body, 'vouchers', Enum::"NPR WalletLineType"::VOUCHER, TempAsset, ErrorText)) then
            exit(false);

        if (not WalletManager.AreAssetsAlive(TempAsset)) then begin
            ErrorText := StrSubstNo(_AssetNotUsable, GetAssetTypeName(TempAsset.Type), TempAsset.LineTypeReference);
            exit(false);
        end;

        exit(true);
    end;

    local procedure CollectAssets(Body: JsonObject; PropertyName: Text; AssetType: Enum "NPR WalletLineType"; var TempAsset: Record "NPR WalletAssetLine" temporary; var ErrorText: Text): Boolean
    var
        WalletManager: Codeunit "NPR AttractionWallet";
        Assets: JsonToken;
        Asset: JsonToken;
        AssetSystemId: Guid;
    begin
        if (not Body.Get(PropertyName, Assets)) then
            exit(true);
        if (not Assets.IsArray()) then
            exit(true);

        foreach Asset in Assets.AsArray() do
            if (Asset.IsValue()) then begin
                if (not WalletManager.FindAsset(AssetType, Asset.AsValue().AsText(), AssetSystemId)) then begin
                    ErrorText := StrSubstNo(_AssetNotFound, GetAssetTypeName(AssetType), Asset.AsValue().AsText());
                    exit(false);
                end;

                TempAsset.Init();
                TempAsset.EntryNo := TempAsset.Count() + 1;
                TempAsset.Type := AssetType;
                TempAsset.LineTypeSystemId := AssetSystemId;
                TempAsset.LineTypeReference := CopyStr(Asset.AsValue().AsText(), 1, MaxStrLen(TempAsset.LineTypeReference));
                TempAsset.Insert();
            end;

        exit(true);
    end;

    local procedure GetAssetTypeName(AssetType: Enum "NPR WalletLineType"): Text
    begin
        exit(AssetType.Names.Get(AssetType.Ordinals.IndexOf(AssetType.AsInteger())).ToLower());
    end;


    local procedure AddWalletExternalReferences(Wallet: Record "NPR AttractionWallet"; References: JsonArray)
    var
        AttractionWallet: Codeunit "NPR AttractionWalletFacade";
        Reference: JsonToken;
        NullGuid: Guid;
    begin
        foreach Reference in References do
            if (Reference.IsValue()) then
                AttractionWallet.SetWalletReferenceNumber(Wallet.EntryNo, 0, NullGuid, CopyStr(Reference.AsValue().AsText(), 1, 100));
    end;

    local procedure GetWalletById(var Request: Codeunit "NPR API Request"; PathPosition: Integer; var Wallet: Record "NPR AttractionWallet"): Boolean
    var
        WalletIdText: Text[50];
        WalletId: Guid;
    begin
        WalletIdText := CopyStr(Request.Paths().Get(PathPosition), 1, MaxStrLen(WalletIdText));
        if (WalletIdText = '') then
            exit(false);

        if (not Evaluate(WalletId, WalletIdText)) then
            exit(false);

        if (not Wallet.GetBySystemId(WalletId)) then
            exit(false);

        exit(true);
    end;

    local procedure GetAssetLineById(var Request: Codeunit "NPR API Request"; PathPosition: Integer; var AssetLine: Record "NPR WalletAssetLine"): Boolean
    var
        IdText: Text[50];
        Id: Guid;
    begin
        IdText := CopyStr(Request.Paths().Get(PathPosition), 1, MaxStrLen(IdText));
        if (IdText = '') then
            exit(false);

        if (not Evaluate(Id, IdText)) then
            exit(false);

        if (not AssetLine.GetBySystemId(Id)) then
            exit(false);

        exit(true);
    end;

    #endregion
}
#endif