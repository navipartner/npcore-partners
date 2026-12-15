codeunit 6184830 "NPR DocLXCityCard"
{
    Access = Internal;

    var
        _ErrorJsonLabel: Label '{"state": {"code": %1, "message": "%2"}}', Locked = true;
        _ValidationFailed: Label 'Card validation failed %1:';
        _HostSecretNameTok: Label 'DocLXCityCard%1%2Host', Locked = true, Comment = '%1 = city name, %2 = environment name';
        _CipherKeySecretNameTok: Label 'DocLXCityCard%1%2CipherKey', Locked = true, Comment = '%1 = city name, %2 = environment name';

    internal procedure ValidateCityCard(CardNumber: Code[20]; CityCode: Code[10]; LocationCode: Code[10]; PosUnitNo: Code[10]; var EntryNo: Integer) Result: JsonObject
    var
        CityCardLocation: Record "NPR DocLXCityCardLocation";
        Client: Codeunit "NPR DocLX City Card Client";
        Sentry: Codeunit "NPR Sentry";
        ErrorText: Text;
        CallStack: Text;
        LastErrorText: Text;
        DirectCall: Boolean;
    begin
        EntryNo := -1;
        if (not ValidateSetup(CardNumber, CityCode, LocationCode, Result)) then
            exit;

        CityCardLocation.Get(CityCode, LocationCode);

        EntryNo := CreateValidationLog(CardNumber, CityCode, LocationCode, PosUnitNo);
        DirectCall := UseDirectCall();
        if (ValidateCard(CardNumber, CityCode, CityCardLocation.CityCardLocationId, DirectCall, Result)) then begin
            UpdateLogValidate(EntryNo, Result);
        end else begin
            Sentry.GetLastErrorInEnglish(ErrorText, CallStack);
            LastErrorText := GetLastErrorText();
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5100, StrSubstNo(_ValidationFailed, StripQuotes(LastErrorText))));
            UpdateLogValidate(EntryNo, Result);
            if DirectCall then
                if not Client.IsCallerInputError(LastErrorText) then
                    SendDirectCallFailure('validate', CityCode, 5100, ErrorText, CallStack);
        end;

    end;

    internal procedure RedeemCityCard(CardNumber: Code[20]; CityCode: Code[10]; LocationCode: Code[10]; var EntryNo: Integer) Result: JsonObject
    var
        CityCardLocation: Record "NPR DocLXCityCardLocation";
        LogEntry: Record "NPR DocLXCityCardHistory";
        Client: Codeunit "NPR DocLX City Card Client";
        Sentry: Codeunit "NPR Sentry";
        ErrorText: Text;
        CallStack: Text;
        LastErrorText: Text;
        DirectCall: Boolean;
        DirectCallFailed: Boolean;
        NotFound: Label 'Card validation entry not found for card: %1';
    begin
        EntryNo := -1;
        if (not ValidateSetup(CardNumber, CityCode, LocationCode, Result)) then
            exit;

        CityCardLocation.Get(CityCode, LocationCode);

        LogEntry.LockTable(true);
        LogEntry.SetCurrentKey(CardNumber, CityCode, LocationCode);
        LogEntry.SetFilter(CardNumber, '=%1', CardNumber);
        LogEntry.SetFilter(CityCode, '=%1', CityCode);
        LogEntry.SetFilter(LocationCode, '=%1', LocationCode);
        LogEntry.SetFilter(ValidationResultCode, '=%1', '200');
        LogEntry.SetFilter(RedemptionResultCode, '=%1', '');
        if (not LogEntry.FindLast()) then begin
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5200, StrSubstNo(NotFound, CardNumber)));
            exit;
        end;

        EntryNo := LogEntry.EntryNo;
        DirectCall := UseDirectCall();
        if (RedeemCard(CardNumber, CityCode, CityCardLocation.CityCardLocationId, LogEntry.ValidatedAtDateTimeUtc, LogEntry.POSUnitNo, DirectCall, Result)) then begin
            UpdateLogRedemption(LogEntry.EntryNo, Result);
        end else begin
            Sentry.GetLastErrorInEnglish(ErrorText, CallStack);
            LastErrorText := GetLastErrorText();
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5200, StrSubstNo(_ValidationFailed, StripQuotes(LastErrorText))));
            UpdateLogRedemption(LogEntry.EntryNo, Result);
            DirectCallFailed := DirectCall;
        end;
        Commit();
        if DirectCallFailed then
            if not Client.IsCallerInputError(LastErrorText) then
                SendDirectCallFailure('redeem', CityCode, 5200, ErrorText, CallStack);
    end;

    internal procedure AcquireCoupon(CardNumber: Code[20]; CityCode: Code[10]; LocationCode: Code[10]; SalesDocumentNo: Code[20]; var EntryNo: Integer) Result: JsonObject
    var
        CityCardLocation: Record "NPR DocLXCityCardLocation";
        LogEntry: Record "NPR DocLXCityCardHistory";
        CityCardItems: Record "NPR DocLXCityCardItem";
        CouponType: Code[10];
        CouponNo: Code[20];
        CouponReferenceNo: Text[50];
        ArticleNotFound: Label 'Article %1 not found for city: %2';
        CouponTypeNotFound: Label 'Coupon type not found for city: %1, location %2, article %3';
        GeneralError: Label 'There was a problem when redeeming the city card %1';
    begin
        EntryNo := -1;
        if (not ValidateSetup(CardNumber, CityCode, LocationCode, Result)) then
            exit;

        CityCardLocation.Get(CityCode, LocationCode);

        LogEntry.SetCurrentKey(CardNumber, CityCode, LocationCode);
        LogEntry.SetFilter(CardNumber, '=%1', CardNumber);
        LogEntry.SetFilter(CityCode, '=%1', CityCode);
        LogEntry.SetFilter(LocationCode, '=%1', LocationCode);
        LogEntry.SetFilter(ValidationResultCode, '=%1', '200');
        LogEntry.SetFilter(RedemptionResultCode, '=%1', '200');

        // Create a new coupon
        LogEntry.SetFilter(CouponResultCode, '=%1', '');
        if (LogEntry.FindLast()) then begin
            EntryNo := LogEntry.EntryNo;
            CouponType := CityCardLocation.CouponType;
            if (CityCardLocation.CouponSelection = CityCardLocation.CouponSelection::ITEM) then begin
                if (not CityCardItems.Get(CityCode, LocationCode, LogEntry.ArticleId)) then begin
                    Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5300, StrSubstNo(ArticleNotFound, LogEntry.ArticleId, CityCode)));
                    UpdateLogCoupon(LogEntry.EntryNo, Result);
                    exit;
                end;
                CouponType := CityCardItems.CouponType;
            end;

            if (CouponType = '') then begin
                Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5301, StrSubstNo(CouponTypeNotFound, CityCode, LocationCode, LogEntry.ArticleId)));
                UpdateLogCoupon(LogEntry.EntryNo, Result);
                exit;
            end;

            // Create a new coupon
            IssueCoupon(CouponType, CouponNo, CouponReferenceNo, LogEntry.ValidTimeSpan);
            Result.ReadFrom(StrSubstNo('{"state": {"code": 200, "message": "Coupon acquired"}, "coupon": {"type": "%1", "no": "%2", "reference_no": "%3", "sales_document_no": "%4"}}', CityCardLocation.CouponType, CouponNo, CouponReferenceNo, SalesDocumentNo));

            UpdateLogCoupon(LogEntry.EntryNo, Result);
            exit;
        end;

        // Reattempting same city card multiple times
        // Note that coupon application will fail if the coupon is already used.
        LogEntry.SetFilter(CouponResultCode, '=%1', '200');
        if (LogEntry.FindLast()) then begin
            Result.ReadFrom(StrSubstNo('{"state": {"code": 200, "message": "Attempt coupon reuse"}, "coupon": {"type": "%1", "no": "%2", "reference_no": "%3", "sales_document_no": "%4"}}', LogEntry.CouponType, LogEntry.CouponNo, LogEntry.CouponReferenceNo, SalesDocumentNo));
            CouponNo := LogEntry.CouponNo;

            LogEntry.Reset();
            LogEntry.SetCurrentKey(CardNumber, CityCode, LocationCode);
            LogEntry.SetFilter(CardNumber, '=%1', CardNumber);
            LogEntry.SetFilter(CityCode, '=%1', CityCode);
            LogEntry.SetFilter(LocationCode, '=%1', LocationCode);
            LogEntry.SetFilter(ValidationResultCode, '=%1', '523'); // City Card already redeemed
            LogEntry.SetFilter(CouponResultCode, '=%1', '');
            if (LogEntry.FindLast()) then begin
                EntryNo := LogEntry.EntryNo;
                if (IsCouponArchived(CouponNo)) then
                    // we need a different error code than 523 to indicate that the coupon is archived but we want to show the original message from CityCard 
                    Result.ReadFrom(StrSubstNo('{"state": {"code": 5230, "message": "523 - %5"}, "coupon": {"type": "%1", "no": "%2", "reference_no": "%3", "sales_document_no": "%4"}}', LogEntry.CouponType, LogEntry.CouponNo, LogEntry.CouponReferenceNo, SalesDocumentNo, LogEntry.ValidationResultMessage));

                UpdateLogCoupon(LogEntry.EntryNo, Result);
                exit
            end;
        end;

        LogEntry.Reset();
        LogEntry.SetCurrentKey(CardNumber, CityCode, LocationCode);
        LogEntry.SetFilter(CardNumber, '=%1', CardNumber);
        LogEntry.SetFilter(CityCode, '=%1', CityCode);
        LogEntry.SetFilter(LocationCode, '=%1', LocationCode);
        if (not LogEntry.FindLast()) then begin
            EntryNo := -1;
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5302, StrSubstNo(GeneralError, CardNumber)));
            exit;
        end;

        EntryNo := LogEntry.EntryNo;
        if (LogEntry.ValidationResultCode <> '200') then begin
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5303, StrSubstNo(GeneralError, CardNumber)));
            UpdateLogCoupon(LogEntry.EntryNo, Result);
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5304, LogEntry.ValidationResultMessage));
            exit;
        end;

        Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5305, StrSubstNo(GeneralError, CardNumber)));
    end;

    internal procedure ExchangeCouponForTicket(CouponNo: Code[20]; EntryNo: Integer; var TicketId: Guid): Boolean
    var
        LogEntry: Record "NPR DocLXCityCardHistory";
        Coupon: Record "NPR NpDc Coupon";
        Ticket: Record "NPR TM Ticket";

        TicketRequestManager: Codeunit "NPR TM Ticket Request Manager";
        Token: Text[100];
        ResponseMessage: Text;
        TicketNo: Code[20];
        ItemNo: Code[20];
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.doclxcitycard.create-ticket');
        LogEntry.Get(EntryNo);

        if (not Coupon.Get(CouponNo)) then
            exit(false);

        if (not GetCouponExtraItem(Coupon."Coupon Type", ItemNo)) then
            exit(false);

        ArchiveCoupon(CouponNo);

        Token := TicketRequestManager.CreateReservationRequest(ItemNo, '', 1, '');
        TicketRequestManager.SetReservationRequestExtraInfo(Token, '', CouponNo, '', '');
        TicketRequestManager.IssueTicketFromReservationToken(Token, true, ResponseMessage);
        TicketRequestManager.ConfirmReservationRequestWithValidate(Token);
        if (not TicketRequestManager.GetTokenTicket(Token, TicketNo)) then
            Error('Exchanged Coupon for Ticket, but no ticket was found for token %1', Token);

        Ticket.Get(TicketNo);
        TicketId := Ticket.SystemId;
        LogEntry.TicketNo := TicketNo;
        LogEntry.Modify();

        Span.Finish();
        exit(true);
    end;


    local procedure GetCouponExtraItem(CouponType: Code[20]; var ItemNo: Code[20]): Boolean
    var
        CouponItem: Record "NPR NpDc Extra Coupon Item";
    begin
        CouponItem.SetFilter("Coupon Type", '=%1', CouponType);
        if (not CouponItem.FindFirst()) then
            exit(false);

        ItemNo := CouponItem."Item No.";
        exit(ItemNo <> '');
    end;

    local procedure ArchiveCoupon(CouponNo: Code[20])
    var
        Coupon: Record "NPR NpDc Coupon";
        CouponMgt: Codeunit "NPR NpDc Coupon Mgt.";
    begin
        if (Coupon.Get(CouponNo)) then
            CouponMgt.ArchiveCoupon(Coupon);
    end;

    local procedure IssueCoupon(CouponTypeCode: Code[20]; var CouponNo: Code[20]; var CouponReferenceNo: Text[50]; ValidTimeSpanHours: Integer)
    var
        CouponType: Record "NPR NpDc Coupon Type";
        Coupon: Record "NPR NpDc Coupon";
        CouponMgt: Codeunit "NPR NpDc Coupon Mgt.";
    begin

        CouponType.Get(CouponTypeCode);

        Coupon.Init();
        Coupon.Validate("Coupon Type", CouponTypeCode);
        Coupon."No." := '';
        Coupon."Starting Date" := CreateDateTime(Today(), 0T);
        Coupon."Ending Date" := CreateDateTime(DT2Date(Coupon."Starting Date" + ValidTimeSpanHours * 3600 * 1000), 235959T);
        Coupon.Insert(true);
        CouponMgt.PostIssueCoupon(Coupon);

        if (CouponType."Print on Issue") then
            CouponMgt.PrintCoupon(Coupon);

        CouponNo := Coupon."No.";
        CouponReferenceNo := Coupon."Reference No.";
    end;

    local procedure IsCouponArchived(CouponNo: Code[20]): Boolean
    var
        Coupon: Record "NPR NpDc Coupon";
    begin
        exit(not Coupon.Get(CouponNo));
    end;

    internal procedure GetDefaultCityCode(LocationCode: Code[10]): Code[10]
    var
        CityCardSetup: Record "NPR DocLXCityCardSetup";
        CityCardLocation: Record "NPR DocLXCityCardLocation";
    begin
        if (CityCardSetup.Count() = 0) then
            error('City Card setup not found');

        if (CityCardSetup.Count() = 1) then begin
            CityCardSetup.FindFirst();
            exit(CityCardSetup.Code);
        end;

        CityCardSetup.SetFilter(Default, '=%1', true);
        if (CityCardSetup.Count() = 1) then begin
            CityCardSetup.FindFirst();
            exit(CityCardSetup.Code);
        end;

        CityCardLocation.SetFilter("Code", '=%1', LocationCode);
        if (CityCardLocation.Count() = 1) then begin
            CityCardLocation.FindFirst();
            exit(CityCardLocation.CityCode);
        end;

        error('Multiple City Card setups found');
    end;

    local procedure ValidateSetup(CardNumber: Code[20]; CityCode: Code[10]; LocationCode: Code[10]; var Result: JsonObject): Boolean
    var
        CityCardLocation: Record "NPR DocLXCityCardLocation";
        CityCardSetup: Record "NPR DocLXCityCardSetup";
        CardNumberRequired: Label 'Card number is required';
        CityCardSetupNotFound: Label 'City Card setup not found for city: %1';
        CityCardCityNotActivated: Label 'City Card city setup is not activated';
        InvalidLocationCode: Label 'Invalid location code: %1';
        InvalidLocationId: Label 'Invalid location id for location code %1';
        CouponTypeNotFound: Label 'Coupon type is required for city %1, location %2';
    begin
        if (CardNumber = '') then begin
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5400, CardNumberRequired));
            exit(false);
        end;

        if (not CityCardSetup.Get(CityCode)) then begin
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5401, StrSubstNo(CityCardSetupNotFound, CityCode)));
            exit(false);
        end;

        if (CityCardSetup.City = CityCardSetup.City::NOT_SELECTED) then begin
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5402, CityCardCityNotActivated));
            exit(false);
        end;

        if (not CityCardLocation.Get(CityCode, LocationCode)) then begin
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5403, StrSubstNo(InvalidLocationCode, LocationCode)));
            exit(false);
        end;

        if (CityCardLocation.CityCardLocationId = 0) then begin
            Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5405, StrSubstNo(InvalidLocationId, LocationCode)));
            exit(false);
        end;

        if (CityCardLocation.CouponSelection = CityCardLocation.CouponSelection::LOCATION) then begin
            if (CityCardLocation.CouponType = '') then begin
                Result.ReadFrom(StrSubstNo(_ErrorJsonLabel, 5406, StrSubstNo(CouponTypeNotFound, CityCode, LocationCode)));
                exit(false);
            end;
        end;

        exit(true);
    end;

    local procedure CreateValidationLog(CardNumber: Code[20]; CityCode: Code[10]; LocationCode: Code[10]; PosUnitNo: Code[10]): Integer
    var
        LogEntry: Record "NPR DocLXCityCardHistory";
        TypeHelper: Codeunit "Type Helper";
    begin

        LogEntry.Init();
        LogEntry.EntryNo := 0;
        LogEntry.CardNumber := CardNumber;
        LogEntry.CityCode := CityCode;
        LogEntry.LocationCode := LocationCode;
        LogEntry.PosUnitNo := PosUnitNo;
        LogEntry.ValidatedAtDateTime := CurrentDateTime();
        LogEntry.ValidatedAtDateTimeUtc := Format(TypeHelper.GetCurrUTCDateTime(), 0, 9);
        LogEntry.Insert(true);

        exit(LogEntry.EntryNo);
    end;

    local procedure UpdateLogValidate(EntryNo: Integer; var Result: JsonObject)
    var
        LogEntry: Record "NPR DocLXCityCardHistory";
        State, DataToken : JsonToken;
        DataObject: JsonObject;
    begin
        LogEntry.Get(EntryNo);

        if (Result.Get('state', State)) then begin
            LogEntry.ValidationResultCode := CopyStr(Get(State.AsObject(), 'code').AsCode(), 1, MaxStrLen(LogEntry.ValidationResultCode));
            LogEntry.ValidationResultMessage := CopyStr(Get(State.AsObject(), 'message').AsText(), 1, MaxStrLen(LogEntry.ValidationResultMessage));
        end;

        // The data block must be read defensively.
        if (Result.Get('data', DataToken)) then
            if (DataToken.IsObject()) then begin
                DataObject := DataToken.AsObject();
                LogEntry.ArticleName := CopyStr(GetText(DataObject, 'article_name'), 1, MaxStrLen(LogEntry.ArticleName));
                LogEntry.ArticleId := CopyStr(GetText(DataObject, 'article_id'), 1, MaxStrLen(LogEntry.ArticleId));
                LogEntry.ShopKey := CopyStr(GetText(DataObject, 'shop_key'), 1, MaxStrLen(LogEntry.ShopKey));
                LogEntry.CategoryName := CopyStr(GetText(DataObject, 'category_name'), 1, MaxStrLen(LogEntry.CategoryName));
                LogEntry.ActivationDate := CopyStr(GetText(DataObject, 'activation_date'), 1, MaxStrLen(LogEntry.ActivationDate));
                LogEntry.ValidUntilDate := CopyStr(GetText(DataObject, 'valid_until'), 1, MaxStrLen(LogEntry.ValidUntilDate));
                LogEntry.ValidTimeSpan := GetInteger(DataObject, 'valid_time_span');
            end;
        LogEntry.Modify();

    end;

    local procedure UpdateLogRedemption(EntryNo: Integer; var Result: JsonObject)
    var
        LogEntry: Record "NPR DocLXCityCardHistory";
        StateToken: JsonToken;
    begin
        LogEntry.Get(EntryNo);

        if (Result.Get('state', StateToken)) then begin
            LogEntry.RedemptionResultCode := CopyStr(Get(StateToken.AsObject(), 'code').AsCode(), 1, MaxStrLen(LogEntry.RedemptionResultCode));
            LogEntry.RedemptionResultMessage := CopyStr(Get(StateToken.AsObject(), 'message').AsText(), 1, MaxStrLen(LogEntry.RedemptionResultMessage));
            LogEntry.RedeemedAtDateTime := CurrentDateTime();
        end;
        LogEntry.Modify();
    end;

    local procedure UpdateLogCoupon(EntryNo: Integer; var Result: JsonObject)
    var
        LogEntry: Record "NPR DocLXCityCardHistory";
        StateToken, CouponToken : JsonToken;
        DataObject: JsonObject;
    begin
        LogEntry.Get(EntryNo);

        if (Result.Get('state', StateToken)) then begin
            LogEntry.CouponResultCode := CopyStr(Get(StateToken.AsObject(), 'code').AsCode(), 1, MaxStrLen(LogEntry.CouponResultCode));
            LogEntry.CouponResultMessage := CopyStr(Get(StateToken.AsObject(), 'message').AsText(), 1, MaxStrLen(LogEntry.CouponResultMessage));
        end;

        if (Result.Get('coupon', CouponToken)) then begin
            DataObject := CouponToken.AsObject();
            LogEntry.CouponType := CopyStr(Get(DataObject, 'type').AsCode(), 1, MaxStrLen(LogEntry.CouponType));
            LogEntry.CouponNo := CopyStr(Get(DataObject, 'no').AsText(), 1, MaxStrLen(LogEntry.CouponNo));
            LogEntry.CouponReferenceNo := CopyStr(Get(DataObject, 'reference_no').AsText(), 1, MaxStrLen(LogEntry.CouponReferenceNo));
            LogEntry.SalesDocumentNo := CopyStr(Get(DataObject, 'sales_document_no').AsCode(), 1, MaxStrLen(LogEntry.SalesDocumentNo));
        end;
        LogEntry.Modify();
    end;


    internal procedure AppendArticlesFromCityCard(CityCode: Code[10]; LocationCode: Code[10])
    var
        Articles: JsonObject;
    begin
        Articles := GetArticles(CityCode);
        AppendArticles(CityCode, LocationCode, Articles);
    end;

    local procedure GetArticles(CityCode: Code[10]) Result: JsonObject
    var
        FailedFetchArticle: Label 'Failed to get articles from City Card Solution';
    begin
        if (not SendGetRequest(GetArticleEndpoint(CityCode), Result)) then
            Error(FailedFetchArticle);
    end;

    local procedure AppendArticles(CityCode: Code[10]; LocationCode: Code[10]; Articles: JsonObject)
    var
        Article: Record "NPR DocLXCityCardItem";
        ResultToken, ArticleToken, CategoryToken : JsonToken;
        ArticleObject: JsonObject;
    begin
        if (not Articles.Get('result', ResultToken)) then
            exit;

        foreach ArticleToken in ResultToken.AsArray() do begin
            ArticleObject := ArticleToken.AsObject();

            if (not Article.Get(CityCode, LocationCode, CopyStr(Get(ArticleObject, 'id').AsCode(), 1, MaxStrLen(Article.ArticleId)))) then begin
                Article.Init();
                Article.CityCode := CityCode;
                Article.LocationCode := LocationCode;
                Article.ArticleId := CopyStr(Get(ArticleObject, 'id').AsCode(), 1, MaxStrLen(Article.ArticleId));
                Article.Insert();
            end;

            Article.ArticleName := CopyStr(Get(ArticleObject, 'title').AsText(), 1, MaxStrLen(Article.ArticleName));
            Article.ShopKey := CopyStr(Get(ArticleObject, 'shop_key').AsCode(), 1, MaxStrLen(Article.ShopKey));
            Article.ValidTimeSpan := Get(ArticleObject, 'validationTime').AsInteger();
            if (ArticleObject.Get('category', CategoryToken)) then
                Article.CategoryName := CopyStr(Get(CategoryToken.AsObject(), 'description').AsText(), 1, MaxStrLen(Article.CategoryName));

            Article.Modify();
        end;
    end;

    internal procedure Get(Obj: JsonObject; KeyName: Text): JsonValue
    var
        JToken: JsonToken;
    begin
        if (Obj.Get(KeyName, JToken)) then
            exit(JToken.AsValue());
    end;

    internal procedure GetText(Obj: JsonObject; KeyName: Text): Text
    var
        JToken: JsonToken;
    begin
        if (Obj.Get(KeyName, JToken)) then
            if (JToken.IsValue()) then
                if (not JToken.AsValue().IsNull()) then
                    exit(JToken.AsValue().AsText());
    end;

    internal procedure GetInteger(Obj: JsonObject; KeyName: Text): Integer
    var
        JToken: JsonToken;
    begin
        if (Obj.Get(KeyName, JToken)) then
            if (JToken.IsValue()) then
                if (not JToken.AsValue().IsNull()) then
                    exit(JToken.AsValue().AsInteger());
    end;

    // Delete with the Azure Function route (see the region "Azure Function route").
    local procedure UseDirectCall(): Boolean
    var
        FeatureFlagsManagement: Codeunit "NPR Feature Flags Management";
    begin
        exit(FeatureFlagsManagement.IsEnabled('docLxCityCardDirectCall'));
    end;

    [TryFunction]
    [NonDebuggable]
    local procedure ValidateCard(CardNumber: Code[20]; CityCode: Code[10]; LocationId: Integer; DirectCall: Boolean; var Result: JsonObject)
    begin
        if DirectCall then
            ValidateCardDirect(CardNumber, CityCode, LocationId, Result)
        else
            ValidateCardViaFunction(CardNumber, CityCode, LocationId, Result);
    end;

    [TryFunction]
    [NonDebuggable]
    local procedure RedeemCard(CardNumber: Code[20]; CityCode: Code[10]; LocationId: Integer; ValidationTimeUtc: Text[30]; PosUnitNo: Code[20]; DirectCall: Boolean; var Result: JsonObject)
    begin
        if DirectCall then
            RedeemCardDirect(CardNumber, CityCode, LocationId, ValidationTimeUtc, PosUnitNo, Result)
        else
            RedeemCardViaFunction(CardNumber, CityCode, LocationId, ValidationTimeUtc, PosUnitNo, Result);
    end;

    internal procedure CheckService(CityCode: Code[10]): Text
    begin
        if UseDirectCall() then
            exit(CheckServiceDirect(CityCode));
        exit(CheckServiceViaFunction(CityCode));
    end;

    [NonDebuggable]
    local procedure ValidateCardDirect(CardNumber: Code[20]; CityCode: Code[10]; LocationId: Integer; var Result: JsonObject)
    var
        Client: Codeunit "NPR DocLX City Card Client";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
        HostName: Text;
        CipherKey: SecretText;
    begin
        Sentry.StartSpan(Span, 'bc.doclxcitycard.validate-card-get-setup');
        HostName := GetCityCardSecret(CityCode, _HostSecretNameTok);
        CipherKey := Client.CheckAndWrapCipherKey(GetCityCardSecret(CityCode, _CipherKeySecretNameTok));
        Span.Finish();

        Sentry.StartSpan(Span, 'bc.doclxcitycard.validate-card-send-request');
        Client.Validate(HostName, CipherKey, CardNumber, LocationId, Result);
        Span.Finish();
    end;

    [NonDebuggable]
    local procedure RedeemCardDirect(CardNumber: Code[20]; CityCode: Code[10]; LocationId: Integer; ValidationTimeUtc: Text[30]; PosUnitNo: Code[20]; var Result: JsonObject)
    var
        Client: Codeunit "NPR DocLX City Card Client";
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
        HostName: Text;
        CipherKey: SecretText;
    begin
        Sentry.StartSpan(Span, 'bc.doclxcitycard.redeem-card-get-setup');
        HostName := GetCityCardSecret(CityCode, _HostSecretNameTok);
        CipherKey := Client.CheckAndWrapCipherKey(GetCityCardSecret(CityCode, _CipherKeySecretNameTok));
        Span.Finish();

        Sentry.StartSpan(Span, 'bc.doclxcitycard.redeem-card-send-request');
        Client.Redeem(HostName, CipherKey, CardNumber, LocationId, ValidationTimeUtc, PosUnitNo, Result);
        Span.Finish();
    end;

    local procedure SendDirectCallFailure(Operation: Text; CityCode: Code[10]; ResultCode: Integer; ErrorText: Text; CallStack: Text)
    var
        Sentry: Codeunit "NPR Sentry";
        OwnsTransaction: Boolean;
        DirectCallFailedLbl: Label 'DocLX City Card direct %1 call for city %2 failed and stored result code %3. Error: %4', Locked = true;
    begin
        OwnsTransaction := not Sentry.HasActiveTransaction();
        if OwnsTransaction then
            Sentry.InitScopeAndTransaction('DocLX City Card direct call failed', 'bc.doclxcitycard.direct-call-failed');
        Sentry.AddTransactionTag('operation', Operation);
        Sentry.AddTransactionTag('city_code', CityCode);
        Sentry.AddTransactionTag('result_code', Format(ResultCode));
        Sentry.AddError(StrSubstNo(DirectCallFailedLbl, Operation, CityCode, ResultCode, ErrorText), CallStack);
        if OwnsTransaction then
            Sentry.FinalizeScope();
    end;

    local procedure CheckServiceDirect(CityCode: Code[10]): Text
    var
        Client: Codeunit "NPR DocLX City Card Client";
    begin
        exit(Client.CheckReachability(GetCityCardSecret(CityCode, _HostSecretNameTok)));
    end;

    [NonDebuggable]
    local procedure GetCityCardSecret(CityCode: Code[10]; SecretNamePattern: Text): Text
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
        CityName: Text;
        EnvironmentName: Text;
        SecretName: Text;
        SecretValue: Text;
        SetupNotValidErr: Label 'City Card setup not found or not valid for city: %1', Comment = '%1 = city code';
        GetSecretFailedErr: Label 'Failed to retrieve Azure KeyVault secret %1', Comment = '%1 = Azure KeyVault secret name';
    begin
        if not GetSetup(CityCode, CityName, EnvironmentName) then
            Error(SetupNotValidErr, CityCode);
        SecretName := StrSubstNo(SecretNamePattern, CityName, EnvironmentName);
        if not AzureKeyVaultMgt.TryGetAzureKeyVaultSecret(SecretName, SecretValue) then
            Error(GetSecretFailedErr, SecretName);
        exit(SecretValue);
    end;

    [TryFunction]
    local procedure SendGetRequest(Url: Text; var Result: JsonObject)
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Headers: HttpHeaders;
        ResponseText: Text;
    begin

        Request.GetHeaders(Headers);
        Headers.Add('Accept', '*/*');

        Request.Method('GET');
        Request.SetRequestUri(Url);

        Client.Timeout(15000);
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (not Response.IsSuccessStatusCode()) then
            Error('%1 - %2', Response.HttpStatusCode, Response.ReasonPhrase);

        Response.Content.ReadAs(ResponseText);
        if (not Result.ReadFrom(ResponseText)) then
            Error('Invalid response from City Card Solution: %1', ResponseText);

    end;

    [NonDebuggable]
    local procedure GetArticleEndpoint(CityCode: Code[10]) ArticleUrl: Text
    var
        CityName: Text;
        EnvironmentName: Text;
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
        ArticleRestEndpoint: Label 'DocLXCityCard%1%2Article', Locked = true, Comment = 'The key name in Azure Key Vault for the validation endpoint, 1=CityName, 2=Environment';
    begin
        if (not GetSetup(CityCode, CityName, EnvironmentName)) then
            Error('City Card setup not found or not valid for city: %1', CityCode);

        ArticleUrl := AzureKeyVaultMgt.GetAzureKeyVaultSecret(StrSubstNo(ArticleRestEndpoint, CityName, EnvironmentName));
    end;

    local procedure GetSetup(CityCode: Code[10]; var CityName: Text; var EnvironmentName: Text): Boolean
    var
        CityCardSetup: Record "NPR DocLXCityCardSetup";
    begin
        if not CityCardSetup.Get(CityCode) then
            exit;

        if (CityCardSetup.City = CityCardSetup.City::NOT_SELECTED) then
            exit;

        // Set the city name based on the selected city - must not be translated
        case CityCardSetup.City of
            CityCardSetup.City::COPENHAGEN:
                CityName := 'Copenhagen';
            CityCardSetup.City::OSLO:
                CityName := 'Oslo';
            else
                exit;
        end;

        // Set the environment - must not be translated
        case CityCardSetup.Environment of
            CityCardSetup.Environment::DEMO:
                EnvironmentName := 'Demo';
            CityCardSetup.Environment::PRODUCTION:
                EnvironmentName := 'Prod';
            else
                exit
        end;

        exit(true);
    end;

    local procedure StripQuotes(Text: Text): Text
    begin
        exit(Text.Replace('"', ''''));
    end;

    #region Azure Function route: delete together with UseDirectCall and the flag docLxCityCardDirectCall
    [NonDebuggable]
    local procedure ValidateCardViaFunction(CardNumber: Code[20]; CityCode: Code[10]; LocationId: Integer; var Result: JsonObject)
    var
        MessageBody: JsonObject;
        ProxyUrl: Text;
        CityCardHostName: Text;
        CipherKey: Text;
        ValidationPath: Text;
        PayloadText: Text;
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin
        Sentry.StartSpan(Span, 'bc.doclxcitycard.validate-card-get-setup');
        GetValidationEndpointAndKeys(CityCode, ProxyUrl, CityCardHostName, ValidationPath, CipherKey);
        Span.Finish();

        MessageBody.Add('function', 'validateCard');
        MessageBody.Add('cardId', CardNumber);
        MessageBody.Add('admissionId', LocationId);
        MessageBody.Add('clientSecret', CipherKey); // The cipher key is used to encrypt the message and should be kept secret on City Card Solution request
        MessageBody.Add('hostname', CityCardHostName);
        MessageBody.Add('path', ValidationPath);
        MessageBody.WriteTo(PayloadText);

        Sentry.StartSpan(Span, 'bc.doclxcitycard.validate-card-send-request');
        SendProxyRequest(ProxyUrl, PayloadText, Result);
        Span.Finish();
    end;

    [NonDebuggable]
    local procedure RedeemCardViaFunction(CardNumber: Code[20]; CityCode: Code[10]; LocationId: Integer; ValidationTimeUtc: Text[30]; PosUnitNo: Code[20]; var Result: JsonObject)
    var
        MessageBody: JsonObject;
        ProxyUrl: Text;
        CityCardHostName: Text;
        CipherKey: Text;
        RedeemPath: Text;
        PayloadText: Text;
        Sentry: Codeunit "NPR Sentry";
        Span: Codeunit "NPR Sentry Span";
    begin

        Sentry.StartSpan(Span, 'bc.doclxcitycard.redeem-card-get-setup');
        GetRedemptionEndpointAndKeys(CityCode, ProxyUrl, CityCardHostName, RedeemPath, CipherKey);
        Span.Finish();

        MessageBody.Add('function', 'redeemCard');
        MessageBody.Add('cardId', CardNumber);
        MessageBody.Add('admissionId', LocationId);
        MessageBody.Add('dateTime', ValidationTimeUtc);
        MessageBody.Add('deviceId', PosUnitNo);
        MessageBody.Add('clientSecret', CipherKey); // The cipher key is used to encrypt the message and should be kept secret on City Card Solution request
        MessageBody.Add('hostname', CityCardHostName);
        MessageBody.Add('path', RedeemPath);
        MessageBody.WriteTo(PayloadText);

        Sentry.StartSpan(Span, 'bc.doclxcitycard.redeem-card-send-request');
        SendProxyRequest(ProxyUrl, PayloadText, Result);
        Span.Finish();
    end;

    local procedure CheckServiceViaFunction(CityCode: Code[10]): Text
    var
        StateCode: Code[10];
        StateMessage: Text;
        ServiceReturnedMsg: Label 'Service returned code: %1 - %2', Comment = '%1 = result code, %2 = result message';
    begin
        CheckServiceHealth(CityCode, StateCode, StateMessage);
        exit(StrSubstNo(ServiceReturnedMsg, StateCode, StateMessage));
    end;

    internal procedure CheckServiceHealth(CityCode: Code[10]; var StateCode: Code[10]; var StateMessage: Text)
    var
        Result: JsonObject;
        State: JsonToken;
        RequestInfo: JsonToken;
    begin
        Result := CheckServiceHealth(CityCode);

        if (Result.Get('state', State)) then begin
            Result.Get('request', RequestInfo);
            StateCode := CopyStr(Get(State.AsObject(), 'code').AsCode(), 1, MaxStrLen(StateCode));
            StateMessage := StrSubstNo('Response from: %1 via %2 was %3',
                Get(RequestInfo.AsObject(), 'hostname').AsText(),
                Get(RequestInfo.AsObject(), 'helloUrl').AsText(),
                Get(State.AsObject(), 'message').AsText()
            );
        end;
    end;

    [NonDebuggable]
    internal procedure CheckServiceHealth(CityCode: Code[10]) Result: JsonObject
    var
        MessageBody: JsonObject;
        HelloUrl: Text;
        CityCardHostName: Text;
        Path: Text;
        PayloadText: Text;
    begin

        GetHelloEndpointAndKeys(CityCode, HelloUrl, CityCardHostName, Path);

        MessageBody.Add('hostname', CityCardHostName);
        MessageBody.Add('path', Path);
        MessageBody.WriteTo(PayloadText);

        SendProxyRequest(HelloUrl, PayloadText, Result);

        MessageBody.Add('helloUrl', HelloUrl.Split('?').Get(1));
        Result.Add('request', MessageBody);

    end;

    [NonDebuggable]
    local procedure SendProxyRequest(ProxyUrl: Text; PayloadText: Text; var Result: JsonObject)
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Headers: HttpHeaders;
        ContentHeader: HttpHeaders;
        Content: HttpContent;
        ResponseText: Text;
    begin

        Content.WriteFrom(PayloadText);
        Content.GetHeaders(ContentHeader);

        ContentHeader.Clear();
        ContentHeader.Remove('Content-Type');
        ContentHeader.Add('Content-Type', 'application/json; charset=utf-8');

        Request.GetHeaders(Headers);
        Headers.Add('Accept', '*/*');

        Request.Method('POST');
        Request.SetRequestUri(ProxyUrl);
        Request.Content(Content);

        Client.Timeout(15000);
        if (not Client.Send(Request, Response)) then
            Error(GetLastErrorText());

        if (not Response.IsSuccessStatusCode()) then
            Error('%1 - %2', Response.HttpStatusCode, Response.ReasonPhrase);

        Response.Content.ReadAs(ResponseText);
        if (not Result.ReadFrom(ResponseText)) then
            Error('Invalid response from City Card Solution: %1', ResponseText);

    end;

    [NonDebuggable]
    local procedure GetHelloEndpointAndKeys(
        CityCode: Code[10];
        var HelloUrl: Text;
        var CityCardHostName: Text;
        var CityCardValidatePath: Text)
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
        CityName: Text;
        EnvironmentName: Text;
        HelloUrlTok: Label 'https://npdoclxcitycardapi.azurewebsites.net/api/hello?code=%1', Locked = true, Comment = '%1 = Azure function code';
    begin
        if (not GetSetup(CityCode, CityName, EnvironmentName)) then
            Error('City Card setup not found or not valid for city: %1', CityCode);

        HelloUrl := StrSubstNo(HelloUrlTok, AzureKeyVaultMgt.GetAzureKeyVaultSecret('DocLXCityCardHelloUrlCode'));

        CityCardHostName := AzureKeyVaultMgt.GetAzureKeyVaultSecret(StrSubstNo(_HostSecretNameTok, CityName, EnvironmentName));
        CityCardValidatePath := '/v1.1/coupon/validate/';
    end;

    [NonDebuggable]
    local procedure GetValidationEndpointAndKeys(
        CityCode: Code[10];
        var ProxyUrl: Text;
        var CityCardHostName: Text;
        var CityCardValidatePath: Text;
        var CityCardCipherKey: Text)
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
        CityName: Text;
        EnvironmentName: Text;
        ProxyUrlTok: Label 'https://npdoclxcitycardapi.azurewebsites.net/api/cityCard?code=%1', Locked = true, Comment = '%1 = Azure function code';
    begin
        if (not GetSetup(CityCode, CityName, EnvironmentName)) then
            Error('City Card setup not found or not valid for city: %1', CityCode);

        ProxyUrl := StrSubstNo(ProxyUrlTok, AzureKeyVaultMgt.GetAzureKeyVaultSecret('DocLXCityCardProxyUrlCode'));

        CityCardHostName := AzureKeyVaultMgt.GetAzureKeyVaultSecret(StrSubstNo(_HostSecretNameTok, CityName, EnvironmentName));
        CityCardCipherKey := AzureKeyVaultMgt.GetAzureKeyVaultSecret(StrSubstNo(_CipherKeySecretNameTok, CityName, EnvironmentName));

        CityCardValidatePath := '/v1.1/coupon/validate/';
    end;

    [NonDebuggable]
    local procedure GetRedemptionEndpointAndKeys(
        CityCode: Code[10];
        var ProxyUrl: Text;
        var CityCardHostName: Text;
        var CityCardRedeemPath: Text;
        var CityCardCipherKey: Text)
    var
        AzureKeyVaultMgt: Codeunit "NPR Azure Key Vault Mgt.";
        CityName: Text;
        EnvironmentName: Text;
        ProxyUrlTok: Label 'https://npdoclxcitycardapi.azurewebsites.net/api/cityCard?code=%1', Locked = true, Comment = '%1 = Azure function code';
    begin
        if (not GetSetup(CityCode, CityName, EnvironmentName)) then
            Error('City Card setup not found or not valid for city: %1', CityCode);

        ProxyUrl := StrSubstNo(ProxyUrlTok, AzureKeyVaultMgt.GetAzureKeyVaultSecret('DocLXCityCardProxyUrlCode'));

        CityCardHostName := AzureKeyVaultMgt.GetAzureKeyVaultSecret(StrSubstNo(_HostSecretNameTok, CityName, EnvironmentName));
        CityCardCipherKey := AzureKeyVaultMgt.GetAzureKeyVaultSecret(StrSubstNo(_CipherKeySecretNameTok, CityName, EnvironmentName));

        CityCardRedeemPath := '/v1.1/coupon/redeem/';
    end;
    #endregion

}