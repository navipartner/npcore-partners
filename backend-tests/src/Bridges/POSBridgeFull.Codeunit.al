codeunit 85700 "NPR POS Bridge Full"
{
    Access = Public;

    var
        _PageId: Guid;
        _SeedSummary: Text;
        _POSBackgroundTaskManager: Codeunit "NPR POS Backgr. Task Manager";
        _FeatureMode: Text;
        _PendingReq: Text;
        _PendingRes: Text;

    trigger OnRun()
    begin
        _PendingRes := HandleRequest(_PendingReq);
    end;

    internal procedure SetPendingCall(ReqText: Text; PageIdParam: Guid)
    begin
        _PendingReq := ReqText;
        _PendingRes := '';
        _PageId := PageIdParam;
    end;

    internal procedure GetPendingResult(var PageIdOut: Guid): Text
    begin
        PageIdOut := _PageId;
        exit(_PendingRes);
    end;

    procedure SeedEnvironment()
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        BridgeRapidStart: Codeunit "NPR POS Bridge RapidStart";
        LibraryAlRunnerFeatures: Codeunit "NPR Library - AL Runner Feat.";
        TempAction: Record "NPR POS Action" temporary;
        InventorySetup: Record "Inventory Setup";
        POSUnit: Record "NPR POS Unit";
        RPDataItemLinks: Record "NPR RP Data Item Links";
        LinkChildRecRef: RecordRef;
        LinkChildFieldRef: FieldRef;
        ConfigText: Text;
        ConfigObj: JsonObject;
        Tok: JsonToken;
        ManifestName: Text;
        DefaultUnitNo: Code[10];
        TablesApplied: Integer;
        RowsApplied: Integer;
        RowsSkipped: Integer;
        ErrorSamples: JsonArray;
        Info: JsonObject;
    begin
        _FeatureMode := 'off';
        ManifestName := 'rapidstart-data.jsonl';
        DefaultUnitNo := '01';

        if Exists('bridge-config.json') then begin
            ConfigText := BridgeCommon.ReadUtf8File('bridge-config.json');
            if ConfigObj.ReadFrom(ConfigText) then begin
                if ConfigObj.Get('featureMode', Tok) then
                    _FeatureMode := LowerCase(Tok.AsValue().AsText());
                if ConfigObj.Get('rapidstartManifest', Tok) then
                    ManifestName := Tok.AsValue().AsText();
                if ConfigObj.Get('defaultPosUnitNo', Tok) then
                    DefaultUnitNo := CopyStr(Tok.AsValue().AsText(), 1, MaxStrLen(DefaultUnitNo));
            end;
        end;

        // Avoid GL automatic cost posting overhead during rapid test iterations.
        if InventorySetup.Get() then begin
            InventorySetup."Automatic Cost Posting" := false;
            InventorySetup."Automatic Cost Adjustment" := InventorySetup."Automatic Cost Adjustment"::Never;
            InventorySetup.Modify();
        end;

        // Apply PLAYWRIGHT.rapidstart overlay on top of CRONUS demo data.
        BridgeRapidStart.ApplyManifestFromFile(ManifestName, TablesApplied, RowsApplied, RowsSkipped, ErrorSamples);

        // Normalize invalid RapidStart RP Data Item Links (exported with SkipTableTriggers=1 where
        // Filter Type=TableLink, Parent Link On=Field, Parent Field ID=0). Field 0 resolves to
        // SystemRowVersion in RecordRef.Field(0), which causes al-runner to refuse restamped
        // SystemRowVersion reads on freshly inserted POS Entry Sales Lines and BigInteger-to-Boolean
        // SetFilter on Z-Report finalization. On real BC, filtering non-Boolean fields against
        // SystemRowVersion matches zero rows (verified by hardware-connector.spec.ts receipt parity),
        // so rewrite non-Boolean links to an equivalent unsatisfiable Fixed Filter and delete Boolean ones.
        RPDataItemLinks.SetRange("Filter Type", RPDataItemLinks."Filter Type"::TableLink);
        RPDataItemLinks.SetRange("Parent Link On", RPDataItemLinks."Parent Link On"::"Field");
        RPDataItemLinks.SetRange("Parent Field ID", 0);
        if RPDataItemLinks.FindSet(true) then
            repeat
                LinkChildRecRef.Open(RPDataItemLinks."Table ID");
                LinkChildFieldRef := LinkChildRecRef.Field(RPDataItemLinks."Field ID");
                case LinkChildFieldRef.Type() of
                    FieldType::Boolean:
                        RPDataItemLinks.Delete();
                    FieldType::Code,
                    FieldType::Text:
                        begin
                            RPDataItemLinks."Filter Type" := RPDataItemLinks."Filter Type"::"Fixed Filter";
                            RPDataItemLinks."Filter Value" := '''''&<>''''';
                            RPDataItemLinks.Modify();
                        end;
                    else begin
                        RPDataItemLinks."Filter Type" := RPDataItemLinks."Filter Type"::"Fixed Filter";
                        RPDataItemLinks."Filter Value" := '0&<>0';
                        RPDataItemLinks.Modify();
                    end;
                end;
                LinkChildRecRef.Close();
            until RPDataItemLinks.Next() = 0;

        // Register all POS workflow actions in NPR POS Action table.
        TempAction.DiscoverActions();

        // Seed ConfigCat flags & user-facing NaviPartner features for the selected mode (off / on).
        LibraryAlRunnerFeatures.InitializeAllFeatures(_FeatureMode = 'on');

        // Map active al-runner UserId() to the requested default POS Unit ('01' = E2EWORKER1).
        if not POSUnit.Get(DefaultUnitNo) then
            if POSUnit.FindFirst() then
                DefaultUnitNo := POSUnit."No.";

        if DefaultUnitNo <> '' then
            BindActiveUserToPosUnit(DefaultUnitNo);

        Commit();

        Info.Add('ready', true);
        Info.Add('mode', 'full');
        Info.Add('featureMode', _FeatureMode);
        Info.Add('defaultPosUnitNo', DefaultUnitNo);
        Info.Add('tablesApplied', TablesApplied);
        Info.Add('rowsApplied', RowsApplied);
        Info.Add('rowsSkipped', RowsSkipped);
        if ErrorSamples.Count() > 0 then
            Info.Add('rapidstartErrors', ErrorSamples);
        Info.WriteTo(_SeedSummary);
    end;

    procedure RunSessionLoop()
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        POSSession: Codeunit "NPR POS Session";
        POSPageStack: Codeunit "NPR POS Page Stack";
        TempAction: Record "NPR POS Action" temporary;
        ReqName: Text;
        ReqDoneName: Text;
        ResName: Text;
        ResDoneName: Text;
        ReqText: Text;
        ResText: Text;
        Seq: Integer;
        Done: Boolean;
    begin
        // Explicitly clear single-instance state because TestIsolation = Function rolls back DB
        // rows but preserves SingleInstance codeunit variables.
        POSSession.ClearAll();
        Clear(POSSession);
        _POSBackgroundTaskManager.ClearQueues();
        _PageId := CreateGuid();
        POSSession.SetPageId(_PageId);
        POSPageStack.SetIsPOSStack(true);
        TempAction.DiscoverActions();

        if Exists('ready.done') then
            Erase('ready.done');
        if Exists('ready.json') then
            Erase('ready.json');
        BridgeCommon.WriteUtf8File('ready.json', _SeedSummary);
        BridgeCommon.WriteUtf8File('ready.done', '1');

        Seq := 1;
        Done := false;

        repeat
            ReqDoneName := StrSubstNo('req_%1.done', Seq);
            if Exists(ReqDoneName) then begin
                ReqName := StrSubstNo('req_%1.json', Seq);
                ReqText := BridgeCommon.ReadUtf8File(ReqName);
                Erase(ReqDoneName);
                Erase(ReqName);

                if ReqText = '__QUIT__' then begin
                    ResText := '{"Success":true,"Quit":true}';
                    Done := true;
                end else
                    ResText := RunIsolatedHandle(ReqText);

                ResName := StrSubstNo('res_%1.json', Seq);
                ResDoneName := StrSubstNo('res_%1.done', Seq);
                BridgeCommon.WriteUtf8File(ResName, ResText);
                BridgeCommon.WriteUtf8File(ResDoneName, '1');

                Seq += 1;
            end;
        until Done;
    end;

    local procedure RunIsolatedHandle(ReqText: Text) ResText: Text
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        ReqJson: JsonObject;
        MethodTok: JsonToken;
        ParamsTok: JsonToken;
        ReqIdTok: JsonToken;
        Method: Text;
        Params: JsonObject;
        RequestId: Integer;
        Worker: Codeunit "NPR POS Bridge Full";
    begin
        Commit();
        if ReqJson.ReadFrom(ReqText) and ReqJson.Get('method', MethodTok) then begin
            Method := MethodTok.AsValue().AsText();
            if (Method <> '__SET_USER__') and
               (Method <> '__QUERY_STATE__') and
               (Method <> '__CONFIGURE_EFT_MOCK__') and
               (Method <> '__CLOSE_POS_UNIT__')
            then begin
                if ReqJson.Get('requestId', ReqIdTok) then
                    RequestId := ReqIdTok.AsValue().AsInteger();
                if ReqJson.Get('parameters', ParamsTok) and ParamsTok.IsObject() then
                    Params := ParamsTok.AsObject();
                ResText := InvokeDragonglassMethod(RequestId, Method, Params);
                Commit();
                exit(ResText);
            end;
        end;

        ClearLastError();
        Worker.SetPendingCall(ReqText, _PageId);
        if Worker.Run() then begin
            Commit();
            ResText := Worker.GetPendingResult(_PageId);
            // Clear the outer bridge's non-SingleInstance task manager when switching users.
            if Method = '__SET_USER__' then
                _POSBackgroundTaskManager.ClearQueues();
        end else
            ResText := BridgeCommon.FormatErrorJson(GetLastErrorText() + ' | ' + GetLastErrorCallStack());
    end;

    local procedure HandleRequest(ReqText: Text) ResText: Text
    var
        ReqJson: JsonObject;
        MethodTok: JsonToken;
        ParamsTok: JsonToken;
        ReqIdTok: JsonToken;
        Method: Text;
        Params: JsonObject;
        RequestId: Integer;
    begin
        if not ReqJson.ReadFrom(ReqText) then
            exit('{"Success":false,"ErrorMessage":"Invalid request JSON"}');

        if ReqJson.Get('requestId', ReqIdTok) then
            RequestId := ReqIdTok.AsValue().AsInteger();
        if ReqJson.Get('method', MethodTok) then
            Method := MethodTok.AsValue().AsText();
        if ReqJson.Get('parameters', ParamsTok) then
            if ParamsTok.IsObject() then
                Params := ParamsTok.AsObject();

        case Method of
            '__SET_USER__':
                exit(HandleSetUser(Params));
            '__QUERY_STATE__':
                exit(HandleQueryState(Params));
            '__CONFIGURE_EFT_MOCK__':
                exit(HandleConfigureEftMock(Params));
            '__CLOSE_POS_UNIT__':
                exit(HandleClosePosUnit(Params));
            else
                exit(InvokeDragonglassMethod(RequestId, Method, Params));
        end;
    end;

    local procedure HandleSetUser(Params: JsonObject) ResText: Text
    var
        POSSession: Codeunit "NPR POS Session";
        POSPageStack: Codeunit "NPR POS Page Stack";
        Tok: JsonToken;
        UserName: Code[50];
        UnitNo: Code[10];
        Resp: JsonObject;
    begin
        if Params.Get('username', Tok) then
            UserName := CopyStr(UpperCase(Tok.AsValue().AsText()), 1, MaxStrLen(UserName));
        if Params.Get('posUnitNo', Tok) then
            UnitNo := CopyStr(Tok.AsValue().AsText(), 1, MaxStrLen(UnitNo));

        if UnitNo = '' then
            UnitNo := MapPlaywrightUserToPosUnit(UserName);

        if UnitNo <> '' then
            BindActiveUserToPosUnit(UnitNo);

        POSSession.ClearAll();
        Clear(POSSession);
        _PageId := CreateGuid();
        POSSession.SetPageId(_PageId);
        POSPageStack.SetIsPOSStack(true);

        Resp.Add('Success', true);
        Resp.Add('username', UserName);
        Resp.Add('posUnitNo', UnitNo);
        Resp.WriteTo(ResText);
    end;

    local procedure HandleClosePosUnit(Params: JsonObject) ResText: Text
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        POSUnit: Record "NPR POS Unit";
        Tok: JsonToken;
        UnitNo: Code[10];
        Resp: JsonObject;
    begin
        UnitNo := '01';
        if Params.Get('unitNo', Tok) then
            UnitNo := CopyStr(Tok.AsValue().AsText(), 1, MaxStrLen(UnitNo));

        POSUnit.Get(UnitNo);
        POSUnit.Validate(Status, POSUnit.Status::CLOSED);
        POSUnit.Modify();

        Resp.Add('Success', true);
        Resp.Add('unitNo', UnitNo);
        Resp.Add('unitStatus', BridgeCommon.FormatUnitStatus(POSUnit.Status));
        Resp.WriteTo(ResText);
    end;

    local procedure MapPlaywrightUserToPosUnit(UserName: Code[50]): Code[10]
    begin
        case UserName of
            'OLDRESTUSER', 'RESTUSER':
                exit('04');
            'MPOSUSER':
                exit('03');
            'E2EWORKER1':
                exit('01');
            'E2EWORKER2':
                exit('02');
            'E2EWORKER3':
                exit('05');
            else
                exit('01');
        end;
    end;

    local procedure BindActiveUserToPosUnit(PosUnitNo: Code[10])
    var
        UserSetup: Record "User Setup";
        ActiveUserId: Code[50];
    begin
        ActiveUserId := CopyStr(UserId(), 1, MaxStrLen(ActiveUserId));
        if not UserSetup.Get(ActiveUserId) then begin
            UserSetup.Init();
            UserSetup."User ID" := ActiveUserId;
            UserSetup."NPR POS Unit No." := PosUnitNo;
            UserSetup.Insert(true);
        end else begin
            UserSetup."NPR POS Unit No." := PosUnitNo;
            UserSetup.Modify(true);
        end;
    end;

    local procedure InvokeDragonglassMethod(RequestId: Integer; Method: Text; Params: JsonObject) ResText: Text
    var
        POSBackgroundTaskAPI: Codeunit "NPR POS Background Task API";
        POSSession: Codeunit "NPR POS Session";
        POSDragonglassRunMethod: Codeunit "NPR POS Dragonglass Run Method";
        POSPageStackCheck: Codeunit "NPR POS Page Stack Check";
        Response: JsonObject;
        Success: Boolean;
        ErrorText: Text;
    begin
        if Method = 'KeepAlive' then begin
            Response.Add('RequestID', RequestId);
            Response.Add('Success', true);
            Response.WriteTo(ResText);
            exit;
        end;

        if Method = 'FrameworkReady' then begin
            POSBackgroundTaskAPI.Initialize(_POSBackgroundTaskManager);
            POSSession.Constructor(POSBackgroundTaskAPI);
            if POSSession.GetErrorOnInitialize() then begin
                ErrorText := GetLastErrorText();
                Response.Add('RequestID', RequestId);
                Response.Add('Success', false);
                Response.Add('ErrorMessage', ErrorText);
            end else begin
                Response.Add('RequestID', RequestId);
                Response.Add('Success', true);
            end;
            Response.WriteTo(ResText);
            exit;
        end;

        POSSession.PopResponseQueue();
        _POSBackgroundTaskManager.ClearQueues();
        BindSubscription(POSPageStackCheck);
        ClearLastError();

        POSDragonglassRunMethod.SetMethodParameters(Method, Params);
        Success := POSDragonglassRunMethod.Run();
        UnbindSubscription(POSPageStackCheck);

        Response.Add('RequestID', RequestId);
        Response.Add('Success', Success);
        if Success then
            Response.Add('Responses', POSSession.PopResponseQueue())
        else
            Response.Add('ErrorMessage', GetLastErrorText());

        Response.WriteTo(ResText);
    end;

    local procedure HandleConfigureEftMock(Params: JsonObject) ResText: Text
    var
        EFTSetup: Record "NPR EFT Setup";
        EFTMockProt: Codeunit "NPR EFT Mock Client Prot.";
        Tok: JsonToken;
        UnitNo: Code[10];
        PaymentTypeCode: Code[10];
        IntegrationCode: Code[20];
        Resp: JsonObject;
    begin
        UnitNo := '01';
        if Params.Get('unitNo', Tok) then
            UnitNo := CopyStr(Tok.AsValue().AsText(), 1, MaxStrLen(UnitNo));
        PaymentTypeCode := 'T';
        if Params.Get('paymentType', Tok) then
            PaymentTypeCode := CopyStr(Tok.AsValue().AsText(), 1, MaxStrLen(PaymentTypeCode));

        IntegrationCode := CopyStr(EFTMockProt.IntegrationType(), 1, MaxStrLen(IntegrationCode));
        if EFTSetup.Get(UnitNo, PaymentTypeCode) then begin
            EFTSetup."EFT Integration Type" := IntegrationCode;
            EFTSetup.Modify();
        end else begin
            EFTSetup.Init();
            EFTSetup."POS Unit No." := UnitNo;
            EFTSetup."Payment Type POS" := PaymentTypeCode;
            EFTSetup."EFT Integration Type" := IntegrationCode;
            EFTSetup.Insert();
        end;

        Resp.Add('Success', true);
        Resp.Add('unitNo', UnitNo);
        Resp.Add('paymentType', PaymentTypeCode);
        Resp.Add('integrationType', IntegrationCode);
        Resp.WriteTo(ResText);
    end;

    local procedure HandleQueryState(Params: JsonObject) ResText: Text
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        UserSetup: Record "User Setup";
        Tok: JsonToken;
        UnitNo: Code[10];
    begin
        if Params.Get('unitNo', Tok) then
            UnitNo := CopyStr(Tok.AsValue().AsText(), 1, MaxStrLen(UnitNo));
        if (UnitNo = '') and UserSetup.Get(CopyStr(UserId(), 1, MaxStrLen(UserSetup."User ID"))) then
            UnitNo := UserSetup."NPR POS Unit No.";

        exit(BridgeCommon.BuildQueryStateJson(UnitNo, true));
    end;
}
