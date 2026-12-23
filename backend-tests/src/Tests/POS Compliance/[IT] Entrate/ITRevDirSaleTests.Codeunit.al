codeunit 85721 "NPR IT Rev. Dir. Sale Tests"
{
    Subtype = Test;

    var
        _Assert: Codeunit Assert;
        _Item: Record Item;
        _POSPaymentMethod: Record "NPR POS Payment Method";
        _POSSession: Codeunit "NPR POS Session";
        _POSStore: Record "NPR POS Store";
        _POSUnit: Record "NPR POS Unit";
        _Initialized: Boolean;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReverseSaleOnNonITUnitInITEnabledCompanyKeepsReceiptNo()
    var
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        SaleLinePOS: Record "NPR POS Sale Line";
        SalesTicketNo: Code[20];
    begin
        // [SCENARIO] Italian fiscalization is enabled for the company, but the POS unit uses a non-Italian audit handler.
        // The generic reverse direct sale must use the entered receipt number as is and not run the Italian translation.
        InitializeData();
        EnableITFiscal();

        // [GIVEN] A completed sale on a POS unit without the IT audit handler
        SalesTicketNo := DoItemSale();

        // [WHEN] The sale is reversed with its own receipt number
        RunReverseDirectSale(SalesTicketNo);

        // [THEN] The reversal line refers to the original sale
        GetCurrentSaleLine(SaleLinePOS);
        POSEntrySalesLine.SetRange("Document No.", SalesTicketNo);
        POSEntrySalesLine.FindFirst();
        _Assert.AreEqual(POSEntrySalesLine."No.", SaleLinePOS."No.", 'The reversed item must match the original sale.');
        _Assert.AreEqual(-POSEntrySalesLine.Quantity, SaleLinePOS.Quantity, 'The quantity must be reversed.');
        _Assert.AreEqual(POSEntrySalesLine.SystemId, SaleLinePOS."Orig.POS Entry S.Line SystemId", 'The reversal must point to the original sale line.');
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReverseSaleOnITUnitTranslatesFiscalReceiptNo()
    var
        ITPOSAuditLogAuxInfo: Record "NPR IT POS Audit Log Aux Info";
        POSEntrySalesLine: Record "NPR POS Entry Sales Line";
        SaleLinePOS: Record "NPR POS Sale Line";
        SalesTicketNo: Code[20];
    begin
        // [SCENARIO] On a POS unit with the IT audit handler, the fiscal receipt number (Z report - receipt no.)
        // is still translated to the NP Retail sales ticket number before the reversal.
        InitializeData();
        EnableITFiscal();

        // [GIVEN] A completed sale, then the POS unit is switched to the IT audit handler
        SalesTicketNo := DoItemSale();
        SetAuditHandler(_POSUnit, 'IT_ENTRATE');

        // [GIVEN] The fiscal printer registered the sale as Z report 0001, receipt 0005
        ITPOSAuditLogAuxInfo.Init();
        ITPOSAuditLogAuxInfo."Audit Entry Type" := ITPOSAuditLogAuxInfo."Audit Entry Type"::"POS Entry";
        ITPOSAuditLogAuxInfo."POS Store Code" := _POSUnit."POS Store Code";
        ITPOSAuditLogAuxInfo."POS Unit No." := _POSUnit."No.";
        ITPOSAuditLogAuxInfo."Z Report No." := '0001';
        ITPOSAuditLogAuxInfo."Receipt No." := '0005';
        ITPOSAuditLogAuxInfo."Source Document No." := SalesTicketNo;
        ITPOSAuditLogAuxInfo.Insert();

        // [WHEN] The sale is reversed with the fiscal receipt number
        RunReverseDirectSale('0001-0005');

        // [THEN] The reversal line refers to the original sale
        GetCurrentSaleLine(SaleLinePOS);
        POSEntrySalesLine.SetRange("Document No.", SalesTicketNo);
        POSEntrySalesLine.FindFirst();
        _Assert.AreEqual(POSEntrySalesLine."No.", SaleLinePOS."No.", 'The reversed item must match the original sale.');
        _Assert.AreEqual(-POSEntrySalesLine.Quantity, SaleLinePOS.Quantity, 'The quantity must be reversed.');
        _Assert.AreEqual(POSEntrySalesLine.SystemId, SaleLinePOS."Orig.POS Entry S.Line SystemId", 'The reversal must point to the original sale line.');
    end;

    local procedure RunReverseDirectSale(Receipt: Text)
    var
        Context: Codeunit "NPR POS JSON Helper";
        FrontEnd: Codeunit "NPR POS Front End Management";
        POSActionRevDirSale: Codeunit "NPR POS Action: Rev. Dir. Sale";
        POSPaymentLine: Codeunit "NPR POS Payment Line";
        POSSale: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        POSSetup: Codeunit "NPR POS Setup";
        Parameters: JsonObject;
        Root: JsonObject;
    begin
        Parameters.Add('ObfucationMethod', 0);
        Parameters.Add('CopyHeaderDimensions', false);
        Parameters.Add('IncludePaymentLines', false);
        Parameters.Add('CopyLineDimensions', false);
        Parameters.Add('TakePhoto', false);
        Root.Add('parameters', Parameters);
        Root.Add('receipt', Receipt);
        Root.Add('ReturnReasonCode', '');
        Context.InitializeJObjectParser(Root);

        _POSSession.GetFrontEnd(FrontEnd, true);
        _POSSession.GetSale(POSSale);
        _POSSession.GetSaleLine(POSSaleLine);
        _POSSession.GetPaymentLine(POSPaymentLine);
        _POSSession.GetSetup(POSSetup);
        POSActionRevDirSale.RunWorkflow('handle', Context, FrontEnd, POSSale, POSSaleLine, POSPaymentLine, POSSetup);
    end;

    local procedure GetCurrentSaleLine(var SaleLinePOS: Record "NPR POS Sale Line")
    var
        POSSaleLine: Codeunit "NPR POS Sale Line";
    begin
        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.GetCurrentSaleLine(SaleLinePOS);
    end;

    local procedure DoItemSale(): Code[20]
    var
        POSEntry: Record "NPR POS Entry";
        POSSaleRecord: Record "NPR POS Sale";
        LibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSSale: Codeunit "NPR POS Sale";
    begin
        LibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, POSSale);
        POSSale.GetCurrentSale(POSSaleRecord);
        LibraryPOSMock.CreateItemLine(_POSSession, _Item."No.", 1);
        if not LibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, _Item."Unit Price", '') then
            Error('Sale did not end as expected');
        POSEntry.SetRange("Document No.", POSSaleRecord."Sales Ticket No.");
        POSEntry.FindFirst();
        exit(POSEntry."Document No.");
    end;

    local procedure EnableITFiscal()
    var
        ITFiscalizationSetup: Record "NPR IT Fiscalization Setup";
    begin
        if not ITFiscalizationSetup.Get() then begin
            ITFiscalizationSetup.Init();
            ITFiscalizationSetup.Insert();
        end;
        ITFiscalizationSetup."Enable IT Fiscal" := true;
        ITFiscalizationSetup.Modify();
    end;

    local procedure SetAuditHandler(POSUnit: Record "NPR POS Unit"; AuditHandler: Code[20])
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
    begin
        POSAuditProfile.Get(POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Handler" := AuditHandler;
        POSAuditProfile.Modify();
    end;

    local procedure InitializeData()
    var
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSSetup: Record "NPR POS Setup";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
    begin
        if _Initialized then begin
            _POSSession.ClearAll();
            Clear(_POSSession);
        end;

        if not _Initialized then begin
            LibraryPOSMasterData.CreatePOSSetup(POSSetup);
            LibraryPOSMasterData.CreateDefaultPostingSetup(POSPostingProfile);
            LibraryPOSMasterData.CreatePOSStore(_POSStore, POSPostingProfile.Code);
            LibraryPOSMasterData.CreatePOSPaymentMethod(_POSPaymentMethod, _POSPaymentMethod."Processing Type"::CASH, '', false);
            LibraryPOSMasterData.CreatePOSUnit(_POSUnit, _POSStore.Code, POSPostingProfile.Code);
            LibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item, _POSUnit, _POSStore);
            _Initialized := true;
        end else
            LibraryPOSMasterData.CreatePOSUnit(_POSUnit, _POSStore.Code, '');

        Commit();
    end;
}
