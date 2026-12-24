codeunit 85226 "NPR POS Act HU L Receipt Tests"
{
    SubType = Test;

    var
        _Item: Record Item;
        _POSPaymentMethod: Record "NPR POS Payment Method";
        _ReturnReason: Record "Return Reason";
        _Salesperson: Record "Salesperson/Purchaser";
        _POSUnit: Record "NPR POS Unit";
        _Customer: Record Customer;
        _Assert: Codeunit Assert;
        _POSSession: Codeunit "NPR POS Session";
        _Initialized: Boolean;
        SalesMustBeFiscalizedErr: Label 'Sales must be fiscalized by the fiscal control unit.', Locked = true;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleCannotStartWhenAuditLogDisabled()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        AuditLogRequiredErr: Label 'You cannot start a sale on POS unit %1 because %2 %3 has %4 %5, which requires %6 to be turned on.', Locked = true;
    begin
        // [SCENARIO] A POS unit whose HU Laurel audit profile has audit logging turned off cannot start a sale, because the Laurel receipt would fail after the customer has paid.
        // [GIVEN] POS and HU Laurel audit setup with Audit Log Enabled turned off
        InitializeData();
        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := false;
        POSAuditProfile.Modify();

        // [WHEN] Starting a sale
        asserterror POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);

        // [THEN] The sale is refused before it starts
        _Assert.ExpectedError(StrSubstNo(AuditLogRequiredErr, _POSUnit."No.", POSAuditProfile.TableCaption(), POSAuditProfile.Code, POSAuditProfile.FieldCaption("Audit Handler"), POSAuditProfile."Audit Handler", POSAuditProfile.FieldCaption("Audit Log Enabled")));

        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := true;
        POSAuditProfile.Modify();
        Commit();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure UnfinishedSaleCannotResumeWhenAuditLogDisabled()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        SalePOS: Record "NPR POS Sale";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        AuditLogRequiredErr: Label 'You cannot start a sale on POS unit %1 because %2 %3 has %4 %5, which requires %6 to be turned on.', Locked = true;
    begin
        // [SCENARIO] A sale left unfinished on a HU Laurel POS unit cannot be resumed after Audit Log Enabled is turned off, because the Laurel receipt would fail after the customer has paid.
        // [GIVEN] An unfinished sale started while Audit Log Enabled was turned on
        InitializeData();
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(SalePOS);
        _POSSession.ClearAll();
        Clear(_POSSession);

        // [GIVEN] Audit Log Enabled is turned off afterwards
        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := false;
        POSAuditProfile.Modify();

        // [WHEN] Resuming the unfinished sale
        asserterror POSMockLibrary.InitializePOSSessionAndResumeSale(_POSSession, _POSUnit, SalePOS, POSSaleWrapper);

        // [THEN] The sale is refused before it resumes
        _Assert.ExpectedError(StrSubstNo(AuditLogRequiredErr, _POSUnit."No.", POSAuditProfile.TableCaption(), POSAuditProfile.Code, POSAuditProfile.FieldCaption("Audit Handler"), POSAuditProfile."Audit Handler", POSAuditProfile.FieldCaption("Audit Log Enabled")));

        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := true;
        POSAuditProfile.Modify();
        SalePOS.Delete(true);
        Commit();
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure OpenSaleCanBeCancelledWhenAuditLogDisabled()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        SalePOS: Record "NPR POS Sale";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSResumeSaleMgt: Codeunit "NPR POS Resume Sale Mgt.";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [SCENARIO] An open sale can still be cancelled, for example when the cashier logs out, after Audit Log Enabled is turned off, so the POS is not left stuck in the sale.
        // [GIVEN] An open sale started while Audit Log Enabled was turned on
        InitializeData();
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(SalePOS);

        // [GIVEN] Audit Log Enabled is turned off afterwards
        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := false;
        POSAuditProfile.Modify();
        Commit();

        // [WHEN] Cancelling the open sale
        POSResumeSaleMgt.DoCancelSale(SalePOS, _POSSession);

        // [THEN] The sale is gone
        _Assert.IsFalse(SalePOS.Find(), 'The open sale was not cancelled.');

        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := true;
        POSAuditProfile.Modify();
        Commit();
    end;

    [Test]
    [HandlerFunctions('CustomerDataInputHandlerFalse')]
    [TestPermissions(TestPermissions::Disabled)]
    procedure NormalFiscalSales()
    var
        HULPOSAuditLogAux: Record "NPR HU L POS Audit Log Aux.";
        POSEntryNo: Integer;
    begin
        // [SCENARIO] Checks that successful cash sales gets successful response from the fiscal printer when HU Laurel audit handler is enabled on POS unit.
        // [GIVEN] POS and HU Laurel audit setup
        InitializeData();

        // [WHEN] Ending normal cash sale
        POSEntryNo := DoItemSale();

        // [THEN] For normal cash sale HU Laurel Audit Log is created and populated from the fiscal printer
        HULPOSAuditLogAux.SetRange("Audit Entry Type", HULPOSAuditLogAux."Audit Entry Type"::"POS Entry");
        HULPOSAuditLogAux.SetRange("POS Entry No.", POSEntryNo);
        HULPOSAuditLogAux.FindFirst();
        _Assert.IsTrue(HULPOSAuditLogAux."FCU BBOX ID" <> '', SalesMustBeFiscalizedErr);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    [HandlerFunctions('CustomerDataInputHandlerTrue,CustomerInfoInputPageHandler')]
    procedure NormalFiscalSalesWithRefund()
    var
        HULPOSAuditLogAux: Record "NPR HU L POS Audit Log Aux.";
        POSEntry: Record "NPR POS Entry";
        POSEntryNo: Integer;
        ReturnPOSEntryNo: Integer;
    begin
        // [SCENARIO] Checks that successful cash sales refund gets successful response from the fiscal printer when HU Laurel audit handler is enabled on POS unit.
        // [GIVEN] POS and HU Laurel audit setup
        InitializeData();

        // [WHEN] Refudning the sale
        POSEntryNo := DoItemSale();
        POSEntry.Get(POSEntryNo);
        ReturnPOSEntryNo := DoReturnSale(POSEntry."Document No.");

        // [THEN] For normal cash sale HU Laurel Audit Log is created and populated from the fiscal printer for both sales and refund
        HULPOSAuditLogAux.SetRange("Audit Entry Type", HULPOSAuditLogAux."Audit Entry Type"::"POS Entry");
        HULPOSAuditLogAux.SetRange("POS Entry No.", POSEntryNo);
        HULPOSAuditLogAux.FindFirst();
        _Assert.IsTrue(HULPOSAuditLogAux."FCU BBOX ID" <> '', SalesMustBeFiscalizedErr);

        HULPOSAuditLogAux.SetRange("Audit Entry Type", HULPOSAuditLogAux."Audit Entry Type"::"POS Entry");
        HULPOSAuditLogAux.SetRange("POS Entry No.", ReturnPOSEntryNo);
        HULPOSAuditLogAux.FindFirst();
        _Assert.IsTrue(HULPOSAuditLogAux."FCU BBOX ID" <> '', SalesMustBeFiscalizedErr);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SplitBillView_BillShown_TotalGoesToTheCustomerDisplay()
    var
        Context: Codeunit "NPR POS JSON Helper";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSActionPublishers: Codeunit "NPR POS Action Publishers";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        PostWorkflows: JsonObject;
    begin
        // [SCENARIO] The split-bill view sends the total to the customer display, as the payment view does
        // [GIVEN] POS and HU Laurel audit setup, and a sale with one item shown on the split-bill view
        InitializeData();
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSMockLibrary.CreateItemLine(_POSSession, _Item."No.", 1);
        _POSSession.ChangeViewSplitBill();

        // [WHEN] The view change collects the workflows to run afterwards
        POSActionPublishers.OnAddPostWorkflowsToRunOnChangeView(Context, POSSaleWrapper, PostWorkflows);

        // [THEN] The customer display workflow is among them
        _Assert.IsTrue(PostWorkflows.Contains(Format(Enum::"NPR POS Workflow"::HUL_FP_DISPLAY)), 'The total should be sent to the customer display.');

        _POSSession.ClearAll();
        Clear(_POSSession);
    end;

    local procedure InitializeData()
    var
        POSAuditLog: Record "NPR POS Audit Log";
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        POSStore: Record "NPR POS Store";
        VATPostingSetup: Record "VAT Posting Setup";
        LibraryERM: Codeunit "Library - ERM";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryHULFiscal: Codeunit "NPR Library HU L Fiscal";
    begin
        //Clean any previous mock session
        _POSSession.ClearAll();
        Clear(_POSSession);

        if not _Initialized then begin
            LibraryPOSMasterData.CreatePOSSetup(POSSetup);
            LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
            POSPostingProfile."POS Period Register No. Series" := '';
            POSPostingProfile.Modify();

            LibraryPOSMasterData.CreatePOSStore(POSStore, POSPostingProfile.Code);
            LibraryPOSMasterData.CreatePOSUnit(_POSUnit, POSStore.Code, POSPostingProfile.Code);
            LibraryHULFiscal.CreateHULPOSUnitMapping(_POSUnit."No.");

            LibraryHULFiscal.CreateSalesperson(_Salesperson);

            LibraryPOSMasterData.CreatePOSPaymentMethod(_POSPaymentMethod, _POSPaymentMethod."Processing Type"::CASH, '', false);
            LibraryHULFiscal.CreateHULPOSPaymentMethodMapping(_POSPaymentMethod);

            LibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item, _POSUnit, POSStore);
            _Item."Unit Price" := 10;
            _Item.Modify();

            LibraryERM.CreateReturnReasonCode(_ReturnReason);
            LibraryHULFiscal.CreateHULReturnReasonMapping(_ReturnReason.Code);

            VATPostingSetup.SetRange("VAT Prod. Posting Group", _Item."VAT Prod. Posting Group");
            VATPostingSetup.SetRange("VAT Bus. Posting Group", POSPostingProfile."VAT Bus. Posting Group");
            VATPostingSetup.SetFilter("VAT %", '<>%1', 0);
            VATPostingSetup.FindFirst();
            LibraryHULFiscal.CreateHULVATPostingSetupMapping(VATPostingSetup);

            LibraryHULFiscal.CreateCustomer(_Customer, POSPostingProfile."VAT Bus. Posting Group");

            LibraryHULFiscal.CreateHULPOSAuditProfileAndSetToPOSUnit(_POSUnit);
            LibraryHULFiscal.CreateHULFiscalizationSetup();

            _Initialized := true;
        end;

        POSAuditLog.DeleteAll(true); //Clean in between tests
        Commit();
    end;

    local procedure DoItemSale(): Integer
    var
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        LibraryHULFiscal: Codeunit "NPR Library HU L Fiscal";
        POSActionHULReceiptB: Codeunit "NPR POS Action: HU L Receipt B";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        SaleNotEndedAsExpectedErr: Label 'Sale not ended as expected.', Locked = true;
        RequestObject: JsonObject;
    begin
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSSale.Validate("Customer No.", _Customer."No.");
        POSMockLibrary.CreateItemLine(_POSSession, _Item."No.", 1);
        if not POSMockLibrary.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, _Item."Unit Price", '') then
            Error(SaleNotEndedAsExpectedErr);

        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();

        POSActionHULReceiptB.CreatePrintReceiptRequest(RequestObject, POSEntry);
        POSActionHULReceiptB.ProcessLaurelMiniPOSResponse(LibraryHULFiscal.GetPrintReceiptMockResponse(), POSEntry);

        _POSSession.ClearAll();
        Clear(_POSSession);
        exit(POSEntry."Entry No.");
    end;

    local procedure DoReturnSale(ReceiptNumberToReturn: Code[20]): Integer
    var
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        LibraryHULFiscal: Codeunit "NPR Library HU L Fiscal";
        POSActionHULReceiptB: Codeunit "NPR POS Action: HU L Receipt B";
        POSActionRevDirSaleB: Codeunit "NPR POS Action: Rev.Dir.Sale B";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        ChangeAmount: Decimal;
        PaidAmount: Decimal;
        RoundingAmount: Decimal;
        SalesAmount: Decimal;
        RequestObject: JsonObject;
        SaleNotEndedAsExpectedErr: Label 'Sale not ended as expected.', Locked = true;
    begin
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSSale.Validate("Customer No.", _Customer."No.");
        POSActionRevDirSaleB.ReverseSalesTicket(POSSale, ReceiptNumberToReturn, _ReturnReason.Code, true);
        POSSaleWrapper.GetTotals(SalesAmount, PaidAmount, ChangeAmount, RoundingAmount);
        if not POSMockLibrary.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, SalesAmount, '') then
            Error(SaleNotEndedAsExpectedErr);

        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();

        POSActionHULReceiptB.CreatePrintReceiptRequest(RequestObject, POSEntry);
        POSActionHULReceiptB.ProcessLaurelMiniPOSResponse(LibraryHULFiscal.GetPrintReceiptMockResponse(), POSEntry);

        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();
        _POSSession.ClearAll();
        Clear(_POSSession);
        exit(POSEntry."Entry No.");
    end;

    [ConfirmHandler]
    procedure CustomerDataInputHandlerFalse(Question: Text[1024]; var Reply: Boolean)
    var
        AddCustomerDataQst: Label 'Do you want to add customer data to the receipt?';
    begin
        _Assert.ExpectedMessage(AddCustomerDataQst, Question);
        Reply := false;
    end;

    [ConfirmHandler]
    procedure CustomerDataInputHandlerTrue(Question: Text[1024]; var Reply: Boolean)
    var
        AddCustomerDataQst: Label 'Do you want to add customer data to the receipt?';
    begin
        _Assert.ExpectedMessage(AddCustomerDataQst, Question);
        Reply := true;
    end;

    [ModalPageHandler]
    procedure CustomerInfoInputPageHandler(var Page: Page "NPR Input Dialog"; var Response: Action)
    begin
        Response := Action::OK;
    end;
}