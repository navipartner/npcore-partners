codeunit 85214 "NPR DE Compliance Tests"
{
    Subtype = Test;

    var
        _Item: Record Item;
        _POSSession: Codeunit "NPR POS Session";
        _Assert: Codeunit Assert;
        _Initialized: Boolean;

        _Salesperson: Record "Salesperson/Purchaser";
        _POSUnit: Record "NPR POS Unit";

        _POSPaymentMethod: Record "NPR POS Payment Method";

        _ReturnReason: Record "Return Reason";

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateTSSandClientData()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        DETSS: Record "NPR DE TSS";
        POSUnit: Record "NPR POS Unit";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] Check that TSS and Client are successfully created.
        // [Given] Enable Mock response instead of real http response
        BindSubscription(LibraryDEFiscal);

        // [When] Creating TSS and Client setup
        LibraryDEFiscal.CreateTestConnectionParameterSet(ConnectionParameterSet);
        LibraryDEFiscal.CreateTSS(DETSS, ConnectionParameterSet);
        DEFiskalyCommunication.CreateTSS(DETSS, ConnectionParameterSet);
        LibraryDEFiscal.CreatePOSUnit(POSUnit, POSStore, POSPostingProfile);
        LibraryDEFiscal.CreateTSSClient(DETSSClient, POSUnit, DETSS);
        DEFiskalyCommunication.CreateClient(DETSSClient);

        // [Then] Setup records are filled with information received from Fiskaly
        _Assert.IsTrue(DETSS."Fiskaly TSS Created at" <> 0DT, 'Fiskaly TSS Created at must be initialized.');
        _Assert.IsTrue(DETSS."Fiskaly TSS State" in [DETSS."Fiskaly TSS State"::CREATED, DETSS."Fiskaly TSS State"::INITIALIZED], 'Fiskaly TSS State must be CREATED or INITIALIZED.');
        _Assert.IsTrue(DETSSClient."Fiskaly Client Created at" <> 0DT, 'Fiskaly Client Created at must be initialized.');
        _Assert.IsTrue(DETSSClient."Fiskaly Client State" in [DETSSClient."Fiskaly Client State"::REGISTERED], 'Fiskaly Client state must be REGISTERED.');

        // [Cleanup] Cleanum and Unbind Event Subscriptions in Test Library Codeunit
        ConnectionParameterSet.DeleteAll();
        DETSS.DeleteAll();
        DETSSClient.DeleteAll();
        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure GetTSSClientList()
    var
        ConnectionParameterSet: Record "NPR DE Audit Setup";
        DETSS: Record "NPR DE TSS";
        DETSSClient: Record "NPR DE POS Unit Aux. Info";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
    begin
        // [Scenario] Check that Clients are successfully retrieved from Fiskaly.
        // [Given] Enable Mock response instead of real http response
        BindSubscription(LibraryDEFiscal);

        // [When] Creating TSS and Client setup
        LibraryDEFiscal.CreateTestConnectionParameterSet(ConnectionParameterSet);
        LibraryDEFiscal.CreateTSS(DETSS, ConnectionParameterSet);
        DEFiskalyCommunication.GetTSSClientList(DETSS, DETSSClient);

        // [Then] Setup records are filled with information received from Fiskaly
        _Assert.IsTrue(DETSSClient.FindFirst(), 'Client List has not been imported correctly');

        // [Cleanup] Cleanum and Unbind Event Subscriptions in Test Library Codeunit
        ConnectionParameterSet.DeleteAll();
        DETSS.DeleteAll();
        DETSSClient.DeleteAll();
        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateNormalSale()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSEntryNo: Integer;
    begin
        // [Scenario] Check that TSS and Client are successfully created.
        // [Given] Enable Mock response instead of real http response
        BindSubscription(LibraryDEFiscal);

        // [Given] Base setup for sale and DE Setup
        InitializeData();

        // [WHEN] Ending normal cash sale
        POSEntryNo := DoItemSale();

        // [Then] DE POS Audit Log filled with information received from Fiskaly
        DEPOSAuditLogAuxInfo.SetRange("POS Entry No.", POSEntryNo);
        DEPOSAuditLogAuxInfo.FindFirst();
        DEPOSAuditLogAuxInfo.CalcFields(Signature);
        _Assert.IsTrue(DEPOSAuditLogAuxInfo."Fiscalization Status" in [DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized], 'POS Sale Transaction must be fiscalized.');
        _Assert.IsTrue(DEPOSAuditLogAuxInfo.Signature.HasValue(), 'Signature must have a value in DE POS Audit Log Aux Info');

        // [Cleanup] Unbind Event Subscriptions in Test Library Codeunit
        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreateReturnSale()
    var
        POSEntry: Record "NPR POS Entry";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        EntryNumber: Integer;
        ReturnEntryNumber: Integer;
    begin
        // [Scenario] Check that TSS and Client are successfully created.
        // [Given] Enable Mock response instead of real http response
        BindSubscription(LibraryDEFiscal);

        // [Given] Base setup for sale and DE Setup
        InitializeData();

        // [WHEN] Ending normal cash sale and returning it
        EntryNumber := DoItemSale();
        POSEntry.Get(EntryNumber);
        ReturnEntryNumber := DoReturnSale(POSEntry."Document No.");

        // [Then] DE POS Audit Log filled with information received from Fiskaly
        DEPOSAuditLogAuxInfo.SetRange("POS Entry No.", EntryNumber);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.IsTrue(DEPOSAuditLogAuxInfo."Fiscalization Status" in [DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized], 'POS Sale Transaction must be fiscalized.');
        DEPOSAuditLogAuxInfo.CalcFields(Signature);
        _Assert.IsTrue(DEPOSAuditLogAuxInfo.Signature.HasValue(), 'Signature must have a value in DE POS Audit Log Aux Info');

        DEPOSAuditLogAuxInfo.SetRange("POS Entry No.", ReturnEntryNumber);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.IsTrue(DEPOSAuditLogAuxInfo."Fiscalization Status" in [DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized], 'POS Return Transaction must be fiscalized.');
        DEPOSAuditLogAuxInfo.CalcFields(Signature);
        _Assert.IsTrue(DEPOSAuditLogAuxInfo.Signature.HasValue(), 'Signature must have a value in DE POS Audit Log Aux Info');

        // [Cleanup] Unbind Event Subscriptions in Test Library Codeunit
        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TseTransactionStartsWhenFirstSaleLineIsEntered()
    var
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] KassenSichV § 2 and AEAO zu § 146a Nr. 2.2.2 require the TSE transaction to start
        //            immediately when the recorded process begins, not when the sale is paid.
        BindSubscription(LibraryDEFiscal);
        InitializeData();

        // [When] The first item line of a sale is entered
        StartSaleWithItemLine(POSSale);

        // [Then] The TSE transaction of that sale is already started, before any payment
        _Assert.AreEqual('ACTIVE@1', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The TSE transaction must start when the first sale line is entered.');

        EndSale();
        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleEndFinishesTransactionStartedAtFirstLine()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
    begin
        // [Scenario] The transaction started at the first line is finished at sale end, without a second start.
        BindSubscription(LibraryDEFiscal);
        InitializeData();

        // [When] A sale with two lines is paid and ended
        StartSaleWithItemLine(POSSale);
        POSMockLibrary.CreateItemLine(_POSSession, _Item."No.", 1);
        EndSale();

        // [Then] The TSE received one start and one finish for the sale, without reading the transaction back
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The sale must be started once and finished once in the TSE.');
        _Assert.AreEqual(0, LibraryDEFiscal.GetGetTransactionRequests(), 'The stored start must be continued without reading it back from Fiskaly.');
        _Assert.AreEqual('RECEIPT', LibraryDEFiscal.GetTransactionReceiptType(POSSale.SystemId), 'A paid sale must be finished as a receipt, not cancelled when the sale is deleted.');
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'POS Sale Transaction must be fiscalized.');
        _Assert.IsFalse(DEPOSSaleFiskalyTrx.Get(POSSale.SystemId), 'The started transaction record must be removed when the sale ends.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FailedStartAtFirstLineDoesNotBlockSaleAndFallsBackAtSaleEnd()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
    begin
        // [Scenario] Fiskaly is unreachable while items are entered. The POS must keep working,
        //            must not retry the start on every line, and must fiscalize the sale at sale end.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        LibraryDEFiscal.SetFailStartRequests(true);

        // [When] Two lines are entered while Fiskaly rejects the start
        StartSaleWithItemLine(POSSale);
        POSMockLibrary.CreateItemLine(_POSSession, _Item."No.", 1);

        // [Then] The start was attempted once and nothing reached the TSE
        _Assert.AreEqual(1, LibraryDEFiscal.GetFailedStartAttempts(), 'The start must be attempted once per sale.');
        _Assert.AreEqual('', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'No TSE request may succeed while Fiskaly is down.');

        // [When] Fiskaly is back and the sale is ended
        LibraryDEFiscal.SetFailStartRequests(false);
        EndSale();

        // [Then] The sale is started and finished at sale end
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The sale must be started and finished at sale end.');
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'POS Sale Transaction must be fiscalized.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LostStartRecordIsRecoveredFromFiskalyAtSaleEnd()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] The start reached Fiskaly but its record was rolled back in BC. Fiskaly rejects a
        //            second start of the same transaction, so the sale end must continue the open one.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);

        // [Given] The record of the started transaction is lost
        DEPOSSaleFiskalyTrx.Get(POSSale.SystemId);
        DEPOSSaleFiskalyTrx.Delete();

        // [When] The sale is ended
        EndSale();

        // [Then] The open TSE transaction is read back from Fiskaly and finished
        _Assert.AreEqual(1, LibraryDEFiscal.GetGetTransactionRequests(), 'The open transaction must be read from Fiskaly once.');
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The open TSE transaction must be finished.');
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'POS Sale Transaction must be fiscalized.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ParkingSaleClosesTseTransactionAsCancellation()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSEntry: Record "NPR POS Entry";
        POSQuoteEntry: Record "NPR POS Saved Sale Entry";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSActSaveSale: Codeunit "NPR POS Action: SavePOSSvSl B";
    begin
        // [Scenario] A parked sale is a process aborted after the TSE transaction started (AVBelegabbruch,
        //            DSFinV-K). Its TSE transaction must be closed as a cancellation and stay traceable.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);

        // [When] The sale is parked
        POSActSaveSale.SaveSaleAndStartNewSale(POSQuoteEntry);

        // [Then] The TSE transaction of the parked sale is finished as a cancellation
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The parked sale must be closed in the TSE.');
        _Assert.AreEqual('CANCELLATION', LibraryDEFiscal.GetTransactionReceiptType(POSSale.SystemId), 'The parked sale must be closed with receipt type CANCELLATION.');

        // [Then] The closing is recorded against the park POS entry
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiskaly Transaction Type"::CANCELLATION, DEPOSAuditLogAuxInfo."Fiskaly Transaction Type", 'The park must be recorded as a cancellation.');
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The park must be fiscalized.');
        POSEntry.Get(DEPOSAuditLogAuxInfo."POS Entry No.");
        _Assert.IsTrue(POSEntry."System Entry", 'The cancellation must be recorded against the park POS entry.');
        AssertCancellationRecordedOnParkEntry(POSSale.SystemId);
        _Assert.IsFalse(DEPOSSaleFiskalyTrx.Get(POSSale.SystemId), 'The started transaction record must be removed when the sale is parked.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LoadedParkedSaleIsFiscalizedWithNewTseTransaction()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSQuoteEntry: Record "NPR POS Saved Sale Entry";
        LoadedSalePOS: Record "NPR POS Sale";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSActLoadSale: Codeunit "NPR POS Action: LoadPOSSvSl B";
        POSActSaveSale: Codeunit "NPR POS Action: SavePOSSvSl B";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        // [Scenario] Loading a parked sale recreates its lines without line insert events and restores the
        //            parked sale's SystemId, whose TSE transaction was already closed when it was parked.
        //            The loaded sale is a new recorded process: it needs its own TSE transaction, started
        //            when it is loaded and finished when it is paid.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        POSActSaveSale.SaveSaleAndStartNewSale(POSQuoteEntry);

        // [When] The parked sale is loaded into a new sale
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(LoadedSalePOS);
        _Assert.AreNotEqual(POSSale.SystemId, LoadedSalePOS.SystemId, 'The parked sale must be loaded into a new sale.');
        LoadedSalePOS.Find();
        _Assert.IsTrue(POSActLoadSale.LoadFromQuote(POSQuoteEntry, LoadedSalePOS), 'The parked sale must load.');
        POSActLoadSale.InsertParkedSale(POSQuoteEntry, LoadedSalePOS);

        // [Then] A new TSE transaction, different from the one closed at park, is started at load
        DEPOSSaleFiskalyTrx.Get(LoadedSalePOS.SystemId);
        _Assert.AreNotEqual(POSSale.SystemId, DEPOSSaleFiskalyTrx."Fiskaly Transaction ID", 'The loaded sale must not reuse the TSE transaction closed at park.');
        _Assert.AreEqual('ACTIVE@1', LibraryDEFiscal.GetTransactionRequests(DEPOSSaleFiskalyTrx."Fiskaly Transaction ID"), 'The TSE transaction must start when a parked sale is loaded.');

        // [When] The loaded sale is paid and ended
        EndSale();

        // [Then] The loaded sale's own TSE transaction is finished and the sale is fiscalized
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(DEPOSSaleFiskalyTrx."Fiskaly Transaction ID"), 'The loaded sale must be finished in its own TSE transaction.');
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", DEPOSSaleFiskalyTrx."Fiskaly Transaction ID");
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The loaded sale must be fiscalized.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ParkingAfterFailedStartStillClosesTseTransaction()
    var
        POSQuoteEntry: Record "NPR POS Saved Sale Entry";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSActSaveSale: Codeunit "NPR POS Action: SavePOSSvSl B";
    begin
        // [Scenario] The start failed in BC (e.g. timed out) but may have reached Fiskaly. Parking must still
        //            close the sale's TSE transaction instead of leaving it open.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        LibraryDEFiscal.SetFailStartRequests(true);
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SetFailStartRequests(false);

        // [When] The sale is parked
        POSActSaveSale.SaveSaleAndStartNewSale(POSQuoteEntry);

        // [Then] The TSE transaction is started if needed and closed as a cancellation
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The parked sale must be closed in the TSE.');
        _Assert.AreEqual('CANCELLATION', LibraryDEFiscal.GetTransactionReceiptType(POSSale.SystemId), 'The parked sale must be closed with receipt type CANCELLATION.');
        AssertCancellationFiscalizedOnSystemEntry(POSSale.SystemId);
        AssertCancellationRecordedOnParkEntry(POSSale.SystemId);

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CreditSaleClosesTseTransactionAsCancellation()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] A sale exported to a sales document ends without a POS receipt. The TSE transaction started
        //            at its first line must be closed as an aborted receipt (AVBelegabbruch), not left open.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);

        // [When] The sale is exported to a sales order
        ExportSaleToSalesOrder();

        // [Then] The TSE transaction is closed as a cancellation on a system POS entry without lines
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The exported sale must be closed in the TSE.');
        _Assert.AreEqual('CANCELLATION', LibraryDEFiscal.GetTransactionReceiptType(POSSale.SystemId), 'The exported sale must be closed with receipt type CANCELLATION.');
        AssertCancellationFiscalizedOnSystemEntry(POSSale.SystemId);
        _Assert.IsFalse(DEPOSSaleFiskalyTrx.Get(POSSale.SystemId), 'The started transaction record must be removed.');

        // [Then] The credit sale POS entry itself gets no DE audit record, so its invoiced amounts never enter the DSFinV-K cash point closing
        POSEntry.SetRange("POS Unit No.", _POSUnit."No.");
        POSEntry.SetRange("Entry Type", POSEntry."Entry Type"::"Credit Sale");
        POSEntry.FindLast();
        _Assert.IsFalse(DEPOSAuditLogAuxInfo.Get(POSEntry."Entry No."), 'The credit sale POS entry must not carry a DE audit record.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure DeletedSaleClosesTseTransactionAsCancellation()
    var
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] A sale with a started TSE transaction is deleted without ending (API delete, dead sale cleanup).
        //            The transaction must be closed as an aborted receipt on a system POS entry.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);

        // [When] The sale is deleted
        POSSale.Find();
        POSSale.Delete(true);

        // [Then] The TSE transaction is closed as a cancellation and recorded on a system POS entry
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The deleted sale must be closed in the TSE.');
        _Assert.AreEqual('CANCELLATION', LibraryDEFiscal.GetTransactionReceiptType(POSSale.SystemId), 'The deleted sale must be closed with receipt type CANCELLATION.');
        AssertCancellationFiscalizedOnSystemEntry(POSSale.SystemId);
        _Assert.IsFalse(DEPOSSaleFiskalyTrx.Get(POSSale.SystemId), 'The started transaction record must be removed.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LoadingParkedSaleIntoSaleWithLinesClosesItsTseTransaction()
    var
        POSQuoteEntry: Record "NPR POS Saved Sale Entry";
        CurrentSalePOS: Record "NPR POS Sale";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSActLoadSale: Codeunit "NPR POS Action: LoadPOSSvSl B";
        POSActSaveSale: Codeunit "NPR POS Action: SavePOSSvSl B";
        ReplacedSaleSystemId: Guid;
    begin
        // [Scenario] The cashier scans an item and then loads a parked sale into the same sale. The load replaces
        //            the current sale, so the TSE transaction of the replaced sale must be closed.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        POSActSaveSale.SaveSaleAndStartNewSale(POSQuoteEntry);
        StartSaleWithItemLine(CurrentSalePOS);

        // [When] The parked sale is loaded into the current sale
        CurrentSalePOS.Find();
        ReplacedSaleSystemId := CurrentSalePOS.SystemId;
        _Assert.IsTrue(POSActLoadSale.LoadFromQuote(POSQuoteEntry, CurrentSalePOS), 'The parked sale must load.');

        // [Then] The TSE transaction of the replaced sale is closed as a cancellation
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(ReplacedSaleSystemId), 'The replaced sale must be closed in the TSE.');
        _Assert.AreEqual('CANCELLATION', LibraryDEFiscal.GetTransactionReceiptType(ReplacedSaleSystemId), 'The replaced sale must be closed with receipt type CANCELLATION.');
        AssertCancellationFiscalizedOnSystemEntry(ReplacedSaleSystemId);

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWithAuditLogDisabledDoesNotStartTseTransaction()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        StartedTransactions: Integer;
    begin
        // [Scenario] With the audit log disabled, the sale end and park events never reach the DE handler, so a
        //            transaction started at the first line could never be closed. It must not be started.
        //            The POS refuses to start a fiscal sale while the audit log is disabled, so no line can be
        //            entered and no TSE transaction can start.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartedTransactions := LibraryDEFiscal.GetStartedTransactionCount();
        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := false;
        POSAuditProfile.Modify();

        // [When] A sale with a line is started
        asserterror StartSaleWithItemLine(POSSale);

        // [Then] The sale is refused and no TSE transaction is started
        _Assert.ExpectedError(POSAuditProfile.FieldCaption("Audit Log Enabled"));
        // The mock keeps its requests in memory, so this still holds after asserterror rolled back the database
        _Assert.AreEqual(StartedTransactions, LibraryDEFiscal.GetStartedTransactionCount(), 'No TSE transaction may be started at Fiskaly.');

        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        POSAuditProfile."Audit Log Enabled" := true;
        POSAuditProfile.Modify();
        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure WebshopCouponCheckDoesNotStartTseTransaction()
    var
        CouponType: Record "NPR NpDc Coupon Type";
        TempCoupon: Record "NPR NpDc Coupon" temporary;
        TempNpDcExtCouponBuffer: Record "NPR NpDc Ext. Coupon Buffer" temporary;
        TempSaleLinePOS: Record "NPR POS Sale Line" temporary;
        TempSalePOS: Record "NPR POS Sale" temporary;
        UserSetup: Record "User Setup";
        LibraryCoupon: Codeunit "NPR Library Coupon";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        LibraryUtility: Codeunit "Library - Utility";
        NpDcNonPOSAppMgt: Codeunit "NPR NpDc Non-POS App. Mgt.";
        StartedTransactions: Integer;
    begin
        // [Scenario] A webshop coupon check builds a POS sale on the user's POS unit, scans the coupon into it and
        //            rolls everything back. A TSE transaction started for that coupon line cannot be rolled back:
        //            it would stay open at Fiskaly with no record in BC, and enough of them block the TSS.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        if not UserSetup.Get(UserId()) then begin
            UserSetup.Init();
            UserSetup."User ID" := CopyStr(UserId(), 1, MaxStrLen(UserSetup."User ID"));
            UserSetup.Insert();
        end;
        UserSetup."NPR POS Unit No." := _POSUnit."No.";
        UserSetup.Modify();

        // [Given] An issued coupon and a webshop basket with one item
        LibraryCoupon.CreateDiscountPctCouponType(LibraryUtility.GenerateRandomCode20(CouponType.FieldNo(Code), Database::"NPR NpDc Coupon Type"), CouponType, 10, LibraryUtility.GenerateRandomCode20(CouponType.FieldNo("Reference No. Pattern"), Database::"NPR NpDc Coupon Type"));
        LibraryCoupon.IssueCouponMultipleQuantity(LibraryUtility.GenerateRandomCode20(TempCoupon.FieldNo("No."), Database::"NPR NpDc Coupon"), CouponType, 1, TempCoupon);
        TempSalePOS.Init();
        TempSalePOS."External Document No." := 'WEB-ORDER-1';
        TempSalePOS.Insert();
        TempSaleLinePOS.Init();
        TempSaleLinePOS."Line Type" := TempSaleLinePOS."Line Type"::Item;
        TempSaleLinePOS."Line No." := 10000;
        TempSaleLinePOS."No." := _Item."No.";
        TempSaleLinePOS.Quantity := 1;
        TempSaleLinePOS."Unit Price" := _Item."Unit Price";
        TempSaleLinePOS."Amount Including VAT" := _Item."Unit Price";
        TempSaleLinePOS."VAT %" := 19;
        TempSaleLinePOS.Insert();
        TempNpDcExtCouponBuffer.Init();
        TempNpDcExtCouponBuffer."Document No." := 'WEB-ORDER-1';
        TempNpDcExtCouponBuffer."Line No." := 10000;
        TempNpDcExtCouponBuffer."Reference No." := TempCoupon."Reference No.";
        TempNpDcExtCouponBuffer.Insert();
        StartedTransactions := LibraryDEFiscal.GetStartedTransactionCount();
        Commit();

        // [When] The webshop asks BC to apply the coupon to the basket
        NpDcNonPOSAppMgt.ApplyDiscount(TempSalePOS, TempSaleLinePOS, TempNpDcExtCouponBuffer, NpDcNonPOSAppMgt);

        // [Then] No TSE transaction is started at Fiskaly
        _Assert.AreEqual(StartedTransactions, LibraryDEFiscal.GetStartedTransactionCount(), 'A webshop coupon check must not start a TSE transaction.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure MovingSaleToWaiterPadClosesTseTransactionAndNextLineStartsNewOne()
    var
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSSale: Record "NPR POS Sale";
        Seating: Record "NPR NPRE Seating";
        ServiceFlowProfile: Record "NPR NPRE Serv.Flow Profile";
        WaiterPad: Record "NPR NPRE Waiter Pad";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        LibraryRestaurant: Codeunit "NPR Library - Restaurant";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
    begin
        // [Scenario] Saving a sale to a waiter pad empties the POS sale but keeps it. The next table's items on the
        //            same POS sale must not continue the previous table's TSE transaction.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        LibraryRestaurant.SetupTableServiceRestaurant(_POSUnit, Seating, ServiceFlowProfile);
        LibraryRestaurant.CreateWaiterPadForSeating(Seating.Code, WaiterPad);
        StartSaleWithItemLine(POSSale);

        // [When] The sale is saved to the waiter pad
        _Assert.IsTrue(LibraryRestaurant.SaveCurrentPOSSaleToWaiterPad(_POSSession, WaiterPad, true), 'The sale must be saved to the waiter pad.');

        // [Then] The TSE transaction of the first table is closed as a cancellation
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The moved sale must be closed in the TSE.');
        _Assert.AreEqual('CANCELLATION', LibraryDEFiscal.GetTransactionReceiptType(POSSale.SystemId), 'The moved sale must be closed with receipt type CANCELLATION.');
        AssertCancellationFiscalizedOnSystemEntry(POSSale.SystemId);

        // [When] The next item is entered on the same POS sale
        POSMockLibrary.CreateItemLine(_POSSession, _Item."No.", 1);

        // [Then] A new TSE transaction is started for it
        DEPOSSaleFiskalyTrx.Get(POSSale.SystemId);
        _Assert.AreNotEqual(POSSale.SystemId, DEPOSSaleFiskalyTrx."Fiskaly Transaction ID", 'The next table must get its own TSE transaction.');
        _Assert.AreEqual('ACTIVE@1', LibraryDEFiscal.GetTransactionRequests(DEPOSSaleFiskalyTrx."Fiskaly Transaction ID"), 'The next table''s TSE transaction must start at its first line.');

        // [When] The next table pays
        EndSale();

        // [Then] Its own TSE transaction is finished as a receipt
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(DEPOSSaleFiskalyTrx."Fiskaly Transaction ID"), 'The next table''s TSE transaction must be finished at sale end.');
        _Assert.AreEqual('RECEIPT', LibraryDEFiscal.GetTransactionReceiptType(DEPOSSaleFiskalyTrx."Fiskaly Transaction ID"), 'The next table must be finished as a receipt.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FinishAppliedAtFiskalyButTimedOutIsAcceptedFromFiskaly()
    var
        POSQuoteEntry: Record "NPR POS Saved Sale Entry";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        POSActSaveSale: Codeunit "NPR POS Action: SavePOSSvSl B";
    begin
        // [Scenario] Fiskaly finishes the transaction but its response arrives after the timeout. Sending the
        //            finish again is rejected by Fiskaly, so BC must read the finished transaction back instead of
        //            leaving the record in error, which would block the DSFinV-K closing.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SetFailFinishAfterApply(true);

        // [When] The sale is parked
        POSActSaveSale.SaveSaleAndStartNewSale(POSQuoteEntry);

        // [Then] The finished transaction is read back from Fiskaly and the cancellation is fiscalized
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The parked sale must be closed once in the TSE.');
        _Assert.AreEqual(1, LibraryDEFiscal.GetGetTransactionRequests(), 'The finished transaction must be read back from Fiskaly once.');
        AssertCancellationFiscalizedOnSystemEntry(POSSale.SystemId);
        AssertCancellationRecordedOnParkEntry(POSSale.SystemId);

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure SaleWhoseTransactionWasClosedAtFiskalyIsFiscalizedWithNewTransaction()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] The sale's TSE transaction was closed at Fiskaly as a cancellation, but BC rolled back and
        //            still sees it as open. Paying the sale must not leave the receipt in error forever: the
        //            receipt is fiscalized in a new TSE transaction.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SimulateTransactionClosedAtFiskaly(POSSale.SystemId, 'CANCELLATION');

        // [When] The sale is paid and ended
        EndSale();

        // [Then] The receipt is fiscalized in a new TSE transaction
        DEPOSAuditLogAuxInfo.SetRange("Fiskaly Transaction Type", DEPOSAuditLogAuxInfo."Fiskaly Transaction Type"::RECEIPT);
        DEPOSAuditLogAuxInfo.FindLast();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The receipt must be fiscalized.');
        _Assert.AreNotEqual(POSSale.SystemId, DEPOSAuditLogAuxInfo."Transaction ID", 'The receipt must not reuse the TSE transaction closed as a cancellation.');
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(DEPOSAuditLogAuxInfo."Transaction ID"), 'The receipt must be started and finished in its own TSE transaction.');
        _Assert.AreEqual('RECEIPT', LibraryDEFiscal.GetTransactionReceiptType(DEPOSAuditLogAuxInfo."Transaction ID"), 'The new TSE transaction must be finished as a receipt.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptFinishedAtFiskalyWithOtherAmountsIsNotAccepted()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] Fiskaly already holds this sale's transaction finished as a receipt, but with other amounts
        //            (an earlier sale end that BC rolled back, then the sale was changed). Accepting it would sign
        //            the new receipt with the old amounts, so the record must stay in error for support to resolve.
        //            The receipt held by Fiskaly has the same VAT rates and payment types as this document, only
        //            one amount differs, so only the amount comparison can reject it.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SetFinishWithOtherVatAmount(true);

        // [When] The sale is paid and ended
        EndSale();

        // [Then] The receipt is not fiscalized with the old transaction and no new transaction is started
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        _Assert.IsTrue(DEPOSAuditLogAuxInfo.FindFirst(), 'The receipt must stay on the sale''s own TSE transaction.');
        _Assert.IsTrue(DEPOSAuditLogAuxInfo."Has Error", 'A receipt finished at Fiskaly with other amounts must stay in error.');
        _Assert.AreNotEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'A receipt finished at Fiskaly with other amounts must not be fiscalized.');
        _Assert.IsTrue(GetErrorMessage(DEPOSAuditLogAuxInfo).Contains('already closed'), 'The error must tell support that Fiskaly already closed the transaction with other data.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CancellationOfReceiptFinishedAtFiskalyIsNotRestarted()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] Fiskaly already holds this sale's transaction finished as a receipt, but BC rolled back and the
        //            sale is then deleted. Closing it as a cancellation in a new transaction would leave the signed
        //            receipt unreferenced, so the cancellation must stay in error for support to resolve.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SimulateTransactionClosedAtFiskaly(POSSale.SystemId, 'RECEIPT');

        // [When] The sale is deleted
        POSSale.Find();
        POSSale.Delete(true);

        // [Then] The cancellation stays on the original transaction, in error
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        _Assert.IsTrue(DEPOSAuditLogAuxInfo.FindFirst(), 'The cancellation must stay on the sale''s own TSE transaction.');
        _Assert.IsTrue(DEPOSAuditLogAuxInfo."Has Error", 'The cancellation of a receipt finished at Fiskaly must stay in error.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LostStartWhoseTransactionWasClosedAtFiskalyIsFiscalizedWithNewTransaction()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] The start at the first line reached Fiskaly but BC never got the response, and Fiskaly later
        //            closed that transaction as a cancellation (BC rolled back after closing it). Paying the sale
        //            must not stay stuck at the start step: the receipt is fiscalized in a new TSE transaction.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        LibraryDEFiscal.SetFailStartRequests(true);
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SetFailStartRequests(false);
        LibraryDEFiscal.SimulateTransactionStartedAtFiskaly(POSSale.SystemId);
        LibraryDEFiscal.SimulateTransactionClosedAtFiskaly(POSSale.SystemId, 'CANCELLATION');

        // [When] The sale is paid and ended
        EndSale();

        // [Then] The receipt is fiscalized in a new TSE transaction
        DEPOSAuditLogAuxInfo.SetRange("Fiskaly Transaction Type", DEPOSAuditLogAuxInfo."Fiskaly Transaction Type"::RECEIPT);
        DEPOSAuditLogAuxInfo.FindLast();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The receipt must be fiscalized.');
        _Assert.AreNotEqual(POSSale.SystemId, DEPOSAuditLogAuxInfo."Transaction ID", 'The receipt must not reuse the TSE transaction closed as a cancellation.');
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(DEPOSAuditLogAuxInfo."Transaction ID"), 'The receipt must be started and finished in its own TSE transaction.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptFinishAppliedAtFiskalyButTimedOutIsAcceptedFromFiskaly()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] Fiskaly finishes the receipt but its response arrives after the timeout. Fiskaly returns the
        //            receipt with its own key order and with the default currency code filled in, so the read-back
        //            check must compare the amounts by value, not as JSON text.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SetFailFinishAfterApply(true);

        // [When] The sale is paid and ended
        EndSale();

        // [Then] The finished receipt is read back from Fiskaly and fiscalized
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The receipt must be finished once in the TSE.');
        _Assert.AreEqual(1, LibraryDEFiscal.GetGetTransactionRequests(), 'The finished receipt must be read back from Fiskaly once.');
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.IsFalse(DEPOSAuditLogAuxInfo."Has Error", 'A receipt finished at Fiskaly with the same amounts must not stay in error.');
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The receipt must be fiscalized.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CancelledSaleClosesItsStartedTseTransactionOnce()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        ActionCancelSale: Codeunit "NPR POSAction: Cancel Sale B";
    begin
        // [Scenario] Cancel Sale is the most common way to abort a sale. The TSE transaction started at the first
        //            line must be closed once as a cancellation, on the cancelled sale entry, without a read-back.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);

        // [When] The sale is cancelled
        ActionCancelSale.CancelSale();

        // [Then] The started TSE transaction is cancelled once
        _Assert.AreEqual('ACTIVE@1,CANCELLED@2', LibraryDEFiscal.GetTransactionRequests(POSSale.SystemId), 'The cancelled sale must be closed once in the TSE.');
        _Assert.AreEqual('CANCELLATION', LibraryDEFiscal.GetTransactionReceiptType(POSSale.SystemId), 'The cancelled sale must be closed with receipt type CANCELLATION.');
        _Assert.AreEqual(0, LibraryDEFiscal.GetGetTransactionRequests(), 'The started transaction must be continued without a read-back from Fiskaly.');

        // [Then] The cancellation is recorded once, on the cancelled sale entry
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        _Assert.AreEqual(1, DEPOSAuditLogAuxInfo.Count(), 'The cancelled sale must be closed once, on the cancelled sale entry only.');
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The cancellation must be fiscalized.');
        POSEntry.Get(DEPOSAuditLogAuxInfo."POS Entry No.");
        _Assert.AreEqual(POSEntry."Entry Type"::"Cancelled Sale", POSEntry."Entry Type", 'The cancellation must be recorded on the cancelled sale entry.');
        _Assert.IsFalse(DEPOSSaleFiskalyTrx.Get(POSSale.SystemId), 'The started transaction record must be removed when the sale is cancelled.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CancellationFinishedAtFiskalyByEarlierVersionIsAcceptedOnRetry()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        DEFiskalyCommunication: Codeunit "NPR DE Fiskaly Communication";
        OriginalTransactionId: Guid;
        GetTransactionRequestsBefore: Integer;
    begin
        // [Scenario] Earlier versions closed cancellations at Fiskaly as FINISHED. If that response was lost, the
        //            record stayed in error. Retrying it must accept the existing FINISHED transaction instead of
        //            signing the cancellation a second time in a new transaction.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        LibraryDEFiscal.SetFailStartRequests(true);
        CancelSaleWithItemLine();
        LibraryDEFiscal.SetFailStartRequests(false);
        DEPOSAuditLogAuxInfo.SetRange("Fiskaly Transaction Type", DEPOSAuditLogAuxInfo."Fiskaly Transaction Type"::CANCELLATION);
        DEPOSAuditLogAuxInfo.FindLast();
        OriginalTransactionId := DEPOSAuditLogAuxInfo."Transaction ID";
        LibraryDEFiscal.SimulateTransactionStartedAtFiskaly(OriginalTransactionId);
        LibraryDEFiscal.SimulateTransactionClosedAtFiskaly(OriginalTransactionId, 'FINISHED', 'CANCELLATION');
        DEPOSAuditLogAuxInfo."Fiscalization Status" := DEPOSAuditLogAuxInfo."Fiscalization Status"::"Transaction Started";
        DEPOSAuditLogAuxInfo."Latest Revision" := 1;
        DEPOSAuditLogAuxInfo.Modify();
        GetTransactionRequestsBefore := LibraryDEFiscal.GetGetTransactionRequests();

        // [When] The record is sent to Fiskaly again
        DEFiskalyCommunication.SendDocument(DEPOSAuditLogAuxInfo);

        // [Then] The existing transaction is accepted and no new one is signed
        DEPOSAuditLogAuxInfo.Find();
        _Assert.AreEqual(OriginalTransactionId, DEPOSAuditLogAuxInfo."Transaction ID", 'The cancellation must stay on its original TSE transaction.');
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The cancellation must be fiscalized.');
        _Assert.IsFalse(DEPOSAuditLogAuxInfo."Has Error", 'The cancellation must not stay in error.');
        _Assert.AreEqual('ACTIVE@1,FINISHED@2', LibraryDEFiscal.GetTransactionRequests(OriginalTransactionId), 'The original TSE transaction must not be changed.');
        _Assert.AreEqual(1, LibraryDEFiscal.GetGetTransactionRequests() - GetTransactionRequestsBefore, 'The finished transaction must be read back from Fiskaly once.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure ReceiptReadBackAtSaleEndUsesSaleEndTimeout()
    var
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] The receipt finish times out and BC reads the transaction back from Fiskaly. The read-back
        //            must use the same timeout as the sale end (0 = default), not the short 5 s timeout used at
        //            sale start, otherwise a slow Fiskaly leaves the record in error on every retry.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SetFailFinishAfterApply(true);

        // [When] The sale is paid and ended
        EndSale();

        // [Then] The read-back uses the default timeout
        _Assert.AreEqual('0', LibraryDEFiscal.GetGetTransactionTimeouts(), 'The read-back after a failed finish must use the sale end timeout.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure LostStartReadBackAtSaleEndUsesSaleEndTimeout()
    var
        DEPOSSaleFiskalyTrx: Record "NPR DE POS Sale Fiskaly Trx";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
    begin
        // [Scenario] The start record was lost in BC, so the sale end start is rejected and BC reads the open
        //            transaction back from Fiskaly. The read-back must use the sale end timeout (0 = default).
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        DEPOSSaleFiskalyTrx.Get(POSSale.SystemId);
        DEPOSSaleFiskalyTrx.Delete();

        // [When] The sale is ended
        EndSale();

        // [Then] The read-back uses the default timeout
        _Assert.AreEqual('0', LibraryDEFiscal.GetGetTransactionTimeouts(), 'The read-back after a rejected start must use the sale end timeout.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure FailedReadBackAfterFailedFinishKeepsBothErrors()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        ErrorMessage: Text;
    begin
        // [Scenario] The receipt finish fails and reading the transaction back from Fiskaly fails too. The error
        //            kept on the record must name both failures, so support can see why the read-back did not help.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SetFailFinishAfterApply(true);
        LibraryDEFiscal.SetFailGetTransactionRequests(true);

        // [When] The sale is paid and ended
        EndSale();

        // [Then] The record stays in error with both the finish and the read-back failure
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.IsTrue(DEPOSAuditLogAuxInfo."Has Error", 'The receipt must stay in error when the read-back fails.');
        ErrorMessage := GetErrorMessage(DEPOSAuditLogAuxInfo);
        _Assert.IsTrue(ErrorMessage.Contains('response did not arrive'), 'The error must keep the finish failure.');
        _Assert.IsTrue(ErrorMessage.Contains('reading transaction'), 'The error must also name the read-back failure.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure StartFailureThatIsAProgrammingBugIsSentToSentry()
    var
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Sentry: Codeunit "NPR Sentry";
    begin
        // [Scenario] The start at the first line fails with a programming bug. The sale must still go on and
        //            fall back to the start at payment, but the bug must reach Sentry instead of being dropped.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        LibraryDEFiscal.SetRequestError('ACTIVE', 'Simulated broken start response. This is a programming bug');

        // [When] The first sale line is entered
        SentryCapture.Start();
        Sentry.InitScopeAndTransaction('DE start test', 'test', 1);
        StartSaleWithItemLine(POSSale);
        Sentry.FinalizeScope();
        SentryCapture.Stop();
        LibraryDEFiscal.SetRequestError('', '');

        // [Then] The failed start is sent to Sentry
        _Assert.IsTrue(SentryCapture.Contains('Simulated broken start response'), 'A start that fails with a programming bug must be sent to Sentry.');

        EndSale();
        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure CancellationWithoutPOSEntryThatFailsWithAProgrammingBugIsSentToSentry()
    var
        POSPeriodRegister: Record "NPR POS Period Register";
        TempPOSPeriodRegister: Record "NPR POS Period Register" temporary;
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
        Sentry: Codeunit "NPR Sentry";
    begin
        // [Scenario] A deleted sale has no POS period register to record its cancellation on, so the cancellation
        //            is only sent to Fiskaly. If that fails with a programming bug, the bug must reach Sentry,
        //            because the transaction ID only lives in a temporary record and is lost afterwards.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);

        // [Given] The POS unit has no POS period register and the cancellation fails with a programming bug
        POSPeriodRegister.SetRange("POS Unit No.", _POSUnit."No.");
        if POSPeriodRegister.FindSet() then
            repeat
                TempPOSPeriodRegister := POSPeriodRegister;
                TempPOSPeriodRegister.Insert();
            until POSPeriodRegister.Next() = 0;
        POSPeriodRegister.DeleteAll();
        LibraryDEFiscal.SetRequestError('CANCELLED', 'Simulated broken cancellation response. This is a programming bug');

        // [When] The sale is deleted
        SentryCapture.Start();
        Sentry.InitScopeAndTransaction('DE cancellation test', 'test', 1);
        POSSale.Find();
        POSSale.Delete(true);
        Sentry.FinalizeScope();
        SentryCapture.Stop();
        LibraryDEFiscal.SetRequestError('', '');
        if TempPOSPeriodRegister.FindSet() then
            repeat
                POSPeriodRegister := TempPOSPeriodRegister;
                POSPeriodRegister.Insert();
            until TempPOSPeriodRegister.Next() = 0;

        // [Then] The failed cancellation is sent to Sentry
        _Assert.IsTrue(SentryCapture.Contains('Simulated broken cancellation response'), 'A cancellation that fails with a programming bug must be sent to Sentry.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TransactionReplacedAfterAbortAtFiskalyIsSentToSentry()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSSale: Record "NPR POS Sale";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        SentryCapture: Codeunit "NPR Library - Sentry Capture";
    begin
        // [Scenario] The sale's TSE transaction was closed at Fiskaly as aborted, but BC rolled back and still sees
        //            it as open. The receipt is signed in a new transaction, so the old transaction ID would be lost
        //            from BC. Both IDs must be sent to Sentry so the TSE export can still be reconciled, also when
        //            no Sentry transaction is open, as in the Fiskaly job and the manual send action.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SimulateTransactionClosedAtFiskaly(POSSale.SystemId, 'CANCELLATION');

        // [When] The sale is paid and ended
        SentryCapture.Start();
        EndSale();
        SentryCapture.Stop();

        // [Then] The old and the new transaction ID are sent to Sentry
        DEPOSAuditLogAuxInfo.SetRange("Fiskaly Transaction Type", DEPOSAuditLogAuxInfo."Fiskaly Transaction Type"::RECEIPT);
        DEPOSAuditLogAuxInfo.FindLast();
        _Assert.IsTrue(SentryCapture.Count(Format(POSSale.SystemId, 0, 4), Format(DEPOSAuditLogAuxInfo."Transaction ID", 0, 4)) > 0, 'The replaced and the new TSE transaction ID must be sent to Sentry.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    [Test]
    [TestPermissions(TestPermissions::Disabled)]
    procedure TransactionReplacedAfterAbortAtFiskalyIsKeptAsCancellationForDSFinVK()
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        DSFINVKClosing: Record "NPR DSFINVK Closing";
        POSSale: Record "NPR POS Sale";
        POSWorkshiftCheckpoint: Record "NPR POS Workshift Checkpoint";
        DEFiskalyDSFINVK: Codeunit "NPR DE Fiskaly DSFINVK";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        DSFINVKJson: JsonObject;
        TransactionHead: JsonObject;
        Transactions: JsonArray;
        TransactionToken: JsonToken;
    begin
        // [Scenario] Park, delete or a waiter pad move cancelled the sale's TSE transaction at Fiskaly, but a later
        //            error rolled BC back, so the abort POS entry and its cancellation record are gone. At payment
        //            the receipt is signed in a new TSE transaction. The cancelled transaction is in the TSE export,
        //            so BC must keep it as a cancellation, or the DSFinV-K export no longer matches the TSE export.
        BindSubscription(LibraryDEFiscal);
        InitializeData();
        StartSaleWithItemLine(POSSale);
        LibraryDEFiscal.SimulateTransactionClosedAtFiskaly(POSSale.SystemId, 'CANCELLATION');

        // [When] The sale is paid and ended
        EndSale();

        // [Then] The cancelled TSE transaction is recorded once, as a fiscalized cancellation on a system POS entry
        AssertCancellationFiscalizedOnSystemEntry(POSSale.SystemId);
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", POSSale.SystemId);
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.IsFalse(DEPOSAuditLogAuxInfo."Has Error", 'The cancellation must not be in error, or the DSFinV-K export stops on it.');
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiskaly Transaction State"::CANCELLED, DEPOSAuditLogAuxInfo."Fiskaly Transaction State", 'The cancellation must carry the state read back from Fiskaly.');

        // [Then] The DSFinV-K export of that POS entry holds the transaction as AVBelegabbruch.
        //        A closed Z-report checkpoint right before the entry scopes the closing to that entry only.
        POSWorkshiftCheckpoint.Init();
        POSWorkshiftCheckpoint."Entry No." := 0;
        POSWorkshiftCheckpoint."POS Unit No." := _POSUnit."No.";
        POSWorkshiftCheckpoint.Type := POSWorkshiftCheckpoint.Type::ZREPORT;
        POSWorkshiftCheckpoint.Open := false;
        POSWorkshiftCheckpoint."POS Entry No." := DEPOSAuditLogAuxInfo."POS Entry No." - 1;
        POSWorkshiftCheckpoint.Insert();
        DSFINVKClosing.Init();
        DSFINVKClosing."DSFINVK Closing No." := 1;
        DSFINVKClosing."POS Unit No." := _POSUnit."No.";
        DSFINVKClosing."Closing Date" := Today();
        DSFINVKClosing."POS Entry No." := DEPOSAuditLogAuxInfo."POS Entry No.";
        _Assert.IsTrue(DEFiskalyDSFINVK.CreateDSFINVKDocument(DSFINVKJson, DSFINVKClosing), GetLastErrorText());
        POSWorkshiftCheckpoint.Delete();

        Transactions := DSFINVKJson.GetArray('transactions');
        _Assert.AreEqual(1, Transactions.Count(), 'Only the cancellation must be in the export of its POS entry.');
        Transactions.Get(0, TransactionToken);
        TransactionHead := TransactionToken.AsObject().GetObject('head');
        _Assert.AreEqual(Format(POSSale.SystemId, 0, 4), TransactionHead.GetText('tx_id'), 'The export must hold the cancelled TSE transaction.');
        _Assert.AreEqual('AVBelegabbruch', TransactionHead.GetText('type'), 'The cancelled TSE transaction must be exported as AVBelegabbruch.');

        UnbindSubscription(LibraryDEFiscal);
    end;

    local procedure AssertCancellationRecordedOnParkEntry(TransactionId: Guid)
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSEntry: Record "NPR POS Entry";
    begin
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", TransactionId);
        _Assert.AreEqual(1, DEPOSAuditLogAuxInfo.Count(), 'The parked sale must be closed once, on the park entry only.');
        DEPOSAuditLogAuxInfo.FindFirst();
        POSEntry.Get(DEPOSAuditLogAuxInfo."POS Entry No.");
        _Assert.AreEqual('[System Event] Unit Park Sale', POSEntry.Description, 'The cancellation must be recorded by the park handling, on the park POS entry.');
    end;

    local procedure GetErrorMessage(var DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info") ErrorMessage: Text
    var
        InStr: InStream;
    begin
        DEPOSAuditLogAuxInfo.CalcFields("Error Message");
        DEPOSAuditLogAuxInfo."Error Message".CreateInStream(InStr, TextEncoding::UTF8);
        InStr.Read(ErrorMessage);
    end;

    local procedure AssertCancellationFiscalizedOnSystemEntry(TransactionId: Guid)
    var
        DEPOSAuditLogAuxInfo: Record "NPR DE POS Audit Log Aux. Info";
        POSEntry: Record "NPR POS Entry";
    begin
        DEPOSAuditLogAuxInfo.SetRange("Transaction ID", TransactionId);
        _Assert.AreEqual(1, DEPOSAuditLogAuxInfo.Count(), 'The sale must be closed once in the TSE, on one system entry only.');
        DEPOSAuditLogAuxInfo.FindFirst();
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiskaly Transaction Type"::CANCELLATION, DEPOSAuditLogAuxInfo."Fiskaly Transaction Type", 'The closing must be recorded as a cancellation.');
        _Assert.AreEqual(DEPOSAuditLogAuxInfo."Fiscalization Status"::Fiscalized, DEPOSAuditLogAuxInfo."Fiscalization Status", 'The cancellation must be fiscalized.');
        POSEntry.Get(DEPOSAuditLogAuxInfo."POS Entry No.");
        _Assert.IsTrue(POSEntry."System Entry", 'The cancellation must be recorded on a system POS entry.');
    end;

    local procedure ExportSaleToSalesOrder()
    var
        Customer: Record Customer;
        POSPostingProfile: Record "NPR POS Posting Profile";
        POSStore: Record "NPR POS Store";
        SalePOS: Record "NPR POS Sale";
        LibrarySales: Codeunit "Library - Sales";
        POSActionDocExportB: Codeunit "NPR POS Action: Doc. ExportB";
        SelectCustomerAction: Codeunit "NPR POS Action: Cust. Select-B";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        POSSaleLine: Codeunit "NPR POS Sale Line";
        RetailSalesDocMgt: Codeunit "NPR Sales Doc. Exp. Mgt.";
        AmountExclVAT: Decimal;
        AmountInclVAT: Decimal;
        VATAmount: Decimal;
        DocumentTypeNegative: Option ReturnOrder,CreditMemo,Restrict;
        DocumentTypePositive: Option "Order",Invoice,Quote,Restrict,"Blanket Order";
        LocationSource: Option Undefined,"POS Store","POS Sale",SpecificLocation;
        PaymentMethodCodeSource: Option "Sales Header Default","Force Blank Code","Specific Payment Method Code";
    begin
        POSStore.Get(_POSUnit."POS Store Code");
        POSStore.GetProfile(POSPostingProfile);
        LibrarySales.CreateCustomer(Customer);
        Customer."VAT Bus. Posting Group" := POSPostingProfile."VAT Bus. Posting Group";
        Customer.Modify();
        _POSSession.GetSale(POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(SalePOS);
        SelectCustomerAction.AttachCustomer(SalePOS, '', 0, Customer."No.", false);

        RetailSalesDocMgt.SetAsk(false);
        RetailSalesDocMgt.SetPrint(false);
        RetailSalesDocMgt.SetInvoice(false);
        RetailSalesDocMgt.SetReceive(false);
        RetailSalesDocMgt.SetShip(false);
        RetailSalesDocMgt.SetSendPostedPdf2Nav(false);
        RetailSalesDocMgt.SetRetailPrint(false);
        RetailSalesDocMgt.SetAutoReserveSalesLine(false);
        RetailSalesDocMgt.SetTransferSalesPerson(true);
        RetailSalesDocMgt.SetTransferPostingsetup(true);
        RetailSalesDocMgt.SetTransferDimensions(true);
        RetailSalesDocMgt.SetTransferTaxSetup(true);
        RetailSalesDocMgt.SetOpenSalesDocAfterExport(false);
        RetailSalesDocMgt.SetSendDocument(false);
        RetailSalesDocMgt.SetSendICOrderConf(false);
        RetailSalesDocMgt.SetCustomerCreditCheck(false);
        RetailSalesDocMgt.SetWarningCustomerCreditCheck(false);
        RetailSalesDocMgt.SetPrintProformaInvoice(false);
        RetailSalesDocMgt.SetAsyncPosting(false);

        _POSSession.GetSaleLine(POSSaleLine);
        POSSaleLine.CalculateBalance(AmountExclVAT, VATAmount, AmountInclVAT);
        POSActionDocExportB.SetDocumentType(AmountInclVAT, RetailSalesDocMgt, DocumentTypePositive::"Order", DocumentTypeNegative::ReturnOrder);
        POSActionDocExportB.SetLocationSource(RetailSalesDocMgt, LocationSource::"POS Store", '');
        POSActionDocExportB.SetPaymentMethodCode(RetailSalesDocMgt, PaymentMethodCodeSource::"Sales Header Default", '');
        _POSSession.GetSale(POSSaleWrapper);
        RetailSalesDocMgt.ProcessPOSSale(POSSaleWrapper);
    end;

    local procedure StartSaleWithItemLine(var POSSale: Record "NPR POS Sale")
    var
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
    begin
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(_POSSession, _Item."No.", 1);
    end;

    local procedure CancelSaleWithItemLine()
    var
        POSSale: Record "NPR POS Sale";
        ActionCancelSale: Codeunit "NPR POSAction: Cancel Sale B";
    begin
        StartSaleWithItemLine(POSSale);
        ActionCancelSale.CancelSale();
    end;

    local procedure EndSale()
    var
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        ChangeAmount: Decimal;
        PaidAmount: Decimal;
        RoundingAmount: Decimal;
        SalesAmount: Decimal;
        SaleNotEndedAsExpectedErr: Label 'Sale not ended as expected.', Locked = true;
    begin
        _POSSession.GetSale(POSSaleWrapper);
        POSSaleWrapper.GetTotals(SalesAmount, PaidAmount, ChangeAmount, RoundingAmount);
        if not POSMockLibrary.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, SalesAmount, '') then
            Error(SaleNotEndedAsExpectedErr);
    end;

    local procedure DoItemSale(): Integer
    var
        POSEntry: Record "NPR POS Entry";
        POSSale: Record "NPR POS Sale";
        POSMockLibrary: Codeunit "NPR Library - POS Mock";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        SaleNotEndedAsExpectedErr: Label 'Sale not ended as expected.', Locked = true;
    begin
        POSMockLibrary.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSale);
        POSMockLibrary.CreateItemLine(_POSSession, _Item."No.", 1);
        if not POSMockLibrary.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, _Item."Unit Price", '') then
            Error(SaleNotEndedAsExpectedErr);

        POSEntry.SetRange("Document No.", POSSale."Sales Ticket No.");
        POSEntry.FindFirst();
        _POSSession.ClearAll();
        Clear(_POSSession);
        exit(POSEntry."Entry No.");
    end;

    local procedure DoReturnSale(ReceiptNumberToReturn: Code[20]): Integer
    var
        POSEntry: Record "NPR POS Entry";
        POSSaleRecord: Record "NPR POS Sale";
        NPRLibraryPOSMock: Codeunit "NPR Library - POS Mock";
        POSActionRevDirSale: Codeunit "NPR POS Action: Rev.Dir.Sale B";
        POSSaleWrapper: Codeunit "NPR POS Sale";
        ChangeAmount: Decimal;
        PaidAmount: Decimal;
        RoundingAmount: Decimal;
        SalesAmount: Decimal;
    begin
        NPRLibraryPOSMock.InitializePOSSessionAndStartSale(_POSSession, _POSUnit, _Salesperson, POSSaleWrapper);
        POSSaleWrapper.GetCurrentSale(POSSaleRecord);
        POSActionRevDirSale.ReverseSalesTicket(POSSaleRecord, ReceiptNumberToReturn, _ReturnReason.Code, true);
        POSSaleWrapper.GetTotals(SalesAmount, PaidAmount, ChangeAmount, RoundingAmount);
        if not (NPRLibraryPOSMock.PayAndTryEndSaleAndStartNew(_POSSession, _POSPaymentMethod.Code, SalesAmount, '')) then
            Error('Sale did not end as expected');
        POSEntry.SetRange("Document No.", POSSaleRecord."Sales Ticket No.");
        POSEntry.FindFirst();
        _POSSession.ClearAll();
        Clear(_POSSession);
        exit(POSEntry."Entry No.");
    end;

    local procedure InitializeData()
    var
        POSAuditProfile: Record "NPR POS Audit Profile";
        POSAuditLog: Record "NPR POS Audit Log";
        POSStore: Record "NPR POS Store";
        POSPostingProfile: Record "NPR POS Posting Profile";
        LibraryDEFiscal: Codeunit "NPR Library DE Fiscal";
        LibraryPOSMasterData: Codeunit "NPR Library - POS Master Data";
        LibraryERM: Codeunit "Library - ERM";
    begin
        if _Initialized then begin
            // Clean any previous mock session
            _POSSession.ClearAll();
            Clear(_POSSession);
        end else begin
            LibraryDEFiscal.CreatePOSUnit(_POSUnit, POSStore, POSPostingProfile);
            LibraryPOSMasterData.CreateItemForPOSSaleUsage(_Item, _POSUnit, POSStore);
            LibraryPOSMasterData.CreateSalespersonForPOSUsage(_Salesperson);
            _Item."Unit Price" := 10;
            _Item.Modify();
            LibraryERM.CreateReturnReasonCode(_ReturnReason);
            LibraryDEFiscal.CreateVATPostingSetup(POSPostingProfile."VAT Bus. Posting Group", _Item."VAT Prod. Posting Group");
            LibraryDEFiscal.CreatePOSPaymentMethod(_POSPaymentMethod, Enum::"NPR Payment Processing Type"::CASH);
            LibraryDEFiscal.CreateAuditProfileSetup(POSAuditProfile, _POSUnit);

            _Initialized := true;
        end;

        // Restore shared setup that single tests change, so a failed test cannot break the following ones
        _POSUnit.Get(_POSUnit."No.");
        if _POSUnit."POS Restaurant Profile" <> '' then begin
            _POSUnit."POS Restaurant Profile" := '';
            _POSUnit.Modify();
        end;
        POSAuditProfile.Get(_POSUnit."POS Audit Profile");
        if not POSAuditProfile."Audit Log Enabled" then begin
            POSAuditProfile."Audit Log Enabled" := true;
            POSAuditProfile.Modify();
        end;

        POSAuditLog.DeleteAll(true); // Clean between tests
        Commit();
    end;
}