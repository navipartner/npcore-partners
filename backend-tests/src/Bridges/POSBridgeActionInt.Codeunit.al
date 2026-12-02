codeunit 85701 "NPR POS Bridge Action Int."
{
    Access = Public;

    var
        _PageId: Guid;
        _POSBackgroundTaskManager: Codeunit "NPR POS Backgr. Task Manager";
        _ActiveUnitNo: Code[10];
        _PendingReq: Text;
        _PendingRes: Text;

    trigger OnRun()
    begin
        _PendingRes := DispatchCommand(_PendingReq);
    end;

    internal procedure SetPendingCall(ReqText: Text; PageIdParam: Guid; ActiveUnitNoParam: Code[10])
    begin
        _PendingReq := ReqText;
        _PendingRes := '';
        _PageId := PageIdParam;
        _ActiveUnitNo := ActiveUnitNoParam;
    end;

    internal procedure GetPendingResult(var PageIdOut: Guid; var ActiveUnitNoOut: Code[10]): Text
    begin
        PageIdOut := _PageId;
        ActiveUnitNoOut := _ActiveUnitNo;
        exit(_PendingRes);
    end;

    procedure InitializeBase()
    var
        TempAction: Record "NPR POS Action" temporary;
    begin
        TempAction.DiscoverActions();
        Commit();
    end;

    procedure RunSessionLoop()
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        POSSession: Codeunit "NPR POS Session";
        POSPageStack: Codeunit "NPR POS Page Stack";
        ReqName: Text;
        ReqDoneName: Text;
        ResName: Text;
        ResDoneName: Text;
        ReqText: Text;
        ResText: Text;
        Seq: Integer;
        Done: Boolean;
    begin
        POSSession.ClearAll();
        Clear(POSSession);
        _POSBackgroundTaskManager.ClearQueues();
        _ActiveUnitNo := '';
        _PageId := CreateGuid();
        POSSession.SetPageId(_PageId);
        POSPageStack.SetIsPOSStack(true);

        if Exists('ready.done') then
            Erase('ready.done');
        if Exists('ready.json') then
            Erase('ready.json');
        BridgeCommon.WriteUtf8File('ready.json', '{"ready":true,"mode":"action-integration"}');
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
                    ResText := RunIsolatedDispatch(ReqText);

                ResName := StrSubstNo('res_%1.json', Seq);
                ResDoneName := StrSubstNo('res_%1.done', Seq);
                BridgeCommon.WriteUtf8File(ResName, ResText);
                BridgeCommon.WriteUtf8File(ResDoneName, '1');

                Seq += 1;
            end;
        until Done;
    end;

    local procedure DispatchCommand(ReqText: Text) ResText: Text
    var
        ReqObj: JsonObject;
        CmdTok: JsonToken;
        ParamsTok: JsonToken;
        Cmd: Text;
        Params: JsonObject;
    begin
        if not ReqObj.ReadFrom(ReqText) then
            exit('{"Success":false,"ErrorMessage":"Invalid JSON command"}');

        if ReqObj.Get('command', CmdTok) then
            Cmd := CmdTok.AsValue().AsText();
        if ReqObj.Get('params', ParamsTok) then
            if ParamsTok.IsObject() then
                Params := ParamsTok.AsObject();

        case Cmd of
            'setFeatureMode':
                exit(CmdSetFeatureMode(Params));
            'seedMinimalPos':
                exit(CmdSeedMinimalPos(Params));
            'getActionDefaults':
                exit(CmdGetActionDefaults(Params));
            'invokeActionStep':
                exit(CmdInvokeActionStep(Params));
            'queryState':
                exit(CmdQueryState(Params));
            else
                exit(StrSubstNo('{"Success":false,"ErrorMessage":"Unknown command: %1"}', Cmd));
        end;
    end;

    local procedure RunIsolatedDispatch(ReqText: Text) ResText: Text
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        Worker: Codeunit "NPR POS Bridge Action Int.";
        ReqObj: JsonObject;
        CmdTok: JsonToken;
        ParamsTok: JsonToken;
        Cmd: Text;
        Params: JsonObject;
    begin
        Commit();
        if ReqObj.ReadFrom(ReqText) and ReqObj.Get('command', CmdTok) then begin
            Cmd := CmdTok.AsValue().AsText();
            if ReqObj.Get('params', ParamsTok) and ParamsTok.IsObject() then
                Params := ParamsTok.AsObject();
            if Cmd = 'invokeActionStep' then begin
                ResText := CmdInvokeActionStep(Params);
                Commit();
                exit(ResText);
            end;
        end;

        ClearLastError();
        Worker.SetPendingCall(ReqText, _PageId, _ActiveUnitNo);
        if Worker.Run() then begin
            Commit();
            ResText := Worker.GetPendingResult(_PageId, _ActiveUnitNo);
            if Cmd = 'seedMinimalPos' then begin
                ResText := FinishMinimalPosSessionInit(ResText);
                Commit();
            end;
        end else
            ResText := BridgeCommon.FormatErrorJson(GetLastErrorText() + ' | ' + GetLastErrorCallStack());
    end;

    local procedure FinishMinimalPosSessionInit(SeedResText: Text) ResText: Text
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        POSSession: Codeunit "NPR POS Session";
        POSPageStack: Codeunit "NPR POS Page Stack";
        POSPageStackCheck: Codeunit "NPR POS Page Stack Check";
        POSBackgroundTaskAPI: Codeunit "NPR POS Background Task API";
        POSDragonglassRunMethod: Codeunit "NPR POS Dragonglass Run Method";
        InitParams: JsonObject;
    begin
        POSSession.ClearAll();
        Clear(POSSession);
        _POSBackgroundTaskManager.ClearQueues();
        _PageId := CreateGuid();
        POSSession.SetPageId(_PageId);
        POSPageStack.SetIsPOSStack(true);
        POSBackgroundTaskAPI.Initialize(_POSBackgroundTaskManager);
        POSSession.Constructor(POSBackgroundTaskAPI);

        BindSubscription(POSPageStackCheck);
        ClearLastError();
        POSDragonglassRunMethod.SetMethodParameters('InitializationComplete', InitParams);
        if not POSDragonglassRunMethod.Run() then begin
            UnbindSubscription(POSPageStackCheck);
            exit(BridgeCommon.FormatErrorJson('InitializationComplete failed: ' + GetLastErrorText() + ' | ' + GetLastErrorCallStack()));
        end;
        POSSession.PopResponseQueue();
        UnbindSubscription(POSPageStackCheck);
        exit(SeedResText);
    end;

    local procedure CmdSetFeatureMode(Params: JsonObject) ResText: Text
    var
        LibraryAlRunnerFeatures: Codeunit "NPR Library - AL Runner Feat.";
        Tok: JsonToken;
        Mode: Text;
        Resp: JsonObject;
    begin
        Mode := 'off';
        if Params.Get('mode', Tok) then
            Mode := LowerCase(Tok.AsValue().AsText());

        LibraryAlRunnerFeatures.InitializeAllFeatures(Mode = 'on');

        Resp.Add('Success', true);
        Resp.Add('mode', Mode);
        Resp.WriteTo(ResText);
    end;

    local procedure CmdSeedMinimalPos(Params: JsonObject) ResText: Text
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryEFT: Codeunit "NPR Library - EFT";
        LibraryAlRunnerFeatures: Codeunit "NPR Library - AL Runner Feat.";
        InventorySetup: Record "Inventory Setup";
        POSSetup: Record "NPR POS Setup";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        POSPaymentMethodCash: Record "NPR POS Payment Method";
        POSPaymentMethodEft: Record "NPR POS Payment Method";
        EFTSetup: Record "NPR EFT Setup";
        EFTMockProt: Codeunit "NPR EFT Mock Client Prot.";
        Salesperson: Record "Salesperson/Purchaser";
        UserSetup: Record "User Setup";
        POSLayout: Record "NPR POS Layout";
        TempAction: Record "NPR POS Action" temporary;
        POSSession: Codeunit "NPR POS Session";
        ItemRec: Record Item;
        Tok: JsonToken;
        ItemsArr: JsonArray;
        ItemTok: JsonToken;
        ItemObj: JsonObject;
        FeatureMode: Text;
        SalespersonPin: Text;
        UnitClosed: Boolean;
        IncludeEftMock: Boolean;
        Resp: JsonObject;
        SeededItems: JsonArray;
        ItemInfo: JsonObject;
        ItemDesc: Text;
        ItemPrice: Decimal;
        ItemNoText: Text;
    begin
        POSSession.ClearAll();
        Clear(POSSession);
        _POSBackgroundTaskManager.ClearQueues();

        FeatureMode := 'off';
        if Params.Get('featureMode', Tok) then
            FeatureMode := LowerCase(Tok.AsValue().AsText());

        SalespersonPin := '1';
        if Params.Get('salespersonPin', Tok) then
            SalespersonPin := Tok.AsValue().AsText();

        UnitClosed := false;
        if Params.Get('unitClosed', Tok) then
            UnitClosed := Tok.AsValue().AsBoolean();

        IncludeEftMock := true;
        if Params.Get('includeEftMock', Tok) then
            IncludeEftMock := Tok.AsValue().AsBoolean();

        if InventorySetup.Get() then begin
            InventorySetup."Automatic Cost Posting" := false;
            InventorySetup."Automatic Cost Adjustment" := InventorySetup."Automatic Cost Adjustment"::Never;
            InventorySetup.Modify();
        end;
        LibraryAlRunnerFeatures.InitializeAllFeatures(FeatureMode = 'on');

        TempAction.DiscoverActions();

        LibraryPOSMasterData.CreatePOSSetup(POSSetup);
        POSSetup.Validate("Login Action Code", 'LOGIN');
        POSSetup.Validate("Text Enter Action Code", 'TEXT_ENTER');
        POSSetup.Validate("Item Insert Action Code", 'ITEM');
        POSSetup.Validate("Payment Action Code", 'PAYMENT_2');
        POSSetup.Validate("Customer Action Code", 'CUSTOMER_SELECT');
        POSSetup.Modify(true);

        LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
        LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
        LibraryPOSMasterData.CreatePOSUnit(POSUnit, POSStore.Code, POSPostingProfile.Code);
        LibraryPOSMasterData.DontPrintReceiptOnSaleEnd(POSUnit);

        LibraryPOSMasterData.CreatePOSPaymentMethod(POSPaymentMethodCash, POSPaymentMethodCash."Processing Type"::CASH, '', false);
        POSPaymentMethodCash."Rounding Precision" := 0.01;
        POSPaymentMethodCash.Modify();
        LibraryPOSMasterData.CreatePOSPostingSetupSet(POSStore.Code, POSPaymentMethodCash.Code, '');

        if IncludeEftMock then begin
            LibraryEFT.CreateEFTPaymentTypePOS(POSPaymentMethodEft, POSUnit, POSStore);
            POSPaymentMethodEft."Rounding Precision" := 0.01;
            POSPaymentMethodEft.Modify();
            LibraryPOSMasterData.CreatePOSPostingSetupSet(POSStore.Code, POSPaymentMethodEft.Code, '');
            EFTSetup.Init();
            EFTSetup."POS Unit No." := POSUnit."No.";
            EFTSetup."Payment Type POS" := POSPaymentMethodEft.Code;
            EFTSetup."EFT Integration Type" := CopyStr(EFTMockProt.IntegrationType(), 1, MaxStrLen(EFTSetup."EFT Integration Type"));
            EFTSetup.Insert();
        end;

        LibraryPOSMasterData.CreateSalespersonForPOSUsage(Salesperson);
        Salesperson."NPR Register Password" := CopyStr(SalespersonPin, 1, MaxStrLen(Salesperson."NPR Register Password"));
        Salesperson.Modify();

        if Params.Get('items', Tok) then begin
            ItemsArr := Tok.AsArray();
            foreach ItemTok in ItemsArr do begin
                ItemObj := ItemTok.AsObject();
                LibraryPOSMasterData.CreateItemForPOSSaleUsage(ItemRec, POSUnit, POSStore);
                if ItemObj.Get('description', Tok) then begin
                    ItemDesc := Tok.AsValue().AsText();
                    ItemRec.Description := CopyStr(ItemDesc, 1, MaxStrLen(ItemRec.Description));
                end;
                if ItemObj.Get('unitPrice', Tok) then begin
                    ItemPrice := Tok.AsValue().AsDecimal();
                    ItemRec."Unit Price" := ItemPrice;
                end;
                ItemRec.Modify();
                Clear(ItemInfo);
                ItemNoText := ItemRec."No.";
                ItemInfo.Add('no', ItemNoText);
                ItemInfo.Add('description', ItemRec.Description);
                ItemInfo.Add('unitPrice', ItemRec."Unit Price");
                SeededItems.Add(ItemInfo);
            end;
        end else begin
            LibraryPOSMasterData.CreateItemForPOSSaleUsage(ItemRec, POSUnit, POSStore);
            ItemRec.Description := 'Test Item';
            ItemRec."Unit Price" := 35;
            ItemRec.Modify();
            Clear(ItemInfo);
            ItemInfo.Add('no', ItemRec."No.");
            ItemInfo.Add('description', ItemRec.Description);
            ItemInfo.Add('unitPrice', ItemRec."Unit Price");
            SeededItems.Add(ItemInfo);
        end;

        LibraryPOSMasterData.ItemReferenceCleanup();

        if not POSLayout.Get('MINIMAL') then begin
            POSLayout.Init();
            POSLayout.Code := 'MINIMAL';
            POSLayout.Description := 'Minimal Action Integration Layout';
            POSLayout."Template Name" := 'Classic1';
            POSLayout.Insert(true);
        end;
        POSUnit."POS Layout Code" := POSLayout.Code;
        if UnitClosed then
            POSUnit.Validate(Status, POSUnit.Status::CLOSED)
        else
            OpenPOSUnitWithoutCommit(POSUnit);
        POSUnit.Modify();

        if not UserSetup.Get(CopyStr(UserId(), 1, MaxStrLen(UserSetup."User ID"))) then begin
            UserSetup.Init();
            UserSetup."User ID" := CopyStr(UserId(), 1, MaxStrLen(UserSetup."User ID"));
            UserSetup."NPR POS Unit No." := POSUnit."No.";
            UserSetup.Insert(true);
        end else begin
            UserSetup."NPR POS Unit No." := POSUnit."No.";
            UserSetup.Modify(true);
        end;

        _ActiveUnitNo := POSUnit."No.";

        Resp.Add('Success', true);
        Resp.Add('featureMode', FeatureMode);
        Resp.Add('storeCode', POSStore.Code);
        Resp.Add('posUnitNo', POSUnit."No.");
        Resp.Add('unitStatus', BridgeCommon.FormatUnitStatus(POSUnit.Status));
        Resp.Add('salespersonCode', Salesperson.Code);
        Resp.Add('salespersonPin', SalespersonPin);
        Resp.Add('cashMethodCode', POSPaymentMethodCash.Code);
        if IncludeEftMock then
            Resp.Add('eftMockMethodCode', POSPaymentMethodEft.Code);
        Resp.Add('items', SeededItems);
        Resp.WriteTo(ResText);
    end;

    local procedure BuildActionDefaultParams(ActionName: Text) DefaultParams: JsonObject
    var
        ActionParam: Record "NPR POS Action Parameter";
        OptionsJson: JsonObject;
        BoolVal: Boolean;
        IntVal: Integer;
        DecVal: Decimal;
        DateVal: Date;
    begin
        ActionParam.SetRange("POS Action Code", CopyStr(ActionName, 1, MaxStrLen(ActionParam."POS Action Code")));
        if ActionParam.FindSet() then
            repeat
                case ActionParam."Data Type" of
                    ActionParam."Data Type"::Boolean:
                        begin
                            BoolVal := false;
                            if ActionParam."Default Value" <> '' then
                                Evaluate(BoolVal, ActionParam."Default Value", 9);
                            DefaultParams.Add(ActionParam.Name, BoolVal);
                        end;
                    ActionParam."Data Type"::Integer:
                        begin
                            IntVal := 0;
                            if ActionParam."Default Value" <> '' then
                                Evaluate(IntVal, ActionParam."Default Value", 9);
                            DefaultParams.Add(ActionParam.Name, IntVal);
                        end;
                    ActionParam."Data Type"::Decimal:
                        begin
                            DecVal := 0;
                            if ActionParam."Default Value" <> '' then
                                Evaluate(DecVal, ActionParam."Default Value", 9);
                            DefaultParams.Add(ActionParam.Name, DecVal);
                        end;
                    ActionParam."Data Type"::Date:
                        begin
                            DateVal := 0D;
                            if ActionParam."Default Value" <> '' then
                                Evaluate(DateVal, ActionParam."Default Value", 9);
                            DefaultParams.Add(ActionParam.Name, DateVal);
                        end;
                    ActionParam."Data Type"::Option:
                        begin
                            DefaultParams.Add(ActionParam.Name, ActionParam.GetOptionInt(ActionParam."Default Value"));
                            Clear(OptionsJson);
                            ActionParam.GetOptionsDictionary(OptionsJson);
                            DefaultParams.Add('_option_' + ActionParam.Name, OptionsJson);
                        end;
                    else
                        DefaultParams.Add(ActionParam.Name, ActionParam."Default Value");
                end;
            until ActionParam.Next() = 0;
    end;

    local procedure CmdGetActionDefaults(Params: JsonObject) ResText: Text
    var
        TempParams: Record "NPR POS Action Parameter" temporary;
        WorkflowConfig: Codeunit "NPR POS Workflow Config";
        Workflow: Interface "NPR IPOS Workflow";
        Tok: JsonToken;
        ActionName: Text;
        WorkflowOrdinal: Integer;
        DefaultParams: JsonObject;
        CaptionsObj: JsonObject;
        Labels: Dictionary of [Text, Text];
        ParamNames: Dictionary of [Text, Text];
        ParamDescs: Dictionary of [Text, Text];
        ParamOpts: Dictionary of [Text, Text];
        LabelKey: Text;
        JsCode: Text;
        Unattended: Boolean;
        BoundToDS: Boolean;
        DataSource: Text;
        CustomJsMethod: Text;
        CustomJsCode: Text;
        NonBlocking: Boolean;
        InsertPlaceholder: Boolean;
        HideSelected: Boolean;
        DescText: Text;
        Resp: JsonObject;
    begin
        if Params.Get('actionName', Tok) then
            ActionName := Tok.AsValue().AsText();

        DefaultParams := BuildActionDefaultParams(ActionName);

        if Enum::"NPR POS Workflow".Names().Contains(ActionName) then begin
            WorkflowOrdinal := Enum::"NPR POS Workflow".Ordinals().Get(Enum::"NPR POS Workflow".Names().IndexOf(ActionName));
            if WorkflowOrdinal <> 0 then begin
                Workflow := Enum::"NPR POS Workflow".FromInteger(WorkflowOrdinal);
                WorkflowConfig.SetActionCode(ActionName);
                Workflow.Register(WorkflowConfig);
                WorkflowConfig.GetWorkflowParameters(
                    TempParams, JsCode, Unattended, BoundToDS, DataSource, CustomJsMethod, CustomJsCode, NonBlocking, InsertPlaceholder, HideSelected, DescText);
                WorkflowConfig.GetWorkflowCaptions(Labels, ParamNames, ParamDescs, ParamOpts);
                foreach LabelKey in Labels.Keys() do
                    CaptionsObj.Add(LabelKey, Labels.Get(LabelKey));
            end;
        end;

        Resp.Add('Success', true);
        Resp.Add('actionName', ActionName);
        Resp.Add('parameters', DefaultParams);
        Resp.Add('captions', CaptionsObj);
        if JsCode <> '' then
            Resp.Add('javascript', JsCode);
        Resp.WriteTo(ResText);
    end;

    local procedure CmdInvokeActionStep(Params: JsonObject) ResText: Text
    var
        POSSession: Codeunit "NPR POS Session";
        POSDragonglassRunMethod: Codeunit "NPR POS Dragonglass Run Method";
        POSPageStackCheck: Codeunit "NPR POS Page Stack Check";
        InvokeParams: JsonObject;
        CtxObj: JsonObject;
        ActionParamsObj: JsonObject;
        Tok: JsonToken;
        ActionName: Text;
        StepName: Text;
        WorkflowId: Integer;
        ActionId: Integer;
        Success: Boolean;
        Responses: JsonArray;
        Response: JsonObject;
    begin
        if Params.Get('actionName', Tok) then
            ActionName := Tok.AsValue().AsText();
        if Params.Get('step', Tok) then
            StepName := Tok.AsValue().AsText();
        WorkflowId := 10;
        if Params.Get('workflowId', Tok) then
            WorkflowId := Tok.AsValue().AsInteger();
        ActionId := 1;
        if Params.Get('actionId', Tok) then
            ActionId := Tok.AsValue().AsInteger();

        if Params.Get('context', Tok) then
            if Tok.IsObject() then
                CtxObj := Tok.AsObject();
        if Params.Get('parameters', Tok) then
            if Tok.IsObject() then
                ActionParamsObj := Tok.AsObject();

        if CtxObj.Contains('parameters') then
            CtxObj.Remove('parameters');
        CtxObj.Add('parameters', ActionParamsObj);
        if not CtxObj.Contains('workflowEngine') then
            CtxObj.Add('workflowEngine', '2.0');

        InvokeParams.Add('name', ActionName);
        InvokeParams.Add('step', StepName);
        InvokeParams.Add('id', WorkflowId);
        InvokeParams.Add('actionId', ActionId);
        InvokeParams.Add('context', CtxObj);

        POSSession.PopResponseQueue();
        _POSBackgroundTaskManager.ClearQueues();
        BindSubscription(POSPageStackCheck);
        ClearLastError();

        POSDragonglassRunMethod.SetMethodParameters('OnAction20', InvokeParams);
        Success := POSDragonglassRunMethod.Run();
        UnbindSubscription(POSPageStackCheck);

        Response.Add('Success', Success);
        if Success then begin
            Responses := POSSession.PopResponseQueue();
            Response.Add('Responses', Responses);
        end else
            Response.Add('ErrorMessage', GetLastErrorText());

        Response.WriteTo(ResText);
    end;

    local procedure OpenPOSUnitWithoutCommit(var POSUnit: Record "NPR POS Unit")
    var
        POSManagePOSUnit: Codeunit "NPR POS Manage POS Unit";
        POSCreateEntry: Codeunit "NPR POS Create Entry";
        Setup: Codeunit "NPR POS Setup";
        OpeningEntryNo: Integer;
    begin
        POSManagePOSUnit.ClosePOSUnitOpenPeriods(POSUnit."POS Store Code", POSUnit."No.");
        POSManagePOSUnit.OpenPosUnit(POSUnit);
        OpeningEntryNo := POSCreateEntry.InsertUnitOpenEntry(POSUnit."No.", Setup.Salesperson());
        POSManagePOSUnit.SetOpeningEntryNo(POSUnit."No.", OpeningEntryNo);
    end;

    local procedure CmdQueryState(Params: JsonObject) ResText: Text
    var
        BridgeCommon: Codeunit "NPR POS Bridge Common";
        Tok: JsonToken;
        UnitNo: Code[10];
    begin
        UnitNo := _ActiveUnitNo;
        if Params.Get('unitNo', Tok) then
            UnitNo := CopyStr(Tok.AsValue().AsText(), 1, MaxStrLen(UnitNo));

        exit(BridgeCommon.BuildQueryStateJson(UnitNo, false));
    end;
}
