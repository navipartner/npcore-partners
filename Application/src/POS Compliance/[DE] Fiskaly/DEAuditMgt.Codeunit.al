codeunit 6014444 "NPR DE Audit Mgt."
{
    Access = Internal;
    SingleInstance = true;

    var
        _SaleTransactionStartSuppressed: Boolean;

    procedure HandlerCode(): Code[20]
    begin
        exit('DE_FISKALY');
    end;

    local procedure IsAuditEnabled(POSAuditProfileCode: Code[20]): Boolean
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        if not POSAuditProfile.Get(POSAuditProfileCode) then
            exit(false);
        exit(IsAuditEnabled(POSAuditProfile));
    end;

    local procedure IsAuditEnabled(POSAuditProfile: Record "NPR POS Audit Profile"): Boolean
    begin
        exit(POSAuditProfile."Audit Handler" = HandlerCode());
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR DE Fiscalization Setup", 'R')]
    internal procedure IsFiscalizationEnabled(): Boolean
    var
        DEFiscalizationSetup: Record "NPR DE Fiscalization Setup";
    begin
        if not DEFiscalizationSetup.Get() then
            exit(false);

        exit(DEFiscalizationSetup."Enable DE Fiscal");
    end;

    procedure ShouldDisplayNotification(POSAuditProfile: Record "NPR POS Audit Profile"; xPOSAuditProfile: Record "NPR POS Audit Profile"): Boolean
    var
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
    begin
        if not IsAuditEnabled(POSAuditProfile) then
            exit(false);
        if POSAuditProfile."Audit Handler" = xPOSAuditProfile."Audit Handler" then
            exit(false);
        exit(DETSSClient.IsEmpty());
    end;

    procedure OnActionShowSetup()
    begin
        Page.RunModal(Page::"NPR DE POS Unit Aux. Info List");
    end;

    procedure OnActionLearnMore()
    var
        LearnMoreLinkLbl: Label 'https://docs.navipartner.com/docs/fiscalization/germany/how-to/setup';
    begin
        Hyperlink(LearnMoreLinkLbl);
    end;

    [EventSubscriber(ObjectType::Page, Page::"NPR POS Audit Profiles", 'OnHandlePOSAuditProfileAdditionalSetup', '', true, true)]
    local procedure OnHandlePOSAuditProfileAdditionalSetup(POSAuditProfile: Record "NPR POS Audit Profile")
    begin
        if not IsAuditEnabled(POSAuditProfile) then
            exit;
        OnActionShowSetup();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Audit Log Mgt.", 'OnLookupAuditHandler', '', true, true)]
    local procedure OnLookupAuditHandler(var tmpRetailList: Record "NPR Retail List" temporary)
    begin
        tmpRetailList.Number += 1;
        tmpRetailList.Choice := CopyStr(HandlerCode(), 1, MaxStrLen(tmpRetailList.Choice));
        tmpRetailList.Insert();
    end;

#if not (BC17 or BC18 or BC19)
    [EventSubscriber(ObjectType::Codeunit, Codeunit::"Environment Cleanup", 'OnClearCompanyConfig', '', false, false)]
    local procedure OnClearCompanyConfig(CompanyName: Text; SourceEnv: Enum "Environment Type"; DestinationEnv: Enum "Environment Type")
    var
        DEFiscalizationSetup: Record "NPR DE Fiscalization Setup";
        DEPOSUnitAuxInfo: Record "NPR DE POS Unit Aux. Info";
        DEAuditSetup: Record "NPR DE Audit Setup";
        DEEstablishment: Record "NPR DE Establishment";
        DETSS: Record "NPR DE TSS";
        DESecretMgt: Codeunit "NPR DE Secret Mgt.";
    begin
        if DestinationEnv <> DestinationEnv::Sandbox then
            exit;

        DEFiscalizationSetup.ChangeCompany(CompanyName);
        if not (DEFiscalizationSetup.Get() and DEFiscalizationSetup."Enable DE Fiscal") then
            exit;
        DEFiscalizationSetup.Delete();

        DEAuditSetup.ChangeCompany(CompanyName);
        if DEAuditSetup.FindSet(true) then begin
            if DESecretMgt.HasSecretKey(DEAuditSetup.ApiSecretLbl()) then
                DESecretMgt.RemoveSecretKey(DEAuditSetup.ApiSecretLbl());

            if DESecretMgt.HasSecretKey(DEAuditSetup.ApiKeyLbl()) then
                DESecretMgt.RemoveSecretKey(DEAuditSetup.ApiKeyLbl());

            Clear(DEAuditSetup."Taxpayer Created");
            DEAuditSetup.Modify();
        end;

        DETSS.ChangeCompany(CompanyName);
        if DETSS.FindSet(true) then begin
            if DESecretMgt.HasSecretKey(DETSS.AdminPINSecretLbl()) then
                DESecretMgt.RemoveSecretKey(DETSS.AdminPINSecretLbl());

            if DESecretMgt.HasSecretKey(DETSS.AdminPUKSecretLbl()) then
                DESecretMgt.RemoveSecretKey(DETSS.AdminPUKSecretLbl());

            Clear(DETSS."Fiskaly TSS Created at");
            Clear(DETSS."Fiskaly TSS State");
            DETSS.Modify();
        end;

        DEPOSUnitAuxInfo.ChangeCompany(CompanyName);
        if DEPOSUnitAuxInfo.FindSet(true) then
            repeat
                Clear(DEPOSUnitAuxInfo."Additional Data Created");
                Clear(DEPOSUnitAuxInfo."Additional Data Decommissioned");
                Clear(DEPOSUnitAuxInfo."Fiskaly Client Created at");
                DEPOSUnitAuxInfo.Modify();
            until DEPOSUnitAuxInfo.Next() = 0;

        DEEstablishment.ChangeCompany(CompanyName);
        if DEEstablishment.FindSet(true) then
            repeat
                Clear(DEEstablishment.Created);
                Clear(DEEstablishment.Decommissioned);
                DEEstablishment.Modify();
            until DEEstablishment.Next() = 0;
    end;
#endif

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Audit Log Mgt.", 'OnHandleAuditLogBeforeInsert', '', true, true)]
    local procedure OnHandleAuditLogBeforeInsert(var POSAuditLog: Record "NPR POS Audit Log")
    var
        DeAuditAux: Record "NPR DE POS Audit Log Aux. Info";
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        POSUnit: Record "NPR POS Unit";
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
    begin
        if (POSAuditLog."Active POS Unit No." = '') then
            POSAuditLog."Active POS Unit No." := POSAuditLog."Acted on POS Unit No.";
        if not DETSSClient.Get(POSAuditLog."Active POS Unit No.") then
            exit;
        if not POSUnit.Get(POSAuditLog."Active POS Unit No.") then
            exit;
        if not IsAuditEnabled(POSUnit."POS Audit Profile") then
            exit;

        case POSAuditLog."Action Type" of
            POSAuditLog."Action Type"::DIRECT_SALE_END:
                begin
                    InitDeAuxInfo(DeAuditAux, DETSSClient, POSAuditLog, Enum::"NPR DE Fiskaly Receipt Type"::RECEIPT);
                    ContinueStartedSaleTransaction(DeAuditAux);
                    OnHandleDEAuditAuxLogBeforeInsert(DeAuditAux);
                    DeAuditAux.Insert(true);
                    DEFiskalyCommunication.SendSaleEndDocument(DeAuditAux);
                end;
            POSAuditLog."Action Type"::CANCEL_SALE_END:
                begin
                    InitDeAuxInfo(DeAuditAux, DETSSClient, POSAuditLog, Enum::"NPR DE Fiskaly Receipt Type"::CANCELLATION);
                    ContinueStartedSaleTransaction(DeAuditAux);
                    OnHandleDEAuditAuxLogBeforeInsert(DeAuditAux);
                    DeAuditAux.Insert(true);
                    DEFiskalyCommunication.SendSaleEndDocument(DeAuditAux);
                end;
            POSAuditLog."Action Type"::SALE_PARK:
                CloseParkedSaleTransaction(DETSSClient, POSAuditLog);
        end;
    end;

    local procedure CloseParkedSaleTransaction(DETSSClient: Record "NPR DE POS Unit Aux. Info"; POSAuditLog: Record "NPR POS Audit Log")
    var
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
    begin
        DEPOSSaleFiskalyTrx.SetCurrentKey("POS Unit No.", "Park Requested");
        DEPOSSaleFiskalyTrx.SetRange("POS Unit No.", POSAuditLog."Active POS Unit No.");
        DEPOSSaleFiskalyTrx.SetRange("Park Requested", true);
        if not DEPOSSaleFiskalyTrx.FindFirst() then
            exit;

        CloseStartedSaleTransaction(DEPOSSaleFiskalyTrx, DETSSClient, POSAuditLog."Acted on POS Entry No.");
        DEPOSSaleFiskalyTrx.Delete();
    end;

    local procedure AbortSaleTransaction(SalePOS: Record "NPR POS Sale"; RestartOnNextLine: Boolean)
    var
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        POSCreateEntry: Codeunit "NPR POS Create Entry";
    begin
        if not DEPOSSaleFiskalyTrx.Get(SalePOS.SystemId) then
            exit;

        if not DEPOSSaleFiskalyTrx."Restart Pending" then
            if DETSSClient.Get(DEPOSSaleFiskalyTrx."POS Unit No.") then
                CloseStartedSaleTransaction(DEPOSSaleFiskalyTrx, DETSSClient, POSCreateEntry.InsertSaleAbortEntry(DEPOSSaleFiskalyTrx."POS Unit No.", SalePOS."Salesperson Code", SalePOS."Sales Ticket No."));

        if not RestartOnNextLine then begin
            DEPOSSaleFiskalyTrx.Delete();
            exit;
        end;

        DEPOSSaleFiskalyTrx."Fiskaly Transaction ID" := CreateGuid();
        DEPOSSaleFiskalyTrx."Latest Revision" := 0;
        DEPOSSaleFiskalyTrx."Park Requested" := false;
        DEPOSSaleFiskalyTrx."Restart Pending" := true;
        DEPOSSaleFiskalyTrx.Modify();
    end;

    local procedure CloseStartedSaleTransaction(DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx"; DETSSClient: Record "NPR DE POS Unit Aux. Info"; POSEntryNo: Integer)
    var
        DeAuditAux: Record "NPR DE POS Audit Log Aux. Info";
        TempDeAuditAux: Record "NPR DE POS Audit Log Aux. Info" temporary;
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
        Sentry: Codeunit "NPR Sentry";
    begin
        if DEPOSSaleFiskalyTrx."Restart Pending" then
            exit;

        if POSEntryNo = 0 then begin
            InitSaleTransactionAuxInfo(TempDeAuditAux, DETSSClient, 0, DEPOSSaleFiskalyTrx);
            if not DEFiskalyCommunication.TrySendCancellation(TempDeAuditAux) then
                Sentry.AddLastErrorIfProgrammingBug();
            exit;
        end;

        InitSaleTransactionAuxInfo(DeAuditAux, DETSSClient, POSEntryNo, DEPOSSaleFiskalyTrx);
        OnHandleDEAuditAuxLogBeforeInsert(DeAuditAux);
        DeAuditAux.Insert(true);
        DEFiskalyCommunication.SendCancellationDocument(DeAuditAux);
    end;

    internal procedure InsertReplacedTransactionCancellation(SaleDeAuditAux: Record "NPR DE POS Audit Log Aux. Info"; ReplacedTransaction: JsonToken)
    var
        DeAuditAux: Record "NPR DE POS Audit Log Aux. Info";
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        POSEntry: Record "NPR POS Entry";
        POSCreateEntry: Codeunit "NPR POS Create Entry";
        TransactionIdToken: JsonToken;
        ReplacedTransactionId: Guid;
        AbortEntryNo: Integer;
    begin
        if not ReplacedTransaction.SelectToken('_id', TransactionIdToken) then
            exit;
        ReplacedTransactionId := TransactionIdToken.AsValue().AsText();
        if not POSEntry.Get(SaleDeAuditAux."POS Entry No.") then
            exit;
        if not DETSSClient.Get(POSEntry."POS Unit No.") then
            exit;
        AbortEntryNo := POSCreateEntry.InsertSaleAbortEntry(POSEntry."POS Unit No.", POSEntry."Salesperson Code", POSEntry."Document No.");
        if AbortEntryNo = 0 then
            exit;

        InitDeAuxInfo(DeAuditAux, DETSSClient, AbortEntryNo, ReplacedTransactionId, Enum::"NPR DE Fiskaly Receipt Type"::CANCELLATION);
        if not DeAuxInfoInsertResponse(DeAuditAux, ReplacedTransaction) then begin
            InitDeAuxInfo(DeAuditAux, DETSSClient, AbortEntryNo, ReplacedTransactionId, Enum::"NPR DE Fiskaly Receipt Type"::CANCELLATION);
            SetErrorMsg(DeAuditAux);
        end;
        OnHandleDEAuditAuxLogBeforeInsert(DeAuditAux);
        DeAuditAux.Insert(true);
    end;

    local procedure InitSaleTransactionAuxInfo(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info"; DETSSClient: Record "NPR DE POS Unit Aux. Info"; POSEntryNo: Integer; DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx")
    begin
        InitDeAuxInfo(DeAuditAux, DETSSClient, POSEntryNo, DEPOSSaleFiskalyTrx."Fiskaly Transaction ID", Enum::"NPR DE Fiskaly Receipt Type"::CANCELLATION);
        if DEPOSSaleFiskalyTrx."Latest Revision" > 0 then
            SetSaleTransactionStarted(DeAuditAux, DEPOSSaleFiskalyTrx);
    end;

    local procedure ContinueStartedSaleTransaction(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info")
    var
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
    begin
        if not DEPOSSaleFiskalyTrx.Get(DeAuditAux."Transaction ID") then
            exit;
        DeAuditAux."Transaction ID" := DEPOSSaleFiskalyTrx."Fiskaly Transaction ID";
        if DEPOSSaleFiskalyTrx."Latest Revision" > 0 then
            SetSaleTransactionStarted(DeAuditAux, DEPOSSaleFiskalyTrx);
        DEPOSSaleFiskalyTrx.Delete();
    end;

    local procedure SetSaleTransactionStarted(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info"; DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx")
    begin
        DeAuditAux."Latest Revision" := DEPOSSaleFiskalyTrx."Latest Revision";
        DeAuditAux."Fiskaly Transaction State" := DeAuditAux."Fiskaly Transaction State"::ACTIVE;
        DeAuditAux."Fiscalization Status" := DeAuditAux."Fiscalization Status"::"Transaction Started";
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Sale Line", 'OnAfterInsertPOSSaleLineAfterCommit', '', false, false)]
    local procedure OnAfterInsertPOSSaleLineAfterCommit(var SaleLinePOS: Record "NPR POS Sale Line")
    var
        SalePOS: Record "NPR POS Sale";
    begin
        if not IsFiscalizationEnabled() then
            exit;
        if not SalePOS.Get(SaleLinePOS."Register No.", SaleLinePOS."Sales Ticket No.") then
            exit;
        if StartSaleTransaction(SalePOS, SalePOS.SystemId) then
            Commit();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Action: LoadPOSSvSl B", 'OnAfterLoadFromQuote', '', false, false)]
    local procedure OnAfterLoadFromQuote(POSQuoteEntry: Record "NPR POS Saved Sale Entry"; var SalePOS: Record "NPR POS Sale")
    begin
        if not IsFiscalizationEnabled() then
            exit;
        StartSaleTransaction(SalePOS, CreateGuid());
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Action: SavePOSSvSl B", 'OnBeforeSaveAsQuote', '', false, false)]
    local procedure OnBeforeSaveAsQuote(var SalePOS: Record "NPR POS Sale")
    var
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
    begin
        if not IsFiscalizationEnabled() then
            exit;
        if not DEPOSSaleFiskalyTrx.Get(SalePOS.SystemId) then
            exit;
        DEPOSSaleFiskalyTrx."Park Requested" := true;
        DEPOSSaleFiskalyTrx.Modify();
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Sale", 'OnAfterDeleteEvent', '', false, false)]
    local procedure OnAfterDeletePOSSale(var Rec: Record "NPR POS Sale"; RunTrigger: Boolean)
    begin
        if Rec.IsTemporary() then
            exit;
        if not IsFiscalizationEnabled() then
            exit;
        AbortSaleTransaction(Rec, false);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR NPRE Waiter Pad POS Mgt.", 'OnAfterCleanupSaleMovedToWaiterPad', '', false, false)]
    local procedure OnAfterCleanupSaleMovedToWaiterPad(var SalePOS: Record "NPR POS Sale")
    begin
        if not IsFiscalizationEnabled() then
            exit;
        AbortSaleTransaction(SalePOS, true);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR NpDc Non-POS App. Mgt.", 'OnBeforeRunRolledBackCouponApplication', '', false, false)]
    local procedure OnBeforeRunRolledBackCouponApplication()
    begin
        _SaleTransactionStartSuppressed := true;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR NpDc Non-POS App. Mgt.", 'OnAfterRunRolledBackCouponApplication', '', false, false)]
    local procedure OnAfterRunRolledBackCouponApplication()
    begin
        _SaleTransactionStartSuppressed := false;
    end;

    local procedure StartSaleTransaction(SalePOS: Record "NPR POS Sale"; FiskalyTransactionId: Guid): Boolean
    var
        TempDeAuditAux: Record "NPR DE POS Audit Log Aux. Info" temporary;
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSUnit: Record "NPR POS Unit";
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
        Sentry: Codeunit "NPR Sentry";
        RestartPending: Boolean;
    begin
        if _SaleTransactionStartSuppressed then
            exit(false);
        if IsNullGuid(SalePOS.SystemId) then
            exit(false);
        if DEPOSSaleFiskalyTrx.Get(SalePOS.SystemId) then begin
            if not DEPOSSaleFiskalyTrx."Restart Pending" then
                exit(false);
            RestartPending := true;
            FiskalyTransactionId := DEPOSSaleFiskalyTrx."Fiskaly Transaction ID";
        end;
        if not DETSSClient.Get(SalePOS."Register No.") then
            exit(false);
        if not POSUnit.Get(SalePOS."Register No.") then
            exit(false);
        if not POSAuditProfile.Get(POSUnit."POS Audit Profile") then
            exit(false);
        if not (IsAuditEnabled(POSAuditProfile) and POSAuditProfile."Audit Log Enabled") then
            exit(false);

        TempDeAuditAux.Init();
        TempDeAuditAux."Transaction ID" := FiskalyTransactionId;
        TempDeAuditAux."Client ID" := DETSSClient.SystemId;
        TempDeAuditAux."TSS Code" := DETSSClient."TSS Code";

        if not RestartPending then begin
            DEPOSSaleFiskalyTrx.Init();
            DEPOSSaleFiskalyTrx."POS Sale SystemId" := SalePOS.SystemId;
            DEPOSSaleFiskalyTrx."POS Unit No." := SalePOS."Register No.";
            DEPOSSaleFiskalyTrx."Fiskaly Transaction ID" := FiskalyTransactionId;
        end;
        DEPOSSaleFiskalyTrx."Restart Pending" := false;
        if DEFiskalyCommunication.TryStartSaleTransaction(TempDeAuditAux) then
            DEPOSSaleFiskalyTrx."Latest Revision" := TempDeAuditAux."Latest Revision"
        else
            Sentry.AddLastErrorIfProgrammingBug();
        if RestartPending then
            DEPOSSaleFiskalyTrx.Modify()
        else
            DEPOSSaleFiskalyTrx.Insert();
        exit(true);
    end;

    procedure CreateDeFiskalyOnSale(SalePOS: Record "NPR POS Sale")
    var
        DeAuditAux: Record "NPR DE POS Audit Log Aux. Info";
        PosAuditProfile: Record "NPR POS Audit Profile";
        PosEntry: Record "NPR POS Entry";
        PosUnit: Record "NPR POS Unit";
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
    begin
        if not PosUnit.Get(SalePOS."Register No.") then
            exit;
        if not PosUnit.GetProfile(PosAuditProfile) then
            exit;
        if not IsAuditEnabled(PosAuditProfile) then
            exit;

        PosEntry.SetCurrentKey("Document No.");
        PosEntry.SetRange("Document No.", SalePOS."Sales Ticket No.");
        PosEntry.SetRange("POS Unit No.", SalePOS."Register No.");
        if not PosEntry.FindFirst() then
            exit;
        if not (PosEntry."Entry Type" in [PosEntry."Entry Type"::"Direct Sale", PosEntry."Entry Type"::"Cancelled Sale"]) then
            exit;
        if not DeAuditAux.Get(PosEntry."Entry No.") then
            exit;

        DEFiskalyCommunication.SendDocument(DeAuditAux);
    end;

    procedure CreateDocumentJson(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info"; NewTransactionState: Enum "NPR DE Fiskaly Trx. State"; var DocumentJson: JsonObject)
    var
        ReceiptDataJson: JsonObject;
        ReceiptJson: JsonObject;
        StandardJson: JsonObject;
    begin
        if DeAuditAux."Fiskaly Transaction Type" = DeAuditAux."Fiskaly Transaction Type"::Unknown then
            DeAuditAux."Fiskaly Transaction Type" := DeAuditAux."Fiskaly Transaction Type"::RECEIPT;
        ReceiptDataJson.Add('receipt_type',
            Enum::"NPR DE Fiskaly Receipt Type".Names().Get(Enum::"NPR DE Fiskaly Receipt Type".Ordinals().IndexOf(DeAuditAux."Fiskaly Transaction Type".AsInteger())));
        ReceiptDataJson.Add('amounts_per_vat_rate', GetVatRates(DeAuditAux."POS Entry No."));
        ReceiptDataJson.Add('amounts_per_payment_type', GetPaymentTypes(DeAuditAux."POS Entry No."));
        ReceiptJson.Add('receipt', ReceiptDataJson);
        StandardJson.Add('standard_v1', ReceiptJson);
        DocumentJson.Add('schema', StandardJson);
        DocumentJson.Add('state', Enum::"NPR DE Fiskaly Trx. State".Names().Get(Enum::"NPR DE Fiskaly Trx. State".Ordinals().IndexOf(NewTransactionState.AsInteger())));
        DocumentJson.Add('client_id', Format(DeAuditAux."Client ID", 0, 4));
    end;

    local procedure GetVatRates(EntryNo: Integer) TaxArray: JsonArray
    var
        TaxAmountLine: Record "NPR POS Entry Tax Line";
        TaxMapper: Record "NPR VAT Post. Group Mapper";
        TaxJsonObject: JsonObject;
    begin
        TaxAmountLine.Reset();
        TaxAmountLine.SetRange("POS Entry No.", EntryNo);
        if TaxAmountLine.FindSet() then
            repeat
                Clear(TaxJsonObject);
                TaxMapper.SetRange("VAT Identifier", TaxAmountLine."VAT Identifier");
                TaxMapper.FindFirst();
                TaxJsonObject.Add('vat_rate', Enum::"NPR DE Fiskaly VAT Rate".Names().Get(Enum::"NPR DE Fiskaly VAT Rate".Ordinals().IndexOf(TaxMapper."Fiskaly VAT Rate Type".AsInteger())));
                TaxJsonObject.Add('amount', Format(TaxAmountLine."Amount Including Tax", 0, '<Precision,2:5><Standard Format,2>'));
                TaxArray.Add(TaxJsonObject);
            until TaxAmountLine.Next() = 0;
    end;

    local procedure GetPaymentTypes(EntryNo: Integer) PaymentArray: JsonArray
    var
        PaymentMapper: Record "NPR Payment Method Mapper";
        PaymentLine: Record "NPR POS Entry Payment Line";
        PaymentJsonObject: JsonObject;
    begin
        PaymentLine.Reset();
        PaymentLine.SetRange("POS Entry No.", EntryNo);
        if PaymentLine.FindSet() then
            repeat
                Clear(PaymentJsonObject);
                PaymentMapper.Get(PaymentLine."POS Payment Method Code");
                PaymentJsonObject.Add('payment_type', Enum::"NPR DE Fiskaly Payment Type".Names().Get(Enum::"NPR DE Fiskaly Payment Type".Ordinals().IndexOf(PaymentMapper."Fiskaly Payment Type".AsInteger())));
                PaymentJsonObject.Add('amount', Format(PaymentLine.Amount, 0, '<Precision,2:26><Standard Format,2>'));
                if PaymentLine."Currency Code" <> '' then
                    PaymentJsonObject.Add('currency_code', PaymentLine."Currency Code");
                PaymentArray.Add(PaymentJsonObject);
            until PaymentLine.Next() = 0;
    end;

    local procedure InitDeAuxInfo(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info"; DETSSClient: Record "NPR DE POS Unit Aux. Info"; POSAuditLog: Record "NPR POS Audit Log"; FiskalyTransactionType: Enum "NPR DE Fiskaly Receipt Type")
    begin
        InitDeAuxInfo(DeAuditAux, DETSSClient, POSAuditLog."Acted on POS Entry No.", POSAuditLog."Active POS Sale SystemId", FiskalyTransactionType);
    end;

    local procedure InitDeAuxInfo(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info"; DETSSClient: Record "NPR DE POS Unit Aux. Info"; POSEntryNo: Integer; TransactionId: Guid; FiskalyTransactionType: Enum "NPR DE Fiskaly Receipt Type")
    var
        Licenseinformation: Codeunit "NPR License Information";
    begin
        DeAuditAux.Init();
        DeAuditAux."POS Entry No." := POSEntryNo;
        DeAuditAux."NPR Version" := CopyStr(Licenseinformation.GetRetailVersion(), 1, MaxStrLen(DeAuditAux."NPR Version"));
        DeAuditAux.Validate("TSS Code", DETSSClient."TSS Code");
        DeAuditAux."Client ID" := DETSSClient.SystemId;
        DeAuditAux."Serial Number" := DETSSClient."Serial Number";
        DeAuditAux."Fiskaly Transaction Type" := FiskalyTransactionType;
        DeAuditAux."Transaction ID" := TransactionId;
        if IsNullGuid(DeAuditAux."Transaction ID") then
            DeAuditAux."Transaction ID" := CreateGuid();
        DeAuditAux."Has Error" := true;
    end;

    [TryFunction]
    procedure DeAuxInfoInsertResponse(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info"; ResponseJson: JsonToken)
    var
        xDeAuditAux: Record "NPR DE POS Audit Log Aux. Info";
        DETSS: Record "NPR DE TSS";
        TypeHelper: Codeunit "Type Helper";
        Token: JsonToken;
        UnexpectedResponseJsonErr: Label 'Unexpected response json.\%1';
        OutStr: OutStream;
        State: Text;
    begin
        if not ResponseJson.IsObject() then
            Error(UnexpectedResponseJsonErr, ResponseJson);

        xDeAuditAux := DeAuditAux;
        DeAuditAux.Init();
        DeAuditAux."POS Entry No." := xDeAuditAux."POS Entry No.";
        DeAuditAux."NPR Version" := xDeAuditAux."NPR Version";
        DeAuditAux."Fiskaly Transaction Type" := xDeAuditAux."Fiskaly Transaction Type";
        if not IsNullGuid(xDeAuditAux.SystemId) then
            DeAuditAux.SystemId := xDeAuditAux.SystemId;

        ResponseJson.SelectToken('_id', Token);
        DeAuditAux."Transaction ID" := Token.AsValue().AsText();

        if ResponseJson.SelectToken('number', Token) then
            DeAuditAux."Transaction Number" := Token.AsValue().AsBigInteger();

        ResponseJson.SelectToken('tss_id', Token);
        DeAuditAux."TSS ID" := Token.AsValue().AsText();
        if DETSS.GetBySystemId(DeAuditAux."TSS ID") then
            DeAuditAux."TSS Code" := DETSS.Code;

        ResponseJson.SelectToken('tss_serial_number', Token);
        DeAuditAux."TSS Serial Number" := CopyStr(Token.AsValue().AsText(), 1, MaxStrLen(DeAuditAux."TSS Serial Number"));

        ResponseJson.SelectToken('client_id', Token);
        DeAuditAux.Validate("Client ID", Token.AsValue().AsText());

        ResponseJson.SelectToken('state', Token);
        State := Token.AsValue().AsText();
        if not Enum::"NPR DE Fiskaly Trx. State".Names().Contains(State) then
            DeAuditAux."Fiskaly Transaction State" := DeAuditAux."Fiskaly Transaction State"::Unknown
        else
            DeAuditAux."Fiskaly Transaction State" := Enum::"NPR DE Fiskaly Trx. State".FromInteger(Enum::"NPR DE Fiskaly Trx. State".Ordinals().Get(Enum::"NPR DE Fiskaly Trx. State".Names().IndexOf(State)));

        ResponseJson.SelectToken('latest_revision', Token);
        DeAuditAux."Latest Revision" := Token.AsValue().AsInteger();

        ResponseJson.SelectToken('time_start', Token);
        DeAuditAux."Start Time" := TypeHelper.EvaluateUnixTimestamp(Token.AsValue().AsBigInteger());
        if ResponseJson.SelectToken('time_end', Token) then
            DeAuditAux."Finish Time" := TypeHelper.EvaluateUnixTimestamp(Token.AsValue().AsBigInteger());
        if ResponseJson.SelectToken('log.timestamp_format', Token) then
            DeAuditAux."Time Format" := CopyStr(Token.AsValue().AsText(), 1, MaxStrLen(DeAuditAux."Time Format"));

        if ResponseJson.SelectToken('signature.counter', Token) then
            DeAuditAux."Signature Count" := Token.AsValue().AsInteger();
        if ResponseJson.SelectToken('signature.algorithm', Token) then
            DeAuditAux."Signature Algorithm" := CopyStr(Token.AsValue().AsText(), 1, MaxStrLen(DeAuditAux."Signature Algorithm"));
        if ResponseJson.SelectToken('signature.value', Token) then begin
            DeAuditAux.Signature.CreateOutStream(OutStr, TextEncoding::UTF8);
            OutStr.WriteText(Token.AsValue().AsText());
        end;
        if ResponseJson.SelectToken('signature.public_key', Token) then begin
            DeAuditAux."Public Key".CreateOutStream(OutStr, TextEncoding::UTF8);
            OutStr.WriteText(Token.AsValue().AsText());
        end;

        if ResponseJson.SelectToken('qr_code_data', Token) then begin
            DeAuditAux."QR Data".CreateOutStream(OutStr, TextEncoding::UTF8);
            OutStr.WriteText(Token.AsValue().AsText());
        end;

        if DeAuditAux."Fiskaly Transaction State" in [DeAuditAux."Fiskaly Transaction State"::FINISHED, DeAuditAux."Fiskaly Transaction State"::CANCELLED] then
            DeAuditAux."Fiscalization Status" := DeAuditAux."Fiscalization Status"::Fiscalized
        else
            DeAuditAux."Fiscalization Status" := DeAuditAux."Fiscalization Status"::"Transaction Started";
        DeAuditAux."Has Error" := false;

        OnHandleDEAuditAuxLogBeforeModify(DeAuditAux, ResponseJson);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Sale", 'OnBeforeInitSale', '', false, false)]
    local procedure OnBeforeLogin(SaleHeader: Record "NPR POS Sale"; FrontEnd: Codeunit "NPR POS Front End Management")
    var
        CompanyInformation: Record "Company Information";
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        DETSS: Record "NPR DE TSS";
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSEndofDayProfile: Record "NPR POS End of Day Profile";
        POSStore: Record "NPR POS Store";
        POSUnit: Record "NPR POS Unit";
        DESecretMgt: Codeunit "NPR DE Secret Mgt.";
        POSSession: Codeunit "NPR POS Session";
        POSSetup: Codeunit "NPR POS Setup";
        MissingConnectionParameterErr: Label 'Please specify %1 in %2 %3=%4 and then try again.', Comment = '%1 - missing parameter name, %2 - "NPR DE Audit Setup" table caption, %3 - "NPR DE Audit Setup" table primary key field caption, %4 - "NPR DE Audit Setup" table primary key field value';
        ParameterFieldCaptionsLbl: Label 'Api Key,Api Secret';
    begin
        //Error upon POS login if any configuration is missing or clearly not set according to compliance

        FrontEnd.GetSession(POSSession);
        POSSession.GetSetup(POSSetup);
        POSSetup.GetPOSUnit(POSUnit);
        if not IsAuditEnabled(POSUnit."POS Audit Profile") then
            exit;

        DETSSClient.Get(POSUnit."No.");
        DETSSClient.TestField(SystemId);
        DETSSClient.TestField("Serial Number");
        DETSSClient.TestField("TSS Code");
        DETSSClient.TestField("Fiskaly Client Created at");

        DETSS.Get(DETSSClient."TSS Code");
        DETSS.TestField(SystemId);
        DETSS.TestField("Fiskaly TSS Created at");
        DETSS.TestField("Connection Parameter Set Code");

        ConnectionParameterSet.Get(DETSS."Connection Parameter Set Code");
        ConnectionParameterSet.TestField("Api URL");
        if not DESecretMgt.HasSecretKey(ConnectionParameterSet.ApiKeyLbl()) then
            Error(MissingConnectionParameterErr, SelectStr(1, ParameterFieldCaptionsLbl), ConnectionParameterSet.TableCaption(), ConnectionParameterSet.FieldCaption("Primary Key"), ConnectionParameterSet."Primary Key");
        if not DESecretMgt.HasSecretKey(ConnectionParameterSet.ApiSecretLbl()) then
            Error(MissingConnectionParameterErr, SelectStr(2, ParameterFieldCaptionsLbl), ConnectionParameterSet.TableCaption(), ConnectionParameterSet.FieldCaption("Primary Key"), ConnectionParameterSet."Primary Key");

        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        POSAuditProfile.TestField("Sale Fiscal No. Series");
        POSAuditProfile.TestField("Credit Sale Fiscal No. Series");
        POSAuditProfile.TestField("Balancing Fiscal No. Series");
        POSAuditProfile.TestField("Fill Sale Fiscal No. On", POSAuditProfile."Fill Sale Fiscal No. On"::Successful);
        POSAuditProfile.TestField("Print Receipt On Sale Cancel", false);
        POSAuditProfile.TestField("Do Not Print Receipt on Sale", false);

        if POSEndofDayProfile.Get(POSUnit."POS End of Day Profile") then
            POSEndofDayProfile.TestField(POSEndofDayProfile."End of Day Type", POSEndofDayProfile."End of Day Type"::INDIVIDUAL);

        POSStore.Get(POSUnit."POS Store Code");
        POSStore.TestField("Registration No.");
        POSStore.TestField("Country/Region Code");

        CompanyInformation.Get();
        CompanyInformation.TestField("VAT Registration No.");
        CheckTssJobQueue();
        CheckDSFINVKJobQueue();
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Fiscal Perm. Check", 'OnAddSaleRequiredPermissions', '', false, false)]
    local procedure OnAddSaleRequiredPermissions(AuditHandler: Code[20]; var POSFiscalPermCheck: Codeunit "NPR POS Fiscal Perm. Check")
    begin
        if AuditHandler <> HandlerCode() then
            exit;

        POSFiscalPermCheck.RequireAuditLog();

        POSFiscalPermCheck.AddRead(Database::"NPR DE Audit Setup");
        POSFiscalPermCheck.AddRead(Database::"NPR DE POS Unit Aux. Info");
        POSFiscalPermCheck.AddRead(Database::"NPR DE TSS");
        POSFiscalPermCheck.AddRead(Database::"NPR Payment Method Mapper");
        POSFiscalPermCheck.AddRead(Database::"NPR VAT Post. Group Mapper");
        POSFiscalPermCheck.AddWrite(Database::"NPR DE POS Audit Log Aux. Info");
        POSFiscalPermCheck.AddWrite(Database::"NPR DE POS Sale Fiskaly Trx");
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR POS Workshift Checkpoint", 'OnAfterEndWorkshift', '', true, true)]
    local procedure OnAfterEndWorkshiftDeFiscaly(Mode: Option; UnitNo: Code[10]; Successful: Boolean; PosEntryNo: Integer)
    begin
        RunEndWorkshiftDeFiscaly(UnitNo, Successful, PosEntryNo);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"NPR End Of Day UI Handler", 'OnAfterZReport', '', true, true)]
    local procedure NPREndOfDayUIHandlerOnAfterZReport(UnitNo: Code[10]; Successful: Boolean; PosEntryNo: Integer)
    begin
        RunEndWorkshiftDeFiscaly(UnitNo, Successful, PosEntryNo);
    end;

    local procedure RunEndWorkshiftDeFiscaly(UnitNo: Code[10]; Successful: Boolean; PosEntryNo: Integer)
    var
        POSUnit: Record "NPR POS Unit";
        DEEndWorkshiftRunner: Codeunit "NPR DE End Workshift Runner";
        Sentry: Codeunit "NPR Sentry";
    begin
        //Filter out non-DE installations before the Codeunit.Run() savepoint is opened. DoEndWorkshiftDeFiscaly repeats these checks as it is also reachable directly.
        if not Successful then
            exit;
        if not POSUnit.Get(UnitNo) then
            exit;
        if not IsAuditEnabled(POSUnit."POS Audit Profile") then
            exit;

        ClearLastError();

        DEEndWorkshiftRunner.SetParameters(UnitNo, Successful, PosEntryNo);
        if DEEndWorkshiftRunner.Run() then
            exit;

        Sentry.AddLastErrorIfProgrammingBug();
    end;

    local procedure CheckTssJobQueue()
    var
        JobQueueEntry: Record "Job Queue Entry";
        JobQueueMgt: Codeunit "NPR Job Queue Management";
        IsHandled: Boolean;
        JobDescLbl: Label 'Auto-created for sending Fiskaly', Locked = true;
    begin
        OnBeforeCheckTssJobQueue(IsHandled);
        if IsHandled then
            exit;
        JobQueueEntry.Reset();
        JobQueueEntry.SetRange("Object Type to Run", JobQueueEntry."Object Type to Run"::Codeunit);
        JobQueueEntry.SetRange("Object ID to Run", Codeunit::"NPR DE Fiskaly Job");
        if JobQueueEntry.FindFirst() then
            exit;
        JobQueueMgt.SetProtected(true);

        if JobQueueMgt.InitRecurringJobQueueEntry(
            JobQueueEntry."Object Type to Run"::Codeunit,
            Codeunit::"NPR DE Fiskaly Job",
            '',
            JobDescLbl,
            CurrentDateTime(),
            10,
            '',
            JobQueueEntry)
        then
            JobQueueMgt.StartJobQueueEntry(JobQueueEntry);
    end;

    local procedure CheckDSFINVKJobQueue()
    var
        JobQueueEntry: Record "Job Queue Entry";
        JobQueueMgt: Codeunit "NPR Job Queue Management";
        IsHandled: Boolean;
        JobDescLbl: Label 'Auto-created for sending DSFINVK', Locked = true;
    begin
        OnBeforeCheckDSFINVKJobQueue(IsHandled);
        if IsHandled then
            exit;
        JobQueueEntry.Reset();
        JobQueueEntry.SetRange("Object Type to Run", JobQueueEntry."Object Type to Run"::Codeunit);
        JobQueueEntry.SetRange("Object ID to Run", Codeunit::"NPR DE Fiskaly DSFINVK Job");
        if JobQueueEntry.FindFirst() then
            exit;
        JobQueueMgt.SetProtected(true);

        if JobQueueMgt.InitRecurringJobQueueEntry(
            JobQueueEntry."Object Type to Run"::Codeunit,
            Codeunit::"NPR DE Fiskaly DSFINVK Job",
            '',
            JobDescLbl,
            CurrentDateTime(),
            10,
            '',
            JobQueueEntry)
        then
            JobQueueMgt.StartJobQueueEntry(JobQueueEntry);
    end;

    internal procedure DoEndWorkshiftDeFiscaly(UnitNo: Code[10]; Successful: Boolean; PosEntryNo: Integer)
    var
        ConnectionParameters: Record "NPR DE Audit Setup";
        DSFINVKClosing: Record "NPR DSFINVK Closing";
        POSEntry: Record "NPR POS Entry";
        POSUnit: Record "NPR POS Unit";
        POSWorkshifCheckpoint: Record "NPR POS Workshift Checkpoint";
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
        DSFINVKMng: Codeunit "NPR DE Fiskaly DSFINVK";
        NextClosingId: Integer;
        DSFINVKJson: JsonObject;
        DSFINVKResponseJson: JsonToken;
    begin
        if not Successful then
            exit;

        if not POSUnit.Get(UnitNo) then
            exit;

        if not IsAuditEnabled(POSUnit."POS Audit Profile") then
            exit;

        POSWorkshifCheckpoint.Reset();
        POSWorkshifCheckpoint.SetRange("POS Entry No.", PosEntryNo);
        if not POSWorkshifCheckpoint.FindFirst() then
            exit;
        if not (POSWorkshifCheckpoint.Type = POSWorkshifCheckpoint.Type::ZREPORT) then
            exit;

        POSEntry.SetLoadFields("Entry Date");
        if not POSEntry.Get(PosEntryNo) then
            exit;

        DSFINVKClosing.Reset();
        DSFINVKClosing.SetRange("POS Unit No.", UnitNo);
        DSFINVKClosing.SetRange("POS Entry No.", PosEntryNo);
        if not DSFINVKClosing.FindFirst() then begin
            DSFINVKClosing.LockTable();
            DSFINVKClosing.Reset();
            DSFINVKClosing.SetRange("POS Unit No.", UnitNo);
            if DSFINVKClosing.FindLast() then
                NextClosingId := DSFINVKClosing."DSFINVK Closing No." + 1
            else
                NextClosingId := 1;

            DSFINVKClosing.Init();
            DSFINVKClosing."DSFINVK Closing No." := NextClosingId;
            DSFINVKClosing."POS Unit No." := UnitNo;
            DSFINVKClosing."POS Entry No." := PosEntryNo;
            DSFINVKClosing."Closing Date" := POSEntry."Entry Date";
            DSFINVKClosing.Insert();

            Commit();
        end
        else
            if DSFINVKClosing.State <> DSFINVKClosing.State::" " then
                exit;

        if not ConnectionParameters.GetSetup(DSFINVKClosing) then begin
            SetDSFINVKErrorMsg(DSFINVKClosing);
            exit;
        end;

        if not DSFINVKMng.CreateDSFINVKDocument(DSFINVKJson, DSFINVKClosing) then begin
            SetDSFINVKErrorMsg(DSFINVKClosing);
            exit;
        end;

        DSFINVKClosing."Closing ID" := CreateGuid(); //Fiskaly does not allow update of Cash Point Closings
        if not DEFiskalyCommunication.SendRequest_DSFinV_K(DSFINVKJson, DSFINVKResponseJson, ConnectionParameters, Enum::"Http Request Type"::PUT, '/cash_point_closings/' + Format(DSFINVKClosing."Closing ID", 0, 4)) then begin
            SetDSFINVKErrorMsg(DSFINVKClosing);
            exit;
        end;
        DSFINVKClosing.State := DSFINVKClosing.State::PENDING;
        DSFINVKClosing."Has Error" := false;
        Clear(DSFINVKClosing."Error Message");
        DSFINVKClosing.Modify();
    end;

    procedure SetErrorMsg(var DeAuditAux: Record "NPR DE POS Audit Log Aux. Info")
    var
        StrOut: OutStream;
    begin
        DeAuditAux."Error Message".CreateOutStream(StrOut, TextEncoding::UTF8);
        StrOut.Write(GetLastErrorText);
        DeAuditAux."Has Error" := true;
    end;

    procedure SetDSFINVKErrorMsg(var DSFINVKClosing: Record "NPR DSFINVK Closing")
    var
        StrOut: OutStream;
    begin
        DSFINVKClosing."Error Message".CreateOutStream(StrOut, TextEncoding::UTF8);
        StrOut.Write(GetLastErrorText);
        DSFINVKClosing."Has Error" := true;
        Clear(DSFINVKClosing."Closing ID");
        DSFINVKClosing.Modify();
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Store", 'OnBeforeRenameEvent', '', false, false)]
    local procedure OnBeforeRenamePOSStore(var Rec: Record "NPR POS Store"; var xRec: Record "NPR POS Store"; RunTrigger: Boolean)
    begin
        ErrorOnRenameOfPOSStoreIfAlreadyUsed(xRec);
    end;

    [EventSubscriber(ObjectType::Table, Database::"NPR POS Unit", 'OnBeforeRenameEvent', '', false, false)]
    local procedure OnBeforeRenamePOSUnit(var Rec: Record "NPR POS Unit"; var xRec: Record "NPR POS Unit"; RunTrigger: Boolean)
    begin
        ErrorOnRenameOfPOSUnitIfAlreadyUsed(xRec);
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR DE Establishment", 'R')]
    local procedure ErrorOnRenameOfPOSStoreIfAlreadyUsed(OldPOSStore: Record "NPR POS Store")
    var
        DEEstablishment: Record "NPR DE Establishment";
        CannotRenameErr: Label 'You cannot rename %1 %2 since there is related %3 record and it can cause data discrepancy since it is being used for fiscalization.', Comment = '%1 - POS Store table caption, %2 - POS Store Code value, %3 - DE Establishment table caption';
    begin
        DEEstablishment.SetRange("POS Store Code", OldPOSStore.Code);
        DEEstablishment.SetRange(Created, true);
        if not DEEstablishment.IsEmpty() then
            Error(CannotRenameErr, OldPOSStore.TableCaption(), OldPOSStore.Code, DEEstablishment.TableCaption());
    end;

    [InherentPermissions(PermissionObjectType::TableData, Database::"NPR DE POS Unit Aux. Info", 'R')]
    local procedure ErrorOnRenameOfPOSUnitIfAlreadyUsed(OldPOSUnit: Record "NPR POS Unit")
    var
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        CannotRenameErr: Label 'You cannot rename %1 %2 since there is related %3 record and it can cause data discrepancy since it is being used for fiscalization.', Comment = '%1 - POS Unit table caption, %2 - POS Unit No. value, %3 - DE POS Unit Aux. Info table caption';
    begin
        DETSSClient.SetRange("POS Unit No.", OldPOSUnit."No.");
        DETSSClient.SetFilter("Fiskaly Client State", '<>%1', DETSSClient."Fiskaly Client State"::Unknown);
        if not DETSSClient.IsEmpty() then
            Error(CannotRenameErr, OldPOSUnit.TableCaption(), OldPOSUnit."No.", DETSSClient.TableCaption());
    end;

    #region DE Fiscal - Aux and Mapping Tables Cleanup
    [EventSubscriber(ObjectType::Table, Database::"NPR POS Payment Method", 'OnAfterDeleteEvent', '', false, false)]
    local procedure PaymentMethod_OnAfterDeleteEvent(var Rec: Record "NPR POS Payment Method"; RunTrigger: Boolean)
    var
        DEPaymentMethodMapping: Record "NPR Payment Method Mapper";
    begin
        if not RunTrigger then
            exit;
        if Rec.IsTemporary() then
            exit;
        if not IsFiscalizationEnabled() then
            exit;
        if DEPaymentMethodMapping.Get(Rec.Code) then
            DEPaymentMethodMapping.Delete(true);
    end;

    [EventSubscriber(ObjectType::Table, Database::"VAT Posting Setup", 'OnAfterDeleteEvent', '', false, false)]
    local procedure VATPostingSetup_OnAfterDeleteEvent(var Rec: Record "VAT Posting Setup"; RunTrigger: Boolean)
    var
        VATPostGroupMapper: Record "NPR VAT Post. Group Mapper";
    begin
        if not RunTrigger then
            exit;
        if Rec.IsTemporary() then
            exit;
        if not IsFiscalizationEnabled() then
            exit;
        if VATPostGroupMapper.Get(Rec."VAT Prod. Posting Group", Rec."VAT Bus. Posting Group") then
            VATPostGroupMapper.Delete(true);
    end;
    #endregion

    [IntegrationEvent(false, false)]
    local procedure OnHandleDEAuditAuxLogBeforeInsert(var DEPOSAuditAuxLog: Record "NPR DE POS Audit Log Aux. Info")
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnHandleDEAuditAuxLogBeforeModify(var DEPOSAuditAuxLog: Record "NPR DE POS Audit Log Aux. Info"; ResponseJson: JsonToken)
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnBeforeCheckTssJobQueue(var IsHandled: Boolean)
    begin
    end;

    [IntegrationEvent(false, false)]
    local procedure OnBeforeCheckDSFINVKJobQueue(var IsHandled: Boolean)
    begin
    end;
}
